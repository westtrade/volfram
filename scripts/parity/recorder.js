// Захват вызовов из jest-спеков MoleculerJS для дифференциального сравнения с Volfram.
//
// Как это работает:
//  1. `scripts/parity/capture.js` копирует `src/` и `test/` в
//     `references/moleculer/.capture/` и в конец каждого `src/*.js`
//     дописывает `require("./__rec").instrument(module.exports, "<rel>")`.
//  2. Прогоняется обычный jest по скопированным спекам.
//  3. Каждый вызов экспортированной функции/метода класса записывается
//     в `.capture/calls.jsonl`: {mod, op, self, args, result, error, ok}.
//  4. `scripts/parity/replay_v.v` проигрывает те же (mod, op, args) в Volfram
//     и сравнивает результат с записанным.
//
// Записываются только вызовы с JSON-представимыми аргументами и результатом;
// всё остальное помечается `representable: false` и в сравнение не идёт
// (но считается в отчёте — чтобы «пропущено» не выглядело как «проверено»).
"use strict";

// fs берём «настоящий»: часть спеков делает `jest.mock("fs")`
// (`references/moleculer/test/unit/transporters/tcp.spec.js:1`), и обычный
// `require("fs")` вернул бы автомок, чьи `openSync`/`writeSync` ничего не
// пишут — захват молча получался пустым (0 вызовов в 0 модулях).
const fs = (() => {
	try {
		if (typeof jest !== "undefined" && typeof jest.requireActual === "function") {
			return jest.requireActual("fs");
		}
	} catch (e) {
		// не в jest — обычный require ниже
	}
	return require("fs");
})();
const path = require("path");

const OUT = process.env.VOLFRAM_CAPTURE_OUT || path.join(__dirname, "calls.jsonl");
const ENABLED = process.env.VOLFRAM_CAPTURE !== "0";

// Максимальная глубина сериализации: глубже — помечаем как несериализуемое,
// иначе на больших объектах захват раздувается до гигабайтов.
// Глубина кодирования. 8 — потому что типичная форма метрики
// (`self.store` → запись → `values` → элемент → `labels` → значение)
// упиралась в 6 и теряла сами метки: элемент приходил как
// `{t:"obj", v:{}, o:["action",...]}`, и проигрыватель видел пустые labels.
const MAX_DEPTH = 8;
// Аргументы кодируются глубже: пакет `INFO` (`serializers/json.js#serialize`)
// уходит на 9 уровней (`services` → `actions` → `$node.metrics` → `params` →
// `includes` → `rules` → `[0]` → `type`), и на глубине 8 ключи `type`/`items`
// терялись — порт получал усечённый аргумент и не мог повторить пакет.
const MAX_DEPTH_ARG = 14;
// SELF_DEPTH — отдельная глубина снимка получателя для методов, чьё состояние
// заведомо глубоко: `ServiceCatalog#getLocalNodeServices` отдаёт описания
// сервисов (`actions` → `params` → `includes` → `rules` → элемент → `type`),
// и на общей глубине 8 у правил терялось содержимое (`rules: [{}, {}]`).
// Поднимать общую глубину нельзя: полный захват вырастает вдвое (498 МБ
// против 252 МБ на `test/unit/service-broker.spec.js`).
const SELF_DEPTH = new Map([
	// Схема действия внутри эндпоинта лежит на 10 уровней
	// (`actions` → запись → `endpoints` → `[0]` → `action` → `params` →
	// `excludes` → `rules` → `[0]` → `type`); при общей глубине 8
	// `rules` пропадали и `ActionCatalog#list` расходился.
	["ActionCatalog#list", 12],
	["ServiceCatalog#getLocalNodeServices", 12],
	["JSONSerializer#serialize", 12],
	["JSON#serialize", 12]
]);
// NESTED_INSTANCE_KEYS — поля-инстансы, чьи скалярные свойства входят в
// состояние и нужны резолверу (`ServiceItem.node` → сравнение `node.id`).
// Список закрытый: общий обход вложенных инстансов раздувает захват на
// порядки (6,9 ГБ против 150 МБ на `test/unit/registry/`).
const NESTED_INSTANCE_KEYS = new Set(["node"]);
const MAX_ITEMS = 200;

// Методы, для которых класс-инстанс в аргументе — это сам предмет вызова.
//
// Раньше такой аргумент обнулял запись целиком (`encode` возвращал
// `bad: "class-instance"`, вызов не попадал в захват), и 67 вызовов
// `getConstructorName` выпадали из сверки. Для этих методов снимаем
// поверхностный снимок инстанса вместе с именем конструктора. Остальные
// вызовы с инстансами по-прежнему пропускаются: приближение аргумента там,
// где порт ждёт настоящее состояние объекта, дало бы ложные расхождения.
const CTOR_ARG_OPS = new Set(["getConstructorName"]);

// Пишем синхронно и отдельным файлом на процесс: jest гоняет спеки в
// нескольких воркерах, а буферизованный `createWriteStream` на выходе
// обрезает последнюю строку и перемешивает записи разных воркеров.
const OUT_FILE = OUT.replace(/\.jsonl$/, `.${process.pid}.jsonl`);
let fd = null;
let skipped = 0;

// Флаг «идёт кодирование». Пока он поднят, вызовы инструментированных
// методов не записываются: `toObject()` у метрик сам зовёт методы порта, и
// без флага захват рекурсивно раздувается в сотни мегабайт.
let encoding = 0;

