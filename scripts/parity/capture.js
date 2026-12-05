#!/usr/bin/env node
// Захват вызовов из спеков MoleculerJS в `.capture/calls.jsonl`.
//
//   node scripts/parity/capture.js [--tests <glob>]
//
// Копирует `references/moleculer/src` и `references/moleculer/test` в
// `references/moleculer/.capture/`, вставляет в каждый модуль `src`
// строку инструментации и прогоняет jest по копии спеков.
// Копия нужна, чтобы не править эталон: спеки делают `require("../../src/x")`,
// и эта относительная ссылка внутри копии указывает на инструментированный `src`.
"use strict";

const fs = require("fs");
const readline = require("readline");
const path = require("path");
const { execFileSync } = require("child_process");

const REF = path.resolve(__dirname, "..", "..", "references", "moleculer");
const CAP = path.join(REF, ".capture");
const OUT = path.join(CAP, "calls.jsonl");

function rmrf(p) {
	fs.rmSync(p, { recursive: true, force: true });
}

function copyTree(from, to) {
	fs.mkdirSync(to, { recursive: true });
	for (const entry of fs.readdirSync(from, { withFileTypes: true })) {
		const s = path.join(from, entry.name);
		const d = path.join(to, entry.name);
		if (entry.isDirectory()) copyTree(s, d);
		else if (entry.isFile()) fs.copyFileSync(s, d);
	}
}

function instrumentFile(file) {
	const rel = path.relative(path.join(CAP, "src"), file).replace(/\\/g, "/");
	const src = fs.readFileSync(file, "utf8");
	if (src.includes("__rec")) return;
	// Абсолютный путь: у вложенных модулей (`src/serializers/base.js`)
	// `./__rec` указывал бы в несуществующий `src/serializers/__rec.js`.
	const rec = JSON.stringify(path.join(CAP, "src", "__rec.js"));
	fs.writeFileSync(
		file,
		src + `\n;try{require(${rec}).instrument(module.exports, ${JSON.stringify(rel)})}catch(e){}\n`
	);
}

function walk(dir, fn) {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const p = path.join(dir, entry.name);
		if (entry.isDirectory()) walk(p, fn);
		else fn(p);
	}
}

async function main() {
	const argv = process.argv.slice(2);
	const testsIdx = argv.indexOf("--tests");
	// Регулярка по пути спека: jest не принимает glob (`**`).
	const tests = testsIdx >= 0 ? argv[testsIdx + 1] : "test/unit/";

	rmrf(CAP);
	copyTree(path.join(REF, "src"), path.join(CAP, "src"));
	copyTree(path.join(REF, "test"), path.join(CAP, "test"));
	fs.copyFileSync(path.join(__dirname, "recorder.js"), path.join(CAP, "src", "__rec.js"));
	// `src/health.js` требует `../package.json` — без него не грузится половина спеков.
	fs.copyFileSync(path.join(REF, "package.json"), path.join(CAP, "package.json"));

	let n = 0;
	walk(path.join(CAP, "src"), (f) => {
		if (!f.endsWith(".js") || f.endsWith("__rec.js")) return;
		instrumentFile(f);
		n++;
	});
	console.log(`инструментировано модулей: ${n}`);

	const jest = path.join(REF, "node_modules", ".bin", "jest");
	const args = [
		"--rootDir", CAP,
		"--roots", path.join(CAP, "test"),
		"--silent",
		"--forceExit",
		"--ci",
		"--testPathPattern", tests
	];
	console.log(`jest ${args.join(" ")}`);
	try {
		execFileSync(jest, args, {
			cwd: REF,
			stdio: ["ignore", "inherit", "inherit"],
			env: { ...process.env, VOLFRAM_CAPTURE_OUT: OUT }
		});
	} catch (err) {
		console.error(`jest завершился с кодом ${err.status}`);
	}

	// Воркеры jest пишут по файлу на процесс — склеиваем в один поток.
	const files = fs.readdirSync(CAP).filter((f) => /^calls\.\d+\.jsonl$/.test(f));
	let total = 0;
	const merged = fs.openSync(OUT, "w");
	for (const f of files) {
		const buf = fs.readFileSync(path.join(CAP, f));
		fs.writeSync(merged, buf);
		fs.unlinkSync(path.join(CAP, f));
	}
	fs.closeSync(merged);

	// Читаем построчно: полный захват бывает под гигабайт, а `readFileSync`
	// целиком падает на такой строке с ERR_STRING_TOO_LONG.
	let ok = 0, skipped = 0, failed = 0;
	const mods = new Set();
	const rl = readline.createInterface({ input: fs.createReadStream(OUT), crlfDelay: Infinity });
	for await (const line of rl) {
		if (!line) continue;
		let r;
		try {
			r = JSON.parse(line);
		} catch (e) {
			console.error(`битая строка захвата: ${line.slice(0, 120)}`);
			continue;
		}
		total++;
		mods.add(r.mod);
		if (r.skip) skipped++;
		else if (r.error) failed++;
		else ok++;
	}
	console.log(`вызовов: ${total} в ${mods.size} модулях (ok=${ok}, ошибка=${failed}, пропущено=${skipped})`);
}

main().catch((err) => {
	console.error(err);
	process.exit(1);
});
