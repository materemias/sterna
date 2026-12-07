#!/usr/bin/env python3
"""Which of the tools that work well with Sterna this machine has.

Prints JSON for the About pages of the Tern plugin and the Plasma applet:

    {"companions": [{"id", "name", "url", "benefit", "installed", "status"}, ...]}

`installed` is true when every part of the tool was found: its omp plugin or
extension, and its Tern plugin where it has one. `status` says the same for
the page: "Installed", "Not found", or which part is missing. It reports
files on disk, never whether omp or Tern loaded them.

`installs()` names the copy each found tool updates from and its version, for
sterna_update.py.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from collections.abc import Callable
from pathlib import Path

from install_integration import CONFIG_DIR, DATA_DIR, omp_agent_dir

COMPANIONS = (
    {
        "id": "tern-awui", "name": "tern-awui",
        "url": "https://github.com/materemias/tern-awui#install",
        "benefit": "The Waiting list, snooze, seen, stop and push notifications on your phone.",
    },
    {
        "id": "omp-stretch", "name": "omp-stretch",
        "url": "https://github.com/materemias/omp-stretch#install",
        "benefit": "omp replies arrive as their gist, and session previews here show the gist, not the markup.",
    },
    {
        "id": "omp-compact", "name": "omp-compact",
        "url": "https://github.com/arksdev/omp-compact#install-from-the-marketplace",
        "benefit": "Folds omp's tool log to one line per action; with omp-stretch a long run reads in a few lines.",
    },
)


def tern_plugins_dir() -> Path:
    """Tern's plugin folder: `tern plugin dir` when Tern is installed, else its default."""
    tern = os.environ.get("TERN_EXE") or shutil.which("tern")
    if tern:
        try:
            result = subprocess.run([tern, "plugin", "dir"], capture_output=True, text=True,
                                    timeout=5, check=False)
            found = result.stdout.strip()
            if result.returncode == 0 and found and os.path.isabs(found):
                return Path(found)
        except (OSError, subprocess.SubprocessError):
            pass
    configured = os.environ.get("TERN_CONFIG_DIR", "")
    if os.path.isabs(configured):
        return Path(configured) / "plugins"
    if sys.platform == "win32":
        appdata = os.environ.get("APPDATA", "")
        root = Path(appdata) if os.path.isabs(appdata) else Path.home() / "AppData" / "Roaming"
        return root / "Tern" / "plugins"
    if sys.platform == "darwin":
        return Path.home() / "Library" / "Application Support" / "Tern" / "plugins"
    return CONFIG_DIR / "tern" / "plugins"


def tern_link(plugins: Path, plugin_id: str) -> Path | None:
    """The folder `<id>.path` names, when it exists."""
    try:
        linked = (plugins / f"{plugin_id}.path").read_text(encoding="utf-8").strip()
    except (OSError, UnicodeError):
        return None
    folder = Path(linked).expanduser() if linked else None
    return folder if folder is not None and folder.is_dir() else None


def has_tern_plugin(plugins: Path, plugin_id: str) -> bool:
    """Linked (`<id>.path` naming an existing folder) or installed (`<id>/plugin.toml`)."""
    return tern_link(plugins, plugin_id) is not None or (plugins / plugin_id / "plugin.toml").is_file()


_MANIFEST_VERSION = re.compile(r'^version\s*=\s*"([^"]*)"', re.M)


def manifest_version(manifest: Path) -> str:
    """The `version` of a plugin.toml's top table, as written; "" when it has none."""
    try:
        text = manifest.read_text(encoding="utf-8")
    except (OSError, UnicodeError):
        return ""
    top = re.split(r"^\s*\[", text, maxsplit=1, flags=re.M)[0]
    found = _MANIFEST_VERSION.search(top)
    return found[1].strip() if found else ""


def omp_plugin_dirs() -> list[Path]:
    """omp's plugin folders: ~/.omp/plugins, or $XDG_DATA_HOME/omp/plugins once omp uses XDG."""
    dirs = [Path.home() / (os.environ.get("PI_CONFIG_DIR") or ".omp") / "plugins"]
    if sys.platform != "win32" and (DATA_DIR / "omp").is_dir():
        dirs.append(DATA_DIR / "omp" / "plugins")
    return dirs


_YAML_COMMENT = re.compile(r"\s+#.*$")


