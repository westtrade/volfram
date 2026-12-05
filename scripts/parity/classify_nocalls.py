#!/usr/bin/env python3
"""Классификация кейсов без вызовов по причине, видимой в исходнике спека.

Кейс попадает в `no-calls`, когда ни одного JSON-вызова из него не записалось.
Причин ровно три (см. `docs/test-parity-remaining.md`), и они различимы по
тексту теста:

  * `instance` — аргумент или результат вызова класс-инстанс/функция:
    кодировщик ставит `skip`, и запись не пишется;
  * `async`    — таймеры, промисы, `Date.now()`: значения недетерминированы,
    а вызовы внутри `await`-цепочек не успевают записаться;
  * `external` — сокеты, `net.Server`, внешние клиенты (Redis/NATS/Kafka/AMQP):
    в V-порте их нет, сравнивать нечего.

Классификация эвристическая: приоритет у `external` (если тест поднимает
сокет или внешний клиент, остальное уже не важно), затем `instance`, затем
`async`. Кейс, не подошедший ни под один признак, помечается `unknown` — такие
надо смотреть руками.

Запуск:
    python3 scripts/parity/classify_nocalls.py \
        --coverage .tmp/case_cov28.json \
        --out .tmp/nocalls28.json --markdown .tmp/nocalls28.md
"""
import argparse
import json
import os
import re
from collections import Counter, defaultdict

# Признаки внешнего мира: сокеты и клиенты, которых в порте нет.
EXTERNAL = re.compile(
    r"\bnet\.(?:createServer|connect|Socket)\b"
    r"|\bnew\s+net\.Server\b"
    r"|\bcreateConnection\b"
    r"|\bredis\b|\bioredis\b"
    r"|\bnats\b|\bkafka\b|\bamqp10?\b|\bmqtt\b"
    r"|\bcreateServer\b|\blisten\s*\(",
    re.IGNORECASE,
)

# Признаки «аргумент не кодируется»: конструктор, экземпляр, функция.
INSTANCE = re.compile(
    r"\bnew\s+(?:[A-Z][\w]*\.)?[A-Z][\w]*\s*\("
    r"|\.toBeInstanceOf\s*\("
    r"|\bjest\.fn\s*\(|\bjest\.spyOn\s*\(|\bjest\.mock\s*\(",
)

# Признаки асинхронщины и времени.
ASYNC = re.compile(
    r"\bsetTimeout\b|\bsetInterval\b|\bsetImmediate\b"
    r"|\buseFakeTimers\b|\blolex\b|\badvanceTimersByTime\b"
    r"|\bawait\b|\bnew\s+Promise\b|\bresolves\b|\brejects\b"
    r"|\bDate\.now\b|\bprocess\.hrtime\b|\bdelay\s*\(",
)

# Признаки «проверяется идентичность обработчика»: мидлвары отдают функцию,
# и спек сравнивает её с исходной (`expect(newHandler).toBe(handler)`).
# Обернуть такую функцию инструментатором нельзя — обёртка меняет идентичность,
# и тест падает; вызовов в захвате поэтому нет ни одного.
WRAP_IDENTITY = re.compile(
    r"\.not\.toBe\(\s*handler\s*\)|\.toBe\(\s*handler\s*\)"
    r"|\.toBe\(\s*handler\d?\s*\)|\.toBe\(\s*originalHandler\s*\)"
    r"|expect\(mw\.\w+\)\.toBeInstanceOf\(Function\)"
    r"|\.call\(broker,\s*handler\b",
)

# Признаки промисов: в V их нет, значения недетерминированы.
PROMISE = re.compile(
    r"\bPromise\.(?:resolve|reject|all|race|mapSeries|method|delay|allSettled)\b"
    r"|\bnew\s+Promise\b|\bprotectReject\b",
)

# Приоритет: внешнее перекрывает остальное, потом идентичность обработчика,
# потом инстансы, промисы и асинхронность.
ORDER = ("external", "wrap-identity", "instance", "promise", "async")


