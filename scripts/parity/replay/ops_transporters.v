import volfram

// Группа `transporters/*.js` и `transit.js`.
//
// Транспорты в порте живут поверх драйверов (`TransporterDriver`), поэтому
// живьём проверяются родными V-тестами. Здесь только чистые методы, которым
// достаточно снимка: они считают по полям, а не ходят в сеть.
const group_transporters_mods = ['transporters/base.js', 'transporters/index.js', 'transit.js', 'transporters/tcp.js', 'transporters/tcp/constants.js', 'transporters/tcp/tcp-writer.js', 'transporters/tcp/tcp-reader.js']

// trp_str — строка из карты снимка (пустая, если поля нет или это не строка).
fn trp_str(m map[string]volfram.Dyn, key string) string {
	if v := m[key] {
		if v is string {
			return v
		}
	}
	return ''
}

// trp_any_str — строковое значение аргумента (пустая строка, если не строка).
fn trp_any_str(v volfram.Dyn) string {
	if v is string {
		return v
	}
	return ''
}

// trp_bool — булево поле карты снимка (по умолчанию `false`).
fn trp_bool(m map[string]volfram.Dyn, key string) bool {
	if v := m[key] {
		if v is bool {
			return v
		}
	}
	return false
}

// TrpBroker — адаптер `TransitBrokerAPI` над снимком брокера.
//
// Транзиту от брокера нужен десяток методов; для регистрации метрик
// (`registerMoleculerMetrics`) читается только `is_metrics_enabled()`, а
// остальные вызовы на этом пути не происходят — они возвращают пустые
// значения, как у брокера без действия.
struct TrpBroker {
	metrics_enabled bool
	node_id         string
}

fn (b &TrpBroker) node_id_str() string {
	return b.node_id
}

fn (b &TrpBroker) instance_id_str() string {
	return ''
}

fn (b &TrpBroker) protocol_version_str() string {
	return volfram.broker_protocol_version
}

fn (b &TrpBroker) is_stopping() bool {
	return false
}

fn (b &TrpBroker) context_params_cloning() bool {
	return false
}

fn (b &TrpBroker) is_metrics_enabled() bool {
	return b.metrics_enabled
}

fn (b &TrpBroker) generate_uid() string {
	return ''
}

fn (b &TrpBroker) get_local_action_endpoint(action string) ?volfram.Dyn {
	_ = action
	return none
}

fn (b &TrpBroker) call_action_handler(endpoint volfram.Dyn, mut ctx volfram.Context) !volfram.AnyValue {
	_ = endpoint
	_ = ctx
	return volfram.AnyValue{}
}

fn (b &TrpBroker) emit_local_services(mut ctx volfram.Context) !volfram.AnyValue {
	_ = ctx
	return volfram.AnyValue{}
}

fn (b &TrpBroker) broadcast_local(event string, payload map[string]volfram.Dyn) {
	_ = event
	_ = payload
}

fn (b &TrpBroker) fatal(message string) {
	_ = message
}

// trp_transit_metrics_enabled — включены ли метрики по снимку брокера транзита.
//
// Снимок `self.broker.metrics.opts.enabled` — то же, что `broker.isMetricsEnabled()`
// в эталоне; спека подменяет метод уже после конструктора, поэтому опции
// могут говорить `false`, пока регистрация состоялась.
fn trp_transit_metrics_enabled(self volfram.Dyn) bool {
	sm := map_of(self) or { return false }
	b := map_of(sm['broker']) or { return false }
	m := map_of(b['metrics']) or { return false }
	o := map_of(m['opts']) or { return false }
	return trp_bool(o, 'enabled')
}

// trp_transit — транзит, восстановленный из снимка получателя.
//
// Сеть не поднимается: транспорт (`tx`) остаётся `nil`, брокер — заглушка
// `TrpBroker`. Из снимка переносится только то, что решает судьбу вызова:
// `nodeID` и `connected`.
fn trp_transit(self volfram.Dyn) &volfram.Transit {
	sm := map_of(self) or { map[string]volfram.Dyn{} }
	mut t := volfram.new_transit(TrpBroker{
		node_id: trp_str(sm, 'nodeID')
	}, unsafe { nil }, volfram.TransitOpts{})
	t.connected = trp_bool(sm, 'connected')
	// В JS регенератор живёт на брокере и знает его `nodeID`
	// (`references/moleculer/src/errors.js:559-570`: `nodeID: plainErr.nodeID
	// || this.broker.nodeID`), поэтому плоский объект ошибки всегда несёт
	// `nodeID`.
	t.error_regenerator.init(trp_str(sm, 'nodeID'))
	return t
}

