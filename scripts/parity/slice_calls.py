#!/usr/bin/env python3
"""Вырезает из захвата вызовы нужных модулей — чтобы прогонять группу отдельно.

    python3 scripts/parity/slice_calls.py --mod 'metrics/' --out .tmp/calls_metrics.jsonl
    python3 scripts/parity/slice_calls.py --mod 'utils.js,errors.js' --out .tmp/calls_a.jsonl

`--mod` — префикс пути модуля (можно несколько через запятую). Без `--mod`
копирует всё.
"""

import argparse
import json
import os
import sys


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--mod", default="")
    ap.add_argument("--inp", default="references/moleculer/.capture/calls.jsonl")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    prefixes = [p.strip() for p in args.mod.split(",") if p.strip()]
    kept = 0
    total = 0
    with open(args.inp, encoding="utf8") as src, open(args.out, "w", encoding="utf8") as dst:
        for line in src:
            total += 1
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                continue
            if prefixes and not any(rec["mod"].startswith(p) for p in prefixes):
                continue
            dst.write(line)
            kept += 1
    print(f"{args.out}: {kept} из {total} вызовов")
    return 0


if __name__ == "__main__":
    sys.exit(main())
