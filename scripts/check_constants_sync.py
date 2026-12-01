#!/usr/bin/env python3
"""
Проверяет синхронизацию между src/constants.v и constants.js.

Источник берётся из локального клона references/moleculer/src/constants.js
(в .gitignore), сеть используется только если клона нет.
"""

import re
import sys
import urllib.request
from pathlib import Path

CONSTANTS_JS_URL = "https://raw.githubusercontent.com/moleculerjs/moleculer/master/src/constants.js"
# Локальный клон референса (см. .gitignore: /references/ не коммитится)
LOCAL_JS_FILE = Path("references/moleculer/src/constants.js")
LOCAL_V_FILE = Path("src/constants.v")


def load_js_constants():
    """Читает constants.js из локального клона, иначе скачивает из GitHub.

    Возвращает (содержимое, описание источника).
    """
    if LOCAL_JS_FILE.exists():
        return LOCAL_JS_FILE.read_text(), str(LOCAL_JS_FILE)

    try:
        with urllib.request.urlopen(CONSTANTS_JS_URL, timeout=10) as response:
            return response.read().decode('utf-8'), CONSTANTS_JS_URL
    except Exception as e:
        print(f"❌ Нет локального {LOCAL_JS_FILE} и не удалось скачать constants.js: {e}")
        print("   Клонируйте референс: git clone https://github.com/moleculerjs/moleculer references/moleculer")
        sys.exit(2)


def fetch_remote_constants():
    """Извлекает пары key-value из constants.js"""
    content, _ = load_js_constants()

    # Парсим JS-объект через regex
    # Ищем строки вида:   CIRCUIT_CLOSE: "close",
    pattern = r'^\s*([A-Z_]+):\s*"([^"]+)"\s*,?\s*$'
    matches = re.findall(pattern, content, re.MULTILINE)
    
    return {key: value for key, value in matches}


def parse_local_v_constants():
    """Парсит constants.v и извлекает пары констант"""
    if not LOCAL_V_FILE.exists():
        print(f"❌ Файл {LOCAL_V_FILE} не найден")
        sys.exit(2)

    content = LOCAL_V_FILE.read_text()
    
    # Парсим константы вида: failed_processing_packet = "failedProcessingPacket"
    pattern = r'^\s*([a-z_]+)\s*=\s*"([^"]+)"\s*$'
    matches = re.findall(pattern, content, re.MULTILINE)
    
    # Также извлекаем значения enum CircuitState
    enum_pattern = r'pub enum CircuitState\s*\{([^}]+)\}'
    enum_match = re.search(enum_pattern, content)
    enum_values = []
    if enum_match:
        enum_body = enum_match.group(1)
        enum_values = re.findall(r'^\s*([a-z_]+)\s*$', enum_body, re.MULTILINE)
    
    return dict(matches), enum_values


def normalize_key(js_key):
    """Конвертирует JS-ключ (UPPER_SNAKE) в V-имя (lower_snake)"""
    return js_key.lower()


def check_sync():
    """Основная функция проверки синхронизации"""
    print("🔍 Проверка синхронизации констант...")
    source = str(LOCAL_JS_FILE) if LOCAL_JS_FILE.exists() else CONSTANTS_JS_URL
    print(f"   Источник: {source}")
    print(f"   Локально: {LOCAL_V_FILE}")
    print()

    remote = fetch_remote_constants()
    local, enum_values = parse_local_v_constants()

    errors = []
    
    # 1. Проверяем, что все JS-константы есть в V
    for js_key, js_value in remote.items():
        v_key = normalize_key(js_key)
        
        # Проверяем, не CircuitState ли это (они в enum, не в const)
        if js_key.startswith("CIRCUIT_"):
            expected_enum_name = js_key.replace("CIRCUIT_", "").lower()
            if expected_enum_name not in enum_values:
                errors.append(f"❌ Отсутствует в CircuitState: {expected_enum_name} (ожидалось из {js_key}={js_value})")
            elif enum_values[enum_values.index(expected_enum_name)] != expected_enum_name:
                errors.append(f"❌ Значение enum не совпадает: {js_key}={js_value}")
        else:
            # Обычная константа
            if v_key not in local:
                errors.append(f"❌ Отсутствует в constants.v: {v_key} (из {js_key}={js_value})")
            elif local[v_key] != js_value:
                errors.append(f"❌ Значение не совпадает: {v_key}='{local[v_key]}' ≠ {js_key}='{js_value}'")

    # 2. Проверяем, что в V нет лишних констант (которые удалили из JS)
    # Но только те, которые явно соответствуют JS-ключам (без packet_type_ и других наших расширений)
    js_normalized_keys = {normalize_key(k) for k in remote.keys() if not k.startswith("CIRCUIT_")}
    enum_js_keys = {k.replace("CIRCUIT_", "").lower() for k in remote.keys() if k.startswith("CIRCUIT_")}
    
    # Разрешённые "наши" расширения (не из оригинала)
    our_extensions = {
        'protocol_version',
        'packet_type_request', 'packet_type_response', 'packet_type_event',
        'packet_type_discover', 'packet_type_info', 'packet_type_disconnect',
        'packet_type_heartbeat', 'packet_type_ping', 'packet_type_pong',
    }
    
    for v_key in local.keys():
        if v_key not in js_normalized_keys and v_key not in our_extensions:
            errors.append(f"⚠️  Лишняя константа в V (нет в оригинале): {v_key}={local[v_key]}")
    
    for ev in enum_values:
        if ev not in enum_js_keys:
            errors.append(f"⚠️  Лишнее значение enum в V (нет в оригинале): CircuitState.{ev}")

    # 3. Выводим результаты
    if errors:
        print(f"❌ Обнаружено расхождений: {len(errors)}\n")
        for err in errors:
            print(f"   {err}")
        print(f"\n🔗 Проверьте изменения: {CONSTANTS_JS_URL}")
        return 1
    else:
        print(f"✅ Все {len(remote)} констант из MoleculerJS совпадают с constants.v")
        print(f"   (включая {len(enum_values)} значений CircuitState)")
        return 0


if __name__ == "__main__":
    sys.exit(check_sync())