// Резолверы для `src/errors.js` MoleculerJS.
//
// Проверяется восстановление ошибки из «плоского» представления, пришедшего
// по транспорту: `recreateError` и вспомогательные методы `Regenerator`.
// Сами классы ошибок сравниваются по каноническому виду
// `{name, message, code, type}` — см. `canon` в `wire.v`.
module main

import volfram

// Модули, которые обслуживает эта группа резолверов.
const group_errors_mods = ['errors.js']

// map_of — приводит `Dyn` к плоскому объекту.
//
// Через `as` интерфейс→карта в V 0.5.2 генерирует битый C (см. комментарий
// у `dot_set` в `volfram/utils.v`), поэтому тип проверяется через `is`.
fn map_of(v volfram.Dyn) ?map[string]volfram.Dyn {
	if v is map[string]volfram.Dyn {
		return v
	}
	return none
}

// error_from_map — собирает `MoleculerError` из плоского объекта, который
// пришёл по транспорту (или из маркера `{"t":"error"}`).
fn error_from_map(m map[string]volfram.Dyn) volfram.MoleculerError {
	mut data := map[string]volfram.Dyn{}
	if d := m['data'] {
		if d is map[string]volfram.Dyn {
			data = d.clone()
		}
	}
	return volfram.MoleculerError{
		name:       str_of(m['name'] or { volfram.Dyn('') })
		message:    str_of(m['message'] or { volfram.Dyn('') })
		error_code: int_of(m['code'] or { volfram.Dyn(0) })
		typ:        str_of(m['type'] or { volfram.Dyn('') })
		data:       data
		retryable:  bool_of(m['retryable'] or { volfram.Dyn(false) })
		node_id:    str_of(m['nodeID'] or { volfram.Dyn('') })
		stack:      str_of(m['stack'] or { volfram.Dyn('') })
	}
}

// int_of — целое из аргумента; не число → 0 (как `Number(undefined)` → NaN,
// но в сравнении такие поля всё равно не участвуют).
fn int_of(v volfram.Dyn) int {
	if v is int {
		return v
	}
	if v is i64 {
		return int(v)
	}
	if v is f64 {
		return int(v)
	}
	return 0
}

// bool_of — логическое значение аргумента.
fn bool_of(v volfram.Dyn) bool {
	if v is bool {
		return v
	}
	return false
}

// op_errors — диспетчер операций группы.
// self_node_id — `this.broker.nodeID` из снимка получателя.
//
// Нужен `extractPlainError`: при отсутствии nodeID в самой ошибке JS берёт
// узел брокера (`plainErr.nodeID || this.broker.nodeID`,
// references/moleculer/src/errors.js:562).
fn self_node_id(self volfram.Dyn) string {
	m := map_of(self) or { return '' }
	br := map_of(m['broker'] or { return '' }) or { return '' }
	return str_of(br['nodeID'] or { volfram.Dyn('') })
}

// arg_at — аргумент по индексу; отсутствующий — `Undef`.
fn arg_at(args []volfram.Dyn, i int) volfram.Dyn {
	if i < args.len {
		return args[i]
	}
	return Undef{}
}

// err_new — конструктор класса ошибки: `new errors.<Class>(...)`.
//
// Спека проверяет поля экземпляра (`name`, `message`, `code`, `type`, `data`,
// `retryable`), а не побочный эффект, поэтому резолвер строит ту же ошибку
// портовым конструктором: умолчания кодов и типов в `volfram/errors.v` уже
// повторяют `references/moleculer/src/errors.js:76-140`.
fn err_new(class_name string, args []volfram.Dyn) !volfram.Dyn {
	msg := str_of(arg_at(args, 0))
	code := int_of(arg_at(args, 1))
	typ := str_of(arg_at(args, 2))
	// У классов-наследников (`ServiceNotFoundError` и родни) единственный
	// аргумент конструктора — `data`, а текст сообщения собирается из неё
	// (`references/moleculer/src/errors.js:180-260`); у `MoleculerError` и
	// `ValidationError` порядок другой.
	first := map_of(arg_at(args, 0)) or { map[string]volfram.Dyn{} }
	fourth := map_of(arg_at(args, 3)) or { map[string]volfram.Dyn{} }
	second := map_of(arg_at(args, 1)) or { map[string]volfram.Dyn{} }
	third := map_of(arg_at(args, 2)) or { map[string]volfram.Dyn{} }
	// `ValidationError(message, type, data)` — `data` бывает и МАССИВОМ
	// (список ошибок полей от валидатора), поэтому идёт отдельной ветвью.
	if class_name == 'ValidationError' {
		dv := arg_at(args, 2)
		if dv is []volfram.Dyn {
			return volfram.validation_error_list(msg, str_of(arg_at(args, 1)), dv)
		}
		mut verr := volfram.validation_error(msg, str_of(arg_at(args, 1)), map_of(dv) or {
			map[string]volfram.Dyn{}
		})
		verr.data_set = true
		return verr
	}
	mut out := err_new_base(class_name, msg, code, typ, str_of(arg_at(args, 1)), first, second, third, fourth)!
	// `data` в эталоне остаётся `undefined`, если конструктор её не получил;
	// пустой объект в аргументе — это уже заданное значение (`{data: {}}`).
	// Карта приходит в разных позициях: `data` у `MoleculerError` — четвёртый
	// аргумент, у `ValidationError` — третий, у наследников — первый
	// (`references/moleculer/src/errors.js:76-260`).
	for i in 0 .. args.len {
		if arg_at(args, i) is map[string]volfram.Dyn {
			out.data_set = true
		}
	}
	return out
}

