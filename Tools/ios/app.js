'use strict';

const byId = id => document.getElementById(id);
const base = new URL('./', location.href).href;
const ipad = /iPad/.test(navigator.userAgent) ||
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const iphone = /iPhone|iPod/.test(navigator.userAgent);
// Decide before engine injection or the first context request. The renderer
// cannot be changed on a canvas that already owns a WebGL context.
globalThis.fightersCanvas2D = ipad || iphone;
try {
    const choice = sessionStorage.getItem('fighters:compatibility');
    if (choice === 'yes' || choice === 'no') globalThis.fightersCanvas2D = choice === 'yes';
} catch { /* Retain the platform default. */ }
const standalone = navigator.standalone === true || matchMedia('(display-mode: standalone)').matches;
if (ipad || iphone) {
    byId('device').textContent = (ipad ? 'iPadOS' : 'iOS') + (standalone ? ' · Home Screen' : ' · Web');
    byId('platform').textContent = ipad ? 'iPad' : 'iPhone';
    if (ipad) {
        byId('page-menu').hidden = true;
        byId('more').textContent = 'Tap View More if needed, then ';
    }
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
    if (label === 'Graphics unavailable') {
        byId('retry').textContent = 'Retry at lower resolution';
        byId('retry').dataset.low = 'yes';
    }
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

// Resizing an active WebKit drawing buffer can leave Godot drawing into a
// black surface without a context-loss event. Keep that buffer for one
// session. Resize the canvas's CSS box instead, including its touch bounds.
const fixedBuffer = iphone || ipad || (/AppleWebKit/.test(navigator.userAgent) &&
    !/Chrome|Chromium|Edg\//.test(navigator.userAgent));
let bufferReady = false;
const qualityKey = 'fighters:' + base + 'height';
const retryKey = qualityKey + ':retry';
let reducedLaunch = false;
let retryBuild = null;
try {
    reducedLaunch = sessionStorage.getItem(retryKey) === 'low';
    if (reducedLaunch) retryBuild = sessionStorage.getItem(retryKey + ':build');
    sessionStorage.removeItem(retryKey);
    sessionStorage.removeItem(retryKey + ':build');
} catch { /* Storage is optional for the one-launch recovery setting. */ }
let maxLines = 720;
if (fixedBuffer) {
    try {
        const saved = Number(localStorage.getItem(qualityKey));
        if ([540, 720, 1080].includes(saved)) maxLines = saved;
    } catch { /* Optional preference. Game data lives in /userfs. */ }
}
window.sdmsResolution = lines => {
    if (![540, 720, 1080].includes(lines) || lines === maxLines) return;
    maxLines = lines;
    if (fixedBuffer) {
        try { localStorage.setItem(qualityKey, String(lines)); } catch { /* Storage unavailable. */ }
        return;
    }
    requestAnimationFrame(fitArena);
};
function fitArena() {
    const {clientWidth: width, clientHeight: height} = byId('arena');
    if (!width || !height) return;
    const canvas = byId('canvas');
    if (!bufferReady || (!fixedBuffer && width >= height)) {
        // A portrait cold launch needs a landscape buffer for the first turn.
        const w = Math.max(width, height), h = Math.min(width, height);
        const lines = reducedLaunch ? 540 : maxLines;
        const ratio = Math.min(devicePixelRatio, lines * 16 / 9 / w, lines / h);
        const x = Math.round(w * ratio), y = Math.round(h * ratio);
        if (canvas.width !== x) canvas.width = x;
        if (canvas.height !== y) canvas.height = y;
        bufferReady = true;
    }
    if (fixedBuffer && width >= height) {
        const scale = Math.min(width / canvas.width, height / canvas.height);
        canvas.style.width = Math.round(canvas.width * scale) + 'px';
        canvas.style.height = Math.round(canvas.height * scale) + 'px';
    }
}

async function startGodot(release, pack) {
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
    // Pass the verified ArrayBuffer directly to Godot's immutable pack
    // mount. Passing a typed array instead makes a full copy in the engine.
    await engine.init(path);
    await engine.preloadFile(pack, 'game.pck');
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
            const {release, pack, warning} = await updates.prepare(retryBuild);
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
                await deadline(Promise.race([startGodot(release, pack), lost]), 120000,
                    'The game took too long to start.');
            } catch (error) {
                // WebKit can fail createProgram before dispatching the loss event.
                const graphicsFailure = graphicsLost || (!globalThis.fightersCanvas2D &&
                    error instanceof TypeError && byId('canvas').getContext('webgl2')?.isContextLost());
                // Let a GL failure retry this exact verified build once with
                // Canvas 2D before falling back to the previous version.
                if (graphicsFailure && !globalThis.fightersCanvas2D) {
                    message('Graphics unavailable', graphicsError);
                    return;
                }
                if (updates.state.pending && await updates.rollback()) {
                    throw new Error('Update could not start. Try again to open the previous version.');
                }
                if (graphicsFailure) return message('Graphics unavailable', graphicsError);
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
    if (byId('retry').dataset.low === 'yes') {
        try {
            sessionStorage.setItem(retryKey, 'low');
            sessionStorage.setItem('fighters:compatibility', 'yes');
            if (!globalThis.fightersCanvas2D) sessionStorage.setItem(retryKey + ':build', window.sdmsBuild);
        } catch { /* Retry normally. */ }
    }
    if (standalone) return location.reload();
    location.replace('./?play');
};
byId('play').onclick = launch;
if (standalone || location.search === '?play') launch();
