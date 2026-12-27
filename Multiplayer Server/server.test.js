"use strict";
const test = require("node:test");
const assert = require("node:assert");
const WebSocket = require("ws");
process.env.TURN_SECRET = "test-only";
process.env.TURN_URLS = "turn:relay.invalid:3478";
const { createServer, LIMITS } = require("./server.js");

const ROOM = "sdmsf/1/" + "a".repeat(32);
let server, base;
test.before(() => new Promise((r) => { server = createServer(); server.listen(0, "127.0.0.1", () => { base = `127.0.0.1:${server.address().port}`; r(); }); }));
test.after(() => server.stop());

const open = () => new Promise((resolve, reject) => {
	const ws = new WebSocket(`ws://${base}`);
	ws.inbox = [];
	ws.waiting = [];
	ws.on("message", (d) => { const m = JSON.parse(d); const w = ws.waiting.shift(); if (w) w(m); else ws.inbox.push(m); });
	ws.next = () => new Promise((r) => (ws.inbox.length ? r(ws.inbox.shift()) : ws.waiting.push(r)));
	ws.say = (o) => ws.send(typeof o === "string" ? o : JSON.stringify(o));
	ws.once("open", () => resolve(ws));
	ws.once("error", reject);
});
const closed = (ws) => new Promise((r) => ws.once("close", (code) => r(code)));

test("health", async () => {
	const j = await (await fetch(`http://${base}/health`)).json();
	assert.equal(j.ok, true);
	assert.equal((await fetch(`http://${base}/x`)).status, 404);
});

test("forwards inside a room only, with relay credentials", async () => {
	const [h, j, x] = [await open(), await open(), await open()];
	h.say({ op: "sub", topics: [ROOM + "/h", ROOM + "/j"] });
	const ok = await h.next();
	assert.equal(ok.op, "ok");
	assert.match(ok.turn[0].username, /^\d+:[0-9a-f]{12}$/);
	j.say({ op: "sub", topics: [ROOM + "/j"] });
	await j.next();
	x.say({ op: "sub", topics: ["sdmsf/1/" + "b".repeat(32) + "/h"] });
	await x.next();
	j.say({ op: "pub", topic: ROOM + "/h", d: "aGk=" });
	assert.deepEqual(await h.next(), { op: "msg", topic: ROOM + "/h", d: "aGk=" });
	x.say({ op: "pub", topic: ROOM + "/h", d: "aGk=" });
	assert.equal((await x.next()).op, "err");
	for (const ws of [h, j, x]) ws.close();
});

test("rejects bad topics, oversized and malformed messages, and floods", async () => {
	const a = await open();
	a.say({ op: "sub", topics: ["#"] });
	assert.equal((await a.next()).why, "topic");
	a.say({ op: "pub", topic: ROOM + "/h", d: "aGk=" });
	assert.equal((await a.next()).why, "pub");
	a.say("not json");
	assert.equal(await closed(a), 1007);
	const b = await open();
	b.say("x".repeat(LIMITS.payload + 1));
	assert.equal(await closed(b), 1009);
	const c = await open();
	const done = closed(c);
	for (let i = 0; i < 80; i++) c.say({ op: "ping" });
	assert.equal(await done, 1008);
});

test("room size limit", async () => {
	const all = [];
	for (let i = 0; i <= LIMITS.perRoom; i++) {
		const ws = await open();
		ws.say({ op: "sub", topics: ["sdmsf/1/" + "c".repeat(32) + "/j"] });
		all.push([ws, await ws.next()]);
	}
	assert.equal(all.at(-1)[1].why, "full");
	assert.equal(all[0][1].op, "ok");
	for (const [ws] of all) ws.close();
});
