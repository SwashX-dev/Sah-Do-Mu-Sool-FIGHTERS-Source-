// Browser tests for online play: real wasm engine in headless Chrome, real native Godot, private loopback server.
//   node run.mjs --godot <console exe> --web <unpacked web template folder> --work <empty folder> [--source <Source>] [case ...]
// Needs Chrome and "npm ci" in "Multiplayer Server". Uses no public endpoint and only temporary profiles.
import { spawn, spawnSync } from "node:child_process";
import { createRequire } from "node:module";
import http from "node:http";
import https from "node:https";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const option = (name, fallback) => { const i = args.indexOf("--" + name); return i < 0 ? fallback : args.splice(i, 2)[1]; };
const source = path.resolve(option("source", path.join(here, "../../..")));
const godot = path.resolve(option("godot"));
const web = path.resolve(option("web"));
const work = path.resolve(option("work"));
const chrome = option("chrome", "C:/Program Files/Google/Chrome/Application/chrome.exe");
const require = createRequire(path.resolve(here, "../../../../Multiplayer Server/server.js"));
const { createServer } = require("./server.js");
const { WebSocketServer } = require("ws");
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// [host, guest] and what the runner does meanwhile
const CASES = {
	"play-web-native": { run: "play", limit: 75, on: ["web", "native"] },
	"play-native-web": { run: "play", limit: 75, on: ["native", "web"] },
	"play-web-web": { run: "play", limit: 75, on: ["web", "web"] },
	"hidden-guest": { run: "hidden", limit: 60, on: ["native", "web"], during: hide("guest") },
	"hidden-host": { run: "hidden", limit: 60, on: ["web", "native"], during: hide("host") },
	"close-tab": { run: "leave", on: ["native", "web"], only: "host", during: leave((t) => t.browser.send("Target.closeTarget", { targetId: t.pages.guest.id })) },
	"reload": { run: "leave", on: ["native", "web"], only: "host", during: leave((t) => t.pages.guest.send("Page.reload")) },
	"follow-link": { run: "leave", on: ["native", "web"], only: "host", during: leave((t) => t.pages.guest.send("Runtime.evaluate", { expression: "location.href = '/godot.offline.html'" })) },
	"burst": { run: "burst", on: ["native", "web"] },
	"keys": { run: "keys", on: ["web", "web"] },
	"server-restart": { run: "restart", limit: 60, on: ["web", "native"], during: async (t) => { await t.note("guest-ready"); await t.note("host-ready"); await t.restart(); t.notes.set("back", "1"); } },
	"version": { run: "error", on: ["native", "web"], only: "guest", version: ["2.2.9", "2.2.1"], expect: /Yours is 2\.2\.1, the host has 2\.2\.9\..*[Rr]eload/ },
	"social": { run: "social", on: ["web", "native"] },
	"mqtt": { run: "meet", mqtt: true, on: ["web", "native"] },
	// As on a page that is neither https nor localhost: the engine makes the keys on the page's only thread.
	"no-webcrypto": { run: "meet", on: ["web", "web"], before: "Object.defineProperty(Crypto.prototype, 'subtle', { value: undefined });" },
	"no-webrtc": { run: "error", on: ["web"], only: "host", before: "delete window.RTCPeerConnection; delete window.webkitRTCPeerConnection;", expect: /browser.*WebRTC/ },
	"mixed-content": { run: "error", on: ["web"], only: "host", secure: true, server: "ws://signal.invalid/", expect: /wss:/ },
};

// The part of a public MQTT broker that the game uses.
function createBroker() {
	const server = http.createServer();
	const wss = new WebSocketServer({ server });
	wss.on("connection", (ws) => {
		ws.topics = new Set();
		ws.on("message", (b) => {
			let i = 1, size = 0, shift = 0;
			do { size |= (b[i] & 127) << shift; shift += 7; } while (b[i++] & 128);
			const body = b.subarray(i, i + size);
			switch (b[0] >> 4) {
				case 1: return ws.send(Buffer.from([0x20, 2, 0, 0]));
				case 8: {
					let at = 2; const granted = [];
					while (at < body.length) { const n = body.readUInt16BE(at); ws.topics.add(body.toString("utf8", at + 2, at + 2 + n)); at += n + 3; granted.push(0); }
					return ws.send(Buffer.from([0x90, 2 + granted.length, body[0], body[1], ...granted]));
				}
				case 12: return ws.send(Buffer.from([0xd0, 0]));
				case 3: { const topic = body.toString("utf8", 2, 2 + body.readUInt16BE(0)); for (const other of wss.clients) if (other.topics.has(topic)) other.send(b); }
			}
		});
	});
	server.stop = () => { for (const ws of wss.clients) ws.terminate(); server.close(); };
	return server;
}

