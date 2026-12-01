module vanadium

// Порт `src/metrics/reporters/csv.js` из MoleculerJS.
//
// Что перенесено:
// - опции `CSVReporterOptions` (`folder`, `delimiter`, `rowDelimiter`, `mode`,
//   `types`, `interval`, `filenameFormatter`, `rowFormatter`) и дефолты JS;
// - режимы `MODE_METRIC` (один файл на метрику) и `MODE_LABEL` (файл на
//   метрику+метки) — `csv_mode_metric` / `csv_mode_label`;
// - `labelsToStr()`: `key=value`, склейка через `--`, пробелы → `_`, удаление
//   символов `|&:;$%@"<>()+,/?`;
// - `getFilename()`, `flush()`, `writeRow()`, `metricChanged()`.
//
// В отличие от большинства репортёров группы, запись в файлы здесь настоящая:
// `write_row` создаёт каталоги (`make_dirs`), пишет заголовок, если файла ещё
// нет, и дописывает строку через `os.open_file(path, 'a')`. Сетевого выхода у
// CSV-репортёра нет и в JS.
//
// Отличия от JS:
// - `registry.list({types, includes, excludes})` заменён входным срезом
//   `[]MetricReportItem`; фильтры `types`/`includes`/`excludes` применяются
//   здесь (см. `flush`);
// - `this.logger.debug(...)` → `logs` (буфер) + `verbose`;
// - `this.logger.error(...)` → `errors` (буфер): `flush` не прерывается из-за
//   одной неудачной строки, как и JS (там try/catch вокруг строки);
// - `filenameFormatter`/`rowFormatter` — это `interface` с одним методом
//   (`CsvFilenameFormatter`/`CsvRowFormatter`): fn-поля в V дают битый C.
//   `this` в вызов не передаётся (интерфейс не знает о репортёре) — в JS
//   форматтер мог читать `this.opts`;
// - порядок ключей меток и бакетов фиксируется сортировкой: в JS порядок
//   вставки, в V карты неупорядочены;
// - отсутствующие `min/mean/variance/stdDev/max` в JS попадают в CSV как
//   `undefined`, здесь — пустая строка;
// - `setInterval` не заводится (TODO(port)), `flush()` вызывается вручную;
// - `path.resolve` заменён `os.abs_path` в конструкторе/`init`.

import os

// csv_mode_metric — один CSV-файл на метрику (JS: MODE_METRIC).
pub const csv_mode_metric = 'metric'
// csv_mode_label — отдельный файл на каждую комбинацию меток (JS: MODE_LABEL).
pub const csv_mode_label = 'label'

// CsvFilenameFormatter — своё имя файла для метрики/значения
// (JS: `opts.filenameFormatter.call(this, metricName, metric, item)`).
pub interface CsvFilenameFormatter {
	format(metric_name string, metric &MetricReportItem, value &MetricReportValue) string
}

// CsvRow — строка CSV: заголовки и значения (JS: мутирует `data`/`headers`).
pub struct CsvRow {
pub mut:
	headers []string
	data    []string
}

// CsvRowFormatter — своё форматирование строки
// (JS: `opts.rowFormatter.call(this, data, headers, metric, item)`).
pub interface CsvRowFormatter {
	format(headers []string, data []string, metric &MetricReportItem, value &MetricReportValue) CsvRow
}

// CsvReporterOptions — опции CSV-репортёра (JS: CSVReporterOptions).
pub struct CsvReporterOptions {
	MetricReporterOpts
pub mut:
	// folder — каталог отчётов (JS: `folder: './reports/metrics'`).
	folder string = './reports/metrics'
	// delimiter — разделитель полей (JS: `delimiter: ','`).
	delimiter string = ','
	// row_delimiter — разделитель строк (JS: `rowDelimiter: '\n'`).
	row_delimiter string = '\n'
	// mode — `csv_mode_metric` или `csv_mode_label`.
	mode string = csv_mode_metric
	// types — фильтр по типам метрик; пусто — все (JS: `types: null`).
	types []string
	// interval — период flush в секундах (JS: `interval: 5`).
	interval int = 5
	// filename_formatter — своё имя файла (JS: `filenameFormatter: null`).
	filename_formatter ?CsvFilenameFormatter
	// row_formatter — своё форматирование строки (JS: `rowFormatter: null`).
	row_formatter ?CsvRowFormatter
	// verbose — добавление порта: печатать служебные сообщения в stdout.
	verbose bool
}