// specOfTest — какой спек и какой кейс сейчас выполняется.
//
// Без этого вызовы нельзя привязать к кейсам каталога (`docs/test-cases.json`),
// и «покрытие» остаётся оценкой по модулям, а не по тестам.
function specOfTest() {
	try {
		if (typeof expect === "undefined" || !expect.getState) return null;
		const st = expect.getState();
		if (!st || !st.testPath) return null;
		const i = st.testPath.lastIndexOf("/test/");
		return {
			spec: i >= 0 ? st.testPath.slice(i + 6) : st.testPath,
			test: st.currentTestName || ""
		};
	} catch (e) {
		return null;
	}
}

// emitSkip — вызов состоялся, но записать его нельзя.
//
// Причина (`args` — не кодируется аргумент, `result` — результат,
// `subclass` — подменённый подкласс) едет в поле `skip`: проигрыватель такие
// записи пропускает, а `case_coverage.py` по ним отличает кейс «вызов был, но
// невыразим» от кейса, где инструментированный код вообще не звали.
function emitSkip(mod, op, reason) {
	skipped++;
	emit({ mod, op, skip: reason });
}

function emit(rec) {
	const where = specOfTest();
	if (where) {
		rec.spec = where.spec;
		rec.test = where.test;
	}
	if (fd === null) {
		fs.mkdirSync(path.dirname(OUT_FILE), { recursive: true });
		fd = fs.openSync(OUT_FILE, "a");
	}
	fs.writeSync(fd, JSON.stringify(rec) + "\n");
}

// encode — приводит значение к JSON-виду, который одинаково читается в V.
// Возвращает {v} либо {bad: причина}.
// encodeViaToObject — последний шанс для класс-инстанса внутри Map/Set.
//
// Реестр метрик хранит `Map<имя, Metric>`; сами метрики — инстансы классов,
// а у каждого есть `toObject()`, то есть ровно тот снимок, который нужен
// проигрывателю, чтобы восстановить `store`. Вне Map/Set такие значения не
// разворачиваем: там инстанс чаще всего означает «объект, которого нет в V».
function encodeViaToObject(value, depth) {
	if (!value || typeof value !== "object") return { bad: "not-object" };
	if (typeof value.toObject !== "function") return { bad: "no-toObject" };
	if (depth > MAX_DEPTH) return { bad: "depth" };
	let inner;
	encoding++;
	try {
		inner = value.toObject();
		// `toObject()` отдаёт уже агрегаты снимка, но у гистограммы в самом
		// значении живёт окно квантилей (`quantileValues`), из которого
		// агрегаты и считаются. Без него восстановленное значение не может
		// ни посчитать квантили, ни вернуть окно из `observe()`.
		// Копия обязательна: `snapshot()` гистограммы кеширует элементы, и
		// мутация испортила бы последующие вызовы самого эталона.
		if (inner && Array.isArray(inner.values) && value.values instanceof Map) {
			inner.values = inner.values.map((item) => {
				const live = value.values.get(item.key);
				return live && live.quantileValues
					? { ...item, quantileValues: live.quantileValues }
					: item;
			});
		}
	} catch (err) {
		encoding--;
		return { bad: "toObject-threw" };
	}
	encoding--;
	const e = encode(inner, depth + 1);
	if (e.bad) return e;
	return { v: { t: "obj", v: e.v } };
}

// seen — объекты, уже встреченные в текущем значении; path — те из них, что
// лежат на текущем пути (настоящий цикл).
//
// Разделять их пришлось из-за повторов по ссылке: в JS `service.settings` и
// `service.schema.settings` — ОДИН объект, и второй раз он попадал в снимок
// как `{t:"circular"}`. Проигрыватель такой маркер считает «значение
// неизвестно» и не спорит, но резолвер терял сами данные: `labelNames`,
// `settings.$cache`, `$noServiceNamePrefix` приходили пустыми.
//
// Поэтому повтор по ссылке разворачивается ещё раз, пока не исчерпан бюджет
// `REUSE_BUDGET` (иначе общий `broker` в каждом поле раздувает захват до
// гигабайт). Настоящий цикл обрывается всегда — по `path`.
const REUSE_BUDGET = 40;
// `onPath` — подмножество `seen`, лежащее на текущем пути (настоящий цикл).
let seen = null;
let onPath = null;
let reuse = 0;
// Текущий лимит глубины: у аргументов он больше (`MAX_DEPTH_ARG`).
let maxDepth = MAX_DEPTH;

// startEncode/endEncode — границы кодирования одного значения: `seen` ловит
// повторы внутри него, но не между аргументами.
function startEncode(depthLimit = MAX_DEPTH) {
	seen = new Set();
	onPath = new Set();
	reuse = REUSE_BUDGET;
	maxDepth = depthLimit;
}

function endEncode() {
	seen = null;
	onPath = null;
	maxDepth = MAX_DEPTH;
}