function leave(how) {
	return async (t) => { await t.note("guest-ready"); await how(t); t.notes.set("gone", "1"); };
}

function hide(who) {
	return async (t) => {
		await t.note("guest-ready"); await t.note("host-ready");
		const { windowId } = await t.browser.send("Browser.getWindowForTarget", { targetId: t.pages[who].id });
		await t.browser.send("Browser.setWindowBounds", { windowId, bounds: { windowState: "minimized" } });
		await sleep(500);
		const state = await t.pages[who].send("Runtime.evaluate", { expression: "document.visibilityState" });
		if (state.result.value !== "hidden") throw new Error("the tab is still " + state.result.value);
		await sleep(20000);
		await t.browser.send("Browser.setWindowBounds", { windowId, bounds: { windowState: "normal" } });
		t.notes.set("shown", "1");
	};
}

function build() {
	const project = path.join(work, "project");
	fs.rmSync(project, { recursive: true, force: true });
	// Only what these scripts load. The export compiles every script it finds, and the whole game takes minutes.
	const copy = (file, from = source) => { fs.mkdirSync(path.dirname(path.join(project, file)), { recursive: true }); fs.copyFileSync(path.join(from, file), path.join(project, file)); };
	const todo = ["Networking/net.gd", "Networking/network_config.json", "Scripts/core/content.gd", "Scripts/meta/save.gd", "Scripts/social/friend_network.gd", "Tests/net/browser221/peer.gd"];
	const seen = new Set(todo);
	while (todo.length) {
		const file = todo.pop();
		const from = file.startsWith("Tests/net/browser221/") ? path.join(here, "../../..") : source;
		if (!fs.existsSync(path.join(from, file))) continue;
		copy(file, from);
		if (!file.endsWith(".gd")) continue;
		for (const [, next] of fs.readFileSync(path.join(from, file), "utf8").matchAll(/"res:\/\/((?:Networking|Scripts|Tests\/net)\/[\w\/.]+\.gd)"/g)) if (!seen.has(next)) { seen.add(next); todo.push(next); }
	}
	fs.cpSync(path.join(source, "Data"), path.join(project, "Data"), { recursive: true });
	for (const dir of ["Characters", "Arenas"]) fs.cpSync(path.join(source, dir), path.join(project, dir), { recursive: true, filter: (f) => fs.statSync(f).isDirectory() || f.endsWith(".json") });
	fs.cpSync(path.join(source, "addons"), path.join(project, "addons"), { recursive: true });
	fs.mkdirSync(path.join(project, ".godot"));
	fs.writeFileSync(path.join(project, ".godot/extension_list.cfg"), "res://addons/webrtc_native/webrtc_native.gdextension\n");
	fs.writeFileSync(path.join(project, ".godot/global_script_class_cache.cfg"), "list=[]\n");
	fs.writeFileSync(path.join(project, "app.gd"), "extends Node\nvar current := &\"menu\"\nvar match_view: Node\nvar match_cfg := {}\nvar screen: Node\nvar _args := {}\n");
	fs.writeFileSync(path.join(project, "main.tscn"), '[gd_scene format=3]\n[ext_resource type="Script" path="res://Tests/net/browser221/peer.gd" id="1"]\n[node name="Main" type="Node"]\nscript = ExtResource("1")\n');
	fs.writeFileSync(path.join(project, "project.godot"), `config_version=5
[application]
config/name="Browser QA"
config/version="2.2.1"
config/use_custom_user_dir=true
config/custom_user_dir_name="QA_browser221"
run/main_scene="res://main.tscn"
config/features=PackedStringArray("4.7", "GL Compatibility")
[autoload]
Content="*res://Scripts/core/content.gd"
Save="*res://Scripts/meta/save.gd"
Net="*res://Networking/net.gd"
App="*res://app.gd"
[rendering]
renderer/rendering_method="gl_compatibility"
`);
	const site = path.join(work, "site");
	fs.rmSync(site, { recursive: true, force: true });
	fs.cpSync(web, site, { recursive: true });
	const pack = path.join(site, "game.pck");
	// The sources go into the pack as they are. An editor export of the same files takes over a minute.
	const tool = path.join(work, "packer");
	fs.mkdirSync(tool, { recursive: true });
	fs.writeFileSync(path.join(tool, "project.godot"), "config_version=5\n");
	fs.writeFileSync(path.join(tool, "pack.gd"), `extends SceneTree
func _init() -> void:
	var from := OS.get_cmdline_user_args()[0]
	var pack := PCKPacker.new()
	var ok := pack.pck_start(OS.get_cmdline_user_args()[1]) == OK
	var folders := [""]
	while not folders.is_empty():
		var folder: String = folders.pop_back()
		for file in DirAccess.get_files_at(from.path_join(folder)):
			if file == "extension_list.cfg":
				continue
			ok = pack.add_file("res://" + folder.path_join(file), from.path_join(folder).path_join(file)) == OK and ok
		for sub in DirAccess.get_directories_at(from.path_join(folder)) + (PackedStringArray([".godot"]) if folder == "" else PackedStringArray()):
			if sub != "addons":
				folders.append(folder.path_join(sub))
	quit(0 if ok and pack.flush() == OK else 1)
`);
	const r = spawnSync(godot, ["--headless", "--path", tool, "-s", "res://pack.gd", "--", project.replaceAll("\\", "/"), pack.replaceAll("\\", "/")], { env: environment("pack"), encoding: "utf8", windowsHide: true, timeout: 60000 });
	if (r.status !== 0) throw new Error("packing failed: " + r.stdout + r.stderr);
	fs.writeFileSync(path.join(site, "qa.html"), `<!doctype html><meta charset=utf-8><canvas id=canvas></canvas><script src=godot.js></script><script>
const user = [...new URLSearchParams(location.search)].map(([k, v]) => k + "=" + v);
new Engine({ canvasResizePolicy: 0, executable: "godot", mainPack: "game.pck", focusCanvas: false, gdextensionLibs: [], canvas: document.getElementById("canvas"),
  args: ["--audio-driver", "Dummy", "--", ...user], onExit: (c) => console.log("QA EXIT " + c) }).startGame().catch((e) => console.log("QA FAIL engine " + e));
</script>`);
	return project;
}

