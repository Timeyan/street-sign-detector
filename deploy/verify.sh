#!/usr/bin/env bash
# End-to-end проверка развёрнутого стенда Street Sign Detector.
#
# Проверяет:
#   1. HTTP-доступность frontend, API, Grafana, Prometheus;
#   2. состояние таргетов Prometheus (api, worker-cpu);
#   3. полный путь детекции: POST /detect -> Kafka -> worker -> Redis -> GET /result.
#
# Использование:
#   ./deploy/verify.sh
#   HOST=192.168.24.145 ./deploy/verify.sh
#   API_PORT=8000 HTTP_PORT=80 ./deploy/verify.sh
#
# HOST по умолчанию берётся из `terraform output access_host`, если Terraform
# state доступен; иначе используется 192.168.24.145.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

HOST="${HOST:-}"
if [[ -z "$HOST" ]]; then
  if [[ -f "$PROJECT_DIR/../clouds (1).yaml" ]]; then
    export OS_CLIENT_CONFIG_FILE="$PROJECT_DIR/../clouds (1).yaml"
    export OS_CLOUD="${OS_CLOUD:-openstack}"
  fi
  TF_BIN="${TERRAFORM:-$(command -v terraform || true)}"
  if [[ -n "$TF_BIN" && -d "$SCRIPT_DIR/terraform/.terraform" ]]; then
    HOST="$("$TF_BIN" -chdir="$SCRIPT_DIR/terraform" output -raw access_host 2>/dev/null || true)"
  fi
fi
HOST="${HOST:-192.168.24.145}"

HTTP_PORT="${HTTP_PORT:-80}"
API_PORT="${API_PORT:-8000}"
GRAFANA_PORT="${GRAFANA_PORT:-3000}"
PROMETHEUS_PORT="${PROMETHEUS_PORT:-9090}"

HTTP_URL="http://${HOST}"
if [[ "$HTTP_PORT" != "80" ]]; then
  HTTP_URL="http://${HOST}:${HTTP_PORT}"
fi
API_URL="http://${HOST}:${API_PORT}"
GRAFANA_URL="http://${HOST}:${GRAFANA_PORT}"
PROM_URL="http://${HOST}:${PROMETHEUS_PORT}"

TEST_IMAGE="$PROJECT_DIR/tests/test_data/test_image.jpg"

pass=0
fail=0

ok() {
  printf '  [ OK ] %s\n' "$1"
  pass=$((pass + 1))
}

bad() {
  printf '  [FAIL] %s\n' "$1"
  fail=$((fail + 1))
}

check_url() {
  local name="$1" url="$2" expected="${3:-200}" code
  code="$(curl -sS -o /dev/null -m 10 -w '%{http_code}' "$url" 2>/dev/null || true)"
  if [[ "$code" == "$expected" ]]; then
    ok "$name: $url -> $code"
  else
    bad "$name: $url -> ${code:-no response} (ожидался $expected)"
  fi
}

json_field() {
  local field="$1"
  python3 -c '
import json, sys
field = sys.argv[1]
try:
    value = json.load(sys.stdin).get(field, "")
except Exception:
    value = ""
print(value if value is not None else "")
' "$field"
}

echo "Street Sign Detector: проверка стенда"
echo "  host:       $HOST"
echo "  frontend:   $HTTP_URL"
echo "  api:        $API_URL"
echo "  grafana:    $GRAFANA_URL"
echo "  prometheus: $PROM_URL"
echo

echo "1. HTTP-эндпоинты"
check_url "frontend" "$HTTP_URL/"
check_url "frontend -> API /health" "$HTTP_URL/health"
check_url "API /health" "$API_URL/health"
check_url "Swagger /docs" "$API_URL/docs"
check_url "Grafana /api/health" "$GRAFANA_URL/api/health"
check_url "Prometheus /-/ready" "$PROM_URL/-/ready"
echo

echo "2. Таргеты Prometheus"
targets_json="$(curl -fsS -m 10 "$PROM_URL/api/v1/targets" 2>/dev/null || true)"
targets="$(printf '%s' "$targets_json" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
    items = data["data"]["activeTargets"]
    print(" ".join(sorted(str(t["labels"].get("job", "?")) + "=" + str(t.get("health", "?")) for t in items)))
except Exception:
    print("")
' 2>/dev/null || true)"
if [[ -z "$targets" ]]; then
  bad "не удалось прочитать /api/v1/targets"
else
  echo "  $targets"
  for job in api worker-cpu; do
    if [[ " $targets " == *" $job=up "* ]]; then
      ok "target $job = up"
    else
      bad "target $job не в состоянии up"
    fi
  done
fi
echo

echo "3. Сквозная детекция (POST /detect -> worker -> GET /result)"
if [[ ! -f "$TEST_IMAGE" ]]; then
  bad "нет тестового изображения: $TEST_IMAGE"
else
  response="$(curl -fsS -m 30 \
    -F "file=@${TEST_IMAGE};type=image/jpeg" \
    -F "confidence_threshold=0.5" \
    "$API_URL/detect" 2>/dev/null || true)"
  task_id="$(printf '%s' "$response" | json_field task_id 2>/dev/null || true)"
  if [[ -z "$task_id" ]]; then
    bad "POST /detect не вернул task_id: ${response:-no response}"
  else
    ok "задача создана: $task_id"
    result=""
    status=""
    for _ in $(seq 1 60); do
      result="$(curl -fsS -m 10 "$API_URL/result/$task_id" 2>/dev/null || true)"
      status="$(printf '%s' "$result" | json_field status 2>/dev/null || true)"
      case "$status" in
        completed|failed) break ;;
      esac
      sleep 2
    done
    detections="$(printf '%s' "$result" | python3 -c '
import json, sys
try:
    print(len(json.load(sys.stdin).get("detections") or []))
except Exception:
    print(0)
' 2>/dev/null || echo 0)"
    error_message="$(printf '%s' "$result" | json_field error_message 2>/dev/null || true)"
    if [[ "$status" == "completed" && "$detections" -gt 0 ]]; then
      ok "задача $task_id завершена, найдено объектов: $detections"
    else
      bad "задача $task_id: status=${status:-timeout}, objects=$detections, error=${error_message:-none}"
    fi
  fi
fi
echo

echo "Итог: $pass проверок успешно, $fail с ошибками"
if (( fail > 0 )); then
  exit 1
fi