def omp_extension_entries(agent_dir: Path) -> list[Path]:
    """The `extensions` paths of omp's settings.json and config.yml that exist on disk."""
    entries: list[str] = []
    try:
        settings = json.loads((agent_dir / "settings.json").read_text(encoding="utf-8"))
        listed = settings.get("extensions") if isinstance(settings, dict) else None
        entries += [entry for entry in listed if isinstance(entry, str)] if isinstance(listed, list) else []
    except (OSError, ValueError):
        pass
    try:
        lines = (agent_dir / "config.yml").read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeError):
        lines = []
    inside = False
    for line in lines:
        line = _YAML_COMMENT.sub("", line)
        if line.startswith("extensions:"):
            rest = line[len("extensions:"):].strip()
            if rest.startswith("[") and rest.endswith("]"):
                entries += [item.strip().strip("\"'") for item in rest[1:-1].split(",") if item.strip()]
            inside = rest == ""
        elif inside and line.lstrip().startswith("- "):
            entries.append(line.lstrip()[2:].strip().strip("\"'"))
        elif inside and line.strip() and not line[0].isspace():
            inside = False
    found = []
    for entry in entries:
        path = Path(entry).expanduser()
        path = path if path.is_absolute() else agent_dir / path
        if path.exists():
            found.append(path)
    return found


def _package_version(module: Path) -> str:
    try:
        version = json.loads((module / "package.json").read_text(encoding="utf-8")).get("version")
    except (OSError, ValueError, AttributeError):
        return ""
    return version.strip() if isinstance(version, str) else ""