function environment(name) {
	const home = path.join(work, "home-" + name);
	fs.mkdirSync(home, { recursive: true });
	const env = { ...process.env };
	for (const k of ["APPDATA", "LOCALAPPDATA", "USERPROFILE", "HOME", "TEMP", "TMP"]) env[k] = home;
	return env;
}

class Socket {
	constructor(url) { this.next = 1; this.waiting = new Map(); this.events = () => {}; this.ws = new WebSocket(url); }
	open() {
		this.ws.onmessage = (e) => { const m = JSON.parse(e.data); if (m.id) { const w = this.waiting.get(m.id); this.waiting.delete(m.id); m.error ? w[1](new Error(m.error.message)) : w[0](m.result); } else this.events(m); };
		return new Promise((ok, no) => { this.ws.onopen = ok; this.ws.onerror = no; });
	}
	send(method, params = {}) { const id = this.next++; this.ws.send(JSON.stringify({ id, method, params })); return new Promise((ok, no) => this.waiting.set(id, [ok, no])); }
}

async function openPage(browser, port, url, log, before) {
	const { targetId } = await browser.send("Target.createTarget", { url: "about:blank", newWindow: true });
	const page = new Socket(`ws://127.0.0.1:${port}/devtools/page/${targetId}`);
	await page.open();
	page.id = targetId;
	page.events = (m) => {
		if (m.method === "Runtime.consoleAPICalled") log(m.params.args.map((a) => a.value ?? a.description ?? "").join(" "));
		if (m.method === "Runtime.exceptionThrown") log("EXCEPTION " + (m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text));
	};
	await page.send("Runtime.enable");
	await page.send("Page.enable");
	if (before) await page.send("Page.addScriptToEvaluateOnNewDocument", { source: before });
	await page.send("Page.navigate", { url });
	return page;
}

