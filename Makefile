.PHONY: all help dev watch test interop build run prod clean fmt check coverage

# Переменные
BINARY_NAME = volfram
BUILD_DIR   = bin

all: help

help:
	@echo "🌿 Volfram - Moleculer для V"
	@echo ""
	@echo "Использование:"
	@echo "  make dev       - Запуск песочницы (playground) с автоперезагрузкой (TDD)"
	@echo "  make test      - Запуск всех unit-тестов (scripts/run_tests.sh)"
	@echo "  make interop   - Сквозной тест Volfram <-> Moleculer (scripts/interop/run.sh)"
	@echo "  make build     - Быстрая сборка для разработки"
	@echo "  make run       - Сборка и запуск бинарника"
	@echo "  make prod      - Оптимизированная сборка для продакшена"
	@echo "  make fmt       - Автоматическое форматирование кода"
	@echo "  make check     - Проверка синтаксиса всех .v файлов + тесты"
	@echo "  make coverage  - Сколько JS-файлов Moleculer уже перенесено"
	@echo "  make clean     - Очистка артефактов сборки и кэша"
	@echo ""

# Разработка с автоперезагрузкой (файл playground.v)
dev:
	v watch run -new-compiler playground.v

# Запуск тестов (обход бага `v test` в read-only VROOT — см. scripts/run_tests.sh)
test:
	bash scripts/run_tests.sh

# Сквозной interop-тест с настоящим JS-брокером Moleculer (нужен npm install
# в references/moleculer; без node_modules тест печатает SKIP и выходит с 0)
interop:
	bash scripts/interop/run.sh

# Сборка для разработки (быстрая компиляция, без оптимизации)
build:
	mkdir -p $(BUILD_DIR)
	v -new-compiler -g -o $(BUILD_DIR)/$(BINARY_NAME) .

# Сборка и сразу запуск
run: build
	./$(BUILD_DIR)/$(BINARY_NAME)

# Продакшен-сборка (максимальная оптимизация)
prod:
	mkdir -p $(BUILD_DIR)
	v -new-compiler -prod -o $(BUILD_DIR)/$(BINARY_NAME) .

# Форматирование кода (аналог gofmt/prettier)
fmt:
	v fmt -w .

# Проверка синтаксиса всех .v файлов + тесты (v check в V 0.5.2 отсутствует)
check:
	@for f in playground.v volfram/*.v volfram/*/*.v; do \
		[ -f "$$f" ] || continue; \
		v -check-syntax "$$f" || exit 1; \
	done
	@echo "✓ Синтаксис в порядке"
	@$(MAKE) --no-print-directory test

# Очистка
clean:
	rm -rf $(BUILD_DIR)
	@if [ -f "$(BINARY_NAME)" ]; then rm -f "$(BINARY_NAME)"; fi
	rm -rf .cache
	rm -rf .tmp

# Проверка синхронизации с оригиналом MoleculerJS
check-constants:
	python3 scripts/check_constants_sync.py

# Покрытие переноса (сколько JS-файлов референса уже имеют V-аналог)
coverage:
	python3 scripts/coverage.py
