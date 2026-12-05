#!/usr/bin/env bash
# run_replay.sh — прогон проигрывателя по большому захвату кусками.
#
# Зачем кусками: V не освобождает память (сборщика мусора по умолчанию нет),
# поэтому один процесс на 200k записей съедает больше 25 ГБ и его убивает
# OOM. Захват режется на куски по N строк, каждый проигрывается своим
# процессом, отчёты складываются по (модуль, операция).
#
# Куски режутся ПО ХОДУ: на диске живёт не больше JOBS кусков. Раньше
# `split` выкладывал весь захват целиком, и прогон по захвату в 2 ГБ требовал
# ещё 2 ГБ свободного места — при заполненном диске это блокировало проверку.
#
# Использование:
#   bash scripts/parity/run_replay.sh [calls.jsonl] [out.tsv] [chunk_lines] [jobs]
#
# По умолчанию: .tmp/calls_full.jsonl → .tmp/parity_report.tsv, 20000 строк,
# 2 параллельных процесса.

set -euo pipefail

CALLS=${1:-.tmp/calls_full.jsonl}
OUT=${2:-.tmp/parity_report.tsv}
CHUNK=${3:-20000}
JOBS=${4:-2}

# Бинарь пересобирается скриптом build_impls.py + v; имя единое, чтобы
# пересборка не оставалась незамеченной (раньше здесь стоял отдельный
# .tmp/replay_all, и полный отчёт считался по устаревшему бинарю).
BIN=${REPLAY_BIN:-.tmp/replay_bin}
CHUNK_DIR=.tmp/replay_chunks

if [[ ! -x $BIN ]]; then
	echo "нет $BIN — соберите: v -o $BIN scripts/parity/replay/" >&2
	exit 1
fi
if [[ ! -f $CALLS ]]; then
	echo "нет входного файла $CALLS" >&2
	exit 1
fi

rm -rf "$CHUNK_DIR"
mkdir -p "$CHUNK_DIR"

python3 - "$CALLS" "$OUT" "$CHUNK" "$JOBS" "$BIN" "$CHUNK_DIR" <<'PY'
import os
import subprocess
import sys

calls, out, chunk, jobs, binary, chunk_dir = sys.argv[1:7]
chunk = int(chunk)
jobs = max(1, int(jobs))

rows = {}
order = []
# Побочный отчёт по кейсам (spec/test): тот же проход, но группировка по
# тесту, а не по операции — из него `case_coverage.py` берёт точные статусы.
case_rows = {}
case_order = []
log = open(os.path.join(chunk_dir, "log.txt"), "w", encoding="utf-8")
running = []  # (путь куска, процесс)
failed = False


def collect(part, proc):
	"""Дождаться куска, влить его отчёт, удалить кусок."""
	global failed
	proc.wait()
	tsv = part + ".tsv"
	if proc.returncode != 0:
		failed = True
		print(f"проигрыватель упал на {part} (код {proc.returncode})", file=sys.stderr)
		return
	with open(tsv, encoding="utf-8") as f:
		for line in f:
			parts = line.rstrip("\n").split("\t")
			if len(parts) != 7:
				continue
			mod, op = parts[0], parts[1]
			nums = [int(x) for x in parts[2:]]
			key = (mod, op)
			if key not in rows:
				rows[key] = nums
				order.append(key)
			else:
				rows[key] = [a + b for a, b in zip(rows[key], nums)]
	cases_tsv = part + ".cases.tsv"
	if os.path.exists(cases_tsv):
		with open(cases_tsv, encoding="utf-8") as f:
			for line in f:
				parts = line.rstrip("\n").split("\t")
				if len(parts) != 7:
					continue
				key = (parts[0], parts[1])
				nums = [int(x) for x in parts[2:]]
				if key not in case_rows:
					case_rows[key] = nums
					case_order.append(key)
				else:
					case_rows[key] = [a + b for a, b in zip(case_rows[key], nums)]
		os.remove(cases_tsv)
	os.remove(tsv)
	os.remove(part)


index = 0
with open(calls, encoding="utf-8") as src:
	while not failed:
		lines = []
		for _ in range(chunk):
			line = src.readline()
			if not line:
				break
			lines.append(line)
		if not lines:
			break
		part = os.path.join(chunk_dir, "part-%04d" % index)
		index += 1
		with open(part, "w", encoding="utf-8") as dst:
			dst.writelines(lines)
		proc = subprocess.Popen(
			[binary, part, part + ".tsv"], stdout=log, stderr=subprocess.STDOUT
		)
		running.append((part, proc))
		while len(running) >= jobs:
			collect(*running.pop(0))

for item in running:
	collect(*item)
log.close()

if failed:
	print("лог: " + os.path.join(chunk_dir, "log.txt"), file=sys.stderr)
	sys.exit(1)

with open(out, "w", encoding="utf-8") as f:
	for key in order:
		f.write("\t".join([key[0], key[1]] + [str(n) for n in rows[key]]) + "\n")

cases_out = out.replace(".tsv", ".cases.tsv")
with open(cases_out, "w", encoding="utf-8") as f:
	for key in case_order:
		f.write("\t".join([key[0], key[1]] + [str(n) for n in case_rows[key]]) + "\n")

total = sum(r[0] for r in rows.values())
match = sum(r[1] for r in rows.values())
differ = sum(r[2] for r in rows.values())
no_impl = sum(r[3] for r in rows.values())
nondet = sum(r[4] for r in rows.values())
compared = match + differ
pct = (100.0 * match / compared) if compared else 0.0
print(f"кусков: {index}, строк в куске: {chunk}, параллельно: {jobs}")
print(f"операций: {len(rows)}")
print(f"проиграно вызовов:   {total}")
print(f"совпало:             {match}")
print(f"расхождений:         {differ}")
print(f"нет в V:             {no_impl}")
print(f"недетерм.:           {nondet}")
print(f"совпадение: {pct:.2f}% из {compared} сверенных")
print(f"кейсов в отчёте: {len(case_rows)}")
print(f"отчёт: {out}")
PY

rm -rf "$CHUNK_DIR"