// withFreshBudget — кодирование с независимым бюджетом повторов.
//
// Общий бюджет `reuse` тратится на повторы `broker`/`registry` в начале
// снимка, и к массиву состояния (`ServiceCatalog.services`) он уже исчерпан:
// каждый элемент схлопывался в `{t:"circular"}`, и каталог восстанавливался
// пустым (`ServiceCatalog#has` → false при эталонном true). Элементы массива
// — самостоятельные записи каталога, поэтому каждый кодируется со своим
// бюджетом, а внешние `seen`/`onPath` восстанавливаются после.
function withFreshBudget(fn) {
	const savedSeen = seen;
	const savedPath = onPath;
	const savedReuse = reuse;
	const savedDepth = maxDepth;
	// Лимит глубины сохраняется: сброс на `MAX_DEPTH` обрезал вложенные
	// правила валидации (`params.includes.rules[].type`) у получателей,
	// которым выдана увеличенная глубина (`SELF_DEPTH`).
	startEncode(savedDepth);
	try {
		return fn();
	} finally {
		seen = savedSeen;
		onPath = savedPath;
		reuse = savedReuse;
		maxDepth = savedDepth;
	}
}

// enter/leave — пометить контейнер как лежащий на текущем пути.
function enter(value) {
	if (seen && seen.has(value)) {
		if (onPath.has(value) || reuse <= 0) return false;
		reuse--;
	}
	if (seen) seen.add(value);
	if (onPath) onPath.add(value);
	return true;
}

function leave(value) {
	if (onPath) onPath.delete(value);
}

// encodeArray — тело кодирования массива (см. `encode`).
function encodeArray(value, depth) {
	if (!enter(value)) return { v: { t: "circular" } };
	if (value.length > MAX_ITEMS) {
		leave(value);
		return { bad: "array-too-long" };
	}
	const arr = [];
	for (const item of value) {
		const e = encode(item, depth + 1);
		if (e.bad) {
			leave(value);
			return e;
		}
		arr.push(e.v);
	}
	leave(value);
	return { v: arr };
}

function encode(value, depth) {
	if (depth > maxDepth) return { bad: "depth" };
	switch (typeof value) {
		case "undefined":
			return { v: { t: "undefined" } };
		case "string":
			return { v: value };
		case "boolean":
			return { v: value };
		case "number":
			if (Number.isNaN(value)) return { v: { t: "number", s: "NaN" } };
			if (!Number.isFinite(value)) return { v: { t: "number", s: value > 0 ? "Infinity" : "-Infinity" } };
			return { v: value };
		case "bigint":
			return { v: { t: "bigint", s: value.toString() } };
		case "function":
			return { bad: "function" };
		case "symbol":
			return { bad: "symbol" };
	}
	if (value === null) return { v: null };
	if (Array.isArray(value)) {
		// Массив состояния верхнего уровня (`ServiceCatalog.services`,
		// `EndpointList.endpoints`): к этому месту бюджет повторов уже
		// израсходован на `broker`, и весь массив схлопывался в `circular` —
		// каталог восстанавливался пустым. Кодируем его с независимым
		// бюджетом: элементы самостоятельны и друг друга не раздувают.
		if (depth <= 1) return withFreshBudget(() => encodeArray(value, depth));
		return encodeArray(value, depth);
	}
	if (value instanceof Map) {
		if (!enter(value)) return { v: { t: "circular" } };
		// Map/Set встречаются в состоянии стратегий (`hostMap`, `hostAvgLatency`)
		// и в кэшерах; без них состояние объекта не восстановить.
		if (value.size > MAX_ITEMS) {
			leave(value);
			return { bad: "map-too-large" };
		}
		const entries = [];
		for (const [k, v] of value) {
			const ek = encode(k, depth + 1);
			if (ek.bad) {
				leave(value);
				return ek;
			}
			let ev = encode(v, depth + 1);
			// Значения `Map` часто и есть состояние. Сначала пробуем штатную
			// сериализацию класса (`toObject()`): у метрик именно она отдаёт
			// `values` с накопленными числами. И только если её нет
			// (`NodeCatalog.nodes` держит `Node`, у которого `toObject` не
			// объявлен) — поверхностный снимок собственных полей: без него
			// `has`/`get`/`count` считались по пустому каталогу.
			if (ev.bad === "class-instance") ev = encodeViaToObject(v, depth + 1);
			if (ev.bad === "class-instance" || ev.bad === "no-toObject") {
				ev = encodeInstance(v, depth + 1);
			}
			if (ev.bad) {
				leave(value);
				return ev;
			}
			entries.push([ek.v, ev.v]);
		}
		leave(value);
		return { v: { t: "map", e: entries } };
	}
	if (value instanceof Set) {
		if (!enter(value)) return { v: { t: "circular" } };
		if (value.size > MAX_ITEMS) {
			leave(value);
			return { bad: "set-too-large" };
		}
		const items = [];
		for (const v of value) {
			let e = encode(v, depth + 1);
			if (e.bad) e = encodeViaToObject(v, depth + 1);
			if (e.bad) {
				leave(value);
				return e;
			}
			items.push(e.v);
		}
		leave(value);
		return { v: { t: "set", e: items } };
	}
	if (value instanceof Date) return { v: { t: "date", s: value.toISOString() } };
	// RegExp: `json-extended` шлёт его строкой `[[RE]]flags|source`, и без
	// этой ветки регулярка попадала в `o` как непереданное поле — эталонный
	// результат (`"re": "[[RE]]i|^[a-z|A-Z]+$"`) сверять было не с чем.
	if (value instanceof RegExp) return { v: { t: "regexp", s: value.flags + "|" + value.source } };
	if (Buffer.isBuffer(value)) return { v: { t: "buffer", s: value.toString("base64") } };
	if (value instanceof Error) {
		// Поля, которые Moleculer переносит через транспорт, нужны проигрывателю
		// целиком: `extractPlainError`/`restore` сравнивают data, retryable,
		// nodeID и stack, а не только имя и сообщение.
		const err = {
			t: "error",
			name: value.name,
			message: value.message,
			code: value.code,
			type: value.type
		};
		if (value.data !== undefined) {
			const d = encode(value.data, depth + 1);
			if (d.bad) return d;
			err.data = d.v;
		}
		if (value.retryable !== undefined) err.retryable = value.retryable;
		if (value.nodeID !== undefined) err.nodeID = value.nodeID;
		if (value.stack !== undefined) err.stack = String(value.stack);
		return { v: err };
	}
	if (!enter(value)) return { v: { t: "circular" } };
	// Класс-инстанс (не plain object) не воспроизвести в V: пропускаем.
	const proto = Object.getPrototypeOf(value);
	if (proto !== Object.prototype && proto !== null) {
		// Окно квантилей гистограммы — исключение: его состояние и есть
		// данные метрики (`ringBuckets[].samples`), а `toObject()` окно не
		// отдаёт вовсе и `snapshot()` возвращает уже агрегаты, из которых
		// исходные наблюдения не восстановить. Кодируем собственные поля.
		if (value.constructor && value.constructor.name === "TimeWindowQuantiles") {
			const ring = [];
			for (const b of value.ringBuckets || []) {
				ring.push({ count: b.count, samples: (b.samples || []).slice() });
			}
			leave(value);
			return {
				v: {
					t: "quantile-window",
					quantiles: (value.quantiles || []).slice(),
					maxAgeSeconds: value.maxAgeSeconds,
					ageBuckets: value.ageBuckets,
					currentBucket: value.currentBucket,
					ringBuckets: ring
				}
			};
		}
		leave(value);
		return { bad: "class-instance" };
	}

	const keys = Object.keys(value);
	if (keys.length > MAX_ITEMS) {
		leave(value);
		return { bad: "object-too-large" };
	}
	// Несериализуемый ребёнок не отменяет весь объект: иначе `self.options`
	// брокера терялся целиком из-за одного класс-инстанса внутри, и вместе с
	// ним пропадали обычные флаги (`metrics.enabled`, `tracing.enabled`).
	// Пропущенные ключи перечисляются в `o` и разворачиваются в V так же, как
	// результат `toObject()`.
	const obj = {};
	const omitted = [];
	for (const k of keys.sort()) {
		const e = encode(value[k], depth + 1);
		if (e.bad) {
			omitted.push(k);
			continue;
		}
		obj[k] = e.v;
	}
	leave(value);
	if (omitted.length) return { v: { t: "obj", v: obj, o: omitted } };
	return { v: obj };
}