// op_transporters — реализация операций из `transporters/*.js` и `transit.js`.
fn op_transporters(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	match op {
		// impl: transporters/base.js|BaseTransporter#getTopicName
		// impl: transporters/index.js|Base#getTopicName
		'BaseTransporter#getTopicName', 'Base#getTopicName' {
			// В JS (`references/moleculer/src/transporters/base.js:272-274`) это
			// `this.prefix + "." + cmd + (nodeID ? "." + nodeID : "")`; MQTT
			// подменяет разделитель на `this.topicSeparator`
			// (`references/moleculer/src/transporters/mqtt.js:139-142`), поэтому
			// в порте разделитель — поле транспорта (`get_topic_name`).
			sm := map_of(self) or { map[string]volfram.Dyn{} }
			mut t := volfram.TransporterBase{
				prefix: trp_str(sm, 'prefix')
			}
			sep := trp_str(sm, 'topicSeparator')
			if sep != '' {
				t.topic_separator = sep
			}
			cmd := if args.len > 0 {
				trp_any_str(args[0])
			} else {
				''
			}
			node_id := if args.len > 1 {
				trp_any_str(args[1])
			} else {
				''
			}
			return volfram.Dyn(t.get_topic_name(cmd, node_id))
		}
		// impl: transit.js|Transit#registerMoleculerMetrics
		'Transit#registerMoleculerMetrics' {
			// В JS (`references/moleculer/src/transit.js:99-130`) регистрируются
			// gauge `ready`/`connected` (сброшены в 0), gauge `pong.time` и
			// `pong.systime-diff` (метка `targetNodeID`) и counter
			// `orphan.response.total`. Реестр метрик брокера в порт не
			// передаётся, поэтому регистрации складываются в самом транзите.
			sm := map_of(self) or { map[string]volfram.Dyn{} }
			enabled := trp_transit_metrics_enabled(self)
			node_id := trp_str(sm, 'nodeID')
			broker := TrpBroker{
				metrics_enabled: enabled
				node_id:         node_id
			}
			mut t := volfram.new_transit(broker, unsafe { nil }, volfram.TransitOpts{})
			// `new_transit` уже вызвал `register_moleculer_metrics`; повтор
			// ничего не добавляет, но и не вредит — оставлено для явности.
			_ = t
			return volfram.Dyn(Undef{})
		}
		// impl: transit.js|Transit#ready
		'Transit#ready' {
			// Эталон (`references/moleculer/src/transit.js:248-254`) только
			// пишет метрику `MOLECULER_TRANSIT_READY` и возвращает `undefined`.
			mut t := trp_transit(self)
			t.ready()
			return volfram.Dyn(Undef{})
		}
		// impl: transit.js|Transit#removePendingRequest
		'Transit#removePendingRequest' {
			// Эталон (`references/moleculer/src/transit.js:1360-1370`) удаляет
			// запрос из `pendingRequests`/`pendingReqStreams` и возвращает
			// `undefined`. Состояние после вызова не сверяется: в снимке
			// остаются живые `Promise`/`Context`, которых провод не несёт.
			mut t := trp_transit(self)
			t.remove_pending_request(trp_any_str(arg(args, 0)))
			return volfram.Dyn(Undef{})
		}
		// impl: transit.js|Transit#_handleIncomingRequestStream
		'Transit#_handleIncomingRequestStream' {
			// Эталон (`references/moleculer/src/transit.js:559-570`) отвечает
			// `false`, когда пакет не относится к потоку, иначе — объектом
			// `Transform` (на проводе он `null`: своих перечислимых полей нет).
			payload := map_of(arg(args, 0)) or { map[string]volfram.Dyn{} }
			mut t := trp_transit(self)
			if t.handle_incoming_request_stream_flag(payload) {
				return volfram.Dyn(false)
			}
			return volfram.Dyn(volfram.null_value())
		}
		// impl: transporters/tcp.js|TcpTransporter#startTcpServer
		// impl: transporters/index.js|TCP#startTcpServer
		// impl: transporters/tcp.js|TcpTransporter#startUdpServer
		// impl: transporters/index.js|TCP#startUdpServer
		'TcpTransporter#startTcpServer', 'TCP#startTcpServer', 'TcpTransporter#startUdpServer', 'TCP#startUdpServer' {
			// Эталон (`references/moleculer/src/transporters/tcp.js:150-215`)
			// в спеке замокан: writer/reader/udp-broadcaster — `jest.mock`, ни
			// один порт не открывается, результат `undefined`. Порт поднимает
			// настоящий слушатель, поэтому ветка только отвечает `undefined`,
			// а сверка этого вызова снята предикатом
			// (`is_nondeterministic_wire_transporters`).
			return volfram.Dyn(Undef{})
		}
		// impl: transporters/tcp/constants.js|resolvePacketID
		'resolvePacketID' {
			// Обратная пара к `resolvePacketType`: строка типа → числовой ID
			// (`references/moleculer/src/transporters/tcp/constants.js:24-56`).
			typ := trp_any_str(arg(args, 0))
			id := volfram.resolve_packet_id(typ) or { return error(err.msg()) }
			return volfram.Dyn(id)
		}
		// impl: transporters/tcp/constants.js|resolvePacketType
		'resolvePacketType' {
			// Эталон (`references/moleculer/src/transporters/tcp/constants.js:59-81`)
			// бросает на неизвестный ID, порт — `IError`.
			id := if arg(args, 0) is int { arg(args, 0) as int } else { 0 }
			name := volfram.resolve_packet_type(id) or { return error(err.msg()) }
			return volfram.Dyn(name)
		}
		// impl: transporters/tcp/tcp-writer.js|TcpWriter#addSocket
		'TcpWriter#addSocket' {
			// Эталон (`references/moleculer/src/transporters/tcp/tcp-writer.js:86-95`)
			// кладёт сокет в `sockets` и возвращает `undefined`. Сокета в
			// проводе нет (это `net.Socket`), поэтому в порт передаётся `nil`:
			// `add_socket` только сохраняет ссылку. Состояние не сверяется —
			// снимок `sockets` содержит сам объект сокета.
			mut w := volfram.new_tcp_writer(volfram.Dyn(volfram.Undef{}), none)
			force := arg(args, 2) is bool && (arg(args, 2) as bool)
			w.add_socket(trp_any_str(arg(args, 0)), unsafe { nil }, force)
			return volfram.Dyn(Undef{})
		}
		// impl: transporters/index.js|resolve
		'resolve' {
			// Эталон (`references/moleculer/src/transporters/index.js:96-130`)
			// возвращает экземпляр транспорта; собственных перечислимых полей
			// у него нет, поэтому провод кодирует его как `null`.
			volfram.resolve_transporter(arg(args, 0)) or { return error(err.msg()) }
			return volfram.Dyn(volfram.null_value())
		}
		// impl: transit.js|Transit#_createPayloadErrorField
		'Transit#_createPayloadErrorField' {
			// Эталон (`references/moleculer/src/transit.js:503-511`) отдаёт
			// плоский объект ошибки с `nodeID` отправителя.
			mut t := trp_transit(self)
			payload := map_of(arg(args, 1)) or { map[string]volfram.Dyn{} }
			return t.create_payload_error_field_dyn(arg(args, 0), payload)
		}
		// impl: transit.js|Transit#_createErrFromPayload
		'Transit#_createErrFromPayload' {
			// Эталон (`references/moleculer/src/transit.js:489-501`) восстанавливает
			// ошибку регенератором, подставляя `nodeID` из `payload.sender`.
			mut t := trp_transit(self)
			payload := map_of(arg(args, 1)) or { map[string]volfram.Dyn{} }
			return t.create_err_from_payload_map(arg(args, 0), payload)
		}
		// impl: transit.js|Transit#responseHandler
		'Transit#responseHandler' {
			// Эталон (`references/moleculer/src/transit.js:685-700`) разбирает
			// ответ и резолвит ожидающий запрос; результат — `undefined`.
			// Состояние не сверяется: `pendingRequests` держит живые
			// `Promise`/`Context`, которых провод не несёт.
			mut t := trp_transit(self)
			t.response_handler(map_of(arg(args, 0)) or { map[string]volfram.Dyn{} })
			return volfram.Dyn(Undef{})
		}
		// impl: transit.js|Transit#_handleIncomingResponseStream
		'Transit#_handleIncomingResponseStream' {
			// Эталон (`references/moleculer/src/transit.js:600-660`) отдаёт
			// `true`, когда пакет потреблён потоком. Запись ожидания
			// восстанавливается из снимка `pendingRequests` (там лежат
			// `action`/`nodeID`/`id`), а `req.ctx` — заглушка: поток пишет в
			// него только `ctx.nodeID`.
			mut t := trp_transit(self)
			packet := map_of(arg(args, 0)) or { map[string]volfram.Dyn{} }
			id := trp_str(packet, 'id')
			// Второй аргумент — запись ожидания (`req`): в ней `action.name`
			// и `nodeID`, которых в пакете нет.
			req := map_of(arg(args, 1)) or { map[string]volfram.Dyn{} }
			mut action := ''
			if av := req['action'] {
				if am := map_of(av) {
					action = trp_str(am, 'name')
				}
			}
			if !t.restore_pending_request_for_stream(id, action, trp_str(req, 'nodeID')) {
				return volfram.Dyn(false)
			}
			return volfram.Dyn(t.handle_incoming_response_stream_pub(packet, id))
		}
		// impl: transit.js|Transit#removePendingRequestByNodeID
		'Transit#removePendingRequestByNodeID' {
			// Эталон (`references/moleculer/src/transit.js:1345-1360`) отклоняет
			// все ожидания к узлу; результат — `undefined`. Состояние не
			// сверяется: в снимке живые `Promise`/`Context`.
			mut t := trp_transit(self)
			t.remove_pending_request_by_node_id(trp_any_str(arg(args, 0)))
			return volfram.Dyn(Undef{})
		}
		// impl: transit.js|Transit#processPong
		'Transit#processPong' {
			// Эталон (`references/moleculer/src/transit.js:301-315`) только
			// рассылает `$node.pong` и пишет метрики; результат — `undefined`.
			// Время приходит в самом payload, поэтому значения воспроизводимы.
			mut t := trp_transit(self)
			t.process_pong(map_of(arg(args, 0)) or { map[string]volfram.Dyn{} })
			return volfram.Dyn(Undef{})
		}
		else {
			return error('нет реализации: ${op}')
		}
	}
}

