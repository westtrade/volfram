# Бриф: покрытие операций JS-модулей в V-проигрывателе

Задача: для группы JS-модулей MoleculerJS сделать так, чтобы **все** снятые из
JS-тестов вызовы этих модулей повторялись на V-реализации и совпадали.

## Что уже есть

| файл | назначение |
| --- | --- |
| `.tmp/calls_full.jsonl` | 186495 вызовов из 102 модулей: `{"mod","op","self","self_after","args","ok","result"\|"error"}`. Это эталон поведения. **Только из `.tmp`**: `capture.js` стирает `.capture/` при каждом прогоне, поэтому рабочий срез держим здесь. |
| `scripts/parity/recorder.js` | как снимаются вызовы (менять не нужно). |
| `scripts/parity/capture.js` | пересъёмка эталона из JS-тестов (нужна редко). |
| `scripts/parity/slice_calls.py` | вырезать вызовы своей группы: `--mod 'metrics/'`. |
| `scripts/parity/replay/*.v` | проигрыватель: `wire.v` (декодирование/сравнение), `ops_<группа>.v` (резолверы), `impl_registry.v` (**генерируется**). |
| `scripts/parity/build_impls.py` | собирает `impl_registry.v` из маркеров `// impl:`. |
| `docs/test-parity-plan.md` | план и текущее состояние. |

## Как добавить свою группу

1. Создать `scripts/parity/replay/ops_<группа>.v`:

```v
module main

import volfram

// Модули, которые обслуживает группа.
const group_metrics_mods = ['metrics/registry.js', 'metrics/index.js']

fn op_metrics(op string, args []volfram.Dyn) !volfram.Dyn {
	a0 := if args.len > 0 { args[0] } else { Undef{} }
	match op {
		// impl: metrics/registry.js|MetricRegistry#set
		'MetricRegistry#set' { return metric_registry_set(a0, args[1..]) }
		else { return error('нет резолвера') }
	}
}
```

2. Над каждой реализованной веткой — маркер `// impl: <mod>|<op>` **без кавычек**.
   Маркер — единственный источник правды: пара без маркера считается непокрытой.
3. Собрать и прогнать:

```bash
python3 scripts/parity/slice_calls.py --mod 'metrics/' --out .tmp/calls_metrics.jsonl
python3 scripts/parity/build_impls.py
v -o .tmp/replay_bin scripts/parity/replay/     # компиляция ~10-20 с
./.tmp/replay_bin .tmp/calls_metrics.jsonl .tmp/report_metrics.tsv
```

4. Смотреть свои строки: `grep '^metrics/' .tmp/report_metrics.tsv`
   (`total match differ no_impl nondet`) и примеры расхождений в
   `.tmp/report_metrics.diff.md`.

## Правила

- **`impl_registry.v` не править** — он генерируется `build_impls.py`.
- **Чужие `ops_*.v` не трогать.** Свой модуль объявляется только в одной группе
  (`build_impls.py` падает на дубликате).
- **Не выдавать непроверенное за проверенное.** Если в пакете `volfram` нет
  функции — не ставить маркер и не писать заглушку, возвращающую константу:
  операция останется в `no-impl` и попадёт в план как работа.
- **Исключения.** Если JS бросает, а V должен бросить — вернуть `error(...)`;
  проигрыватель сверит сам факт исключения. Текст ошибки сверять не нужно,
  но в отчёте отметить, если V бросает в другом месте.
- **Недетерминизм** (UUID, время, сеть, ГПСЧ) — добавить операцию в
  `is_nondeterministic` в `ops_utils.v` **нельзя** (чужой файл); вместо этого
  завести свою функцию `is_nondeterministic_<группа>(mod string, op string, args []volfram.Dyn) bool`
  — `build_impls.py` подхватит её сам.
- **Недетерминизм по состоянию** (решение зависит от `self`) — функция
  `is_nondeterministic_state_<группа>(mod string, op string, self volfram.Dyn) bool`.
  Пример: `LatencyStrategy#select` случаен только при пустом `self.hostAvgLatency`.
- **Получатель метода** приходит третьим параметром: `fn op_<группа>(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn`.
  В записи есть `self` (снимок `this` до вызова) и `self_after` (после), а также
  `self_omitted`/`self_after_omitted` — поля, которые захват не смог закодировать
  (брокер, функции, промисы). Отсутствующие в `self` поля восстанавливать
  нельзя: это пробел эталона, а не поведение порта.
- **Мутаторы** (методы, меняющие `this` и возвращающие `undefined`) возвращают
  карту изменённых полей; проигрыватель сверяет её с `self_after`, поля из
  `self_after_omitted` при сверке отбрасываются.
- **`v` 0.5.2, генератор кода**: `Dyn(m)` для карты внутри резолвера печатает
  битый инициализатор (`invalid initializer`), срез интерфейсов в `Dyn` —
  `incompatible types`. Обёртка: `fn dyn_map(m map[string]volfram.Dyn) volfram.Dyn { return m }`.
- **Сборка только своей копии**: общий `scripts/parity/replay/` не компилируется,
  пока группы пишутся параллельно. Копируйте свои файлы в `.tmp/replay_<группа>/`,
  запускайте `REPLAY_DIR=.tmp/replay_<группа> python3 scripts/parity/build_impls.py`
  и `v -o .tmp/replay_<группа>_bin .tmp/replay_<группа>/`.
- **`v` может висеть на выводе ошибок** — используйте
  `timeout 200 v -o out .tmp/dir/ 2>&1 | grep -E "error:|\.v:[0-9]+"`.
- **Аргументы приходят как `volfram.Dyn`.** Маркеры JS-значений:
  `Undef{}` (undefined), `JsDate{s}`, `JsBuffer{b}`, `JsSpecial{kind,s}`
  (NaN/Infinity/bigint); `null` — `volfram.NullValue{}`. Помощники:
  `js_decode`, `canon`, `same`, `str_of`.
- **Правки пакета `volfram`** допустимы, если это исправление расхождения, и
  только с прогоном затронутых тестов: `v test volfram/<файл>_test.v`
  (полный прогон — `VOLFRAM_JOBS=4 bash scripts/run_tests.sh`). Нельзя
  ослаблять существующие тесты.
- **Стиль кода**: комментарии по-русски, объясняют «почему», а не «что».

## Отчёт в конце

Короткий список: сколько операций помечено, `total/match/differ/no_impl`,
какие расхождения найдены и что исправлено в пакете, что осталось.
