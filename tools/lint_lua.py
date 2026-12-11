#!/usr/bin/env python3
"""Pre-release lint for ObservationTimeUnlocker.

Two layers:

1. Policy checks that a Lua VM cannot express: no bundled game binaries, no
   leaked credentials, no decompiler fingerprints, no absolute developer paths,
   version consistency across the mod / installer / changelog, documented
   config keys, and a clean archive layout.
2. A real syntax check of every shipped Lua file through the lupa runtime
   (skipped, not silently passed, when lupa is unavailable).

Exit code 0 means clean; 1 means at least one finding.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
MOD_DIR = REPO_ROOT / "Mod" / "ObservationTimeUnlocker"
SCRIPTS_DIR = MOD_DIR / "Scripts"

# File types that must never enter the repository or the archive.
FORBIDDEN_SUFFIXES = {
    ".dll", ".exe", ".pak", ".ucas", ".utoc", ".sig", ".pdb",
    ".uasset", ".umap", ".bin", ".dmp", ".exe.config",
}

# Legitimate binary assets (the Thunderstore icon); skipped by the text scanners.
BINARY_SUFFIXES = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".ico", ".zip"}

# Credential shapes. The build must never ship a key, even in an example.
SECRET_PATTERNS = (
    r"github_pat_[A-Za-z0-9_]{20,}",
    r"ghp_[A-Za-z0-9]{30,}",
    r"sk-ant-[A-Za-z0-9\-_]{20,}",
    r"sk-proj-[A-Za-z0-9\-_]{20,}",
    r"AKIA[0-9A-Z]{16}",
    r"(?i)fal[_-]?key\s*=\s*['\"]?[A-Za-z0-9]{16,}",
)

# Names produced by decompilers; shipping them suggests copied disassembly.
DECOMPILER_PATTERNS = (r"\bFUN_[0-9a-f]{6,}\b", r"\bDAT_[0-9a-f]{6,}\b", r"\bsub_[0-9a-f]{6,}\b",
                       r"(?i)decompiled with")

# Local developer paths that would leak a machine layout.
ABSOLUTE_PATH_PATTERNS = (r"[A-Za-z]:\\\\?Users\\\\?", r"[A-Za-z]:\\\\?antigravity\\\\?",
                          r"/home/[a-z0-9_]+/")

CONFIG_KEYS = (
    "enabled", "target_wait", "require_private_session",
    "allow_unverified_session", "restore_on_exit", "debug_log",
)

# Player-facing documentation is maintained in every language; maintainer docs
# (HOW-IT-WORKS, TESTING, RELEASING) are Russian only and are not listed here.
USER_DOCS = ("README", "docs/INSTALL", "docs/CONFIG", "docs/LIMITATIONS")
LANGUAGE_SUFFIXES = ("", ".en", ".zh-CN")
README_FILES = tuple(f"README{suffix}.md" for suffix in LANGUAGE_SUFFIXES)


class Findings:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def error(self, message: str) -> None:
        self.errors.append(message)

    def warn(self, message: str) -> None:
        self.warnings.append(message)

    def report(self) -> int:
        for message in self.errors:
            print(f"FAIL {message}")
        for message in self.warnings:
            print(f"WARN {message}")
        print(f"\n{len(self.errors)} error(s), {len(self.warnings)} warning(s)")
        return 1 if self.errors else 0


def mod_version() -> str:
    text = (SCRIPTS_DIR / "main.lua").read_text(encoding="utf-8")
    match = re.search(r'^local VERSION = "([^"]+)"', text, re.MULTILINE)
    return match.group(1) if match else ""


def check_lua_syntax(findings: Findings) -> None:
    try:
        from lupa import LuaRuntime
    except ImportError:
        findings.warn("lupa is not installed; Lua syntax check skipped "
                      "(pip install -r tools/requirements.txt)")
        return

    lua = LuaRuntime()
    for path in sorted(SCRIPTS_DIR.glob("*.lua")) + [REPO_ROOT / "tests" / "spec.lua",
                                                     REPO_ROOT / "tests" / "mock_ue4ss.lua"]:
        if not path.is_file():
            continue
        loaded, err = lua.eval("function(p) local f, e = loadfile(p); return f ~= nil, e end")(str(path))
        if not loaded:
            findings.error(f"Lua syntax error in {path.relative_to(REPO_ROOT)}: {err}")


def check_source_text(findings: Findings) -> None:
    sources = (sorted(MOD_DIR.rglob("*"))
               + sorted((REPO_ROOT / "tests").glob("*.lua"))
               + sorted((REPO_ROOT / "packaging").rglob("*")))
    for path in sources:
        if not path.is_file():
            continue
        relative = path.relative_to(REPO_ROOT)
        if path.suffix in FORBIDDEN_SUFFIXES:
            findings.error(f"forbidden file type in the mod tree: {relative}")
        if path.suffix.lower() in BINARY_SUFFIXES:
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            findings.error(f"not valid UTF-8: {relative}")
            continue

        for pattern in SECRET_PATTERNS:
            if re.search(pattern, text):
                findings.error(f"possible credential in {relative} (pattern {pattern})")
        for pattern in DECOMPILER_PATTERNS:
            if re.search(pattern, text):
                findings.error(f"decompiler fingerprint in {relative} (pattern {pattern})")
        for pattern in ABSOLUTE_PATH_PATTERNS:
            if re.search(pattern, text):
                findings.error(f"absolute developer path in {relative} (pattern {pattern})")

        if path.suffix == ".lua" or path.suffix == ".md":
            if "\t" in text:
                findings.warn(f"tab character in {relative}")
            trailing = [i + 1 for i, line in enumerate(text.splitlines()) if line != line.rstrip()]
            if trailing:
                findings.warn(f"trailing whitespace in {relative}: lines {trailing[:5]}")
            if not text.endswith("\n"):
                findings.warn(f"no trailing newline in {relative}")


def check_mod_tree(findings: Findings) -> None:
    expected = {
        "enabled.txt",
        "Scripts/main.lua",
        "Scripts/config.lua",
        "Scripts/config_defaults.lua",
        "Scripts/otu_session.lua",
    }
    present = {str(p.relative_to(MOD_DIR)).replace("\\", "/") for p in MOD_DIR.rglob("*") if p.is_file()}
    for missing in sorted(expected - present):
        findings.error(f"missing mod file: {missing}")
    for extra in sorted(present - expected):
        findings.warn(f"unexpected file in the mod tree (not packaged): {extra}")

    marker = MOD_DIR / "enabled.txt"
    if marker.is_file() and marker.read_bytes().strip():
        findings.error("enabled.txt must be an empty marker file")


def check_log_prefix(findings: Findings) -> None:
    for path in [SCRIPTS_DIR / "main.lua", SCRIPTS_DIR / "otu_session.lua"]:
        text = path.read_text(encoding="utf-8")
        # Only the two helpers may call print directly, and both use the tag.
        for match in re.finditer(r"print\(", text):
            window = text[match.start(): match.start() + 120]
            if "[ObservationTimeUnlocker" not in window:
                findings.warn(f"print() without the mod tag in {path.name}")
                break


def check_versions(findings: Findings) -> None:
    version = mod_version()
    if not version:
        findings.error("cannot read VERSION from Scripts/main.lua")
        return

    changelog = REPO_ROOT / "CHANGELOG.md"
    if changelog.is_file():
        if f"## [{version}]" not in changelog.read_text(encoding="utf-8"):
            findings.error(f"CHANGELOG.md has no '## [{version}]' section")
    else:
        findings.error("CHANGELOG.md is missing")

    installer = REPO_ROOT / "Install-ObservationTimeUnlocker.ps1"
    if installer.is_file():
        text = installer.read_text(encoding="utf-8")
        match = re.search(r'\$ModVersion\s*=\s*"([^"]+)"', text)
        if not match:
            findings.warn("installer has no $ModVersion to compare")
        elif match.group(1) != version:
            findings.error(f"installer version {match.group(1)} != main.lua {version}")

    instructions = REPO_ROOT / "packaging" / "INSTALL.txt"
    if not instructions.is_file():
        findings.error("packaging/INSTALL.txt is missing; the release archive would ship no instructions")
    else:
        text = instructions.read_text(encoding="utf-8")
        if f"v{version}" not in text:
            findings.error(f"packaging/INSTALL.txt does not mention v{version}")
        if "ObservationTimeUnlocker : 1" not in text:
            findings.error("packaging/INSTALL.txt does not tell the user the mods.txt line")

    defaults = (SCRIPTS_DIR / "config_defaults.lua").read_text(encoding="utf-8")
    for key in CONFIG_KEYS:
        if not re.search(rf"^\s*{key}\s*=", defaults, re.MULTILINE):
            findings.error(f"config_defaults.lua is missing key '{key}'")
        config_doc = REPO_ROOT / "docs" / "CONFIG.md"
        if config_doc.is_file() and f"`{key}`" not in config_doc.read_text(encoding="utf-8"):
            findings.error(f"docs/CONFIG.md does not document '{key}'")
    for key in re.findall(r"^\s*([a-z_]+)\s*=", defaults, re.MULTILINE):
        if key not in CONFIG_KEYS:
            findings.warn(f"config key '{key}' is not covered by the lint allowlist")


def check_docs(findings: Findings) -> None:
    required = ["README.md", "README.en.md", "LICENSE", "CHANGELOG.md", "SECURITY.md",
                "THIRD_PARTY.md", "docs/INSTALL.md", "docs/CONFIG.md", "docs/HOW-IT-WORKS.md",
                "docs/LIMITATIONS.md", "docs/TESTING.md", "docs/RELEASING.md",
                "docs/THUNDERSTORE.md"]
    for relative in required:
        if not (REPO_ROOT / relative).is_file():
            findings.error(f"missing document: {relative}")

    readme = REPO_ROOT / "README.md"
    if readme.is_file():
        text = readme.read_text(encoding="utf-8")
        for needle in ("UE4SS", "mods.txt", "AI", "v" + mod_version()):
            if needle not in text:
                findings.warn(f"README.md does not mention '{needle}'")

    license_file = REPO_ROOT / "LICENSE"
    if license_file.is_file():
        text = license_file.read_text(encoding="utf-8")
        if "MIT License" not in text:
            findings.error("LICENSE is not the expected MIT text")


def _github_slug(heading: str) -> str:
    """Approximate GitHub's heading anchors (Cyrillic kept, punctuation dropped)."""
    text = heading.strip().lower()
    text = re.sub(r"[^\w\s\-а-яё]", "", text)
    return text.replace(" ", "-")