// encodeSelf — снимок получателя метода (`this`).
//
// Методы классов (`Context#call`, `Service#addAction`) без состояния объекта
// воспроизвести нельзя, а сам объект — класс-инстанс, который `encode`
// отвергает. Здесь инстанс кодируется как обычный объект из собственных
// перечислимых полей: этого достаточно, чтобы собрать такой же объект в V.
function encodeSelf(self, depth) {
	if (self === null || self === undefined) return { v: null };
	if (typeof self !== "object") return { bad: "primitive-self" };
	if (Array.isArray(self)) return encode(self, depth);
	const keys = Object.keys(self);
	if (keys.length > MAX_ITEMS) return { bad: "self-too-large" };
	// Поля, которые не кодируются (брокер, эндпоинт, функции), опускаются:
	// их отсутствие фиксируется в `omitted`, чтобы резолвер знал о пробеле.
	// Исключение — вложенный класс-инстанс: его собственные поля часто и есть
	// нужное состояние (`broker.metrics.opts.enabled`), поэтому пробуем снять
	// поверхностный снимок, прежде чем отказаться.
	const obj = {};
	const omitted = [];
	for (const k of keys.sort()) {
		const e = encode(self[k], depth + 1);
		if (e.bad) {
			if (e.bad === "class-instance") {
				const inst = encodeInstance(self[k], depth + 1);
				if (!inst.bad) {
					obj[k] = inst.v;
					continue;
				}
			}
			omitted.push(k);
			continue;
		}
		obj[k] = e.v;
	}
	const out = { v: obj };
	if (omitted.length) out.omitted = omitted;
	return out;
}

// encodeInstance — поверхностный снимок класс-инстанса внутри `self`
// или в аргументе вызова.
//
// Нужен для вложенных объектов состояния (`broker.metrics`, `broker.tracer`):
// без него флаг «включено» лежит в несериализуемом поле и теряется целиком.
// Глубина ограничена: снимок берётся на один уровень, вложенные инстансы
// снова попадают в `o`.
//
// `withCtor` — для аргументов: имя конструктора едет отдельным маркером
// `t: "instance"` с полем `c`. Без него `getConstructorName(obj)` неотличим
// от `getConstructorName({})`: аргумент приходил пустой картой, и порт
// отвечал `"Object"` вместо `"Cacher"`. Для снимков `self` маркер не нужен —
// там форма `{t:"obj"}` уже сложилась и лишний ключ сломал бы сверку состояния.
// arg_ctor_name — имя конструктора аргумента так, как его увидит
// `utils.getConstructorName` (`references/moleculer/src/utils.js:471-484`):
// сначала `obj.prototype.constructor.name` (аргумент — класс), потом
// `obj.constructor.name`.
function arg_ctor_name(value) {
	if (!value) return undefined;
	if (typeof value === "function") {
		const proto = value.prototype;
		if (proto && proto.constructor && proto.constructor.name) return proto.constructor.name;
		// Стрелочная функция прототипа не имеет: в эталоне её
		// `obj.constructor` — это `Function`, и имя выходит `"Function"`.
		return "Function";
	}
	if (typeof value === "object") {
		const proto = value.prototype;
		if (proto && proto.constructor && proto.constructor.name) return proto.constructor.name;
		if (value.constructor && value.constructor.name) return value.constructor.name;
	}
	return undefined;
}

