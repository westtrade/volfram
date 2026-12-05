#!/usr/bin/env bash
# Прогон unit-тестов Volfram без `v test`.
#
# Почему не `v test`: в этом окружении V установлен в read-only каталог
# ($VROOT/cmd/tools), и `vtest` не может создать там временный C-каталог:
#   failed to create C build directory .../cmd/tools/.vtest.v3cc.*: Read-only file system
# Поэтому каждый *_test.v компилируется в .tmp/build и запускается напрямую.
#
# Прогон параллельный: каждая тестовая программа — отдельная сборка пакета
# (~20 с, пик ~900 MB), поэтому последовательный прогон 133 файлов занимал
# ~45 минут. Параллельность задаётся VOLFRAM_JOBS (по умолчанию 2).

# Жёсткие таймауты обязательны: при внутренней ошибке компилятора V 0.5.2
# (например `'string' has no member named '__v_sum_type_tag__'`) он пытается
# пересобрать себя через `make v1`, падает на read-only каталоге V и ЗАВИСАЕТ.
# Без таймаута весь пул заданий встаёт навсегда.
set -uo pipefail

cd "$(dirname "$0")/.."

# Каталог сборки уникален для каждого запуска. Раньше он был общим
# (`.tmp/build`), и два одновременных прогона (например, агент гоняет свои
# файлы, пока идёт общий прогон) затирали друг другу `<name>.result`:
# сводка показывала «результат прогона потерян» для половины файлов.
# Плюс каждый запуск чистил чужие бинарники, оставляя после себя 300+ MB.
BUILD_DIR=".tmp/build/run-$$"
mkdir -p "$BUILD_DIR"
cleanup() { rm -rf "$BUILD_DIR"; }
trap cleanup EXIT

# Защита от зависания машины.
#
# Лимит адресного пространства на процесс (по умолчанию 8 GiB, переопределяется
# VOLFRAM_MEM_KB) и НИКОГДА -no-memory-limit: при реальном OOM он позволяет
# компилятору съесть всю RAM и подвесить систему. Историческая справка: пакет
# когда-то требовал 15.6 GB из-за квадратичного роста `__v3_autostr`; после
# явных `str()` в `volfram/zz_str_overrides.v` — 866 MB. Если лимит снова
# начал упираться, значит появилась структура с `Dyn`-полем без `str()`.
JOBS="${VOLFRAM_JOBS:-2}"
# Общий бюджет памяти на ВСЕ параллельные сборки. Раньше лимит задавался
# на процесс (8 GiB) при 4 заданиях — это 32 GiB на 30 GB RAM, и машина
# подвисала. Теперь делим общий бюджет на число заданий.
TOTAL_KB="${VOLFRAM_TOTAL_KB:-10485760}" # 10 GiB на весь прогон
MEM_KB="${VOLFRAM_MEM_KB:-$((TOTAL_KB / JOBS))}"
COMPILE_TIMEOUT="${VOLFRAM_COMPILE_TIMEOUT:-300}" # секунд на сборку одного файла
RUN_TIMEOUT="${VOLFRAM_RUN_TIMEOUT:-120}"        # секунд на прогон одного файла
ulimit -v "$MEM_KB" 2>/dev/null || echo "⚠ не удалось выставить ulimit -v $MEM_KB"

# Тесты ищутся и в корне пакета, и в подпакетах (volfram/core, volfram/mid, ...).
test_files() {
	for f in volfram/*_test.v volfram/*/*_test.v; do
		[ -e "$f" ] && printf '%s\n' "$f"
	done
}

# Имя бинаря включает подпакет, чтобы core/errors_test и top/errors_test не сталкивались.
binary_name() {
	printf '%s' "$1" | sed -e 's|^volfram/||' -e 's|\.v$||' -e 's|/|_|g'
}

