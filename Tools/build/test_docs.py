"""Checks that need no Godot: the documents, the test plan and the export settings fit the project."""
import json
import re
import unittest
import urllib.parse
from fractions import Fraction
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
                    self.assertIn(target.removeprefix(RELEASES), [*package.PUBLISHED, package.ANDROID_APK,
                                                                  "SHA256SUMS.txt"], page.name)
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
        android = (REPO / "Documentation" / "ANDROID.md").read_text(encoding="utf-8")
        folder = REPO / "Documentation" / "screenshots"
        for picture in [*folder.iterdir(), *(folder / "android").iterdir()]:
            if picture.is_file():
                mobile = picture.parent == folder / "android"
                self.assertIn(picture.relative_to(folder).as_posix(), android if mobile else readme)
                # Original lossless Android screencaps are larger than the desktop JPEGs.
                self.assertLess(picture.stat().st_size, 2_000_000 if mobile else 1_000_000, picture.name)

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
        self.assertEqual(re.findall(r'^platform="(.+)"', text, re.M), ["Windows Desktop", "macOS", "Linux", "Android", "Web"])
        android = text.split("[preset.3]")[1].split("[preset.4]")[0]
        for option in ["architectures/arm64-v8a=true", "architectures/x86_64=true", "permissions/internet=true",
                       "permissions/record_audio=true", "android.permission.REQUEST_INSTALL_PACKAGES",
                       'package/unique_name="com.swashx.sahdomusoolfighters"']:
            self.assertIn(option, android)
        version = package.project_version()
        self.assertIn(f'version/code={package.android_version_code(version)}\nversion/name="{version}"\n', android)
        linux = text.split("[preset.2]")[1].split("[preset.3]")[0]
        self.assertIn('name="Linux"', linux)
        self.assertIn('binary_format/architecture="x86_64"', linux)
        self.assertIn('binary_format/embed_pck=false', linux)
        for filters in re.findall(r'^include_filter="(.*)"', text, re.M):
            self.assertIn("*.json", filters.split(","))
        for filters in re.findall(r'^exclude_filter="(.*)"', text, re.M):
            self.assertLessEqual({"Tests/*", "*.md"}, set(filters.split(",")))
        self.assertIn('application/bundle_identifier="com.swashx.sahdomusoolfighters"', text)
        project = (SOURCE / "project.godot").read_text(encoding="utf-8")
        self.assertIn('config/custom_user_dir_name="SahDoMuSoolFighters"', project)

    def test_published_odds_add_up(self):
        crates, rarities = make_cosmetics.load("crates.json"), make_cosmetics.load("rarities.json")
        rule, order = crates["exclusive"], sorted(rarities["rarities"], key=lambda r: r["order"])
        self.assertEqual((rule["tickets"], rule["out_of"]), (1, 10000))
        self.assertNotIn(rule["rarity"], [r["id"] for r in order])
        for crate in crates["crates"]:
            chances = [Fraction(*v) for v in make_cosmetics.rarity_odds(crate, order, rule).values()]
            total = sum(chances) + (Fraction(rule["tickets"], rule["out_of"]) if crate.get("exclusive") else 0)
            self.assertEqual(total, 1, crate["id"])
            self.assertGreater(min(chances), 0, crate["id"])

    def test_nothing_is_published_before_every_check(self):
        workflow = (REPO / ".github/workflows/release.yml").read_text(encoding="utf-8")
        jobs = {m[1]: m[2] for m in re.finditer(r"^  ([a-z-]+):\n((?:(?:    .*)?\n)+)", workflow.split("\njobs:\n")[1], re.M)}
        publish = jobs["publish"]
        needed = {n.strip() for n in re.search(r"^    needs: \[(.*)\]$", publish, re.M)[1].split(",")}
        after, information = {"publish", "previous-client", "downloads"}, {"window"}
        self.assertEqual(needed, set(jobs) - after - information)
        self.assertLessEqual({"windows", "linux", "android", "macos", "macos-launch", "packages", "updater", "rehearsal"}, needed)
        self.assertIn('unzip -q "dist/$NAME-Linux.zip"', jobs["linux"])
        self.assertIn('smoke --exe "unpacked/$NAME/$NAME.x86_64" --arch x86_64', jobs["linux"])
        self.assertIn("ubuntu-24.04", jobs["updater"])
        self.assertIn("name: release-metadata", jobs["packages"])
        self.assertIn("name: release-metadata", jobs["rehearsal"])
        self.assertNotIn("--only", jobs["rehearsal"])
        self.assertIn("name: release-metadata", publish)
        self.assertIn("cmp tested/update.json downloaded/update.json", jobs["downloads"])
        self.assertIn('smoke --exe "unpacked/$NAME/$NAME.x86_64" --arch x86_64', jobs["downloads"])
        self.assertIn("sha256sum --check SHA256SUMS.txt", publish)
        for name in [*package.PUBLISHED, package.ANDROID_APK, package.ANDROID_FEED, "update.json", "SHA256SUMS.txt"]:
            self.assertIn("dist/" + name.replace(package.NAME, "$NAME"), publish)
        condition = re.search(r"^    if: (.*)$", publish, re.M)[1]
        self.assertEqual(condition, "(github.event_name == 'push' && github.ref_type == 'tag') || inputs.publish")
        for word in ("always()", "cancelled()", "failure()"):
            self.assertNotIn(word, condition)
        self.assertLess(publish.index("verify-upload"), publish.index("--draft=false"))
        self.assertLess(publish.index("gh release download"), publish.index("--draft=false"))
        self.assertEqual([name for name, job in jobs.items() if "contents: write" in job], ["publish"])

    def test_self_check_expects_the_content_of_this_project(self):
        smoke = (SOURCE / "Scripts/update/smoke_test.gd").read_text(encoding="utf-8")
        def listed(name):
            return re.findall(r'"([a-z]+)"', re.search(rf"^const {name}: PackedStringArray = \[(.*?)\]", smoke, re.M | re.S)[1])
        self.assertEqual(set(listed("FIGHTERS")), set(make_cosmetics.fighters()))
        self.assertEqual(listed("RARITIES"), [r["id"] for r in sorted(make_cosmetics.load("rarities.json")["rarities"], key=lambda r: r["order"])])
        arenas = len(list((SOURCE / "Arenas").glob("*/arena.json")))
        self.assertIn(f"const ARENA_COUNT := {arenas}\n", smoke)

    def test_release_contents_are_complete(self):
        """The smoke test compares a build with these files. This keeps both from shrinking together by mistake."""
        chapters = sorted((SOURCE / "Data/Story").glob("chapter*.json"))
        missions = [m["id"] for c in chapters for m in json.loads(c.read_text(encoding="utf-8"))["missions"]]
        self.assertEqual((len(make_cosmetics.fighters()), len(list((SOURCE / "Arenas").glob("*/arena.json"))), len(chapters)), (15, 40, 12))
        self.assertEqual((len(missions), len(set(missions))), (180, 180))

    def test_android_key_is_only_available_to_a_tag(self):
        workflow = (REPO / ".github/workflows/release.yml").read_text(encoding="utf-8")
        self.assertEqual(len(re.findall(r"secrets\.", workflow)), 2)
        android = workflow.split("\n  android:\n")[1].split("\n  packages:\n")[0]
        self.assertIn("environment: ${{ github.ref_type == 'tag' && 'android-release' || 'android-preview' }}", android)
        steps = {s.split("\n")[0]: s for s in android.split("      - name: ")[1:]}
        signing = [s for s in steps.values() if "secrets." in s]
        self.assertEqual(len(signing), 1)
        self.assertIn("        if: github.ref_type == 'tag'\n", signing[0])
        rehearsal, = [s for s in steps.values() if "--rehearse" in s]
        self.assertIn("        if: github.ref_type != 'tag'\n", rehearsal)
        self.assertIn("inputs.publish && github.ref_type != 'tag'", workflow.split("\n  test:\n")[0])

    def test_crates_know_every_fighter_and_token(self):
        crates = json.loads((SOURCE / "Data/crates.json").read_text(encoding="utf-8"))
        shop = json.loads((SOURCE / "Data/shop.json").read_text(encoding="utf-8"))
        apart = {"noel", crates["exclusive"]["character"]}  # the free starter, and the one with a fixed chance of his own
        self.assertEqual({c["id"] for c in crates["characters"]}, set(make_cosmetics.fighters()) - apart)
        self.assertEqual(set(crates["tokens"]), {i["id"] for i in shop["items"] if i["category"] == "token"})


if __name__ == "__main__":
    unittest.main()