function encodeInstance(value, depth, withCtor) {
	if (typeof value === "function") {
		const name = arg_ctor_name(value);
		return { v: { t: "instance", c: name || null, v: {}, o: [] } };
	}
	if (!value || typeof value !== "object") return { bad: "not-object" };
	if (depth > maxDepth) return { bad: "depth" };
	// Массив инстансов (`EndpointList.endpoints` — это `[ActionEndpoint, ...]`):
	// `encode` отвергает такой массив целиком из-за первого же элемента, и
	// список приезжал пустым (`{t:"obj", v:{}, o:["0"]}`). Между тем именно
	// элементы и есть состояние: `count()`/`hasLocal()`/`hasAvailable()`
	// считаются по флагам `local`/`state` каждого эндпоинта. Снимаем каждый
	// элемент тем же поверхностным способом.
	if (Array.isArray(value)) {
		if (!enter(value)) return { v: { t: "circular" } };
		if (value.length > MAX_ITEMS) {
			leave(value);
			return { bad: "array-too-long" };
		}
		const arr = [];
		for (const item of value) {
			const one = () => {
				let e = encode(item, depth + 1);
				if (e.bad === "class-instance") e = encodeInstance(item, depth + 1);
				return e;
			};
			// Каждый элемент — самостоятельная запись каталога (`ServiceItem`,
			// `ActionEndpoint`), и общий бюджет к середине массива уже пуст:
			// остальные схлопывались в `{t:"circular"}`, и `has()`/`list()`
			// отвечали по пустому каталогу. Свой бюджет у элемента безопасен:
			// в нём нет общего `broker`, на котором бюджет и расходовался.
			const e = withFreshBudget(one);
			if (e.bad) {
				leave(value);
				return e;
			}
			arr.push(e.v);
		}
		leave(value);
		return { v: arr };
	}
	const keys = Object.keys(value);
	if (keys.length > MAX_ITEMS) return { bad: "instance-too-large" };
	// Только скаляры и плоские объекты: цель снимка — флаги вроде
	// `metrics.opts.enabled`, а не всё поддерево реестра. Полный снимок
	// раздувал захват до 1.3 ГБ и замедлял проигрыватель.
	const obj = {};
	const omitted = [];
	for (const k of keys.sort()) {
		const child = value[k];
		const scalar = child === null || child === undefined || typeof child !== "object";
		const flat =
			child &&
			typeof child === "object" &&
			!Array.isArray(child) &&
			!isMapLike(child) &&
			!isSetLike(child) &&
			Object.getPrototypeOf(child) === Object.prototype;
		// Массив скаляров (`ipList` у узла) — тоже состояние, а не поддерево:
		// он короткий и кодируется целиком. Без этого `ipList` попадал в `o`,
		// и снимок узла выглядел как узел без адресов.
		const scalarArray = Array.isArray(child) && child.length <= MAX_ITEMS
			&& child.every((it) => it === null || it === undefined || typeof it !== "object");
		// Вложенный класс-инстанс снимаем только для полей-идентификаторов
		// (`ServiceItem.node`): `has(fullName, nodeID)` сравнивает `node.id`,
		// а без снимка узел выглядит пустым. Список закрытый намеренно:
		// общий обход вложенных инстансов разворачивал полдерева реестра и
		// раздувал захват с 150 МБ до 6,9 ГБ (49 файлов рабочих потоков).
		if (!scalar && !flat && !scalarArray) {
			// Ошибка — состояние, а не поддерево: у спана в очереди
			// экспортёра `error` это `ServiceNotFoundError`, и ровно по нему
			// `errorToObject` строит элемент результата `generateTracingData()`
			// (`test/integration/tracing.spec.js`). Без этого поля снимок терял
			// причину отказа, и восстановить её из остальных полей нельзя.
			if (child instanceof Error && depth + 1 < maxDepth) {
				const err = encode(child, depth + 1);
				if (!err.bad) {
					obj[k] = err.v;
					continue;
				}
			}
			// Массив класс-инстансов — тоже состояние: `ServiceCatalog.services`
			// в MoleculerJS это `[Service, ...]`, и именно по нему отвечают
			// `has()`/`list()`. Без снимка элементов каталог выглядел пустым
			// (`Registry#hasService` → false там, где эталон отвечает true).
			if (Array.isArray(child) && depth + 1 < maxDepth) {
				const nestedArr = encodeInstance(child, depth + 1);
				if (!nestedArr.bad && nestedArr.v) {
					obj[k] = nestedArr.v;
					continue;
				}
			}
			// Map-поле инстанса — тоже состояние (`ActionCatalog.actions`,
			// `NodeCatalog.nodes`): `ActionCatalog#list` и `NodeCatalog#count`
			// считаются ровно по ней.
			if (isMapLike(child) && depth + 1 < maxDepth) {
				const em = encode(child, depth + 1);
				if (!em.bad && em.v) {
					obj[k] = em.v;
					continue;
				}
			}
			if (NESTED_INSTANCE_KEYS.has(k) && child && typeof child === "object"
				&& !Array.isArray(child) && depth + 1 < maxDepth && !isMapLike(child)
				&& !isSetLike(child)) {
				const nested = encodeInstance(child, depth + 1);
				if (!nested.bad && nested.v) {
					obj[k] = nested.v;
					continue;
				}
			}
			omitted.push(k);
			continue;
		}
		const e = encode(child, depth + 1);
		if (e.bad) {
			omitted.push(k);
			continue;
		}
		obj[k] = e.v;
	}
	// Аргумент-инстанс: имя конструктора едет отдельным маркером, потому что
	// собственные поля пустого инстанса (`new Cacher()`) от пустого объекта
	// неотличимы.
	if (withCtor) {
		const name = value.constructor && value.constructor.name;
		return { v: { t: "instance", c: name || null, v: obj, o: omitted } };
	}
	return { v: { t: "obj", v: obj, o: omitted } };
}

