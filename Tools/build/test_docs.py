"""Checks that need no Godot: the documents, the test plan and the export settings fit the project."""
import json
import re
import unittest
import urllib.parse
from pathlib import Path

import make_cosmetics
import package
import run_tests

REPO = Path(__file__).resolve().parents[2]
SOURCE = REPO / "Source"
RELEASES = "https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/releases/latest/download/"


def anchor(heading: str) -> str:
    return re.sub(r"[^\w\- ]", "", heading.strip().lower()).replace(" ", "-")


class Documents(unittest.TestCase):
    def test_cosmetics_matches_the_game_data(self):
        self.assertEqual(make_cosmetics.TARGET.read_text(encoding="utf-8"), make_cosmetics.build(),
                         "run python Tools/build/make_cosmetics.py")

    def test_links_and_pictures_exist(self):
        for page in [REPO / "README.md", REPO / "CHANGELOG.md", *(REPO / "Documentation").glob("*.md")]:
            text = re.sub(r"```.*?```", "", page.read_text(encoding="utf-8"), flags=re.S)
            for link in re.findall(r"\]\(([^)\s]+)\)|(?:href|src)=\"([^\"]+)\"", text):
                target = urllib.parse.unquote(link[0] or link[1])
                if target.startswith(RELEASES):
                    self.assertIn(target.removeprefix(RELEASES), [*package.PUBLISHED, "SHA256SUMS.txt"], page.name)
                if re.match(r"[a-z]+:", target):
                    continue
                path, _, part = target.partition("#")
                file = page.parent / path if path else page
                self.assertTrue(file.exists(), f"{page.name} links to {target}")
                if part:
                    headings = re.findall(r"^#+ (.+)$", file.read_text(encoding="utf-8"), re.M)
                    self.assertIn(part, [anchor(h) for h in headings], f"{page.name} links to {target}")

    def test_every_screenshot_is_used(self):
        readme = (REPO / "README.md").read_text(encoding="utf-8")
        for picture in (REPO / "Documentation" / "screenshots").iterdir():
            self.assertIn(picture.name, readme)
            self.assertLess(picture.stat().st_size, 1_000_000, picture.name)

    def test_release_notes(self):
        version = package.project_version()
        notes = package.changelog_section(version)
        self.assertEqual(notes.splitlines()[0], package.release_title(version))
        self.assertLessEqual(len(notes.splitlines()[0]), 64)
        self.assertLessEqual(len(notes), 4000, "the game keeps only 4000 characters")


class Project(unittest.TestCase):
    def test_plan_names_real_tests(self):
        plan = run_tests.PLAN
        for name in {*plan["skip"], *plan["windowed"], *plan["runs"], *plan["seconds"]}:
            self.assertTrue((SOURCE / name).is_file(), name)
        self.assertTrue(all(plan["skip"].values()))

    def test_parts_hold_every_test_once(self):
        tests = sorted((SOURCE / "Tests").rglob("test_*.gd"))
        for count in (1, 3):
            parts = [run_tests.part_of(tests, f"{i + 1}/{count}") for i in range(count)]
            self.assertEqual(sorted(t for part in parts for t in part), tests)

    def test_export_settings(self):
        text = (SOURCE / "export_presets.cfg").read_text(encoding="utf-8")
        self.assertEqual(re.findall(r'^platform="(.+)"', text, re.M), ["Windows Desktop", "macOS"])
        for filters in re.findall(r'^include_filter="(.*)"', text, re.M):
            self.assertIn("*.json", filters.split(","))
        for filters in re.findall(r'^exclude_filter="(.*)"', text, re.M):
            self.assertLessEqual({"Tests/*", "*.md"}, set(filters.split(",")))
        self.assertIn('application/bundle_identifier="com.swashx.sahdomusoolfighters"', text)
        project = (SOURCE / "project.godot").read_text(encoding="utf-8")
        self.assertIn('config/custom_user_dir_name="SahDoMuSoolFighters"', project)

    def test_crates_know_every_fighter_and_token(self):
        crates = json.loads((SOURCE / "Data/crates.json").read_text(encoding="utf-8"))
        shop = json.loads((SOURCE / "Data/shop.json").read_text(encoding="utf-8"))
        self.assertEqual({c["id"] for c in crates["characters"]}, set(make_cosmetics.fighters()) - {"noel"})
        self.assertEqual(set(crates["tokens"]), {i["id"] for i in shop["items"] if i["category"] == "token"})


if __name__ == "__main__":
    unittest.main()
