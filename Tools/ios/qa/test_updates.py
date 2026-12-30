"""Exercise real browser storage, fetch, update code and worker with a tiny fake engine."""
import argparse
from contextlib import contextmanager
import json
from pathlib import Path
import shutil
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

from smoke import check, launch, serve, sync_playwright

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from package_ios import FILES, package

ENGINE = """
window.Engine = class {
    constructor(c) { this.path = c.executable; }
    async init() {
        const r = await fetch(this.path + '.wasm');
        if (await r.text() !== 'game.wasm') throw new Error('Wrong WASM');
    }
    async preloadFile(bytes) {
        if (!(bytes instanceof ArrayBuffer)) throw new Error('Pack must transfer without copying');
        const decode = part => new TextDecoder().decode(part);
        this.version = decode(bytes.slice(0, 5));
        if (decode(bytes.slice(-5)) !== this.version) throw new Error('Mixed pack parts');
    }
    async start() {
        if (this.version !== sdmsVersion) throw new Error('Mixed engine and pack');
        if (this.version === '2.2.5' && !globalThis.fightersCanvas2D) {
            document.querySelector('canvas').dispatchEvent(new Event('webglcontextlost'));
            return;
        }
        if (this.version === '2.2.6') throw new Error('Simulated broken scene');
        sdmsReady();
    }
};
"""


