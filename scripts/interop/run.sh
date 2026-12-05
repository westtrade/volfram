#!/usr/bin/env bash
# Сквозной тест Volfram ↔ Moleculer по TCP-транспорту.
#
# Поднимает настоящую JS-ноду Moleculer (`scripts/interop/js_node.cjs`) и
# V-ноду (`scripts/interop/v_node.v`) в одном namespace и проверяет обмен
# в ОБЕ стороны:
#
#   JS → V: вызов действия (успех, эхо параметров, ошибка с code/type/data)
#   JS → V: событие `from.js`
#   V → JS: вызов действия на JS-узле (`jsmath.mul`, `jsmath.whoami`)
#   V → JS: событие `from.v`
#
# Использование:
#   bash scripts/interop/run.sh [--no-build] [--secs N]
#
# Переменные окружения:
#   INTEROP_JS_LOG=debug   — подробный лог JS-ноды
#   INTEROP_KEEP=1         — не удалять логи после прогона
#
# Код возврата 0 — все проверки прошли.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" || exit 1

BUILD=1
SECS=8
while [ $# -gt 0 ]; do
	case "$1" in
	--no-build) BUILD=0 ;;
	--secs) shift; SECS="${1:-8}" ;;
	*) echo "неизвестный аргумент: $1" >&2; exit 2 ;;
	esac
	shift
done

OUT=".tmp/interop"
BIN="$OUT/v_node"
VLOG="$OUT/v_node.log"
JSLOG="$OUT/js_node.log"
mkdir -p "$OUT"

if [ ! -d "references/moleculer/node_modules" ]; then
	echo "SKIP: нет references/moleculer/node_modules (нужен npm install в references/moleculer)"
	exit 0
fi

PORT=$(python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
)

if [ "$BUILD" = "1" ]; then
	echo "сборка V-ноды…"
	if ! timeout 600 v -o "$BIN" scripts/interop/v_node.v > "$OUT/build.log" 2>&1; then
		echo "FAIL: сборка V-ноды не прошла"
		grep -E "error:" "$OUT/build.log" | head -20
		exit 1
	fi
elif [ ! -x "$BIN" ]; then
	echo "FAIL: нет $BIN (соберите без --no-build)"
	exit 1
fi

rm -f "$VLOG" "$JSLOG"

# JS-нода стартует первой: V-нода подключается к ней по url-у.
node scripts/interop/js_node.cjs "$PORT" > "$JSLOG" 2>&1 &
JS_PID=$!

sleep 1.5

"$BIN" "$PORT" "$SECS" > "$VLOG" 2>&1
V_CODE=$?

# JS-нода живёт дольше V-ноды (ей нужно дождаться обратных вызовов и события).
for _ in $(seq 1 40); do
	kill -0 "$JS_PID" 2>/dev/null || break
	sleep 0.5
done
kill "$JS_PID" 2>/dev/null
wait "$JS_PID" 2>/dev/null

fail=0
check() {
	local file="$1" pattern="$2" label="$3"
	if grep -qF -- "$pattern" "$file"; then
		echo "  ok   $label"
	else
		echo "  FAIL $label  (нет строки: $pattern)"
		fail=1
	fi
}

echo "проверки JS-ноды ($JSLOG):"
check "$JSLOG" 'INTEROP js.nodes=2' 'js видит две ноды'
check "$JSLOG" 'INTEROP js.services=["$node","jsmath","math"]' 'js получил INFO v-ноды'
check "$JSLOG" 'INTEROP js.call.add=42' 'js → v: вызов math.add'
check "$JSLOG" 'INTEROP js.call.echo={"hello":"from-js"}' 'js → v: параметры доезжают без искажений'
check "$JSLOG" 'INTEROP js.call.fail=boom from V|422|V_BOOM|{"reason":"test"}' 'js → v: ошибка с code/type/data'
check "$JSLOG" 'INTEROP js.event.from.v={"msg":"hello-js","n":9}' 'v → js: событие from.v'
check "$JSLOG" 'INTEROP js.emit.ok=1' 'js → v: событие from.js отправлено'

echo "проверки V-ноды ($VLOG):"
check "$VLOG" 'INTEROP v.ready=true' 'v-нода получила INFO js-узла'
check "$VLOG" 'INTEROP v.call.mul=42' 'v → js: вызов jsmath.mul'
check "$VLOG" 'INTEROP v.call.whoami="js-node"' 'v → js: вызов jsmath.whoami'
check "$VLOG" 'INTEROP v.call.slow="slow-ok"' 'v: локальный вызов при подключённом транзите'
check "$VLOG" 'INTEROP v.event.from.js={"msg":"hello-v","n":7}' 'js → v: событие from.js'
check "$VLOG" 'INTEROP v.emit.ok=1' 'v → js: событие from.v отправлено'
check "$VLOG" 'INTEROP v.stopped=1' 'v-нода штатно остановилась'

if [ "$V_CODE" != "0" ]; then
	echo "FAIL: V-нода завершилась с кодом $V_CODE"
	fail=1
fi

if [ "$fail" = "0" ]; then
	echo "PASS: обмен Volfram ↔ Moleculer работает в обе стороны"
	[ "${INTEROP_KEEP:-0}" = "1" ] || rm -f "$VLOG" "$JSLOG"
	exit 0
fi

echo "FAIL: логи оставлены в $VLOG и $JSLOG"
exit 1