def _marketplace_copy(plugins: Path, key: str, package: str) -> dict | None:
    """omp's install of `key` in the plugin folder `plugins`."""
    try:
        installed = json.loads((plugins / "installed_plugins.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        installed = None
    listed = installed.get("plugins") if isinstance(installed, dict) else None
    module = plugins / "node_modules" / package
    if isinstance(listed, dict) and key in listed:
        scopes = listed[key]
        entry = scopes[0] if isinstance(scopes, list) and scopes and isinstance(scopes[0], dict) else {}
        version, where = entry.get("version"), entry.get("installPath")
        return {"kind": "marketplace", "plugins": plugins,
                "root": Path(where) if isinstance(where, str) and os.path.isabs(where) else module,
                "version": version.strip() if isinstance(version, str) else ""}
    if module.is_dir():
        return {"kind": "marketplace", "plugins": plugins, "root": module, "version": _package_version(module)}
    return None


def checkout_root(path: Path) -> Path | None:
    """The git checkout holding `path`: the nearest folder upward with a `.git`."""
    for folder in (path, *path.parents):
        if (folder / ".git").exists():
            return folder
    return None


def _copy_at(path: Path) -> dict:
    """The copy a file or folder of a companion belongs to: its git checkout, else its folder."""
    path = path.resolve()
    root = checkout_root(path)
    return ({"kind": "checkout", "root": root} if root is not None
            else {"kind": "folder", "root": path if path.is_dir() else path.parent})


def omp_plugin_copy(plugin_dirs: list[Path], entries: list[Path], key: str, package: str,
                    matches: Callable[[Path], bool]) -> dict | None:
    """Where omp's half of a companion comes from: a checkout listed among omp's
    extensions, which the user linked on purpose, else omp's marketplace install."""
    for entry in entries:
        if matches(entry):
            return _copy_at(entry)
    for plugins in plugin_dirs:
        found = _marketplace_copy(plugins, key, package)
        if found is not None:
            return found
    return None


def has_omp_plugin(plugin_dirs: list[Path], entries: list[Path], key: str, package: str,
                   matches: Callable[[Path], bool]) -> bool:
    return (any(matches(entry) for entry in entries)
            or any(_marketplace_copy(plugins, key, package) is not None for plugins in plugin_dirs))


def tag_version(checkout: Path) -> tuple[str, str]:
    """The checkout's latest tag without its `v`, and why it couldn't be read ("" when it could)."""
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0")
    try:
        done = subprocess.run(["git", "-C", str(checkout), "describe", "--tags", "--abbrev=0"],
                              capture_output=True, text=True, timeout=10, check=False, env=env)
    except (OSError, subprocess.SubprocessError) as error:
        return "", f"git: {error}"
    tag = done.stdout.strip()
    if done.returncode != 0 or not tag:
        reason = next((line.strip() for line in done.stderr.splitlines() if line.strip()), "")
        return "", reason or f"git describe exited {done.returncode}"
    return (tag[1:] if tag.startswith("v") else tag), ""


# The omp halves of omp-stretch and omp-compact: marketplace key, package, and the entry file of a checkout.
_OMP_STRETCH = ("omp-stretch@omp-stretch", "omp-stretch",
                lambda path: path.parts[-2:] == ("omp-stretch", "stretch.ts"))
_OMP_COMPACT = ("omp-compact@arksdev", "omp-compact", lambda path: "omp-compact" in path.parts)


def omp_stretch_installed() -> bool:
    """Whether omp's half of omp-stretch is here, the half that has the model write stretches."""
    return has_omp_plugin(omp_plugin_dirs(), omp_extension_entries(omp_agent_dir()), *_OMP_STRETCH)


def installs(plugins: Path | None = None) -> list[dict]:
    """Each companion found here, in COMPANIONS order, with the copy it updates from:
    {"id", "kind", "root", "version", "error"?, "ternLinked", "plugins"?}.

    `kind` "checkout": a git checkout, at the version of its latest tag;
    "marketplace": omp's install (`plugins` is its plugin folder), at the
    version installed_plugins.json records; "tern": only a copy installed in
    Tern's plugin folder, at its plugin.toml's version; "folder": none of
    these, version unknown; "unknown": a file or folder couldn't be read,
    `error` says which. The argument `plugins` is Tern's plugin folder."""
    plugins = tern_plugins_dir() if plugins is None else plugins
    agent_dir = omp_agent_dir()
    omp_dirs = omp_plugin_dirs()
    entries = omp_extension_entries(agent_dir)

    def tern_awui() -> dict | None:
        mobile = agent_dir / "extensions" / "tern-mobile.ts"
        linked = tern_link(plugins, "tern-awui")
        return _copy_at(mobile) if mobile.exists() else _copy_at(linked) if linked else None

    def omp_stretch() -> dict | None:
        linked = tern_link(plugins, "omp-stretch")
        return omp_plugin_copy(omp_dirs, entries, *_OMP_STRETCH) or (_copy_at(linked) if linked else None)

    finders = {"tern-awui": tern_awui, "omp-stretch": omp_stretch,
               "omp-compact": lambda: omp_plugin_copy(omp_dirs, entries, *_OMP_COMPACT)}
    rows = []
    for companion in COMPANIONS:
        name = companion["id"]
        try:
            copy = finders[name]()
            if copy is None and (plugins / name / "plugin.toml").is_file():
                copy = {"kind": "tern", "root": plugins / name,
                        "version": manifest_version(plugins / name / "plugin.toml")}
            if copy is None:
                continue
            if copy["kind"] == "checkout":
                copy["version"], error = tag_version(copy["root"])
                if error:
                    copy["error"] = error
            copy.setdefault("version", "")
            copy["ternLinked"] = tern_link(plugins, name) is not None
        except OSError as error:
            copy = {"kind": "unknown", "root": None, "version": "", "error": str(error), "ternLinked": False}
        rows.append({"id": name, **copy})
    return rows


def statuses() -> list[dict]:
    agent_dir = omp_agent_dir()
    plugins = tern_plugins_dir()
    omp_dirs = omp_plugin_dirs()
    entries = omp_extension_entries(agent_dir)
    found = {
        "tern-awui": {
            "omp extension": (agent_dir / "extensions" / "tern-mobile.ts").exists(),
            "Tern plugin": has_tern_plugin(plugins, "tern-awui"),
        },
        "omp-stretch": {
            "omp plugin": has_omp_plugin(omp_dirs, entries, *_OMP_STRETCH),
            "Tern plugin": has_tern_plugin(plugins, "omp-stretch"),
        },
        "omp-compact": {
            "omp plugin": has_omp_plugin(omp_dirs, entries, *_OMP_COMPACT),
        },
    }
    rows = []
    for companion in COMPANIONS:
        parts = found[companion["id"]]
        missing = [part for part, here in parts.items() if not here]
        status = ("Installed" if not missing else "Not found" if len(missing) == len(parts)
                  else f"{' and '.join(missing)} not found")
        # Installed: the button opens the project; otherwise its install steps.
        url = companion["url"].split("#")[0] if not missing else companion["url"]
        rows.append({**companion, "url": url, "installed": not missing, "status": status})
    return rows


def main() -> int:
    print(json.dumps({"companions": statuses()}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