async function runCase(name, project, base, browser, port, all) {
	const c = CASES[name];
	const notes = new Map();
	all.set(name, notes);
	let signaling = c.mqtt ? createBroker() : createServer();
	await new Promise((r) => signaling.listen(0, "127.0.0.1", r));
	const signalPort = signaling.address().port;
	const logs = { host: [], guest: [] };
	const pages = {}, procs = {}, over = {};
	const t = {
		notes, pages, browser,
		note: async (k) => { while (!notes.has(k)) await sleep(50); return notes.get(k); },
		restart: async () => { signaling.stop(); await sleep(14000); signaling = createServer(); await new Promise((r) => signaling.listen(signalPort, "127.0.0.1", r)); },
	};
	const began = Date.now();
	for (const [i, platform] of c.on.entries()) {
		const role = ["host", "guest"][i];
		const o = { case: c.run, role, notes: `${c.secure ? secureBase : base}/notes/${name}/`.replace("127.0.0.1", platform === "web" && role === "guest" ? "localhost" : "127.0.0.1"), server: c.server ?? `ws://127.0.0.1:${signalPort}`, mqtt: c.mqtt ? "1" : "", version: c.version?.[i] ?? "" };
		const log = (line) => { for (const l of String(line).split("\n")) { logs[role].push(l); if (/^QA (PASS|FAIL)/.test(l)) over[role] = l; } };
		if (platform === "web") pages[role] = await openPage(browser, port, `${(c.secure ? secureBase : base).replace("127.0.0.1", role === "host" ? "127.0.0.1" : "localhost")}/qa.html?${new URLSearchParams(o)}`, log, c.before);
		else {
			const p = spawn(godot, ["--headless", "--audio-driver", "Dummy", "--max-fps", "120", "--path", project, "--", ...Object.entries(o).map(([k, v]) => k + "=" + v)], { env: environment(role), windowsHide: true });
			procs[role] = p;
			p.stdout.on("data", (d) => log(d.toString().trimEnd()));
			p.stderr.on("data", (d) => log(d.toString().trimEnd()));
		}
	}
	const wanted = c.only ? [c.only] : ["host", "guest"].slice(0, c.on.length);
	let trouble = "";
	c.during?.(t).catch((e) => { trouble = String(e); });
	while (Date.now() - began < 1000 * (c.limit ?? 40) && !trouble && !wanted.every((r) => over[r])) await sleep(100);
	let ok = !trouble && wanted.every((r) => over[r]?.startsWith("QA PASS"));
	const text = wanted.map((r) => logs[r].join("\n")).join("\n");
	if (ok && c.expect && !c.expect.test(text)) { ok = false; trouble = "message does not match " + c.expect; }
	const bad = Object.values(logs).flat().filter((l) => !/BUG: Unreferenced static string|RID allocations|resources still in use/.test(l) && /SCRIPT ERROR|USER ERROR|^ERROR|^\s*ERROR|EXCEPTION|not supported/.test(l));
	for (const p of Object.values(pages)) await browser.send("Target.closeTarget", { targetId: p.id }).catch(() => {});
	for (const p of Object.values(procs)) if (p.exitCode === null) process.platform === "win32" ? spawnSync("taskkill", ["/pid", String(p.pid), "/t", "/f"], { windowsHide: true }) : p.kill();
	signaling.stop();
	fs.mkdirSync(path.join(work, "logs"), { recursive: true });
	for (const r in logs) fs.writeFileSync(path.join(work, "logs", `${name}-${r}.log`), logs[r].join("\n"));
	console.log(`${ok && !bad.length ? "PASS" : "FAIL"} ${name} (${((Date.now() - began) / 1000).toFixed(1)} s) ${trouble}`);
	for (const r of ["host", "guest"]) for (const l of logs[r]) if (/^QA /.test(l)) console.log(`   ${c.on[r === "host" ? 0 : 1]} | ${l}`);
	for (const l of [...new Set(bad)].slice(0, 12)) console.log("   ! " + l);
	return ok && !bad.length;
}

