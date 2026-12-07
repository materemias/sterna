"""Repository rules that used to live as prose in CLAUDE.md, checked by code."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "contents/scripts"
UI = ROOT / "contents/ui"
LUAU_COMPILE = shutil.which("luau-compile")
GIT = shutil.which("git")


def _text(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def _tracked(*patterns: str) -> list[Path]:
    """Files git tracks under ROOT matching the patterns; every file under ROOT outside a git checkout."""
    if GIT and (ROOT / ".git").exists():
        out = subprocess.run([GIT, "ls-files", "-co", "--exclude-standard", *patterns], cwd=ROOT,
                             capture_output=True, encoding="utf-8", check=True).stdout
        return [ROOT / line for line in out.splitlines() if (ROOT / line).is_file()]
    return [p for pattern in patterns for p in ROOT.glob(f"**/{pattern}") if "/build/" not in str(p)]


class FormerNameTests(unittest.TestCase):
    # The former names migrate old installs only; anywhere else, CodexBar means the upstream CLI.
    FORMER = re.compile(r"codexbar[-_ ]?agent[-_ ]?view", re.IGNORECASE)
    ALLOWED = {
        "contents/scripts/state_paths.py", "contents/scripts/sterna_update.py",
        "contents/scripts/install_integration.py", "tern/host.luau", "tern/window.luau",
        "README.md", "docs/plasma.md", "CHANGELOG.md",
    }

    def test_former_name_only_where_it_migrates_old_installs(self) -> None:
        offenders = []
        for path in _tracked("*.py", "*.luau", "*.qml", "*.js", "*.ts", "*.md", "*.toml", "*.xml", "*.json",
                             "*.cpp", "*.h", "*.yml", "*.txt"):
            rel = path.relative_to(ROOT).as_posix()
            if rel in self.ALLOWED or rel.startswith("tests/"):
                continue
            if self.FORMER.search(_text(path)):
                offenders.append(rel)
        self.assertEqual(offenders, [], "the former name belongs only to the migration code listed in ALLOWED")

    def test_former_card_links_go_in_2_1(self) -> None:
        version = tuple(int(p) for p in json.loads(_text(ROOT / "metadata.json"))["KPlugin"]["Version"].split("."))
        if version >= (2, 1):
            self.assertNotIn("codexbar-agentview://card/", _text(ROOT / "tern/window.luau"),
                             "window.luau accepts the former card links for 2.0 only")


class StateBoundaryTests(unittest.TestCase):
    def test_only_state_paths_reads_xdg_state_home(self) -> None:
        reads = re.compile(r"environ(?:\.get\(|\[)\s*['\"]XDG_STATE_HOME|getenv\(\s*['\"]XDG_STATE_HOME")
        offenders = [p.name for p in SCRIPTS.glob("*.py") if p.name != "state_paths.py" and reads.search(_text(p))]
        self.assertEqual(offenders, [], "state locations come from state_paths.state_dir()")

    def test_codexbar_cli_directory_is_read_for_config_json_only(self) -> None:
        # ~/.codexbar/ belongs to the CLI; state_paths only moves our own old files out of it.
        use = re.compile(r"\.codexbar/(?!config\.json)[\w.]")
        offenders = [f"{p.name}:{n}" for p in SCRIPTS.glob("*.py") if p.name != "state_paths.py"
                     for n, line in enumerate(_text(p).splitlines(), 1) if use.search(line)]
        self.assertEqual(offenders, [])


class QmlRuleTests(unittest.TestCase):
    def test_no_executable_data_source(self) -> None:
        # Each unique executable source name grows Plasma's metadata; processes go through native/.
        offenders = [p.name for p in UI.glob("*.qml") if re.search(r"engine\s*:\s*['\"]executable['\"]", _text(p))]
        self.assertEqual(offenders, [], "run processes through Process.CommandRunner (native/)")

    def test_qml_never_writes_agents_json(self) -> None:
        # Dismissal goes through `sterna_agents.py --dismiss` under the writer lock.
        writes = re.compile(r"""open\(\s*['"](?:PUT|POST)['"]""")
        offenders = [p.name for p in UI.glob("*.qml") if writes.search(_text(p))]
        self.assertEqual(offenders, [])

    def test_usage_fetch_timeouts_cover_a_claude_oauth_fetch(self) -> None:
        # A Claude OAuth fetch takes about 16 s; a shorter timeout kills healthy fetches.
        floor = 30000
        for path in UI.glob("*.qml"):
            text = _text(path)
            if "sterna_fetch.py" not in text:
                continue
            for value in re.findall(r"timeoutMs\s*:\s*(\d+)", text):
                self.assertGreaterEqual(int(value), floor, path.name)
        host = _text(ROOT / "tern/host.luau")
        timeouts = re.findall(r'python\("sterna_fetch\.py",[^\n]*?,\s*(\d+)\s*,', host)
        self.assertTrue(timeouts, "no sterna_fetch.py call found in host.luau")
        for value in timeouts:
            self.assertGreaterEqual(int(value), floor, "host.luau sterna_fetch.py timeout")


class ProviderOrderTests(unittest.TestCase):
    def test_every_frontend_lists_providers_in_the_helper_order(self) -> None:
        source = _text(SCRIPTS / "sterna_fetch.py")
        known = re.search(r"^KNOWN_PROVIDERS = \(([^)]*)\)", source, re.MULTILINE)
        self.assertIsNotNone(known)
        order = re.findall(r'"(\w+)"', known.group(1))
        lists = {
            "contents/ui/main.qml": r"_providerIcons:\s*\[([^\]]*)\]",
            "contents/ui/configTray.qml": r"_knownProviders:\s*\[([^\]]*)\]",
            "tern/host.luau": r"^local PROVIDER_ORDER = \{([^}]*)\}",
        }
        for rel, pattern in lists.items():
            with self.subTest(file=rel):
                found = re.search(pattern, _text(ROOT / rel), re.MULTILINE)
                self.assertIsNotNone(found, f"provider list not found in {rel}")
                self.assertEqual(re.findall(r'"(\w+)"', found.group(1)), order)


@unittest.skipUnless(LUAU_COMPILE, "needs luau-compile (Arch: pacman -S luau)")
class TernLocalsTests(unittest.TestCase):
    # Tern loads a half as if two non-constant locals preceded it: measured
    # with Tern 0.9.44, host.luau plus one top-level local fails "Out of local
    # registers when trying to allocate initialGoto" in Tern, and luau-compile
    # gives that same error only with two such locals prepended. luau-compile
    # alone accepts two more locals than Tern. Constant locals fold away in both.
    TERN_RESERVED = 2

    def test_halves_fit_tern_local_register_limit(self) -> None:
        names = [f"__tern_reserved{i}" for i in range(self.TERN_RESERVED)]
        before = "".join(f"local {name} = os.clock()\n" for name in names)
        after = f"\nprint({', '.join(names)})\n"
        for half in ("host", "window"):
            with self.subTest(half=half), tempfile.TemporaryDirectory() as folder:
                chunk = Path(folder) / f"{half}.luau"
                chunk.write_text(before + _text(ROOT / f"tern/{half}.luau") + after, encoding="utf-8")
                proc = subprocess.run([LUAU_COMPILE, "--null", str(chunk)], capture_output=True,
                                      encoding="utf-8", timeout=30)
                self.assertEqual(proc.returncode, 0,
                                 f"tern/{half}.luau has too many top-level locals for Tern to load it; "
                                 f"move code into an existing function or table:\n{proc.stdout}{proc.stderr}")


class DocsTests(unittest.TestCase):
    def test_readme_links_every_docs_page(self) -> None:
        readme = _text(ROOT / "README.md")
        missing = [p.name for p in (ROOT / "docs").glob("*.md") if f"docs/{p.name}" not in readme]
        self.assertEqual(missing, [], "each capability page under docs/ is linked from the README")


@unittest.skipUnless(GIT and (ROOT / ".git").exists(), "needs a git checkout")
class CommitMessageTests(unittest.TestCase):
    LAST_FREEFORM = "0579a44"  # history up to here uses plain sentences
    SUBJECT = re.compile(r"^(feat|fix|docs|ci|refactor|test|chore|perf|build|style|revert)(\([\w./-]+\))?!?: \S")

    def test_commits_after_the_cutover_use_conventional_commits(self) -> None:
        known = subprocess.run([GIT, "cat-file", "-e", f"{self.LAST_FREEFORM}^{{commit}}"], cwd=ROOT,
                               capture_output=True).returncode == 0
        # A shallow clone lacks the cutover commit; every commit it holds is newer.
        span = [f"{self.LAST_FREEFORM}..HEAD"] if known else ["HEAD"]
        subjects = subprocess.run([GIT, "log", "--no-merges", "--format=%h %s", *span], cwd=ROOT,
                                  capture_output=True, encoding="utf-8", check=True).stdout.splitlines()
        bad = [s for s in subjects if not self.SUBJECT.match(s.split(" ", 1)[1])]
        self.assertEqual(bad, [], "subjects must read `type(scope): summary`")


if __name__ == "__main__":
    unittest.main()