// isMapLike / isSetLike — проверки контейнеров без привязки к глобалам.
function isMapLike(v) {
	return Object.prototype.toString.call(v) === "[object Map]";
}

function isSetLike(v) {
	return Object.prototype.toString.call(v) === "[object Set]";
}

// isMockFn — подмена, поставленная тестом, а не автомок модуля.
//
// `jest.mock("../strategies/round-robin")` заменяет КЛАСС целиком: у такого
// значения есть прототип с методами, и оно лежит полем у настоящих
// зависимостей (`StrategyFactory.Strategy`), хотя к текущей операции
// отношения не имеет. `jest.fn()` же — обычная функция с пустым прототипом
// (только `constructor`), и именно такие подмены ставят спеки
// (`registry.services.list = jest.fn()` в
// `references/moleculer/test/unit/registry/registry.spec.js:832`).
function isMockFn(f) {
	if (typeof f !== "function" || !f._isMockFunction) return false;
	// Автомок модуля (`jest.mock("../strategies/round-robin")`) сохраняет
	// имя метода (`select`) и лежит полем у настоящих зависимостей
	// (`StrategyFactory.Strategy`, `EndpointList.strategy`). Подмена,
	// поставленная тестом, всегда безымянная: `name === "mockConstructor"`.
	return f.name === "mockConstructor";
}

function ownHasMock(o) {
	if (!o || typeof o !== "object") return false;
	if (o._isMockFunction) return true;
	for (const k of Object.keys(o)) {
		if (isMockFn(o[k])) return true;
	}
	return false;
}

// hasMock(value, depth) — есть ли в получателе подменённый моком метод.
//
// Спеки метрик подменяют методы экземпляров (`histogram.observe = jest.fn()`,
// `references/moleculer/test/unit/metrics/registry.spec.js:376`), а спеки
// реестра — методы вложенных каталогов (`registry.services.list = jest.fn()`).
// Подменённый метод не выполняется, поэтому ни результат, ни побочный эффект
// эталона воспроизвести нельзя: у порта метод настоящий. Такой вызов не
// сверяется.
//
// Обход ограничен двумя уровнями и идёт только по собственным перечислимым
// полям: у инстансов (`registry`, настоящая стратегия) автомоки jest сидят
// на классах-полях вроде `StrategyFactory.Strategy` и к операции отношения
// не имеют — их отсекает `isMockFn`.
// PLUMBING — поля, чьи подмены не меняют результат операции.
//
// Спеки массово подменяют служебные каналы (`broker.emit = jest.fn()`,
// `opts.logger = jest.fn()`): результат сверяемого метода от них не зависит,
// а побочные эффекты сверка не сравнивает. Без этого исключения под флаг
// `mocked` попадало 19.6 тыс. вызовов (9 % захвата) — в том числе весь
// `MetricRegistry#set`, у которого в `self` лежит брокер с подменённым emit.
// Настоящие подмены, ради которых флаг и заведён, лежат на самом получателе
// (`histogram.observe`), в элементах `store`/`reporter` или на каталоге,
// которому делегирует операция (`registry.services.list`).
const PLUMBING = new Set([
	"broker",
	"logger",
	"opts",
	"options",
	"metrics",
	"tracer",
	"transit",
	"transporter",
	"registry",
	"node",
	"localNode",
	"service",
	"cache",
	"cacher",
	"serializer",
	"validator",
	"log"
]);

// DELEGATE_FIELDS — поля, чей метод и есть предмет операции: `isMetricsEnabled()`
// сводится ровно к `this.metrics.isEnabled()` (`src/service-broker.js:337-341`),
// поэтому подмена на этом поле меняет результат, и для такой операции поле
// перестаёт быть служебным (исключение из `PLUMBING`). Пример —
// `broker.metrics.isEnabled = jest.fn(() => true)`,
// `references/moleculer/test/unit/service-broker.spec.js:1150`.
const DELEGATE_FIELDS = {
	"ServiceBroker#isMetricsEnabled": ["metrics"],
	"ServiceBroker#isTracingEnabled": ["tracer"]
};

// SUBCLASS_SENSITIVE — операции, чьё поведение спека меняет подклассом:
// `class MyErrorRegenerator extends errors.Regenerator { restoreCustomError() {...} }`
// (`references/moleculer/test/unit/errors.spec.js:715-722`). Хук — это код,
// которого в снимке нет, а виден он только по имени конструктора получателя
// (собственных полей подкласс не добавляет), поэтому такие вызовы несверяемы.
const SUBCLASS_SENSITIVE = {
	"Regenerator#restore": "Regenerator"
};