// CsvReporter — CSV-репортёр (JS: class CSVReporter).
pub struct CsvReporter {
	MetricBaseReporter
pub mut:
	opts CsvReporterOptions
	// last_changes — ключи `имя|метки` изменённых значений (JS: `new Set()`).
	last_changes map[string]bool
	// folder — абсолютный каталог отчётов (JS: `this.folder` после init).
	folder string
	// written_files — файлы, в которые писал `flush` (журнал для тестов/логов).
	written_files []string
	// logs — буфер debug/info-сообщений (замена `this.logger`).
	logs []string
	// errors — буфер ошибок записи (замена `this.logger.error`).
	errors []string
	// started — был ли `init()` с включённым интервалом.
	started bool
}

// new_csv_reporter — конструктор (JS: `new CSVReporter(opts)`).
pub fn new_csv_reporter(opts ?CsvReporterOptions) CsvReporter {
	o := opts or { CsvReporterOptions{} }
	return CsvReporter{
		MetricBaseReporter: new_metric_base_reporter(o.MetricReporterOpts)
		opts:               o
		last_changes:       map[string]bool{}
		folder:             os.abs_path(o.folder)
		written_files:      []string{}
		logs:               []string{}
		errors:             []string{}
	}
}

// init — инициализация (JS: init(registry)): каталог отчётов + флаг таймера.
pub fn (mut r CsvReporter) init(registry Dyn) {
	r.MetricBaseReporter.init(registry)
	r.folder = os.abs_path(r.opts.folder)
	make_dirs(r.folder) or { r.errors << 'Unable to create folder ${r.folder}. Error: ${err.msg()}' }
	if r.opts.interval > 0 {
		// TODO(port): setInterval(() => this.flush(), interval * 1000).
		r.started = true
	}
}

// stop — остановить репортёр.
pub fn (mut r CsvReporter) stop() {
	r.started = false
	r.MetricBaseReporter.stop()
}

// labels_to_str — метки в строку (JS: labelsToStr).
//
// `key=value`, склейка `--`, все пробельные символы → `_`, служебные символы
// `|&:;$%@"<>()+,/?` удаляются.
pub fn (r &CsvReporter) labels_to_str(labels map[string]Dyn) string {
	if labels.len == 0 {
		return ''
	}
	mut parts := []string{}
	for key in metric_report_sorted_keys(labels) {
		parts << r.format_label_name(key) + '=' + metric_report_label_value(labels[key])
	}
	raw := parts.join('--')
	// Замена /[\s]/g → '_' и /[|&:;$%@"<>()+,/?]/g → ''.
	forbidden := '|&:;$%@"<>()+,/?'
	mut out := []u8{cap: raw.len}
	for ch in raw {
		if ch == ` ` || ch == `\t` || ch == `\n` || ch == `\r` || ch == `\v` || ch == `\f` {
			out << `_`
			continue
		}
		if forbidden.contains(ch.ascii_str()) {
			continue
		}
		out << ch
	}
	return out.bytestr()
}

// get_filename — имя файла для метрики/значения (JS: getFilename).
//
// `filename_formatter` важнее режима; неизвестный режим даёт ''.
pub fn (r &CsvReporter) get_filename(metric &MetricReportItem, value &MetricReportValue, metric_name string) string {
	if f := r.opts.filename_formatter {
		return f.format(metric_name, metric, value)
	}
	match r.opts.mode {
		csv_mode_metric {
			return os.join_path(r.folder, '${metric_name}.csv')
		}
		csv_mode_label {
			label_str := r.labels_to_str(value.labels)
			suffix := if label_str != '' { '--' + label_str } else { '' }
			return os.join_path(r.folder, metric_name, '${metric_name}${suffix}.csv')
		}
		else {
			return ''
		}
	}
}

// metric_num_or_empty — число в CSV-поле; отсутствующее значение — ''.
fn metric_num_or_empty(value f64, has_value bool) string {
	return if has_value { metric_number_str(value) } else { '' }
}

