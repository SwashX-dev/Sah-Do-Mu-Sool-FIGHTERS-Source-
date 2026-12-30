extends RefCounted
## What online play needs from a web page and the engine does not offer: key work that leaves the page responsive,
## the reason why a connection is impossible, and a sign of life while the tab is hidden.
## Safe to call in every build. Outside a browser nothing here does anything.

## A hidden tab gets no frames, and its timers run once a second at best. The clock of a worker keeps its pace.
## Where a page may not start one, the slow timer has to do.
const HIDDEN_TICK_MS := 500

## Sentences that differ in a browser, see Net.TEXT.
const TEXT := {
	"network": "Could not reach the matchmaking network. Check your connection, and whether an ad blocker or firewall stops it.",
	"connect_failed": "Found the room but could not connect directly. A VPN, a browser extension or one of the networks blocks peer-to-peer traffic.",
	"unsupported": "This browser has WebRTC turned off, and online play needs it. Turn it on or try another browser.",
	"protocol": "Different network versions. Reload this page to get the latest version. The host needs it too.",
	"content": "Game files do not match the host's. Reload this page to get the latest version.",
}

const SCRIPT := """(function () {
	if (globalThis.sdmsfNet) return true;
	const subtle = globalThis.isSecureContext && globalThis.crypto ? globalThis.crypto.subtle : null;
	const text = (buffer) => btoa(String.fromCharCode(...new Uint8Array(buffer)));
	globalThis.sdmsfNet = {
		crypto: !!subtle,
		pbkdf2(password, salt, rounds, done) {
			const bytes = (s) => new TextEncoder().encode(s);
			subtle.importKey("raw", bytes(password), "PBKDF2", false, ["deriveBits"])
				.then((key) => subtle.deriveBits({ name: "PBKDF2", hash: "SHA-256", salt: bytes(salt), iterations: rounds }, key, 256))
				.then((bits) => done(text(bits)), () => done(""));
		},
		rsa(size, done) {
			subtle.generateKey({ name: "RSA-OAEP", modulusLength: size, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" }, true, ["encrypt", "decrypt"])
				.then((pair) => subtle.exportKey("pkcs8", pair.privateKey))
				.then((der) => done("-----BEGIN PRIVATE KEY-----\\n" + text(der).match(/.{1,64}/g).join("\\n") + "\\n-----END PRIVATE KEY-----\\n"), () => done(""));
		},
		watch(every, hidden, leaving, online) {
			const tick = () => { if (document.hidden) hidden(); };
			const plain = () => setInterval(tick, every);
			try {
				const code = new Blob(["setInterval(() => postMessage(0), " + every + ")"], { type: "text/javascript" });
				const clock = new Worker(URL.createObjectURL(code));
				clock.onmessage = tick;
				clock.onerror = plain;
			} catch (error) { plain(); }
			addEventListener("pagehide", () => leaving());
			addEventListener("online", () => online());
		},
	};
	return true;
})()"""

static var _callbacks: Array = [] ## the page only holds on to these while the game does


static func active() -> bool:
	return OS.has_feature("web")


## The bridge hands over true as the number 1, and null when the script could not run.
static func _ask(script: String) -> bool:
	return true if JavaScriptBridge.eval(script, true) else false


## The page's side of this file, or null when the page forbids it (no browser, or a policy without eval).
static func page() -> JavaScriptObject:
	if not active() or not _ask(SCRIPT):
		return null
	return JavaScriptBridge.get_interface("sdmsfNet")


## WebCrypto exists on https pages and on localhost only.
static func has_crypto() -> bool:
	var p := page()
	return p != null and p.crypto


## Makes a connection and throws it away. The first one of a browser session can block the page for seconds. Asked when a
## player opens or joins a room, that happens before anybody is connected, not in the middle of somebody else joining.
static func has_webrtc() -> bool:
	return not active() or _ask("(() => { try { new RTCPeerConnection().close(); return true; } catch (error) { return false; } })()")


## True only when the browser is sure. False says nothing.
static func offline() -> bool:
	return active() and _ask("navigator.onLine === false")


static func secure_page() -> bool:
	return active() and _ask("location.protocol === 'https:'")


## A page loaded over https must not open an unencrypted socket. The browser would refuse with no usable reason.
static func can_dial(url: String, from_secure_page: bool = secure_page()) -> bool:
	return not from_secure_page or url.begins_with("wss://")


## leaving also fires when the browser keeps the page to bring it back later. Its connections are gone either way.
## hidden: every HIDDEN_TICK_MS while the tab is not shown. leaving: the page is closing, last chance to say goodbye.
## online: the device has a network again.
static func watch(hidden: Callable, leaving: Callable, online: Callable) -> void:
	var p := page()
	if p == null:
		return
	for c: Callable in [hidden, leaving, online]:
		_callbacks.append(JavaScriptBridge.create_callback(func(_args: Array) -> void: c.call()))
	p.watch(HIDDEN_TICK_MS, _callbacks[-3], _callbacks[-2], _callbacks[-1])
