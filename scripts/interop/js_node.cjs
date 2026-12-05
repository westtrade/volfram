// Сквозная interop-нода: настоящий JS-брокер Moleculer из `references/moleculer`,
// который подключается к V-узлу (`scripts/interop/v_node.v`) по TCP-транспорту.
//
// Строки, которые проверяет `scripts/interop/run.sh`, начинаются с `INTEROP `.
//
// ВАЖНО: `src/*.js` — CommonJS и экспортируют КЛАСС напрямую
// (`module.exports = ServiceBroker`), поэтому `require(...)` без деструктуризации.
const path = require("path");

const ROOT = path.resolve(__dirname, "../../references/moleculer/src");
const ServiceBroker = require(ROOT + "/service-broker.js");
const TcpTransporter = require(ROOT + "/transporters/tcp.js");

const port = parseInt(process.argv[2] || "4711", 10);
const wait = ms => new Promise(r => setTimeout(r, ms));

async function main() {
	const broker = new ServiceBroker({
		namespace: "interop",
		nodeID: "js-node",
		transporter: new TcpTransporter({
			// Формат URL обязателен: `<host>:<port>/<nodeID>`. Без nodeID
			// `loadUrls()` пишет WARN и не подключается.
			urls: [`127.0.0.1:${port}/v-node`],
			udpDiscovery: false,
			gossipPeriod: 1
		}),
		logLevel: process.env.JS_LOG || "info"
	});

	broker.createService({
		name: "jsmath",
		actions: {
			mul(ctx) {
				return ctx.params.a * ctx.params.b;
			},
			whoami() {
				return "js-node";
			}
		},
		events: {
			"from.v"(ctx) {
				console.log(`INTEROP js.event.from.v=${JSON.stringify(ctx.params)}`);
			}
		}
	});

	await broker.start();

	const nodes = broker.registry.nodes;
	for (let i = 0; i < 60; i++) {
		if (nodes.list().length > 1) break;
		await wait(250);
	}
	// Дождаться именно INFO с сервисами V-ноды: узел появляется по HELLO
	// раньше, чем приходит INFO, и вызов без этого падает с «Service not found».
	for (let i = 0; i < 60; i++) {
		const hasMath = broker.registry.getServiceList().some(s => s.fullName === "math");
		if (hasMath) break;
		await wait(250);
	}
	console.log(`INTEROP js.nodes=${nodes.list().length}`);
	console.log(
		`INTEROP js.services=${JSON.stringify(
			broker.registry.getServiceList({ withActions: true }).map(s => s.fullName)
		)}`
	);

	try {
		const r = await broker.call("math.add", { a: 2, b: 40 });
		console.log(`INTEROP js.call.add=${r}`);
	} catch (err) {
		console.log(`INTEROP js.call.add.error=${err.message}`);
	}

	try {
		const r = await broker.call("math.echo", { hello: "from-js" });
		console.log(`INTEROP js.call.echo=${JSON.stringify(r)}`);
	} catch (err) {
		console.log(`INTEROP js.call.echo.error=${err.message}`);
	}

	try {
		const r = await broker.call("math.fail", {});
		console.log(`INTEROP js.call.fail=${r}`);
	} catch (err) {
		console.log(`INTEROP js.call.fail=${err.message}|${err.code}|${err.type}|${JSON.stringify(err.data)}`);
	}

	// Событие шлём несколько раз: у V-ноды INFO о событиях JS-узла появляется
	// с той же задержкой, что и у нас, — первый пакет может её опередить.
	for (let i = 0; i < 3; i++) {
		await broker.emit("from.js", { msg: "hello-v", n: 7 });
		await wait(700);
	}
	console.log("INTEROP js.emit.ok=1");

	// Дать V-узлу время на обратные вызовы и событие `from.v`.
	await wait(6000);
	await broker.stop();
	console.log("INTEROP js.stopped=1");
}

main().catch(err => {
	console.error("INTEROP js.error=" + (err && err.message ? err.message : err));
	process.exit(1);
});