def check_markdown_links(findings: Findings) -> None:
    documents = [path for path in REPO_ROOT.rglob("*.md")
                 if ".git" not in path.parts and "dist" not in path.parts]
    anchors = {
        path.resolve(): {_github_slug(match.group(1))
                         for match in re.finditer(r"^#{1,6}\s+(.+)$", path.read_text(encoding="utf-8"),
                                                  re.MULTILINE)}
        for path in documents
    }
    for path in documents:
        text = path.read_text(encoding="utf-8")
        for match in re.finditer(r"\[[^\]]*\]\(([^)]+)\)", text):
            target = match.group(1).strip()
            if target.startswith(("http://", "https://", "mailto:")):
                continue
            relative, _, anchor = target.partition("#")
            destination = (path.parent / relative).resolve() if relative else path.resolve()
            if not destination.exists():
                findings.error(f"broken link in {path.relative_to(REPO_ROOT)}: {target} (no such file)")
                continue
            if anchor and destination in anchors and anchor not in anchors[destination]:
                findings.error(f"broken anchor in {path.relative_to(REPO_ROOT)}: {target}")


def check_translations(findings: Findings) -> None:
    """Every player-facing document exists in RU/EN/ZH and cross-links the others."""
    version = mod_version()

    for base in USER_DOCS:
        for suffix in LANGUAGE_SUFFIXES:
            relative = f"{base}{suffix}.md"
            if not (REPO_ROOT / relative).is_file():
                findings.error(f"missing translation: {relative}")

    for name in README_FILES:
        path = REPO_ROOT / name
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8")
        for other in README_FILES:
            if other != name and f"]({other})" not in text:
                findings.error(f"{name} has no language link to {other}")
        if f"v{version}" not in text:
            findings.error(f"{name} does not mention v{version}")

    for suffix in LANGUAGE_SUFFIXES:
        config_doc = REPO_ROOT / f"docs/CONFIG{suffix}.md"
        if not config_doc.is_file():
            continue
        text = config_doc.read_text(encoding="utf-8")
        for key in CONFIG_KEYS:
            if f"`{key}`" not in text:
                findings.error(f"docs/CONFIG{suffix}.md does not document '{key}'")

    for base in USER_DOCS:
        for suffix in LANGUAGE_SUFFIXES:
            path = REPO_ROOT / f"{base}{suffix}.md"
            if not path.is_file():
                continue
            text = path.read_text(encoding="utf-8")
            for other in LANGUAGE_SUFFIXES:
                if other == suffix:
                    continue
                sibling = f"{base.rsplit('/', 1)[-1]}{other}.md"
                if f"]({sibling})" not in text:
                    findings.error(
                        f"{path.relative_to(REPO_ROOT)} has no language switch link to {sibling}"
                    )


