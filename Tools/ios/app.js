'use strict';

const byId = id => document.getElementById(id);
const base = new URL('./', location.href).href;
const ipad = /iPad/.test(navigator.userAgent) ||
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const iphone = /iPhone|iPod/.test(navigator.userAgent);
const standalone = navigator.standalone === true || matchMedia('(display-mode: standalone)').matches;
if (ipad || iphone) {
    byId('device').textContent = (ipad ? 'iPadOS' : 'iOS') + (standalone ? ' · Home Screen' : ' · Web');
    byId('platform').textContent = ipad ? 'iPad' : 'iPhone';
    if (ipad) byId('more').textContent = 'Tap More if needed, then ';
}
if (standalone) byId('install').hidden = true;

function report(label, done, total) {
    const status = byId('status');
    if (status.textContent !== label) status.textContent = label;
    const meter = byId('progress');
    if (total) {
        meter.max = total;
        meter.value = done;
    } else {
        meter.removeAttribute('value');
    }
    const mb = n => (n / 1e6).toFixed(1);
    byId('detail').textContent = total ?
        Math.floor(done / total * 100) + '%  ·  ' + mb(done) + ' / ' + mb(total) + ' MB' :
        'Keep FIGHTERS open until it’s ready.';
}

function message(label, detail) {
    byId('status').textContent = label;
    byId('detail').textContent = detail;
    byId('progress').hidden = true;
    byId('retry').hidden = false;
    document.body.dataset.phase = 'stopped';
}

function deadline(task, ms, text) {
    let timer;
    return Promise.race([task, new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error(text)), ms);
    })]).finally(() => clearTimeout(timer));
}

async function connect() {
    if (!isSecureContext || !navigator.serviceWorker || !window.caches || !crypto.subtle ||
        !window.WebAssembly || !navigator.locks || !window.WebGL2RenderingContext) {
        throw new Error('Open the HTTPS link in an up-to-date Safari with website storage enabled.');
    }
    const sw = navigator.serviceWorker;
    const ownsPage = () => sw.controller?.scriptURL === base + 'sw.js';
    // An already controlled page must be playable without a network connection.
    if (ownsPage()) return;
    await sw.register('sw.js', {scope: './', updateViaCache: 'none'});
    if (!ownsPage()) await new Promise(resolve => {
        sw.addEventListener('controllerchange', () => { if (ownsPage()) resolve(); });
    });
}

let maxLines = 720;
window.sdmsResolution = lines => {
    if (![540, 720, 1080].includes(lines) || lines === maxLines) return;
    maxLines = lines;
    requestAnimationFrame(fitArena);
};
function fitArena() {
    const {clientWidth: width, clientHeight: height} = byId('arena');
    if (!width || !height) return;
    if (height > width) {
        // Keep the last landscape viewport during rotations and keyboard entry.
        // At a portrait cold start only the rotate prompt is visible.
        if (!byId('canvas').hasAttribute('width')) {
            byId('canvas').width = 640;
            byId('canvas').height = 360;
        }
        return;
    }
    const ratio = Math.min(devicePixelRatio, maxLines * 16 / 9 / width, maxLines / height);
    const canvas = byId('canvas');
    const w = Math.round(width * ratio), h = Math.round(height * ratio);
    if (canvas.width !== w) canvas.width = w;
    if (canvas.height !== h) canvas.height = h;
}

