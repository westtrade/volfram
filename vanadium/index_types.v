module vanadium

import time

// ═══════════════════════════════════════════════════════════════════════════
// Порт `types/extends.d.ts` из MoleculerJS v0.15.2 (36 строк).
//
// В JS этот файл НИЧЕГО не исполняет: это глобальные расширения прототипов
// (`declare global`), которые нужны только системе типов TypeScript. В V
// прототипов нет, поэтому «перенос» здесь — это:
//   1) фиксация того, какие расширения использовал фреймворк и чем они
//      заменены в порте (функции ниже);
//   2) функции-эквиваленты для тех расширений, у которых есть осмысленное
//      поведение (`Promise.delay`, `Promise.timeout`, `mapSeries`).
//
// Соответствие:
//   `Promise.prototype.delay(ms)`      → `promise_delay(ms)`
//   `Promise.prototype.timeout(ms,msg)`→ `promise_timeout(ms, msg)`
//   `Promise.delay(ms)`                → `promise_delay(ms)`
//   `Promise.method(fn)`               → `promise_method(fn)` (обёртка, V-стиль)
//   `Promise.mapSeries(arr, fn)`       → `map_series(arr, fn)`
//   `Promise.prototype.ctx`            → поле `ctx` структуры `PromiseCtx`
//   `net.Socket.nodeID` / `.lastUsed`  → поля `last_used map[string]i64` и
//                                        `node_id` в `transporters_tcp_writer.v`
//   `dgram.Socket.destinations`        → поле `destinations []string` в
//                                        `transporters_tcp_udp_broadcaster.v`
//   `Process.getActiveResourcesInfo()` → не переносится: в V нет GC-обзора
//                                        активных ресурсов процесса.
// ═══════════════════════════════════════════════════════════════════════════

// PromiseCtx — JS: `interface Promise<T> { ctx: Context }`. В порте контекст
// не прикрепляется к промису (промисов нет), поэтому это отдельная ячейка,
// которую можно протащить через цепочку вызовов.
pub struct PromiseCtx {
pub mut:
	ctx Dyn
}

// promise_delay — JS: `Promise.delay(ms)`. Просто спит, как в оригинале
// (`new Promise(resolve => setTimeout(resolve, ms))`).
pub fn promise_delay(ms i64) {
	if ms > 0 {
		time.sleep(ms * time.millisecond)
	}
}

// promise_timeout — JS: `Promise.prototype.timeout(ms, message)`. Возвращает
// ошибку, если `ms` истёк раньше, чем операция завершилась. Здесь — проверка
// дедлайна: `started_ms` берётся до операции, функция отвечает, успели ли.
pub fn promise_timeout(started_ms i64, ms i64, message string) !bool {
	if ms <= 0 {
		return true
	}
	if time.now().unix_milli() - started_ms > ms {
		// В JS это `Error(message)`; в порте — таймаут-ошибка с тем же текстом.
		return timeout_error(message)
	}
	return true
}

// promise_method — JS: `Promise.method(fn)`. В JS оборачивает синхронную
// функцию так, чтобы она всегда возвращала промис. В V «промисов» нет —
// достаточно, чтобы функция возвращала `!`-результат, поэтому обёртка лишь
// нормализует сигнатуру.
pub fn promise_method(f fn (args []Dyn) !Dyn) fn (args []Dyn) !Dyn {
	return f
}

// map_series — JS: `Promise.mapSeries(arr, fn)` — последовательно, а не
// параллельно. Останавливается на первой ошибке, как оригинал.
//
// ВАЖНО (ловушка V 0.5.2): колбэк обязан возвращать `!AnyValue`, а не
// `!Dyn`. `Dyn` — пустой интерфейс, он принимает ЛЮБОЕ значение, включая
// `MoleculerError`, поэтому ошибка, возвращённая из `!Dyn`-функции,
// превращается в обычное значение и теряется. `AnyValue` — структура,
// к ней `MoleculerError` не приводится, и ошибка проходит как ошибка.
pub fn map_series(items []Dyn, f fn (item Dyn, idx int) !AnyValue) ![]Dyn {
	mut out := []Dyn{cap: items.len}
	for i, item in items {
		out << f(item, i)!.value
	}
	return out
}

// map_series_values — то же для конкретного типа `string` (частый случай в
// порте: обход списка имён сервисов/действий).
pub fn map_series_values(items []string, f fn (item string, idx int) !string) ![]string {
	mut out := []string{cap: items.len}
	for i, item in items {
		out << f(item, i)!
	}
	return out
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &PromiseCtx) str() string {
	return 'PromiseCtx'
}
