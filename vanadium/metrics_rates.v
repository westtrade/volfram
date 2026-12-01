module vanadium

import math
import time

// Порт `src/metrics/rates.js` из MoleculerJS.
//
// В JS `MetricRate` — вспомогательный класс одной метрики: раз в 5 секунд он
// сравнивает текущее значение со значением на прошлом тике и обновляет
// сглаженный rate (запросов в минуту). Класс держит ссылку на метрику и на
// элемент `item`, чтобы вызвать `metric.changed(item.value, item.labels, now)`.
//
// В V ссылок на «элемент» нет: вместо них `MetricRates` хранит имя метрики,
// метки и колбэк `notify`, который вызывает метрика-владелец. Это позволяет
// держать rates отдельно от `MetricBase` и тестировать их без реестра.
//
// Отличия от оригинала:
// - нет `setInterval`: тик вызывается явно (`tick()`/`tick_at()`), а период
//   задаётся константой `metric_rate_interval_sec` (5 с, как в JS);
// - `value == null` заменено на флаг `has_value` (в JS `null - 0` даёт 0);
// - добавлены `tick_at()` (детерминированное время для тестов) и `snapshot()`.

// metric_rate_interval_sec — период тика в секундах (JS: INTERVAL = 5).
pub const metric_rate_interval_sec = 5

// metric_seconds_per_minute — секунд в минуте (JS: SECONDS_PER_MINUTE = 60.0).
pub const metric_seconds_per_minute = 60.0

// MetricRateNotifyFn — уведомление владельца об изменении rate.
// Заменяет `this.metric.changed(this.item.value, this.item.labels, now)`.
pub type MetricRateNotifyFn = fn (value f64, labels map[string]Dyn, timestamp i64)

// MetricRateSnapshot — снимок состояния rate (расширение порта; в JS метода нет).
pub struct MetricRateSnapshot {
pub mut:
	rate      f64
	value     f64
	min       f64
	has_value bool
}

// MetricRates — сглаженный rate одной метрики (JS: class MetricRate).
pub struct MetricRates {
pub mut:
	metric_name string
	labels      map[string]Dyn
	min         f64 // окно в минутах (в JS используется как параметр EWMA)
	rate        f64
	last_value  f64
	// last_tick_time — время последнего тика в миллисекундах (JS: Date.now()).
	last_tick_time i64
	value          f64
	// has_value — был ли хотя бы один update (JS: value !== null).
	has_value bool
	// notify — колбэк в метрику-владелец; none → тик только считает rate.
	notify ?MetricRateNotifyFn
}

// new_metric_rates — конструктор (JS: new MetricRate(metric, item, min)).
// `metric_name` и `labels` заменяют ссылки на metric/item из JS.
pub fn new_metric_rates(metric_name string, labels map[string]Dyn, min f64, notify ?MetricRateNotifyFn) MetricRates {
	return MetricRates{
		metric_name:    metric_name
		labels:         labels.clone()
		min:            min
		rate:           0.0
		last_value:     0.0
		last_tick_time: time.now().unix_milli()
		value:          0.0
		has_value:      false
		notify:         notify
	}
}

// get_alpha — коэффициент сглаживания EWMA для окна `min` минут.
// В JS функция закомментирована (`getAlpha`); здесь экспортирована, чтобы
// можно было строить 1/5/15/60-минутные окна, как в dropwizard/metrics.
pub fn get_alpha(min f64) f64 {
	if min <= 0 {
		return 0.0
	}
	return 1.0 - math.exp(-f64(metric_rate_interval_sec) / metric_seconds_per_minute / min)
}

// update — запоминает новое значение (JS: update(value) { this.value = value }).
pub fn (mut r MetricRates) update(value f64) {
	r.value = value
	r.has_value = true
}

// tick — тик по текущему времени (JS: setInterval(() => this.tick(), 5000)).
pub fn (mut r MetricRates) tick() {
	r.tick_at(time.now().unix_milli())
}

// tick_at — тик на заданном времени (мс). Вынесено из tick() для тестов:
// в JS время берётся из Date.now(), здесь его можно подставить.
pub fn (mut r MetricRates) tick_at(now i64) {
	// Прошедшие секунды (JS: (now - lastTickTime) / 1000).
	elapsed_sec := f64(now - r.last_tick_time) / 1000.0
	r.last_tick_time = now

	// Разница между новым и старым значением (JS: this.value - this.lastValue).
	diff := if r.has_value { r.value - r.last_value } else { 0.0 }
	if r.has_value {
		r.last_value = r.value
	}

	// Текущий rate в запросах/минуту.
	one_min_rate := if elapsed_sec > 0.0 {
		(diff / elapsed_sec) * metric_seconds_per_minute
	} else {
		0.0
	}

	// Взвешенный расчёт: rate + (oneMinRate - rate) * 0.5.
	old_rate := r.rate
	mut rate := r.rate + (one_min_rate - r.rate) * 0.5

	// Округление: |rate| < 0.05 → 0.
	if math.abs(rate) < 0.05 {
		rate = 0.0
	}
	changed := math.abs(rate - old_rate) > 0.01

	r.rate = rate

	// if (changed) this.metric.changed(this.item.value, this.item.labels, now)
	if changed {
		r.notify_change(now)
	}
}

// notify_change — вызов колбэка владельца, если он задан.
fn (r &MetricRates) notify_change(timestamp i64) {
	if cb := r.notify {
		cb(r.value, r.labels, timestamp)
	}
}

// reset — сбрасывает накопленное состояние (JS: reset()).
// `lastTickTime` в оригинале не сбрасывается — сохранено.
pub fn (mut r MetricRates) reset() {
	r.last_value = 0.0
	r.value = 0.0
	r.has_value = false
	r.rate = 0.0
}

// snapshot — снимок rate (расширение порта).
pub fn (r &MetricRates) snapshot() MetricRateSnapshot {
	return MetricRateSnapshot{
		rate:      r.rate
		value:     r.value
		min:       r.min
		has_value: r.has_value
	}
}

// start — заглушка автоматического тика.
// TODO(port): в JS конструктор запускает `setInterval(...).unref()` каждые
// INTERVAL секунд. В V таймер должен жить в реестре метрик (цикл сбора) или в
// отдельном `go`-потоке с синхронизацией; сейчас тик вызывается снаружи.
pub fn (mut r MetricRates) start() {
	// TODO(port): запуск периодического тика (см. комментарий выше).
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricRates) str() string {
	return 'MetricRates'
}