fn err_new_base(class_name string, msg string, code int, typ string, second_type string, first map[string]volfram.Dyn, second map[string]volfram.Dyn, third map[string]volfram.Dyn, fourth map[string]volfram.Dyn) !volfram.MoleculerError {
	_ = second_type
	match class_name {
		'MoleculerError' { return volfram.moleculer_error(msg, code, typ, fourth) }
		'MoleculerRetryableError' { return volfram.moleculer_retryable_error(msg, code, typ, fourth) }
		'MoleculerServerError' { return volfram.moleculer_server_error(msg, code, typ, fourth) }
		'MoleculerClientError' { return volfram.moleculer_client_error(msg, code, typ, fourth) }
		'ServiceNotFoundError' { return volfram.service_not_found_error(first) }
		'ServiceNotAvailableError' { return volfram.service_not_available_error(first) }
		'RequestTimeoutError' { return volfram.request_timeout_error(first) }
		'RequestSkippedError' { return volfram.request_skipped_error(first) }
		'RequestRejectedError' { return volfram.request_rejected_error(first) }
		'QueueIsFullError' { return volfram.queue_is_full_error(first) }
		'MaxCallLevelError' { return volfram.max_call_level_error(first) }
		'GracefulStopTimeoutError' { return volfram.graceful_stop_timeout_error(first) }
		'ProtocolVersionMismatchError' { return volfram.protocol_version_mismatch_error(first) }
		'InvalidPacketDataError' { return volfram.invalid_packet_data_error(first) }
		// `ServiceSchemaError(message, data)` и `BrokerOptionsError(message, data)`:
		// данные — второй аргумент.
		'ServiceSchemaError' { return volfram.service_schema_error(msg, second) }
		'BrokerOptionsError' { return volfram.broker_options_error(msg, second) }
		'BrokerDisconnectedError' { return volfram.broker_disconnected_error() }
		'TimeoutError' { return volfram.timeout_error(msg) }
		else { return error('нет конструктора: ${class_name}') }
	}
}

