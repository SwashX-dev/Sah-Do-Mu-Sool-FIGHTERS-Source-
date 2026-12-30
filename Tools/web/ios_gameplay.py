"""Loopback-only simulator check. Drive the unmodified Godot game through its DOM touch listener."""

from pathlib import Path


STAGES = ("welcome", "thanks", "title", "nickname", "notes", "menu",
          "story", "dialogue", "loaner", "lesson", "pause", "missions", "home",
          "match", "jump", "light", "released")


def save_capture(handler, prefix: str, out: Path) -> bool:
    """Accept only a named PNG from the injected QA script on the local simulator."""
    route = prefix + "__shot/"
    if not handler.path.startswith(route):
        return False
    stage = handler.path[len(route):]
    if stage not in STAGES:
        handler.send_error(404)
        return True
    try:
        length = int(handler.headers.get("Content-Length", 0))
    except ValueError:
        handler.send_error(400)
        return True
    if not 8 < length <= 8 * 1024 * 1024:
        handler.send_error(413)
        return True
    data = handler.rfile.read(length)
    if len(data) != length or not data.startswith(b"\x89PNG\r\n\x1a\n"):
        handler.send_error(400)
        return True
    (out / (stage + ".png")).write_bytes(data)
    handler.send_response(204)
    handler.end_headers()
    return True


# The simulator boots in portrait. The game already renders into a landscape
# buffer behind the rotation notice. Map design coordinates through that buffer
# and the real DOM rect. Do not alter the game's viewport, scene or save files.
SCRIPT = b"""<script>
window.exerciseGame = async function () {
    const canvas = document.getElementById('canvas');
    const scale = Math.min(canvas.width / 1920, canvas.height / 1080);
    const w = canvas.width / scale, h = canvas.height / scale;
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    const active = new Map();
    function touch(id, x, y) {
        const rect = canvas.getBoundingClientRect();
        const previous = active.get(id);
        const type = x === undefined ? 'touchend' : previous ? 'touchmove' : 'touchstart';
        const finger = type === 'touchend' ? previous : {
            identifier: id, clientX: rect.left + x * rect.width / w,
            clientY: rect.top + y * rect.height / h
        };
        if (type === 'touchend') active.delete(id);
        else active.set(id, finger);
        // Mobile Safari does not expose a public Touch constructor on all
        // versions. Godot reads identifier/clientX/clientY from changedTouches.
        const event = new Event(type, {bubbles: true, cancelable: true});
        Object.defineProperties(event, {
            changedTouches: {value: [finger]}, touches: {value: [...active.values()]}
        });
        canvas.dispatchEvent(event);
        if (!event.defaultPrevented) throw Error('Godot did not consume ' + type);
    }
    async function settle(ms) {
        const until = performance.now() + ms;
        for (let i = 0; i < 5 || performance.now() < until; ++i) {
            if (document.body.dataset.phase !== 'playing') throw Error('Game stopped');
            await new Promise(requestAnimationFrame);
        }
    }
    async function tap(x, y) {
        touch(1, x, y);
        await sleep(120);
        touch(1);
    }
    const sample = document.createElement('canvas');
    sample.width = 256;
    sample.height = Math.round(256 * h / w);
    const ctx = sample.getContext('2d', {willReadFrequently: true});
    function read() {
        ctx.drawImage(canvas, 0, 0, sample.width, sample.height);
        return ctx.getImageData(0, 0, sample.width, sample.height).data;
    }
    function count(data, predicate, x=0, y=0, width=w, height=h) {
        let total = 0;
        for (let j = Math.round(y * sample.height / h); j < (y + height) * sample.height / h; ++j) {
            for (let i = Math.round(x * sample.width / w); i < (x + width) * sample.width / w; ++i) {
                const p = 4 * (j * sample.width + i);
                if (predicate(data[p], data[p+1], data[p+2], p)) ++total;
            }
        }
        return total;
    }
    const red = (r,g,b) => r > 110 && r > g + 65 && r > b + 55;
    const blue = (r,g,b) => b > 120 && b > r + 50 && b > g + 20;
    async function capture(stage, ms) {
        await settle(ms);
        const image = await new Promise(resolve => canvas.toBlob(resolve, 'image/png'));
        if (!image || !(await fetch('./__shot/' + stage, {method:'POST',body:image})).ok)
            throw Error('Could not capture ' + stage);
        return read();
    }
    const first = await capture('welcome', 2000);
    if (count(first, red, w-470, h-202, 282, 68) < 30) throw Error('Missing Continue button');
    await tap(w-322, h-164);
    const second = await capture('thanks', 1700);
    if (count(second, (r,g,b,p) => Math.abs(first[p]-r)>32, 730, 170, w-980, h-450) < 50)
        throw Error('Welcome text did not advance');
    await tap(w-322, h-164);
    await capture('title', 4000);
    await tap(w/2, h/2);
    await capture('nickname', 3900);
    await tap(w/2+24, h/2+175);
    await capture('notes', 4700);
    await tap(785, h-45);
    const menu = await capture('menu', 3500);
    if (count(menu, red, 90, 150, 430, 85) < 70) throw Error('Play category not visible');
    // Story loads a second render target. Seeing a HUD on an empty white
    // rectangle is not sufficient. Check the arena behind the lesson text.
    await tap(163, h/4);
    await settle(1200);
    await tap(850, 202);
    await capture('story', 3200);
    await tap(w/2+180, h-165);
    await capture('dialogue', 2400);
    await tap(w-540, h-165);
    await capture('loaner', 1800);
    await tap(w/2+85, h/2+116);
    const deadline=performance.now()+65000;
    while (count(read(),blue)<900 && performance.now()<deadline) await settle(1500);
    const lesson=await capture('lesson', 4300);
    if (count(lesson,blue)<900 || count(lesson,(r,g,b)=>r>247 && g>247 && b>247)>9000)
        throw Error('The Story training floor is missing');
    await tap(w-94, 93);
    const pause=await capture('pause', 1800);
    if (count(pause,red,w/2-240,h/2-48,480,86)<75)
        throw Error('Missing Story resume action');
    await tap(w/2,h/2+180);
    await capture('missions', 3400);
    await tap(684,h-46);
    await capture('home', 3200);
    await tap(155,202);
    await settle(1200);
    await tap(850, 202);
    const limit = performance.now() + 85000;
    do {
        await settle(2200);
    } while (count(read(), blue) < 900 && performance.now() < limit);
    const match = await capture('match', 6200);
    if (count(match, blue) < 900) throw Error('Quick Play did not reach the blue mat');
    // Hold a direction during a jump and a light attack. Check that each
    // pressed disc actually lights up, then that both return to idle.
    const jump = data => count(data, red, w-177, h-216, 114, 114);
    const light = data => count(data, red, w-373, h-230, 114, 114);
    touch(1, 244, h-254);
    touch(1, 374, h-254);
    touch(2, w-120, h-159);
    const raised = await capture('jump', 350);
    touch(2);
    touch(3, w-316, h-173);
    const attacked = await capture('light', 350);
    touch(3);
    touch(1);
    const released = await capture('released', 1800);
    if (jump(raised) < 30 || light(attacked) < 30 || jump(released) > 15 || light(released) > 15)
        throw Error('Touch feedback did not press and release');
    if (count(released, (r,g,b,p) => Math.abs(match[p]-r)>40, 420, 100, w-960, h-400) < 30)
        throw Error('No arena motion after Quick Play input');
};
</script>"""
