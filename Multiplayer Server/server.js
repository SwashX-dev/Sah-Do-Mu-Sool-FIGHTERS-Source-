"use strict";
// Signaling server. It forwards small sealed messages between the players of one room and never sees
// a room code, a name or an address: clients send a derived topic and encrypted payloads.
// Protocol (JSON text frames):
//   client -> {"op":"sub","topics":["sdmsf/1/<32 hex>/h"]}      server -> {"op":"ok","turn":[..]}
//   client -> {"op":"pub","topic":"..","d":"<base64>"}          server -> {"op":"msg","topic":"..","d":".."} to the others
//   client -> {"op":"ping"}                                     server -> {"op":"pong"}

const http = require("node:http");
const crypto = require("node:crypto");
const { WebSocketServer } = require("ws");

const num = (name, fallback) => {
	const v = Number(process.env[name]);
	return Number.isFinite(v) && v > 0 ? v : fallback;
};

const LIMITS = {
	payload: 24 * 1024,
	rooms: num("MAX_ROOMS", 2000),
	perRoom: 6,
	perAddress: num("MAX_PER_ADDRESS", 20),
	connectsPerMinute: num("MAX_CONNECTS_PER_MINUTE", 60),
	burst: 40,
	perSecond: 12,
	roomTtlMs: num("ROOM_TTL_MINUTES", 240) * 60000,
	idleMs: num("IDLE_SECONDS", 90) * 1000,
};
const TOPIC = /^sdmsf\/1\/([0-9a-f]{32})\/[hj]$/;
const BASE64 = /^[A-Za-z0-9+/]+={0,2}$/;

function turnFor() {
	const secret = process.env.TURN_SECRET;
	const urls = (process.env.TURN_URLS || "").split(",").map((s) => s.trim()).filter(Boolean);
	if (!secret || urls.length === 0) return [];
	// The "TURN REST API" scheme that coturn understands: a user name that expires, signed with the shared secret.
	const username = `${Math.floor(Date.now() / 1000) + 4 * 3600}:${crypto.randomBytes(6).toString("hex")}`;
	const credential = crypto.createHmac("sha1", secret).update(username).digest("base64");
	return [{ urls, username, credential }];
}