def load_cases(path):
    doc = json.load(open(path, encoding="utf-8"))
    out = {}
    for item in doc.get("items") or []:
        out[item["id"]] = {
            "spec": item["spec"],
            "line": item["line"],
            "name": " ".join(item["describe"] + [item["title"]]),
        }
    return out


def load_nocalls(path):
    doc = json.load(open(path, encoding="utf-8"))
    cases = doc.get("cases") or doc
    out = []
    for cid, value in cases.items():
        status = value["status"] if isinstance(value, dict) else value
        if status == "no-calls":
            out.append(cid)
    return out


def test_body(source_lines, start_line):
    """Тело теста: от строки объявления до закрытия `it(...)`.

    Грубое деление по отступу: тело заканчивается на первой строке, которая
    начинается с того же отступа, что и `it(`, и содержит `);`.
    """
    idx = max(0, start_line - 1)
    if idx >= len(source_lines):
        return ""
    first = source_lines[idx]
    indent = len(first) - len(first.lstrip())
    body = [first]
    for line in source_lines[idx + 1 :]:
        stripped = line.strip()
        cur = len(line) - len(line.lstrip())
        if stripped.startswith(("it(", "it.each(", "describe(")) and cur <= indent:
            break
        body.append(line)
        if stripped == "});" and cur <= indent:
            break
        if len(body) > 400:
            break
    return "\n".join(body)


def classify(body):
    hits = []
    if EXTERNAL.search(body):
        hits.append("external")
    if WRAP_IDENTITY.search(body):
        hits.append("wrap-identity")
    if INSTANCE.search(body):
        hits.append("instance")
    if PROMISE.search(body):
        hits.append("promise")
    if ASYNC.search(body):
        hits.append("async")
    for kind in ORDER:
        if kind in hits:
            return kind, hits
    return "unknown", hits


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--coverage", required=True, help="итог case_coverage.py (JSON)")
    ap.add_argument("--cases", default="docs/test-cases.json")
    ap.add_argument("--root", default="references/moleculer/test")
    ap.add_argument("--out", default=".tmp/nocalls.json")
    ap.add_argument("--markdown", default="")
    args = ap.parse_args()

    cases = load_cases(args.cases)
    ids = load_nocalls(args.coverage)

    sources = {}
    result = {}
    by_spec = Counter()
    by_kind = Counter()
    for cid in ids:
        case = cases.get(cid)
        if case is None:
            continue
        spec = case["spec"]
        path = os.path.join(args.root, spec)
        if spec not in sources:
            try:
                sources[spec] = open(path, encoding="utf-8").read().split("\n")
            except OSError:
                sources[spec] = []
        body = test_body(sources[spec], case["line"])
        kind, hits = classify(body)
        result[cid] = {
            "spec": spec,
            "line": case["line"],
            "name": case["name"],
            "kind": kind,
            "hits": hits,
        }
        by_spec[spec] += 1
        by_kind[kind] += 1

    json.dump(
        {"total": len(result), "by_kind": dict(by_kind), "cases": result},
        open(args.out, "w", encoding="utf-8"),
        ensure_ascii=False,
        indent=1,
    )

    print(f"кейсов без вызовов: {len(result)}")
    for kind in ORDER + ("unknown",):
        print(f"  {kind:9s} {by_kind.get(kind, 0)}")

    if args.markdown:
        lines = ["| площадь | кейсов | причина |", "|---|---:|---|"]
        kinds_by_spec = defaultdict(Counter)
        for cid, item in result.items():
            kinds_by_spec[item["spec"]][item["kind"]] += 1
        for spec, counter in sorted(kinds_by_spec.items(), key=lambda kv: -sum(kv[1].values())):
            reason = ", ".join(f"{k} {v}" for k, v in counter.most_common())
            lines.append(f"| `{spec}` | {sum(counter.values())} | {reason} |")
        open(args.markdown, "w", encoding="utf-8").write("\n".join(lines) + "\n")
        print(f"таблица: {args.markdown}")


if __name__ == "__main__":
    main()