// build_row — заголовки и значения одной строки (JS: тело forEach в flush).
//
// В JS при `item.value == null` элемент пропускается — здесь возвращается
// `none`, и `flush` пропускает значение.
fn (r &CsvReporter) build_row(metric &MetricReportItem, value &MetricReportValue, metric_name string) ?CsvRow {
	mut headers := ['Timestamp', 'Metric']
	mut data := ['${value.timestamp}', metric_name]

	for label in metric.label_names {
		headers << 'Label ' + label
		if lv := value.labels[label] {
			data << metric_report_label_value(lv)
		} else {
			data << ''
		}
	}

	match metric.typ {
		metric_type_counter, metric_type_gauge {
			if !value.has_value {
				return none
			}
			headers << 'Value'
			data << metric_number_str(value.value)
		}
		metric_type_info {
			// JS: `if (item.value == null) return;` — у info пустое значение
			// (null) не пишется, пустая строка пишется как есть.
			if !value.has_raw {
				return none
			}
			headers << 'Value'
			data << metric_report_label_value(value.raw)
		}
		metric_type_histogram {
			headers << 'Count'
			data << '${value.count}'
			headers << 'Sum'
			data << metric_number_str(value.sum)
			if value.has_buckets {
				for bucket in metric_report_sorted_numeric_keys(value.buckets.keys()) {
					headers << 'Bucket_${bucket}'
					data << '${value.buckets[bucket]}'
				}
			}
			if value.has_quantiles {
				headers << 'Min'
				data << metric_num_or_empty(value.min, value.has_min)
				headers << 'Mean'
				data << metric_num_or_empty(value.mean, value.has_mean)
				headers << 'Var'
				data << metric_num_or_empty(value.variance, value.has_variance)
				headers << 'StdDev'
				data << metric_num_or_empty(value.std_dev, value.has_std_dev)
				headers << 'Max'
				data << metric_num_or_empty(value.max, value.has_max)
				for q in metric_report_sorted_numeric_keys(value.quantiles.keys()) {
					headers << 'Quantile_${q}'
					data << metric_number_str(value.quantiles[q])
				}
			}
		}
		else {}
	}

	return CsvRow{
		headers: headers
		data:    data
	}
}

// flush — записать изменённые значения в CSV (JS: flush()).
//
// Возвращает список файлов, в которые шла запись; после записи `last_changes`
// очищается (как в JS). Если метрик нет — ничего не делает и не очищает набор.
pub fn (mut r CsvReporter) flush(items []MetricReportItem) []string {
	mut written := []string{}
	if items.len == 0 {
		return written
	}
	r.logs << 'Write metrics values to CSV files...'

	for metric in items {
		if r.opts.types.len > 0 && metric.typ !in r.opts.types {
			continue
		}
		if !r.match_metric_name(metric.name) {
			continue
		}
		metric_name := r.format_metric_name(metric.name)
		for value in metric.values {
			key := '${metric.name}|${r.labels_to_str(value.labels)}'
			if !(key in r.last_changes) {
				continue
			}
			row := r.build_row(metric, value, metric_name) or { continue }
			filename := r.get_filename(metric, value, metric_name)
			if filename == '' {
				continue
			}
			mut headers := row.headers.clone()
			mut data := row.data.clone()
			if f := r.opts.row_formatter {
				formatted := f.format(headers, data, metric, value)
				headers = formatted.headers
				data = formatted.data
			}
			r.write_row(filename, headers, data) or {
				r.errors << "Unable to write metrics values to the '${filename}' file. Error: ${err.msg()}"
				continue
			}
			if filename !in written {
				written << filename
			}
		}
	}

	r.last_changes.clear()
	r.written_files << written
	return written
}

// write_row — дописать строку в CSV (JS: writeRow).
//
// Заголовок пишется только при создании файла; строка дописывается всегда.
pub fn (mut r CsvReporter) write_row(filename string, headers []string, fields []string) ! {
	dir := os.dir(filename)
	if dir != '' {
		make_dirs(dir)!
	}
	exists := os.exists(filename)
	mut f := os.open_file(filename, 'a')!
	if !exists {
		f.write_string(headers.join(r.opts.delimiter) + r.opts.row_delimiter)!
	}
	f.write_string(fields.join(r.opts.delimiter) + r.opts.row_delimiter)!
	f.close()
}

// metric_changed — значение изменилось (JS: metricChanged(metric, value, labels)).
//
// Ключ — `имя|labelsToStr(labels)`: в JS это `Set` из таких строк.
pub fn (mut r CsvReporter) metric_changed(metric &MetricBase, value Dyn, labels map[string]Dyn, timestamp i64) {
	if !r.match_metric_name(metric.name) {
		return
	}
	r.last_changes['${metric.name}|${r.labels_to_str(labels)}'] = true
}

// has_changes — есть ли изменённые значения с прошлого flush.
pub fn (r &CsvReporter) has_changes() bool {
	return r.last_changes.len > 0
}

// changed_keys — отсортированный список ключей изменений (для тестов/логов).
pub fn (r &CsvReporter) changed_keys() []string {
	return metric_report_sorted_keys(r.last_changes)
}

// drain_logs — забрать накопленные служебные сообщения.
pub fn (mut r CsvReporter) drain_logs() []string {
	logs := r.logs.clone()
	r.logs.clear()
	return logs
}

// drain_errors — забрать накопленные ошибки записи.
pub fn (mut r CsvReporter) drain_errors() []string {
	errors := r.errors.clone()
	r.errors.clear()
	return errors
}