def check_thunderstore(findings: Findings) -> None:
    """The Thunderstore package must stay publishable."""
    import json
    import struct

    package_dir = REPO_ROOT / "packaging" / "thunderstore"
    version = mod_version()
    manifest_path = package_dir / "manifest.json"
    if not manifest_path.is_file():
        findings.error("packaging/thunderstore/manifest.json is missing")
    else:
        try:
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            findings.error(f"thunderstore manifest is not valid JSON: {exc}")
            manifest = None
        if isinstance(manifest, dict):
            if manifest.get("name") != "ObservationTimeUnlocker":
                findings.error("thunderstore manifest name must be ObservationTimeUnlocker")
            if manifest.get("version_number") != version:
                findings.error(
                    f"thunderstore manifest version {manifest.get('version_number')} != main.lua {version}"
                )
            description = manifest.get("description", "")
            if not isinstance(description, str) or not 1 <= len(description) <= 250:
                findings.error("thunderstore manifest description must be 1-250 characters")
            website = manifest.get("website_url", "")
            if website and not str(website).startswith("https://"):
                findings.error("thunderstore manifest website_url must start with https://")
            dependencies = manifest.get("dependencies") or []
            if not isinstance(dependencies, list) or not dependencies:
                findings.error("thunderstore manifest needs at least one dependency")
            else:
                for dependency in dependencies:
                    if not re.fullmatch(r"[A-Za-z0-9_]+-[A-Za-z0-9_]+-\d+\.\d+\.\d+", str(dependency)):
                        findings.error(f"thunderstore dependency {dependency!r} is not Namespace-Name-1.2.3")
                if not any(str(d).startswith("Thunderstore-MecchaChameleon_UE4SS-") for d in dependencies):
                    findings.error("thunderstore dependencies must include the MecchaChameleon_UE4SS loader")

    icon = package_dir / "icon.png"
    if not icon.is_file():
        findings.error("packaging/thunderstore/icon.png is missing (Thunderstore requires 256x256)")
    else:
        data = icon.read_bytes()
        if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
            findings.error("packaging/thunderstore/icon.png is not a PNG")
        else:
            width, height = struct.unpack(">II", data[16:24])
            if (width, height) != (256, 256):
                findings.error(f"icon.png is {width}x{height}; Thunderstore requires 256x256")

    readme = package_dir / "README.md"
    if not readme.is_file():
        findings.error("packaging/thunderstore/README.md is missing")
    else:
        text = readme.read_text(encoding="utf-8")
        if "MecchaChameleon_UE4SS" not in text:
            findings.warn("thunderstore README does not name the loader dependency")
        if "mods.txt" not in text:
            findings.warn("thunderstore README has no manual install path (mods.txt)")

    allowed = {"manifest.json", "README.md", "icon.png"}
    present = {path.name for path in package_dir.iterdir() if path.is_file()}
    for extra in sorted(present - allowed):
        findings.error(
            f"packaging/thunderstore/{extra} is not shipped; the package must stay minimal"
        )
    for missing in sorted(allowed - present):
        findings.error(f"packaging/thunderstore/{missing} is missing")

    if not (REPO_ROOT / "docs" / "THUNDERSTORE.md").is_file():
        findings.error("docs/THUNDERSTORE.md is missing")


def main() -> int:
    findings = Findings()
    check_mod_tree(findings)
    check_source_text(findings)
    check_lua_syntax(findings)
    check_log_prefix(findings)
    check_versions(findings)
    check_docs(findings)
    check_markdown_links(findings)
    check_translations(findings)
    check_thunderstore(findings)
    return findings.report()


if __name__ == "__main__":
    sys.exit(main())
