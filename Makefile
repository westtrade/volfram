.PHONY: all help dev watch test build run prod clean fmt check coverage

# Переменные
BINARY_NAME = vanadium
BUILD_DIR   = bin

all: help

help:
	@echo "🌿 Vanadium - Moleculer для V"
	@echo ""
	@echo "Использование:"
	@echo "  make dev       - Запуск песочницы (playground) с автоперезагрузкой (TDD)"
	@echo "  make test      - Запуск всех unit-тестов (scripts/run_tests.sh)"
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
	@for f in playground.v vanadium/*.v vanadium/*/*.v; do \
		v -check-syntax "$$f" || exit 1; \
	done
	@echo "✓ Синтаксис в порядке"
	@$(MAKE) --no-print-directory test

# Очистка
clean:
	rm -rf $(BUILD_DIR)
	rm -f $(BINARY_NAME)
	rm -rf .cache
	rm -rf .tmp

# Проверка синхронизации с оригиналом MoleculerJS
check-constants:
	python3 scripts/check_constants_sync.py

# Покрытие переноса (сколько JS-файлов референса уже имеют V-аналог)
coverage:
	python3 scripts/coverage.py