async function startGodot(release, updates) {
    const path = '_runtime/' + release.build + '/game';
    window.sdmsVersion = release.version;
    window.sdmsBuild = release.build;
    byId('version').textContent = 'v' + release.version;
    report('Starting FIGHTERS');
    const ready = new Promise(resolve => { window.sdmsReady = resolve; });
    await new Promise((resolve, reject) => {
        const script = document.createElement('script');
        script.src = path + '.js';
        script.onload = resolve;
        script.onerror = () => reject(new Error('Could not read the game engine.'));
        document.head.append(script);
    });
    fitArena();
    new ResizeObserver(fitArena).observe(byId('arena'));
    const engine = new Engine({
        executable: path, canvas: byId('canvas'), canvasResizePolicy: 0,
        experimentalVK: true, persistentPaths: ['/userfs'],
        args: ['--main-pack', 'game.pck'],
        onExit: () => message('Game closed', 'Tap below to relaunch FIGHTERS.')
    });
    // Use the engine's explicit startup steps so the pack is read into one
    // known-size buffer. Keep its virtual filename independent of the build.
    await engine.init(path);
    // Fill the pack directly from Cache Storage. Streaming the entire file
    // through WebKit's service worker can buffer a second copy of the pack.
    const file = release.files.find(file => file.name === 'game.pck');
    const pack = new Uint8Array(file.bytes);
    let offset = 0;
    for (const part of file.parts) {
        const key = updates.partURL(part);
        const bytes = await (await updates.cache.match(key))?.arrayBuffer();
        if (!bytes || bytes.byteLength !== part.bytes || await Updates.hash(bytes) !== part.sha256) {
            await updates.cache.delete(key);
            throw new Error('A cached game file is damaged. Retry to download it again.');
        }
        pack.set(new Uint8Array(bytes), offset);
        offset += bytes.byteLength;
        report('Loading game', offset, file.bytes);
    }
    await engine.preloadFile(pack.buffer, 'game.pck');
    report('Entering the dojo');
    await engine.start();
    await ready;
}

async function launch() {
    byId('install').hidden = true;
    byId('loader').hidden = false;
    document.body.dataset.phase = 'loading';
    report('Preparing your game');
    try {
        await deadline(connect(), 90000, 'Setup took too long. Check your connection and retry.');
        await navigator.locks.request('fighters:' + base, {ifAvailable: true}, async lock => {
            if (!lock) throw new Error('Close the other FIGHTERS window before launching here.');
            navigator.storage?.persist?.().catch(() => {});
            const updates = new Updates(base, report);
            const {release, warning} = await updates.prepare();
            if (warning) {
                report('Using saved version ' + release.version);
                byId('detail').textContent = warning;
                await new Promise(resolve => setTimeout(resolve, 2000));
            }
            // A lost context cannot draw another frame. Offer a player-controlled
            // restart instead of leaving a blocking WebGL alert over the loader.
            const graphicsError = 'The graphics session stopped. Close other apps, then try again.';
            let graphicsLost = false;
            const lost = new Promise((_, reject) => {
                byId('canvas').addEventListener('webglcontextlost', event => {
                    event.preventDefault();
                    event.stopImmediatePropagation();
                    graphicsLost = true;
                    if (document.body.dataset.phase === 'playing') {
                        message('Graphics unavailable', graphicsError);
                    } else {
                        reject(new Error(graphicsError));
                    }
                }, {capture: true, once: true});
            });
            try {
                await deadline(Promise.race([startGodot(release, updates), lost]), 120000,
                    'The game took too long to start.');
            } catch (error) {
                if (updates.state.pending && await updates.rollback()) {
                    throw new Error('Update could not start. Try again to open the previous version.');
                }
                // WebKit can fail createProgram before dispatching the loss event.
                if (graphicsLost || (error instanceof TypeError &&
                    byId('canvas').getContext('webgl2')?.isContextLost())) throw new Error(graphicsError);
                throw error;
            }
            await updates.confirm(release).catch(console.warn);
            if (graphicsLost) throw new Error(graphicsError);
            document.body.dataset.phase = 'playing';
            byId('canvas').focus({preventScroll: true});
            // Keep the lock while playing. A second tab must not install a new
            // pack or write the same profile during a match. Navigation and
            // closing the document automatically release its Web Locks.
            await new Promise(resolve => {
                const observer = new MutationObserver(() => {
                    if (document.body.dataset.phase !== 'playing') {
                        observer.disconnect();
                        resolve();
                    }
                });
                observer.observe(document.body, {attributes: true, attributeFilter: ['data-phase']});
            });
        });
    } catch (error) {
        console.error(error);
        message('Launch paused', Updates.describe(error));
    }
}

byId('retry').onclick = () => {
    if (standalone) return location.reload();
    location.replace('./?play');
};
byId('play').onclick = launch;
if (standalone || location.search === '?play') launch();
