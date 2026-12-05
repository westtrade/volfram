module volfram

// ═══════════════════════════════════════════════════════════════════════════
// Порт `src/transporters/index.js` из MoleculerJS v0.15.2.
//
// Реестр транспортов и разрешение опции `transporter`:
//   * строка-имя (`'NATS'`, `'redis'`) → конструктор по имени;
//   * строка-URL (`'nats://localhost:4222'`, `'mqtt://…'`) → транспорт по
//     схеме, а сама строка уходит в опции;
//   * карта (`{ type: 'Redis', options: {...} }`) → тип по `type`
//     (по умолчанию `NATS`, как в JS) и опции из `options`.
//
// Отличия от JS:
//  * `register(name, value)` не перенесён: в V нет глобального изменяемого
//    реестра без `-enable-globals`; набор транспортов фиксирован списком
//    `transporter_names()`. TODO(port) — если понадобится расширение извне,
//    передавать реестр явным параметром.
//  * `isInheritedClass(opt, Transporters.Base)` → `is_transporter_instance`,
//    проверка по всем известным структурам (в V нет наследования классов).
// ═══════════════════════════════════════════════════════════════════════════

// transporter_names — `Object.keys(Transporters)` в порядке JS-объекта.
pub fn transporter_names() []string {
	mut out := []string{cap: 9}
	out << 'Base'
	out << 'Fake'
	out << 'NATS'
	out << 'MQTT'
	out << 'Redis'
	out << 'AMQP'
	out << 'AMQP10'
	out << 'Kafka'
	out << 'TCP'
	return out
}

// transporter_canonical_name — `getByName(name)`: каноническое имя без учёта
// регистра, либо `none`.
pub fn transporter_canonical_name(name string) ?string {
	if name.len == 0 {
		return none
	}
	lower := name.to_lower()
	for n in transporter_names() {
		if n.to_lower() == lower {
			return n
		}
	}
	return none
}

// invalid_transporter_error — `new BrokerOptionsError("Invalid transporter type …")`.
pub fn invalid_transporter_error(name string) MoleculerError {
	mut data := map[string]Dyn{}
	data['type'] = Dyn(name)
	return broker_options_error("Invalid transporter type '${name}'.", data)
}

// is_transporter_instance — `isInheritedClass(opt, Transporters.Base)`:
// проверяем, что значение — конкретная реализация транспорта.
pub fn is_transporter_instance(v Dyn) bool {
	// JS: `isInheritedClass(opt, Transporters.Base)` — базовый класс тоже
	// считается транспортом (`Base` входит в `Transporters`).
	if v is TransporterBase || v is TransporterFake || v is TransporterNATS
		|| v is TransporterMQTT || v is TransporterRedis || v is TransporterAMQP
		|| v is TransporterAMQP10 || v is TransporterKafka || v is TcpTransporter {
		return true
	}
	return false
}

// transporter_type_of — имя типа значения (для сообщений об ошибках и тестов).
pub fn transporter_type_of(v Dyn) string {
	if v is TransporterBase {
		return 'Base'
	} else if v is TransporterFake {
		return 'Fake'
	} else if v is TransporterNATS {
		return 'NATS'
	} else if v is TransporterMQTT {
		return 'MQTT'
	} else if v is TransporterRedis {
		return 'Redis'
	} else if v is TransporterAMQP {
		return 'AMQP'
	} else if v is TransporterAMQP10 {
		return 'AMQP10'
	} else if v is TransporterKafka {
		return 'Kafka'
	} else if v is TcpTransporter {
		return 'TCP'
	}
	return ''
}

// transporter_url_scheme — схема строки-URL (до `://`), либо пустая строка.
fn transporter_url_scheme(s string) string {
	idx := s.index('://') or { return '' }
	return s[..idx].to_lower()
}

// new_transporter_by_name — `new TransporterClass(opts)` по каноническому
// имени. Неизвестное имя — `none` (JS вернул бы `undefined`).
pub fn new_transporter_by_name(name string, opts ?Dyn) !AnyValue {
	canonical := transporter_canonical_name(name) or {
		return invalid_transporter_error(name)
	}
	match canonical {
		'Base' {
			return any_value(Dyn(new_transporter_base(opts)))
		}
		'Fake' {
			return any_value(Dyn(new_transporter_fake(none)))
		}
		'NATS' {
			return any_value(Dyn(new_transporter_nats(opts)))
		}
		'MQTT' {
			return any_value(Dyn(new_transporter_mqtt(opts)))
		}
		'Redis' {
			return any_value(Dyn(new_transporter_redis(opts)))
		}
		'AMQP' {
			return any_value(Dyn(new_transporter_amqp(opts)))
		}
		'AMQP10' {
			return any_value(Dyn(new_transporter_amqp10(opts)))
		}
		'Kafka' {
			return any_value(Dyn(new_transporter_kafka(opts)))
		}
		'TCP' {
			return any_value(Dyn(new_tcp_transporter(opts)))
		}
		else {
			return invalid_transporter_error(name)
		}
	}
}

// resolve_transporter — порт `resolve(opt)` из `transporters/index.js`.
//
// Возвращает `AnyValue` с готовым транспортом. Ошибки — как в JS:
// `Invalid transporter type '<name>'.` (тип `BROKER_OPTIONS`).
pub fn resolve_transporter(opt Dyn) !AnyValue {
	// 1. Уже готовый экземпляр транспорта — возвращаем как есть.
	if is_transporter_instance(opt) {
		return any_value(opt)
	}

	// 2. Строка: имя или URL.
	if opt is string {
		raw := opt as string
		if raw.len == 0 {
			return invalid_transporter_error(raw)
		}
		if _ := transporter_canonical_name(raw) {
			return new_transporter_by_name(raw, none)
		}
		scheme := transporter_url_scheme(raw)
		match scheme {
			'nats' {
				return new_transporter_by_name('NATS', Dyn(raw))
			}
			'mqtt', 'mqtts' {
				return new_transporter_by_name('MQTT', Dyn(raw))
			}
			'redis', 'rediss' {
				return new_transporter_by_name('Redis', Dyn(raw))
			}
			'amqp', 'amqps' {
				return new_transporter_by_name('AMQP', Dyn(raw))
			}
			'amqp10' {
				return new_transporter_by_name('AMQP10', Dyn(raw))
			}
			'kafka' {
				return new_transporter_by_name('Kafka', Dyn(raw))
			}
			'tcp' {
				return new_transporter_by_name('TCP', Dyn(raw))
			}
			else {
				return invalid_transporter_error(raw)
			}
		}
	}

	// 3. Карта: `{ type, options }`. `type` по умолчанию `NATS`, как в JS.
	if is_map(opt) {
		m := as_map(opt)
		typ := if 'type' in m { as_string(m['type']) } else { 'NATS' }
		opts := if 'options' in m { m['options'] } else { Dyn(map[string]Dyn{}) }
		if canonical := transporter_canonical_name(typ) {
			return new_transporter_by_name(canonical, opts)
		}
		return invalid_transporter_error(typ)
	}

	// 4. Всё остальное (число, bool, null, undefined) — эталон возвращает
	// `null`, а не бросает: `return null` в конце `resolve`
	// (`references/moleculer/src/transporters/index.js:69`).
	return any_value(Dyn(null_value()))
}