function createServer() {
	const rooms = new Map(); // id -> { born, members:Set }
	const addresses = new Map(); // address -> { open, stamps:[] }

	const server = http.createServer((req, res) => {
		if (req.method === "GET" && (req.url === "/health" || req.url === "/")) {
			res.writeHead(200, { "content-type": "application/json", "cache-control": "no-store" });
			res.end(JSON.stringify({ ok: true, rooms: rooms.size, clients: wss.clients.size, uptime: Math.floor(process.uptime()), relay: turnFor().length > 0 }));
			return;
		}
		res.writeHead(404).end();
	});
	server.headersTimeout = 10000;
	server.requestTimeout = 10000;

	const wss = new WebSocketServer({ noServer: true, maxPayload: LIMITS.payload, perMessageDeflate: false });

	const addressOf = (req) => {
		if (process.env.TRUST_PROXY === "1") {
			const f = String(req.headers["x-forwarded-for"] || "").split(",").pop().trim();
			if (f) return f;
		}
		return req.socket.remoteAddress || "?";
	};

	server.on("upgrade", (req, socket, head) => {
		socket.on("error", () => {});
		const addr = addressOf(req);
		const a = addresses.get(addr) || { open: 0, stamps: [] };
		const now = Date.now();
		a.stamps = a.stamps.filter((t) => now - t < 60000);
		if (a.open >= LIMITS.perAddress || a.stamps.length >= LIMITS.connectsPerMinute) {
			socket.end("HTTP/1.1 429 Too Many Requests\r\nConnection: close\r\n\r\n");
			return;
		}
		a.stamps.push(now);
		addresses.set(addr, a);
		wss.handleUpgrade(req, socket, head, (ws) => {
			a.open++;
			ws.on("close", () => a.open--);
			accept(ws);
		});
	});

	const say = (ws, o) => ws.readyState === ws.OPEN && ws.send(JSON.stringify(o));

	function leave(ws) {
		const room = rooms.get(ws.room);
		if (!room) return;
		room.members.delete(ws);
		if (room.members.size === 0) rooms.delete(ws.room);
	}

	function accept(ws) {
		ws.seen = Date.now();
		ws.tokens = LIMITS.burst;
		ws.refill = ws.seen;
		ws.topics = null;
		ws.room = null;
		ws.on("error", () => {});
		ws.on("pong", () => { ws.seen = Date.now(); });
		ws.on("close", () => leave(ws));
		ws.on("message", (data, binary) => {
			const now = Date.now();
			ws.seen = now;
			ws.tokens = Math.min(LIMITS.burst, ws.tokens + ((now - ws.refill) / 1000) * LIMITS.perSecond);
			ws.refill = now;
			if (ws.tokens < 1) return ws.close(1008, "rate");
			ws.tokens -= 1;
			if (binary) return ws.close(1003, "text only");
			let m;
			try { m = JSON.parse(data.toString("utf8")); } catch { return ws.close(1007, "json"); }
			if (m === null || typeof m !== "object") return ws.close(1007, "json");
			if (m.op === "ping") return say(ws, { op: "pong" });
			if (m.op === "sub") return subscribe(ws, m);
			if (m.op === "pub") return publish(ws, m);
			say(ws, { op: "err", why: "op" });
		});
	}

	function subscribe(ws, m) {
		if (ws.room !== null || !Array.isArray(m.topics) || m.topics.length < 1 || m.topics.length > 2) return say(ws, { op: "err", why: "sub" });
		const ids = m.topics.map((t) => (typeof t === "string" ? (TOPIC.exec(t) || [])[1] : undefined));
		if (!ids[0] || ids.some((id) => id !== ids[0])) return say(ws, { op: "err", why: "topic" });
		let room = rooms.get(ids[0]);
		if (!room) {
			if (rooms.size >= LIMITS.rooms) return say(ws, { op: "err", why: "busy" });
			room = { born: Date.now(), members: new Set() };
			rooms.set(ids[0], room);
		}
		if (room.members.size >= LIMITS.perRoom) return say(ws, { op: "err", why: "full" });
		room.members.add(ws);
		ws.room = ids[0];
		ws.topics = new Set(m.topics);
		say(ws, { op: "ok", turn: turnFor() });
	}

	function publish(ws, m) {
		const id = typeof m.topic === "string" ? (TOPIC.exec(m.topic) || [])[1] : undefined;
		if (ws.room === null || id !== ws.room || typeof m.d !== "string" || !BASE64.test(m.d)) return say(ws, { op: "err", why: "pub" });
		for (const other of rooms.get(ws.room)?.members ?? []) {
			if (other !== ws && other.topics.has(m.topic)) say(other, { op: "msg", topic: m.topic, d: m.d });
		}
	}

	const sweep = setInterval(() => {
		const now = Date.now();
		for (const ws of wss.clients) {
			if (now - ws.seen > LIMITS.idleMs) ws.terminate();
			else if (now - ws.seen > LIMITS.idleMs / 3) ws.ping();
		}
		for (const room of rooms.values()) {
			if (now - room.born > LIMITS.roomTtlMs) for (const ws of room.members) ws.close(1000, "expired");
		}
		for (const [k, a] of addresses) {
			if (a.open === 0 && a.stamps.every((t) => now - t > 60000)) addresses.delete(k);
		}
	}, 10000);
	server.on("close", () => clearInterval(sweep));
	server.stop = () => { for (const ws of wss.clients) ws.terminate(); server.close(); };
	return server;
}

if (require.main === module) {
	const port = num("PORT", 8787);
	const server = createServer();
	server.listen(port, process.env.HOST || undefined, () => console.log(`signaling server listening on port ${port}`));
	for (const s of ["SIGINT", "SIGTERM"]) process.on(s, () => { server.stop(); setTimeout(() => process.exit(0), 300).unref(); });
}

module.exports = { createServer, LIMITS };
