/* The packager embeds the offline shell table and its revision. */
'use strict';
const shell = /*@SHELL@*/null;
const base = self.registration.scope;
const prefix = 'fighters:' + base;
const offline = prefix + 'shell-@REVISION@';
const url = path => new URL(path, base).href;

async function hash(bytes) {
    const digest = await crypto.subtle.digest('SHA-256', bytes);
    return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
}

// A partial deploy must never replace a complete offline launcher. Allow normal
// worker activation only after clients of the old worker have closed.
self.addEventListener('install', event => event.waitUntil((async () => {
    const cache = await caches.open(offline);
    // The complete shell is about 1 MB. Overlap these small independent
    // requests instead of forcing a network round trip per font and icon.
    await Promise.all(Object.entries(shell).map(async ([name, sha]) => {
        const response = await fetch(url(name), {cache: 'no-store', redirect: 'error'});
        if (!response.ok || await hash(await response.clone().arrayBuffer()) !== sha) {
            throw new Error('Incomplete launcher download');
        }
        await cache.put(url(name), response);
    }));
})()));

self.addEventListener('activate', event => event.waitUntil((async () => {
    for (const name of await caches.keys()) {
        if (name.startsWith(prefix + 'shell-') && name !== offline) await caches.delete(name);
    }
    await self.clients.claim();
})()));

// Pin the URL to its exact build. Never fall through to the network for a
// missing cached part or substitute a file from a different build.
async function runtime(build, name) {
    const cache = await caches.open(prefix + 'game');
    const state = await (await cache.match(url('state')))?.json();
    const release = [state?.current, state?.previous].find(item => item?.build === build);
    const file = release?.files.find(item => item.name === name);
    if (!file) return Response.error();
    let index = 0;
    const stream = new ReadableStream({
        async pull(controller) {
            const part = file.parts[index++];
            if (!part) return controller.close();
            const key = url('parts/' + part.sha256 + '.bin');
            const bytes = await (await cache.match(key))?.arrayBuffer();
            if (!bytes || bytes.byteLength !== part.bytes || await hash(bytes) !== part.sha256) {
                await cache.delete(key);
                throw new Error('Damaged game file');
            }
            controller.enqueue(new Uint8Array(bytes));
        }
    });
    const type = name.endsWith('.wasm') ? 'application/wasm' :
        name.endsWith('.js') ? 'text/javascript' : 'application/octet-stream';
    return new Response(stream, {headers: {
        'Content-Type': type, 'Content-Length': String(file.bytes), 'Cache-Control': 'no-store'
    }});
}

self.addEventListener('fetch', event => {
    const req = event.request;
    if (req.method !== 'GET' || !req.url.startsWith(base)) return;
    const path = req.url.slice(base.length).split('?')[0] || 'index.html';
    const match = /^_runtime\/([a-f0-9]{64})\/([a-z.]+)$/.exec(path);
    if (match) {
        event.respondWith(runtime(match[1], match[2]));
    } else if (Object.hasOwn(shell, path)) {
        event.respondWith(caches.open(offline).then(async cache =>
            await cache.match(url(path)) || fetch(req)));
    }
    // version.json and content requests always go directly to the server.
});