const buildBegan = Date.now();
const project = build();
console.log(`built in ${((Date.now() - buildBegan) / 1000).toFixed(1)} s`);
const all = new Map();
const types = { ".js": "text/javascript", ".wasm": "application/wasm", ".html": "text/html" };
const serve = (req, res) => {
	const url = new URL(req.url, "http://x");
	if (url.pathname.startsWith("/notes/")) {
		const [, , name, key] = url.pathname.split("/");
		const notes = all.get(name);
		if (req.method === "PUT") { let b = ""; req.on("data", (d) => (b += d)).on("end", () => { notes.set(key, b); res.end("ok"); }); return; }
		res.setHeader("access-control-allow-origin", "*");
		if (notes.has(key)) res.end(notes.get(key)); else { res.statusCode = 204; res.end(); }
		return;
	}
	const file = path.join(work, "site", path.basename(url.pathname));
	if (!fs.existsSync(file)) { res.statusCode = 404; res.end(); return; }
	res.writeHead(200, { "content-type": types[path.extname(file)] ?? "application/octet-stream", "cross-origin-opener-policy": "same-origin", "cross-origin-embedder-policy": "require-corp" });
	fs.createReadStream(file).pipe(res);
};
const site = http.createServer(serve);
// A real https page, with a throwaway certificate that only this Chrome accepts.
const made = spawnSync("openssl", ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=localhost", "-keyout", path.join(work, "key.pem"), "-out", path.join(work, "cert.pem")], { windowsHide: true, env: { ...process.env, MSYS_NO_PATHCONV: "1" } });
if (made.status !== 0) throw new Error("openssl is needed for the https page");
const secureSite = https.createServer({ key: fs.readFileSync(path.join(work, "key.pem")), cert: fs.readFileSync(path.join(work, "cert.pem")) }, serve);
await new Promise((r) => secureSite.listen(0, "127.0.0.1", r));
const secureBase = `https://127.0.0.1:${secureSite.address().port}`;
await new Promise((r) => site.listen(0, "127.0.0.1", r));
const profile = fs.mkdtempSync(path.join(work, "chrome-"));
const chromium = spawn(chrome, ["--headless=new", "--remote-debugging-port=0", "--user-data-dir=" + profile, "--no-first-run", "--no-default-browser-check", "--disable-background-networking", "--disable-sync", "--disable-component-update", "--mute-audio", "--ignore-certificate-errors", "--disable-features=CalculateNativeWinOcclusion", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "about:blank"], { windowsHide: true, stdio: "ignore" });
let port = 0, socketPath = "";
for (let i = 0; i < 100 && !port; i++) { await sleep(200); try { [port, socketPath] = fs.readFileSync(path.join(profile, "DevToolsActivePort"), "utf8").trim().split("\n"); } catch {} }
const browser = new Socket(`ws://127.0.0.1:${port}${socketPath}`);
await browser.open();
let failed = 0;
try {
	const queue = args.length ? args : Object.keys(CASES);
	for (const name of queue) if (!CASES[name]) throw new Error("unknown case " + name);
	const base = `http://127.0.0.1:${site.address().port}`;
	// Two at a time: software rendering is slow, and a starved page would look like a bad connection.
	await Promise.all([1, 2].map(async () => { while (queue.length) if (!(await runCase(queue.shift(), project, base, browser, port, all))) failed++; }));
} finally {
	await browser.send("Browser.close").catch(() => {});
	// The profile can only go once Chrome is really gone.
	await Promise.race([new Promise((r) => (chromium.exitCode === null ? chromium.once("exit", r) : r())), sleep(5000)]);
	chromium.kill();
	try { fs.rmSync(profile, { recursive: true, force: true, maxRetries: 20, retryDelay: 250 }); } catch (e) { console.log("left behind: " + profile); }
	for (const s of [site, secureSite]) { s.close(); s.closeAllConnections(); }
}
console.log(failed ? `${failed} FAILED` : "ALL PASSED");
process.exit(failed ? 1 : 0);