# run_one — собрать и запустить один тестовый файл.
# Результат пишется в $BUILD_DIR/<name>.result как одна строка: ok|compile|oom|fail,
# чтобы параллельные задания не перемешивали вывод.
run_one() {
	local f="$1"
	local name log
	name="$(binary_name "$f")"
	log="$BUILD_DIR/$name.compile.log"
	timeout "$COMPILE_TIMEOUT" v -skip-unused -o "$BUILD_DIR/$name" "$f" >"$log" 2>&1
	local rc=$?
	if [ "$rc" -ne 0 ]; then
		if [ "$rc" -eq 124 ]; then
			printf 'timeout\n' >"$BUILD_DIR/$name.result"
		elif grep -qE "could not allocate|memory usage reached|Cannot allocate memory" "$log"; then
			printf 'oom\n' >"$BUILD_DIR/$name.result"
		else
			printf 'compile\n' >"$BUILD_DIR/$name.result"
		fi
		return 0
	fi
	if timeout "$RUN_TIMEOUT" "./$BUILD_DIR/$name" >"$BUILD_DIR/$name.run.log" 2>&1; then
		printf 'ok\n' >"$BUILD_DIR/$name.result"
	else
		printf 'fail\n' >"$BUILD_DIR/$name.result"
	fi
}

# Фильтр по подстроке имени файла: `scripts/run_tests.sh registry cacher`.
selected=()
while IFS= read -r f; do
	if [ "$#" -gt 0 ]; then
		matched=0
		for pat in "$@"; do
			case "$f" in *"$pat"*) matched=1 ;; esac
		done
		[ "$matched" -eq 1 ] || continue
	fi
	selected+=("$f")
done < <(test_files)

count="${#selected[@]}"
if [ "$count" -eq 0 ]; then
	echo "Тестов не найдено (volfram/**/*_test.v)"
	exit 1
fi

echo "Прогон $count тестовых файлов, параллельно: $JOBS (лимит ${MEM_KB} KB/процесс, всего ${TOTAL_KB} KB)"

# Пул заданий без xargs: держим не больше $JOBS процессов одновременно.
running=0
for f in "${selected[@]}"; do
	run_one "$f" &
	running=$((running + 1))
	if [ "$running" -ge "$JOBS" ]; then
		wait -n 2>/dev/null || true
		running=$((running - 1))
	fi
done
wait

# Сводка в порядке имён файлов (детерминированная, удобно сравнивать прогоны).
fail=0
oom=0
for f in "${selected[@]}"; do
	name="$(binary_name "$f")"
	result="$(cat "$BUILD_DIR/$name.result" 2>/dev/null || echo missing)"
	case "$result" in
		ok)
			echo "✓ $f"
			;;
		compile)
			fail=$((fail + 1))
			echo "✗ $f — не компилируется"
			grep -E "error:" "$BUILD_DIR/$name.compile.log" 2>/dev/null | head -5
			;;
		oom)
			fail=$((fail + 1))
			oom=$((oom + 1))
			echo "✗ $f — не влезло в лимит памяти (${MEM_KB} KB)"
			;;
		timeout)
			fail=$((fail + 1))
			echo "✗ $f — сборка не уложилась в ${COMPILE_TIMEOUT} с (компилятор завис)"
			tail -5 "$BUILD_DIR/$name.compile.log" 2>/dev/null
			;;
		fail)
			fail=$((fail + 1))
			echo "✗ $f — тесты упали"
			tail -20 "$BUILD_DIR/$name.run.log" 2>/dev/null
			;;
		*)
			fail=$((fail + 1))
			echo "✗ $f — результат прогона потерян"
			;;
	esac
done

if [ "$oom" -ne 0 ]; then
	echo "⚠ $oom из $count сборок упёрлись в лимит памяти."
	echo "  Проверьте, не появилась ли структура с Dyn-полем без явного str()"
	echo "  (см. volfram/zz_str_overrides.v и docs/migration-status.md)."
	echo "  Не снимайте лимит через -no-memory-limit — это вешает машину."
fi

if [ "$fail" -ne 0 ]; then
	echo "❌ Падающих тестовых файлов: $fail из $count"
	exit 1
fi

echo "✅ Все $count тестовых файлов прошли"
