"""Isolated, loopback-only smoke test of a packaged site. Requires Python Playwright."""
import argparse
from contextlib import contextmanager
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from pathlib import Path
import threading
from urllib.parse import urlsplit

from playwright.sync_api import sync_playwright
from PIL import Image, ImageChops

SCOPE = "/Sah-Do-Mu-Sool-FIGHTERS-Source-/"


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if not self.path.startswith(SCOPE):
            self.send_error(404)
            return
        self.path = "/" + self.path[len(SCOPE):]
        self.server.requests.append(urlsplit(self.path).path)
        super().do_GET()


@contextmanager
def serve(site):
    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=site))
    server.requests = []
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        yield f"http://127.0.0.1:{server.server_port}{SCOPE}", server
    finally:
        server.shutdown()
        server.server_close()
        thread.join()


def launch(p, browser):
    return p.chromium.launch(executable_path=browser, headless=True,
                             args=["--enable-unsafe-swiftshader", "--disable-background-networking"])


def check(page, expected="playing", timeout=240000):
    page.wait_for_function("['playing','stopped'].includes(document.body.dataset.phase)", timeout=timeout)
    assert page.get_attribute("body", "data-phase") == expected, page.locator("#loader").inner_text()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site", type=Path, required=True)
    parser.add_argument("--browser", help="Optional path to a Chromium executable")
    parser.add_argument("--screenshot")
    args = parser.parse_args()
    with serve(args.site.resolve()) as (url, server), sync_playwright() as p:
        browser = launch(p, args.browser)
        page = browser.new_page(viewport={"width": 844, "height": 390}, has_touch=True, is_mobile=True)
        # A running AudioContext may still be completely silent. Observe
        # samples sent to the speakers without modifying the output chain.
        page.add_init_script(path=Path(__file__).resolve().parents[2] / "web/audio_probe.js")
        page.on("console", lambda msg: print(msg.text[:400], flush=True) if msg.type in ("error", "warning") else None)
        page.on("pageerror", lambda exc: print("Page error", exc, flush=True))
        page.goto(url)
        page.locator("#play").click()
        check(page)
        # The engine can signal readiness while the display is frozen.
        # Read both dedication pages and check the text area, excluding
        # the moving background and the focus ring around the button.
        page.wait_for_timeout(2000)
        def capture():
            shot = Image.open(BytesIO(page.screenshot())).convert("RGB")
            return shot.resize((844, 390))
        first = capture()
        if args.screenshot:
            first.save(args.screenshot)
        page.evaluate("async () => {await mix.outputs[0].context.suspend(); mix.peak=0}")
        page.touchscreen.tap(716, 329)
        page.wait_for_function("mix.outputs[0].context.state==='running' && mix.peak>0.001", timeout=15000)
        print("Mixer resumed with peak", page.evaluate("mix.peak"))
        page.wait_for_timeout(2000)
        second = capture()
        delta = ImageChops.difference(first, second).crop((265, 50, 770, 230))
        changed = sum(delta.convert("L").histogram()[40:])
        assert changed > 1000, f"Welcome text did not change after tapping Continue ({changed} pixels)"
        assert page.get_attribute("body", "data-phase") == "playing"
        print("Reached main scene", page.evaluate("sdmsVersion"), page.evaluate("sdmsBuild"))
        assert server.requests.count("/version.json") == 1
        browser.close()


if __name__ == "__main__":
    main()