function hasMock(value, depth = 0, delegates = null) {
	if (!value || typeof value !== "object") return false;
	if (ownHasMock(value)) return true;
	if (depth >= 2) return false;
	// Моки ставятся на объекты внутри `store` (Map) и `reporter` (массив),
	// а также на вложенные каталоги и стратегии: `endpoint-list.spec.js`
	// строит `MockStrategy = () => ({ select: jest.fn() })` и ждёт ошибку
	// «Strategy returned an invalid endpoint», а `registry.spec.js` подменяет
	// `registry.services.list`.
	for (const k of Object.keys(value)) {
		if (PLUMBING.has(k) && !(delegates && delegates.includes(k))) continue;
		const v = value[k];
		if (v instanceof Map) {
			for (const item of v.values()) if (ownHasMock(item)) return true;
		} else if (Array.isArray(v)) {
			for (const item of v) if (ownHasMock(item)) return true;
		} else if (v && typeof v === "object" && ownHasMock(v)) {
			return true;
		} else if (v && typeof v === "object" && hasMock(v, depth + 1, delegates)) {
			return true;
		}
	}
	return false;
}

function wrap(mod, op, fn) {
	if (typeof fn !== "function") return fn;
	const wrapped = function (...args) {
		// Вызов через `new` не записываем и не ломаем: у классов с пустым
		// прототипом (только constructor) обёртка иначе подменяет
		// `this.constructor.name`, а на нём в errors.js держится `err.name`.
		if (new.target) return Reflect.construct(fn, args, new.target === wrapped ? fn : new.target);
		// Вложенный вызов из `encode` (например, `toObject()` метрики) не
		// записываем: иначе одна запись порождает лавину производных.
		if (encoding > 0) return fn.apply(this, args);
		let rec;
		// Каждый аргумент и снимок кодируются независимо: `seen` должен
		// ловить циклы внутри значения, а не повторное использование объекта
		// между аргументами.
		const argEnc = args.map((a) => {
			startEncode(MAX_DEPTH_ARG);
			let e = encode(a, 0);
			endEncode();
			// `getConstructorName` отвечает по типу аргумента, а тип у
			// прототипа класса (`Discoverers.Base.prototype`) и у самой
			// функции-класса в обычной записи теряется: у прототипа нет
			// собственных перечислимых ключей, и он неотличим от `{}`.
			// Поэтому имя конструктора едет маркером всегда, когда оно
			// содержательно (у литерала `{}` это `"Object"`).
			if (CTOR_ARG_OPS.has(op) && arg_ctor_name(a) !== "Object") {
				const inst = encodeInstance(a, 0, true);
				if (!inst.bad) e = inst;
			}
			return e;
		});
		// Подменённый моком метод воспроизвести нельзя (см. `hasMock`).
		// Подкласс-получатель — тоже подмена: его переопределённый метод
		// (например `restoreCustomError`) проводом не передаётся.
		const baseClass = SUBCLASS_SENSITIVE[op];
		const subclassed = !!baseClass && this && this.constructor && this.constructor.name !== baseClass;
		const mocked = op.includes("#")
			&& (subclassed || hasMock(this, 0, DELEGATE_FIELDS[op] || null));
		// Для методов класса сохраняем получателя: без него вызов не восстановить.
		startEncode(SELF_DEPTH.get(op) || MAX_DEPTH);
		const selfEnc = op.includes("#") ? encodeSelf(this, 0) : null;
		endEncode();
		const badArg = argEnc.find((e) => e.bad);
		try {
			const result = fn.apply(this, args);
			if (badArg) {
				emitSkip(mod, op, "args");
				return result;
			}
			startEncode();
			const enc = encode(result, 0);
			endEncode();
			rec = { mod, op, args: argEnc.map((e) => e.v), ok: !enc.bad };
			if (mocked) rec.mocked = true;
			if (selfEnc && selfEnc.v !== undefined) rec.self = selfEnc.v;
			if (selfEnc && selfEnc.omitted) rec.self_omitted = selfEnc.omitted;
			if (op.includes("#")) {
				startEncode(SELF_DEPTH.get(op) || MAX_DEPTH);
				const after = encodeSelf(this, 0);
				endEncode();
				if (after.v !== undefined) rec.self_after = after.v;
				// Поля, которые не удалось закодировать, тоже важны: без них
				// сверка состояния требовала бы от V значение там, где
				// эталон его не передал.
				if (after.omitted) rec.self_after_omitted = after.omitted;
			}
			if (enc.bad) rec.skip = enc.bad;
			else rec.result = enc.v;
			emit(rec);
			return result;
		} catch (err) {
			if (badArg) {
				emitSkip(mod, op, "args");
				throw err;
			}
			const recErr = {
				mod,
				op,
				args: argEnc.map((e) => e.v),
				ok: true,
				error: { name: err && err.name, message: err && err.message, code: err && err.code }
			};
			if (mocked) recErr.mocked = true;
			if (selfEnc && selfEnc.v !== undefined) recErr.self = selfEnc.v;
			if (selfEnc && selfEnc.omitted) recErr.self_omitted = selfEnc.omitted;
			if (op.includes("#")) {
				startEncode();
				const after = encodeSelf(this, 0);
				endEncode();
				if (after.v !== undefined) recErr.self_after = after.v;
			}
			emit(recErr);
			throw err;
		}
	};
	Object.defineProperty(wrapped, "name", { value: fn.name, configurable: true });
	return wrapped;
}