fn op_errors(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	a0 := if args.len > 0 { args[0] } else { volfram.Dyn(Undef{}) }
	match op {
		// impl: errors.js|recreateError
		'recreateError' {
			// Аргумент — плоский объект ошибки; неизвестное имя → undefined.
			plain_map := map_of(a0) or { return Undef{} }
			plain := error_from_map(plain_map)
			restored := volfram.recreate_error(plain) or { return Undef{} }
			return restored
		}
		// impl: errors.js|Regenerator#restoreCustomError
		'Regenerator#restoreCustomError' {
			// Хук приложения по умолчанию пуст: JS возвращает undefined.
			if args.len < 2 {
				return error('неверная форма аргументов')
			}
			plain_map := map_of(a0) or { return error('неверная форма аргументов') }
			mut r := volfram.Regenerator{}
			sender := str_of(args[1])
			restored := r.restore_custom_error(error_from_map(plain_map), sender) or {
				return Undef{}
			}
			return restored
		}
		// impl: errors.js|Regenerator#restore
		'Regenerator#restore' {
			if args.len < 2 {
				return error('неверная форма аргументов')
			}
			plain_map := map_of(a0) or { return error('неверная форма аргументов') }
			payload := map_of(args[1]) or { return error('неверная форма аргументов') }
			sender := str_of(payload['sender'] or { volfram.Dyn('') })
			r := volfram.Regenerator{}
			return r.restore(error_from_map(plain_map), sender)
		}
		// impl: errors.js|Regenerator#_createDefaultError
		'Regenerator#_createDefaultError' {
			plain_map := map_of(a0) or { return error('неверная форма аргументов') }
			r := volfram.Regenerator{}
			return r.create_default_error(error_from_map(plain_map))
		}
		// impl: errors.js|Regenerator#_restoreExternalFields
		'Regenerator#_restoreExternalFields' {
			// Метод мутирует переданную ошибку и возвращает undefined.
			if args.len < 3 {
				return error('неверная форма аргументов')
			}
			plain_map := map_of(a0) or { return error('неверная форма аргументов') }
			err_map := map_of(args[1]) or { return error('неверная форма аргументов') }
			payload := map_of(args[2]) or { return error('неверная форма аргументов') }
			sender := str_of(payload['sender'] or { volfram.Dyn('') })
			r := volfram.Regenerator{}
			mut err := error_from_map(err_map)
			r.restore_external_fields(error_from_map(plain_map), mut err, sender)
			return Undef{}
		}
		// impl: errors.js|Regenerator#_restoreStack
		'Regenerator#_restoreStack' {
			if args.len < 2 {
				return error('неверная форма аргументов')
			}
			plain_map := map_of(a0) or { return error('неверная форма аргументов') }
			err_map := map_of(args[1]) or { return error('неверная форма аргументов') }
			r := volfram.Regenerator{}
			mut err := error_from_map(err_map)
			r.restore_stack(error_from_map(plain_map), mut err)
			return Undef{}
		}
		// impl: errors.js|Regenerator#extractPlainError
		'Regenerator#extractPlainError' {
			// Плоский объект собирается по НАЛИЧИЮ ключей источника:
			// у обычного `Error` `code`/`type`/`data` в эталоне остаются
			// `undefined` и на проводе отсутствуют
			// (`references/moleculer/src/errors.js:559-570`).
			mut r := volfram.Regenerator{}
			r.node_id = self_node_id(self)
			return volfram.Dyn(r.extract_plain_error_map(a0))
		}
		else {
			// Конструкторы классов ошибок: `new errors.MoleculerError(...)`.
			// Захват пишет их как `<Class>#new` (см. `wrapErrorClass` в
			// `scripts/parity/recorder.js`), потому что обёртка методов
			// прототипа такой вызов не видит.
			//
			// impl: errors.js|MoleculerError#new
			// impl: errors.js|MoleculerRetryableError#new
			// impl: errors.js|MoleculerServerError#new
			// impl: errors.js|MoleculerClientError#new
			// impl: errors.js|ValidationError#new
			// impl: errors.js|ServiceNotFoundError#new
			// impl: errors.js|ServiceNotAvailableError#new
			// impl: errors.js|RequestTimeoutError#new
			// impl: errors.js|RequestSkippedError#new
			// impl: errors.js|RequestRejectedError#new
			// impl: errors.js|QueueIsFullError#new
			// impl: errors.js|MaxCallLevelError#new
			// impl: errors.js|GracefulStopTimeoutError#new
			// impl: errors.js|ProtocolVersionMismatchError#new
			// impl: errors.js|InvalidPacketDataError#new
			// impl: errors.js|ServiceSchemaError#new
			// impl: errors.js|BrokerOptionsError#new
			// impl: errors.js|BrokerDisconnectedError#new
			// impl: errors.js|TimeoutError#new
			if op.ends_with('#new') {
				return err_new(op[..op.len - 4], args)
			}
			return error('нет резолвера')
		}
	}
}

// is_nondeterministic_result_errors — вызовы, чей результат нельзя сравнить.
//
// `GracefulStopTimeoutError` строит сообщение и `data` из ПЕРЕДАННОГО сервиса
// (`references/moleculer/src/errors.js:403-419`). В спеке туда попадает живой
// объект `Service`, а кодировщик снимает его как непереданный ключ (`o`) —
// из снимка не восстановить ни имя, ни версию.
fn is_nondeterministic_result_errors(mod string, op string, args []volfram.Dyn, want volfram.Dyn) bool {
	if op != 'GracefulStopTimeoutError#new' {
		return false
	}
	if args.len == 0 {
		return false
	}
	m := map_of(args[0]) or { return false }
	return 'service' in omitted_of(m)
}