def fixture(base, version):
    raw = base / "raw"
    raw.mkdir(exist_ok=True)
    for name in FILES:
        (raw / name).write_text(name)
    (raw / "game.js").write_text(ENGINE)
    (raw / "game.pck").write_bytes(version.encode() + b"a" * (8 * 1024 ** 2) + version.encode())
    site = base / version
    package(raw, site, version)
    return site


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    engines = parser.add_mutually_exclusive_group()
    engines.add_argument("--browser")
    engines.add_argument("--webkit", action="store_true", help="Run Playwright WebKit instead of Chromium")
    parser.add_argument("--screenshots", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory() as tmp, sync_playwright() as p:
        root = Path(tmp)
        site = fixture(root, "2.2.1")
        browser = p.webkit.launch(headless=True) if args.webkit else launch(p, args.browser)
        context = browser.new_context(viewport={"width": 390, "height": 844}, has_touch=True, is_mobile=True)
        context.add_init_script("""
            Object.defineProperty(navigator, 'platform', {value:'MacIntel'});
            Object.defineProperty(navigator, 'maxTouchPoints', {value:5});
            Object.defineProperty(navigator, 'standalone', {get: () => location.search.includes('installed')});
            if (location.search.includes('full')) Object.defineProperty(navigator, 'storage', {
                value: {estimate: async () => ({usage: 10, quota: 10})}
            });
        """)
        page = context.new_page()
        page.on("pageerror", lambda error: print("Page error", error))
        with serve(site) as (url, server):
            @contextmanager
            def offline():
                # WebKit's offline emulation blocks a navigation before the
                # worker receives it. Refuse all connections on the server.
                if args.webkit:
                    with patch.object(server, "verify_request", return_value=False):
                        yield
                else:
                    context.set_offline(True)
                    try:
                        yield
                    finally:
                        context.set_offline(False)

            def publish(version):
                source = fixture(root, version)
                shutil.copytree(source / "parts", site / "parts", dirs_exist_ok=True)
                shutil.copyfile(source / "version.json", site / "version.json")
                data = json.loads((site / "version.json").read_text())
                return [site / "parts" / (part["sha256"] + ".bin") for part in data["files"][-1]["parts"]]

            def boot(version, flags=""):
                server.requests.clear()
                page.goto(url + "?installed" + flags)
                check(page, "playing" if version else "stopped", timeout=30000)
                if version:
                    assert page.evaluate("sdmsVersion") == version
                return [p for p in server.requests if p.startswith("/parts/")]

            page.goto(url)
            assert page.locator("#platform").inner_text().lower() == "ipad"
            assert not any(r.startswith("/parts/") for r in server.requests)
            if args.screenshots:
                args.screenshots.mkdir(exist_ok=True)
                for w, h in [(390, 844), (844, 390), (1440, 900), (768, 1024)]:
                    page.set_viewport_size({"width": w, "height": h})
                    page.screenshot(path=args.screenshots / f"install-{w}.png", full_page=True)
            page.set_viewport_size({"width": 844, "height": 390})
            page.locator("#play").click()
            check(page)
            assert page.evaluate("sdmsVersion") == "2.2.1"
            assert page.evaluate("globalThis.fightersCanvas2D")
            buffer = page.locator("#canvas").evaluate("c => [c.width,c.height]")
            page.add_style_tag(content=":root {--left: 44px; --right: 44px; --bottom: 20px}")
            page.wait_for_function("document.querySelector('canvas').clientWidth===756")
            rect = page.locator("#canvas").bounding_box()
            assert rect["x"] == 44 and rect["width"] == 756
            assert 0 <= rect["y"] and rect["y"] + rect["height"] <= 370
            assert abs(rect["height"] - 756 * buffer[1] / buffer[0]) <= 1
            page.set_viewport_size({"width": 390, "height": 844})
            assert page.locator("#rotate").is_visible() and not page.locator("#canvas").is_visible()
            page.set_viewport_size({"width": 844, "height": 390})
            assert page.locator("#canvas").evaluate("c => [c.width,c.height]") == buffer
            assert not boot("2.2.1")
            assert [p for p in server.requests if p != "/sw.js"] == ["/version.json"], server.requests
            second = context.new_page()
            second.goto(url + "?installed")
            check(second, "stopped")
            assert "Close the other" in second.locator("#detail").inner_text()
            assert server.requests.count("/version.json") == 1
            second.close()
            page.evaluate("document.querySelector('canvas').dispatchEvent(new Event('webglcontextlost'))")
            check(page, "stopped")
            assert "graphics session" in page.locator("#detail").inner_text()
            page.set_viewport_size({"width": 1600, "height": 900})
            with page.expect_navigation():
                page.locator("#retry").click()
            check(page)
            assert page.locator("#canvas").evaluate("c => c.height") == 540
            assert page.evaluate("globalThis.fightersCanvas2D")
            assert not boot("2.2.1")
            assert page.locator("#canvas").evaluate("c => c.height") > 540

            parts = publish("2.2.2")
            # Publishing cannot switch the game under an active match.
            page.wait_for_timeout(300)
            assert page.evaluate("sdmsVersion") == "2.2.1"
            data = parts[-1].read_bytes()
            parts[-1].write_bytes(b"x" * len(data))
            assert len(boot("2.2.1")) == 2
            parts[-1].write_bytes(data)
            assert len(boot("2.2.2")) == 1  # resumed from the verified first part
            parts = publish("2.2.3")
            parts[-1].write_bytes(b"")
            assert len(boot("2.2.2")) == 2
            publish("2.2.4")
            assert not boot("2.2.2", "&full")
            # Simulate a damaged part reused by the next release.
            await_damage = """async () => {
                const cache = await caches.open('fighters:' + new URL('./', location.href).href + 'game');
                const state = await (await cache.match('state')).json();
                const key = 'parts/' + state.current.files[1].parts[0].sha256 + '.bin';
                await cache.put(key, new Response('damaged'));
            }"""
            page.evaluate(await_damage)
            assert len(boot("2.2.4")) == 3
            # A damaged current file must be repaired even at the same version.
            page.evaluate(await_damage)
            assert len(boot("2.2.4")) == 1
            # A killed tab during onboarding should not permanently exclude
            # the update. Start safely once, then retry using verified chunks.
            page.evaluate("""async () => {
                const cache = await caches.open('fighters:' + new URL('./', location.href).href + 'game');
                const state = await (await cache.match('state')).json();
                await cache.put('state', new Response(JSON.stringify({...state, pending:true})));
            }""")
            assert not boot("2.2.2")
            assert server.requests.count("/version.json") == 1, server.requests
            assert not boot("2.2.4")
            # Only the current PCK is corrupt. The previous PCK is usable
            # offline and the damaged chunk alone is replaced on reconnect.
            page.evaluate(await_damage.replace("files[1]", "files.at(-1)"))
            with offline():
                assert not boot("2.2.2")
            assert len(boot("2.2.4")) == 1
            # Malformed cache metadata can be reconstructed on the next
            # online boot. The cached game data and user saves stay intact.
            page.evaluate("""async () => {
                const cache = await caches.open('fighters:' + new URL('./', location.href).href + 'game');
                await cache.put('state', new Response('broken'));
            }""")
            assert not boot("2.2.4")
            (site / "version.json").write_text("{}")
            assert not boot("2.2.4")
            with offline():
                assert not boot("2.2.4")
            # A WebGL failure before a new scene appears must allow the
            # already verified update to launch through Canvas 2D on retry.
            publish("2.2.5")
            page.evaluate("sessionStorage.setItem('fighters:compatibility', 'no')")
            boot(None)
            assert not page.evaluate("globalThis.fightersCanvas2D")
            assert "graphics session" in page.locator("#detail").inner_text()
            server.requests.clear()
            with page.expect_navigation():
                page.locator("#retry").click()
            check(page)
            assert page.evaluate("globalThis.fightersCanvas2D && sdmsVersion === '2.2.5'")
            assert not any(path.startswith("/parts/") for path in server.requests)
            publish("2.2.6")
            boot(None)
            assert "previous" in page.locator("#detail").inner_text()
            assert not boot("2.2.5")
            print("PASS: tab, standalone, active game lock, graphics retry, hash rejection, resume, truncation, quota, offline, manifest, cache repair, interrupted update, failed boot rollback")
        browser.close()


if __name__ == "__main__":
    main()