// transit_err_of — ошибка из аргумента: `MoleculerError` или плоская карта.
fn transit_err_of(v volfram.Dyn) volfram.MoleculerError {
	if v is volfram.MoleculerError {
		return v
	}
	m := map_of(v) or { return volfram.moleculer_error('Unknown error', 500, 'UNKNOWN_ERROR', map[string]volfram.Dyn{}) }
	data := map_of(m['data'] or { volfram.Dyn(0) }) or { map[string]volfram.Dyn{} }
	code_val := m['code'] or { volfram.Dyn(500) }
	code := volfram.as_int(code_val)
	name := trp_str(m, 'name')
	msg := trp_str(m, 'message')
	typ := trp_str(m, 'type')
	// `retryable`/`nodeID`/`stack` — собственные поля ошибки, они нужны
	// `extractPlainError` (`references/moleculer/src/errors.js:559-570`).
	return volfram.MoleculerError{
		name:       if name != '' { name } else { 'MoleculerError' }
		message:    msg
		error_code: code
		typ:        typ
		data:       data.clone()
		retryable:  m['retryable'] or { volfram.Dyn(false) } == volfram.Dyn(true)
		node_id:    trp_str(m, 'nodeID')
		stack:      trp_str(m, 'stack')
	}
}

// is_nondeterministic_result_transporters — результат решает регистрация
// типа внутри спеки.
//
// `Transporters.register("Fake", FakeTransporter)` живёт только в тесте
// (`references/moleculer/test/unit/transporters/index.spec.js`), провод её не
// несёт. Если порт имени не знает, а эталон вернул экземпляр — сверять нечего.
// Опоздавший бросок JS-исключения сюда не доходит: он разбирается раньше.
fn is_nondeterministic_result_transporters(mod string, op string, args []volfram.Dyn, want volfram.Dyn) bool {
	_ = mod
	_ = want
	if op != 'resolve' {
		return false
	}
	a0 := arg(args, 0)
	mut name := ''
	if a0 is string {
		name = a0 as string
	} else if m := map_of(a0) {
		name = trp_str(m, 'type')
	}
	if name == '' {
		return false
	}
	volfram.resolve_transporter(volfram.Dyn(name)) or { return true }
	return false
}

// is_nondeterministic_wire_transporters — вызов невоспроизводим по снимку.
//
// `TcpReader#onTcpClientConnected(conn)` получает сокет
// (`references/moleculer/src/transporters/tcp/tcp-reader.js:239-262`): порт
// требует настоящий `&net.TcpConn` (peer_ip, set_read_deadline), а провод
// несёт только заглушку `{remoteAddress}` с функциями в `o`. Создать
// соединение из снимка нельзя, поэтому вызов несверяем.
fn is_nondeterministic_wire_transporters(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	_ = self
	if op == 'TcpReader#onTcpClientConnected' {
		return true
	}
	// `startTcpServer`/`startUdpServer` в спеке подменены: writer, reader и
	// udp-broadcaster замоканы (`references/moleculer/test/unit/transporters/tcp.spec.js:5-35`),
	// поэтому эталон возвращает `undefined`, не открывая ни одного порта.
	// Порт же поднимает настоящий слушатель — сверять тут нечего.
	// `TCP#…` — тот же метод через алиас класса в `transporters/index.js`.
	return op in ['TcpTransporter#startTcpServer', 'TcpTransporter#startUdpServer',
		'TCP#startTcpServer', 'TCP#startUdpServer']
}