// isErrorClass — класс-ошибка (`extends Error`).
function isErrorClass(fn) {
	if (typeof fn !== "function" || !fn.prototype) return false;
	return fn.prototype instanceof Error;
}

// wrapErrorClass — запись конструктора класса-ошибки.
//
// `new Errors.MoleculerError("msg", 555, "ERR_TYPE", {a: 5})` — не вызов
// метода, обёртка на прототипе его не видит, и весь `unit/errors.spec.js`
// (24 кейса) оставался без вызовов. Поля экземпляра (`name`, `message`,
// `code`, `type`, `data`, `retryable`) — это и есть проверяемое поведение
// (`references/moleculer/test/unit/errors.spec.js:8-24`), поэтому запись
// несёт сам экземпляр в кодировке ошибки.
//
// Прокси, а не обёртка-функция: `expect(err).toBeInstanceOf(errors.MoleculerError)`
// и `this.constructor.name` внутри `ExtendableError` должны видеть исходный
// класс, иначе `err.name` перестанет быть именем класса
// (`references/moleculer/src/errors.js:35-40`).
function wrapErrorClass(rel, name, cls) {
	const proxy = new Proxy(cls, {
		construct(target, args, newTarget) {
			const result = Reflect.construct(target, args, newTarget === proxy ? target : newTarget);
			// Подкласс (`class MyCustomError extends Errors.MoleculerError`) —
			// подмена: его имя и поля задаёт код спеки, проводом он не едет
			// (`references/moleculer/test/unit/errors.spec.js:712-722`).
			if (newTarget !== proxy) {
				emitSkip(rel, name + "#new", "subclass");
				return result;
			}
			if (!ENABLED || encoding > 0) return result;
			const argEnc = args.map((a) => {
				startEncode(MAX_DEPTH_ARG);
				const e = encode(a, 0);
				endEncode();
				return e;
			});
			if (argEnc.find((e) => e.bad)) {
				emitSkip(rel, name + "#new", "args");
				return result;
			}
			startEncode();
			const enc = encode(result, 0);
			endEncode();
			const rec = { mod: rel, op: name + "#new", args: argEnc.map((e) => e.v), ok: !enc.bad };
			if (enc.bad) rec.skip = enc.bad;
			else rec.result = enc.v;
			emit(rec);
			return result;
		}
	});
	return proxy;
}

// Класс определяется по исходнику (`class X`), а не по числу методов
// прототипа: `class TimeoutError extends MoleculerError {}` без своих методов
// иначе оборачивался бы как обычная функция и терял `constructor.name`.
function isClassLike(fn) {
	if (typeof fn !== "function" || !fn.prototype) return false;
	const src = Function.prototype.toString.call(fn);
	return /^\s*class\b/.test(src);
}

// instrument — оборачивает экспорт модуля на месте (объект не подменяется,
// иначе сломаются `toBe(Service)` и circular-require).
function instrument(exports, rel) {
	if (!ENABLED || !exports) return;
	if (typeof exports === "function") {
		// Экспорт-класс: конструктор не трогаем (сломается instanceof),
		// оборачиваем методы прототипа и статику.
		if (isClassLike(exports)) {
			for (const name of Object.getOwnPropertyNames(exports.prototype)) {
				if (name === "constructor") continue;
				const d = Object.getOwnPropertyDescriptor(exports.prototype, name);
				if (!d || typeof d.value !== "function") continue;
				exports.prototype[name] = wrap(rel, exports.name + "#" + name, d.value);
			}
			for (const name of Object.getOwnPropertyNames(exports)) {
				if (["length", "name", "prototype", "arguments", "caller"].includes(name)) continue;
				const d = Object.getOwnPropertyDescriptor(exports, name);
				if (!d || typeof d.value !== "function") continue;
				// Вложенный класс (`HistogramMetric.TimeWindowQuantiles`) сам не
				// подменяем: спеки пишут `expect.any(HistogramMetric.TimeWindowQuantiles)`,
				// а обёртка — обычная функция, и `instanceof` перестал бы работать.
				// Методы прототипа оборачиваем на месте — класс остаётся классом.
				if (isClassLike(d.value)) {
					for (const m of Object.getOwnPropertyNames(d.value.prototype)) {
						if (m === "constructor") continue;
						const pd = Object.getOwnPropertyDescriptor(d.value.prototype, m);
						if (!pd || typeof pd.value !== "function") continue;
						d.value.prototype[m] = wrap(rel, exports.name + "." + name + "#" + m, pd.value);
					}
					continue;
				}
				exports[name] = wrap(rel, exports.name + "." + name, d.value);
			}
		}
		return;
	}
	if (typeof exports !== "object") return;
	for (const name of Object.keys(exports)) {
		const v = exports[name];
		if (typeof v === "function") {
			if (isClassLike(v)) {
				for (const m of Object.getOwnPropertyNames(v.prototype)) {
					if (m === "constructor") continue;
					const d = Object.getOwnPropertyDescriptor(v.prototype, m);
					if (!d || typeof d.value !== "function") continue;
					v.prototype[m] = wrap(rel, name + "#" + m, d.value);
				}
				if (isErrorClass(v)) exports[name] = wrapErrorClass(rel, name, v);
				continue;
			}
			exports[name] = wrap(rel, name, v);
		}
	}
}

module.exports = { instrument, encode };
