'use strict';
// Shared chunks are immutable. One atomic Cache.put replaces both version
// pointers. Game saves live separately in Godot's persistent /userfs mount.
class Updates {
    constructor(base, report) {
        this.base = base;
        this.report = report;
        this.key = base + 'state';
        this.cacheName = 'fighters:' + base + 'game';
    }

    static async hash(bytes) {
        const digest = await crypto.subtle.digest('SHA-256', bytes);
        return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
    }

    static async validate(data) {
        const valid = test => { if (!test) throw new Error('Manifest verification failed.'); };
        const sum = list => list.reduce((total, item) => total + item.bytes, 0);
        const names = new Set(['game.js', 'game.wasm', 'game.pck',
            'game.audio.worklet.js', 'game.audio.position.worklet.js']);
        valid(data?.schema === 1 && typeof data.version === 'string' &&
            /^(0|[1-9]\d{0,5})(\.(0|[1-9]\d{0,5})){2}$/.test(data.version));
        valid(Array.isArray(data.files) && data.files.length === names.size);
        for (const file of data.files) {
            valid(names.delete(file.name) && Array.isArray(file.parts) && file.parts.length);
            for (const part of file.parts) {
                valid(Number.isInteger(part.bytes) && part.bytes > 0 && part.bytes <= 8 * 1024 ** 2 &&
                    typeof part.sha256 === 'string' && /^[a-f0-9]{64}$/.test(part.sha256));
            }
            valid(sum(file.parts) === file.bytes);
        }
        valid(sum(data.files) === data.bytes && data.bytes < 1e9);
        const table = new TextEncoder().encode(JSON.stringify([data.version, data.files]));
        valid(await Updates.hash(table) === data.build);
        return data;
    }

    static versionNumber(tag) {
        return tag.split('.').reduce((n, v) => n * 1000000n + BigInt(v), 0n);
    }

    static async read(url, limit, onBytes, timeout) {
        const controller = new AbortController();
        let timer;
        function reset() {
            clearTimeout(timer);
            timer = setTimeout(() => controller.abort(), timeout);
        }
        reset();
        try {
            const response = await fetch(url, {signal: controller.signal, cache: 'no-store', redirect: 'error'});
            if (!response.ok || !response.body) throw new Error('Download unavailable.');
            const reader = response.body.getReader();
            const bytes = new Uint8Array(limit);
            let length = 0;
            while (true) {
                const {done, value} = await reader.read();
                if (done) return bytes.subarray(0, length);
                if (length + value.length > limit) {
                    controller.abort();
                    throw new Error('Unexpected download size.');
                }
                bytes.set(value, length);
                length += value.length;
                onBytes(length);
                reset();
            }
        } finally {
            clearTimeout(timer);
        }
    }

    static describe(error) {
        if (error?.name === 'QuotaExceededError') return 'Free up storage on this device and retry.';
        if (error?.name === 'AbortError') return 'The download timed out. Check your connection.';
        if (error instanceof TypeError || error instanceof SyntaxError) return 'Check your connection and try again.';
        return error.message || 'Download interrupted.';
    }

    partURL(part) {
        return this.base + 'parts/' + part.sha256 + '.bin';
    }

    async commit(state) {
        await this.cache.put(this.key, new Response(JSON.stringify(state)));
        this.state = state;
    }

    async prune(releases) {
        const keep = new Set([this.key]);
        for (const release of releases) {
            for (const file of release.files) for (const part of file.parts) keep.add(this.partURL(part));
        }
        for (const req of await this.cache.keys()) {
            if (!keep.has(req.url)) await this.cache.delete(req);
        }
    }

    async stage(release, fallback) {
        await this.prune([release, fallback].filter(Boolean));
        const cached = new Set((await this.cache.keys()).map(req => req.url));
        const parts = release.files.flatMap(file => file.parts);
        const missing = new Map(parts.filter(part => !cached.has(this.partURL(part))).map(p => [p.sha256, p.bytes]));
        const needed = [...missing.values()].reduce((a, b) => a + b, 0);
        const estimate = await navigator.storage?.estimate?.().catch(() => null);
        if (estimate && estimate.quota - estimate.usage < needed) {
            throw new DOMException('Storage full', 'QuotaExceededError');
        }
        let done = 0;
        const progress = (action, delta = 0) =>
            this.report(action + ' ' + release.version, done + delta, release.bytes);
        for (const part of parts) {
            const key = this.partURL(part);
            if (cached.has(key)) {
                progress('Checking files');
                const bytes = await (await this.cache.match(key))?.arrayBuffer();
                if (!bytes || bytes.byteLength !== part.bytes || await Updates.hash(bytes) !== part.sha256) {
                    cached.delete(key);
                }
            }
            if (!cached.has(key)) {
                progress('Downloading');
                const bytes = await Updates.read(key, part.bytes, n => progress('Downloading', n), 30000);
                progress('Verifying', bytes.length);
                if (bytes.length !== part.bytes || await Updates.hash(bytes) !== part.sha256) {
                    throw new Error('A game file failed verification. Retry to download it again.');
                }
                progress('Installing', bytes.length);
                await this.cache.put(key, new Response(bytes));
                cached.add(key);
            }
            done += part.bytes;
            progress('Installing');
        }
        // All parts are verified. Only now may the worker see this release.
        await this.commit({current: release, previous: fallback, pending: true});
    }

    async prepare() {
        this.cache = await caches.open(this.cacheName);
        this.state = await (await this.cache.match(this.key))?.json() || {};
        // A tab kill, memory pressure or failed scene can leave a pending stamp.
        if (this.state.pending && this.state.previous) await this.rollback();
        const keys = new Set((await this.cache.keys()).map(req => req.url));
        const complete = release => release?.files.every(file =>
            file.parts.every(part => keys.has(this.partURL(part))));
        const {current, previous, failed} = this.state;
        const fallback = complete(current) ? current : complete(previous) ? previous : null;
        try {
            this.report('Checking for updates');
            // A fresh install cannot fall back to a saved game on a slow
            // connection. Give it the same timeout as the other downloads.
            const bytes = await Updates.read(this.base + 'version.json', 128 * 1024, () => {}, fallback ? 5500 : 30000);
            const release = await Updates.validate(JSON.parse(new TextDecoder().decode(bytes)));
            if (release.build === failed && fallback) {
                throw new Error('The last update could not start.');
            }
            if (fallback && Updates.versionNumber(release.version) < Updates.versionNumber(fallback.version)) {
                throw new Error('The server has an older release.');
            }
            if (release.build !== fallback?.build) await this.stage(release, fallback);
            return {release};
        } catch (error) {
            if (!fallback) throw error;
            return {release: fallback, warning: Updates.describe(error)};
        }
    }

    async confirm(release) {
        if (this.state.pending && this.state.current.build === release.build) {
            await this.commit({...this.state, pending: false});
        }
    }

    async rollback() {
        const {current, previous} = this.state;
        if (!previous) return false;
        await this.commit({current: previous, failed: current.build});
        return true;
    }
}
