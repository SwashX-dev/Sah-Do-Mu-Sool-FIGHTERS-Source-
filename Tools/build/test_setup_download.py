"""Exercise the editor/template download without network access."""
import hashlib
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import setup_godot


class Download(unittest.TestCase):
    def test_retry_stalled_and_partial_downloads_then_verify(self):
        expected = b"fixture"
        short, full = io.BytesIO(expected[:2]), io.BytesIO(expected)
        short.headers = full.headers = {"Content-Length": str(len(expected))}
        pins = {"fixture.zip": hashlib.sha512(expected).hexdigest()}
        with tempfile.TemporaryDirectory() as tmp, patch.dict(setup_godot.SHA512, pins), \
                patch("time.sleep"), patch("urllib.request.urlopen", side_effect=[
                    TimeoutError(), short, full]) as fetch:
            path = setup_godot.fetch("fixture.zip", Path(tmp))
            self.assertEqual(path.read_bytes(), expected)
            self.assertEqual(fetch.call_count, 3)
            self.assertTrue(all(c.kwargs["timeout"] > 0 for c in fetch.call_args_list))
            self.assertFalse(Path(tmp, "fixture.zip.part").exists())

    def test_incorrect_digest_cannot_be_reused(self):
        response = io.BytesIO(b"wrong")
        response.headers = {}
        with tempfile.TemporaryDirectory() as tmp, patch.dict(setup_godot.SHA512, {"fixture.zip": "0" * 128}), \
                patch("urllib.request.urlopen", return_value=response):
            with self.assertRaises(SystemExit):
                setup_godot.fetch("fixture.zip", Path(tmp))
            self.assertEqual(list(Path(tmp).iterdir()), [])
