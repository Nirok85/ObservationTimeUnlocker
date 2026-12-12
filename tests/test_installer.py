#!/usr/bin/env python3
"""Smoke tests for Install-ObservationTimeUnlocker.ps1 (AUDIT OTU-20).

Every scenario builds a fake MECCHA CHAMELEON tree and a fake checkout in a
temporary directory, and always passes -GameDir, so a real Steam installation is
never discovered or touched. The installer is executed with Windows PowerShell
5.1 (powershell.exe), the version the script declares support for.

    python tests/test_installer.py

The process exits 0 when every scenario passes and 1 otherwise. Each scenario
prints one PASS/FAIL line and the last line is "<n> passed, <m> failed".

The rollback scenario (j) injects a deterministic failure: mods.txt is marked
read-only after the old installation and its mods.txt backup are in place, which
lets the installer get all the way through the staging and folder swap and then
fail on the mods.txt write. Everything before the mods.txt edit must be undone.
"""

from __future__ import annotations

import contextlib
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
INSTALLER = REPO_ROOT / "Install-ObservationTimeUnlocker.ps1"
MOD_SOURCE = REPO_ROOT / "Mod" / "ObservationTimeUnlocker"
MOD_NAME = "ObservationTimeUnlocker"
GAME_EXE = "PenguinHotel-Win64-Shipping.exe"
POWERSHELL = "powershell.exe"
TIMEOUT = 120

ENTRY_PATTERN = re.compile(r"^\s*" + re.escape(MOD_NAME) + r"\s*:\s*(-?\d+)\s*$", re.MULTILINE)


class ScenarioFailure(Exception):
    """A test assertion failed; the scenario is reported as FAIL."""


def expect(condition, message):
    if not condition:
        raise ScenarioFailure(message)


# ---------------------------------------------------------------------------
# harness
# ---------------------------------------------------------------------------

RUNS = []


@contextlib.contextmanager
def temporary_directory():
    root = Path(tempfile.mkdtemp(prefix="otu-it-"))
    try:
        yield root
    finally:
        make_writable(root)
        shutil.rmtree(root, ignore_errors=True)


def make_writable(root):
    """Clear read-only attributes so TemporaryDirectory cleanup cannot fail."""
    for directory, _dirnames, filenames in os.walk(root):
        for name in filenames:
            try:
                os.chmod(os.path.join(directory, name), stat.S_IWRITE)
            except OSError:
                pass


def run_installer(workspace, *arguments):
    """Run the checkout copy of the installer, isolated to the fake game tree."""
    script = workspace / INSTALLER.name
    command = [
        POWERSHELL,
        "-NoProfile",
        "-NonInteractive",
        "-ExecutionPolicy", "Bypass",
        "-File", str(script),
        *[str(argument) for argument in arguments],
    ]
    completed = subprocess.run(
        command,
        capture_output=True,
        text=True,
        errors="replace",
        timeout=TIMEOUT,
        cwd=str(REPO_ROOT),
    )
    RUNS.append(completed)
    return completed


def combined_output(completed):
    return (completed.stdout or "") + (completed.stderr or "")


def print_runs():
    for index, completed in enumerate(RUNS, 1):
        print(f"----- installer run {index}: exit {completed.returncode} -----")
        print("stdout:")
        print(completed.stdout.rstrip("\n"))
        if (completed.stderr or "").strip():
            print("stderr:")
            print(completed.stderr.rstrip("\n"))


# ---------------------------------------------------------------------------
# fixtures
# ---------------------------------------------------------------------------


def make_workspace(temporary):
    """A fake checkout: the installer plus a full copy of the repository Mod tree."""
    expect(MOD_SOURCE.is_dir(), f"missing mod source tree: {MOD_SOURCE}")
    workspace = temporary / "w"
    (workspace / "Mod").mkdir(parents=True)
    shutil.copy2(INSTALLER, workspace / INSTALLER.name)
    source = workspace / "Mod" / MOD_NAME
    shutil.copytree(MOD_SOURCE, source)
    return workspace, source


def set_enabled_marker(source, present):
    """Add or remove the archive's enabled.txt marker in the fake source tree."""
    marker = source / "enabled.txt"
    if present:
        marker.write_bytes(b"\n")
    elif marker.exists():
        marker.unlink()


def write_mods_txt(mods_dir, entries):
    lines = list(entries) + ["", "; Built-in keybinds, do not move up!", "Keybinds : 1"]
    (mods_dir / "mods.txt").write_bytes(("\r\n".join(lines) + "\r\n").encode("utf-8"))


def make_game(temporary, *, layout="ue4ss", exe=True, ue4ss_dll=True, proxy=True,
              mods_txt=True, entries=("WhistleMinimap : 1",)):
    """Build a fake game install and return (game_root, mods_dir)."""
    game = temporary / "g"
    win64 = game / "Chameleon" / "Binaries" / "Win64"
    win64.mkdir(parents=True)
    if exe:
        (win64 / GAME_EXE).write_bytes(b"MZ fake game executable\r\n")
    if proxy:
        (win64 / "dwmapi.dll").write_bytes(b"fake loader proxy\r\n")
    if layout == "ue4ss":
        ue4ss = win64 / "ue4ss"
        ue4ss.mkdir()
        if ue4ss_dll:
            (ue4ss / "UE4SS.dll").write_bytes(b"fake UE4SS.dll\r\n")
        mods = ue4ss / "Mods"
    elif layout == "win64":
        if ue4ss_dll:
            (win64 / "UE4SS.dll").write_bytes(b"fake UE4SS.dll\r\n")
        mods = win64 / "Mods"
    else:
        raise AssertionError(f"unknown layout {layout!r}")
    mods.mkdir()
    if mods_txt:
        write_mods_txt(mods, entries)
    return game, mods


def other_mods_folder(game, layout):
    """The supported Mods folder that make_game() did not create."""
    win64 = game / "Chameleon" / "Binaries" / "Win64"
    return win64 / "Mods" if layout == "ue4ss" else win64 / "ue4ss" / "Mods"


def install_copy(destination, source, config=None):
    """Copy the mod tree to a destination, optionally with a custom config.lua."""
    shutil.copytree(source, destination)
    if config is not None:
        (destination / "Scripts" / "config.lua").write_bytes(config)
    return destination


def snapshot_tree(root):
    """Map every relative file path under root to its exact bytes."""
    return {
        str(path.relative_to(root)): path.read_bytes()
        for path in sorted(root.rglob("*"))
        if path.is_file()
    }


def transaction_leftovers(mods_dir):
    """Transaction folders/files the installer must not leave next to the mod."""
    return sorted(path.name for path in mods_dir.iterdir() if path.name.startswith(f".{MOD_NAME}."))


def mods_entry_values(mods_dir):
    text = (mods_dir / "mods.txt").read_text(encoding="utf-8")
    return [int(match.group(1)) for match in ENTRY_PATTERN.finditer(text)]


def expect_single_mods_entry(mods_dir, value):
    values = mods_entry_values(mods_dir)
    expect(
        values == [value],
        f"mods.txt should contain exactly one '{MOD_NAME} : {value}', found {values}",
    )


# ---------------------------------------------------------------------------
# scenarios
# ---------------------------------------------------------------------------


def scenario_parse(temporary):
    """a. The script parses under Windows PowerShell 5.1 and is CRLF/no-BOM."""
    data = INSTALLER.read_bytes()
    expect(not data.startswith(b"\xef\xbb\xbf"), "installer must not start with a UTF-8 BOM")
    expect(b'$ModVersion = "1.0.1"' in data, "installer should be release version 1.0.1")
    expect(b"\r\n" in data, "installer should use CRLF line endings")
    bare_lf = data.replace(b"\r\n", b"").count(b"\n")
    expect(bare_lf == 0, f"installer has {bare_lf} line ending(s) that are not CRLF")

    path = str(INSTALLER).replace("'", "''")
    command = "\r\n".join([
        "$tokens = $null",
        "$errors = $null",
        f"[void][System.Management.Automation.Language.Parser]::ParseFile('{path}', [ref]$tokens, [ref]$errors)",
        "if ($null -ne $errors -and $errors.Count -gt 0) {",
        "    $errors | ForEach-Object { Write-Output ('PARSE ERROR ' + $_.Extent.StartLineNumber + ': ' + $_.Message) }",
        "    exit 1",
        "}",
        "Write-Output 'parse ok'",
    ])
    completed = subprocess.run(
        [POWERSHELL, "-NoProfile", "-NonInteractive", "-Command", command],
        capture_output=True,
        text=True,
        errors="replace",
        timeout=TIMEOUT,
    )
    expect(
        completed.returncode == 0 and "parse ok" in completed.stdout,
        f"PowerShell 5.1 parser rejected the script: {combined_output(completed)}",
    )


def scenario_fresh_install(temporary):
    """b. A fresh install lands the three Scripts files and enables mods.txt."""
    workspace, source = make_workspace(temporary)
    set_enabled_marker(source, False)  # the installer must not require it
    game, mods = make_game(temporary)
    mods_before = (mods / "mods.txt").read_bytes()

    completed = run_installer(workspace, "-GameDir", game)
    expect(completed.returncode == 0, f"installer exited {completed.returncode}")

    target = mods / MOD_NAME
    expect(target.is_dir(), f"installed folder missing: {target}")
    for relative in ("Scripts/main.lua", "Scripts/otu_session.lua", "Scripts/config_defaults.lua"):
        installed = target / relative
        expect(installed.is_file(), f"installed tree is missing {relative}")
        expect(
            installed.read_bytes() == (source / relative).read_bytes(),
            f"{relative} was not copied from the source",
        )
    expect(not (target / "enabled.txt").exists(), "enabled.txt must not be installed (OTU-06)")
    expect_single_mods_entry(mods, 1)

    mods_backup = mods / f"mods.txt.{MOD_NAME}.bak"
    expect(mods_backup.is_file(), "the first mods.txt backup was not created")
    expect(
        mods_backup.read_bytes() == mods_before,
        "the mods.txt backup is not a copy of the file from before the edit",
    )
    leftovers = transaction_leftovers(mods)
    expect(not leftovers, f"transaction folders left behind: {leftovers}")


def scenario_update_preserves_config(temporary):
    """c. Update keeps config.lua byte for byte and removes a stale enabled.txt."""
    workspace, source = make_workspace(temporary)
    set_enabled_marker(source, True)
    game, mods = make_game(temporary, entries=("WhistleMinimap : 1", f"{MOD_NAME} : 1"))

    target = mods / MOD_NAME
    (target / "Scripts").mkdir(parents=True)
    (target / "Scripts" / "main.lua").write_bytes(b"OLD MAIN\r\n")
    (target / "Scripts" / "config_defaults.lua").write_bytes(b"OLD DEFAULTS\r\n")
    (target / "Scripts" / "otu_session.lua").write_bytes(b"OLD SESSION\r\n")
    custom_config = b"-- user settings\r\ntarget_wait = 0.25\r\ndebug_log = true\r\n"
    (target / "Scripts" / "config.lua").write_bytes(custom_config)
    (target / "enabled.txt").write_bytes(b"\n")

    completed = run_installer(workspace, "-GameDir", game)
    expect(completed.returncode == 0, f"installer exited {completed.returncode}")

    expect(
        (target / "Scripts" / "config.lua").read_bytes() == custom_config,
        "a custom Scripts\\config.lua was not preserved byte for byte",
    )
    expect(
        (target / "Scripts" / "main.lua").read_bytes() == (source / "Scripts" / "main.lua").read_bytes(),
        "the update did not install the new main.lua",
    )
    expect(not (target / "enabled.txt").exists(), "a stale enabled.txt survived the update")
    expect_single_mods_entry(mods, 1)
    leftovers = transaction_leftovers(mods)
    expect(not leftovers, f"transaction folders left behind: {leftovers}")


def scenario_incomplete_source(temporary):
    """d. A source tree missing otu_session.lua fails before touching anything."""
    workspace, source = make_workspace(temporary)
    (source / "Scripts" / "otu_session.lua").unlink()
    game, mods = make_game(temporary, entries=(f"{MOD_NAME} : 1",))

    target = mods / MOD_NAME
    (target / "Scripts").mkdir(parents=True)
    (target / "Scripts" / "main.lua").write_bytes(b"OLD MAIN\r\n")
    (target / "Scripts" / "config.lua").write_bytes(b"OLD CONFIG\r\n")
    before_tree = snapshot_tree(target)
    before_mods = (mods / "mods.txt").read_bytes()

    completed = run_installer(workspace, "-GameDir", game)
    output = combined_output(completed).lower()
    expect(completed.returncode != 0, "installer should fail when the source tree is incomplete")
    expect("otu_session" in output, f"error should name the missing file; output:\n{combined_output(completed)}")
    expect(snapshot_tree(target) == before_tree, "the existing installation changed after a preflight failure")
    expect((mods / "mods.txt").read_bytes() == before_mods, "mods.txt changed after a preflight failure")
    leftovers = transaction_leftovers(mods)
    expect(not leftovers, f"transaction folders created before the failure: {leftovers}")


def scenario_missing_game_exe(temporary):
    """e. A missing game executable fails before mutation."""
    workspace, _source = make_workspace(temporary)
    game, mods = make_game(temporary, exe=False)
    before_mods = (mods / "mods.txt").read_bytes()

    completed = run_installer(workspace, "-GameDir", game)
    expect(completed.returncode != 0, "installer should fail when the game executable is missing")
    expect(
        "executable" in combined_output(completed).lower(),
        f"error should mention the game executable; output:\n{combined_output(completed)}",
    )
    expect(not (mods / MOD_NAME).exists(), "installer created the mod folder despite a failed preflight")
    expect((mods / "mods.txt").read_bytes() == before_mods, "mods.txt changed after a preflight failure")
    expect(not transaction_leftovers(mods), "transaction folders were created despite a failed preflight")


def scenario_missing_loader_proxy(temporary):
    """f. A missing loader proxy is a hard preflight error (OTU-15)."""
    workspace, _source = make_workspace(temporary)
    game, mods = make_game(temporary, proxy=False)

    completed = run_installer(workspace, "-GameDir", game)
    expect(completed.returncode != 0, "installer should fail when the loader proxy is missing")
    expect(
        "proxy" in combined_output(completed).lower(),
        f"error should mention the loader proxy; output:\n{combined_output(completed)}",
    )
    expect(not (mods / MOD_NAME).exists(), "installer created the mod folder despite a failed preflight")


def scenario_missing_ue4ss(temporary):
    """g. A missing UE4SS.dll is a hard preflight error."""
    workspace, _source = make_workspace(temporary)
    game, mods = make_game(temporary, ue4ss_dll=False)

    completed = run_installer(workspace, "-GameDir", game)
    expect(completed.returncode != 0, "installer should fail when UE4SS.dll is missing")
    expect(
        "ue4ss" in combined_output(completed).lower(),
        f"error should mention UE4SS; output:\n{combined_output(completed)}",
    )
    expect(not (mods / MOD_NAME).exists(), "installer created the mod folder despite a failed preflight")


def scenario_alternate_layout(temporary):
    """h. The <Win64>\\Mods layout is detected and installed into."""
    workspace, source = make_workspace(temporary)
    set_enabled_marker(source, False)
    game, mods = make_game(temporary, layout="win64")
    win64 = game / "Chameleon" / "Binaries" / "Win64"
    expect(not (win64 / "ue4ss").exists(), "the fixture should not contain a ue4ss folder")

    completed = run_installer(workspace, "-GameDir", game)
    expect(completed.returncode == 0, f"installer exited {completed.returncode}")

    target = mods / MOD_NAME
    expect(target.is_dir(), f"alternate-layout install missing: {target}")
    expect((target / "Scripts" / "main.lua").is_file(), "main.lua missing in the alternate layout")
    expect_single_mods_entry(mods, 1)


def scenario_repeated_install(temporary):
    """i. Two installs in a row leave exactly one stable mods.txt entry."""
    workspace, source = make_workspace(temporary)
    set_enabled_marker(source, False)
    game, mods = make_game(temporary, entries=("WhistleMinimap : 1", "SizeScoreMod : 1"))
    original_mods = (mods / "mods.txt").read_bytes()
    mods_backup = mods / f"mods.txt.{MOD_NAME}.bak"

    first = run_installer(workspace, "-GameDir", game)
    expect(first.returncode == 0, f"first install exited {first.returncode}")
    expect_single_mods_entry(mods, 1)
    after_first = (mods / "mods.txt").read_bytes()
    expect(mods_backup.is_file(), "the first mods.txt backup was not created")
    expect(mods_backup.read_bytes() == original_mods, "the mods.txt backup is not the pre-install file")

    second = run_installer(workspace, "-GameDir", game)
    expect(second.returncode == 0, f"second install exited {second.returncode}")
    expect_single_mods_entry(mods, 1)
    after_second = (mods / "mods.txt").read_bytes()
    expect(after_second == after_first, "mods.txt grew or changed between two identical installs")
    expect(
        mods_backup.read_bytes() == original_mods,
        "the first mods.txt backup was overwritten by a later install",
    )

    text = (mods / "mods.txt").read_text(encoding="utf-8")
    expect("WhistleMinimap : 1" in text, "another mod's mods.txt entry was lost")
    expect("SizeScoreMod : 1" in text, "another mod's mods.txt entry was lost")
    expect("Built-in keybinds" in text, "the built-in keybinds comment was removed")
    expect("Keybinds : 1" in text, "the built-in keybinds entry was removed")


def scenario_rollback(temporary):
    """j. A failed mods.txt edit rolls the folder, config and mods.txt back."""
    workspace, source = make_workspace(temporary)
    set_enabled_marker(source, True)
    game, mods = make_game(temporary, entries=("WhistleMinimap : 1", f"{MOD_NAME} : 1"))

    target = mods / MOD_NAME
    (target / "Scripts").mkdir(parents=True)
    (target / "Scripts" / "main.lua").write_bytes(b"OLD MAIN\r\n")
    (target / "Scripts" / "otu_session.lua").write_bytes(b"OLD SESSION\r\n")
    (target / "Scripts" / "config_defaults.lua").write_bytes(b"OLD DEFAULTS\r\n")
    (target / "Scripts" / "extra-notes.txt").write_bytes(b"keep me\r\n")
    custom_config = b"-- rollback test\r\ntarget_wait = 0.5\r\n"
    (target / "Scripts" / "config.lua").write_bytes(custom_config)
    before_tree = snapshot_tree(target)
    before_mods = (mods / "mods.txt").read_bytes()
    expect_single_mods_entry(mods, 1)

    # Deterministic injection: a read-only mods.txt lets every earlier step
    # succeed (config backup, staging, folder swap, config restore) and makes
    # only the mods.txt write fail, after the previous installation has been
    # moved aside.
    mods_txt = mods / "mods.txt"
    os.chmod(mods_txt, stat.S_IREAD)
    try:
        completed = run_installer(workspace, "-GameDir", game)
    finally:
        os.chmod(mods_txt, stat.S_IWRITE)

    output = combined_output(completed).lower()
    expect(completed.returncode != 0, "installer should fail when mods.txt cannot be written")
    expect("installation failed" in output, f"no failure was reported; output:\n{combined_output(completed)}")
    expect(
        "restored the previous installation" in output,
        f"the rollback was not reported; output:\n{combined_output(completed)}",
    )
    expect(
        snapshot_tree(target) == before_tree,
        "the previous installation was not left intact after the failed update",
    )
    expect(
        (mods / "mods.txt").read_bytes() == before_mods,
        "mods.txt was not restored after the failed update",
    )
    expect_single_mods_entry(mods, 1)
    leftovers = transaction_leftovers(mods)
    expect(not leftovers, f"transaction folders left behind after rollback: {leftovers}")


def scenario_uninstall(temporary):
    """k. Uninstall removes the folder, keeps the config and disables mods.txt."""
    workspace, source = make_workspace(temporary)
    set_enabled_marker(source, False)
    game, mods = make_game(temporary, entries=("WhistleMinimap : 1",))

    install = run_installer(workspace, "-GameDir", game)
    expect(install.returncode == 0, f"install before uninstall exited {install.returncode}")
    target = mods / MOD_NAME
    expect(target.is_dir(), "install before uninstall did not create the mod folder")

    custom_config = b"-- custom uninstall test\r\ntarget_wait = 0.5\r\n"
    (target / "Scripts" / "config.lua").write_bytes(custom_config)

    stale_staging = mods / f".{MOD_NAME}.staging.424242"
    stale_staging.mkdir()
    (stale_staging / "leftover.txt").write_bytes(b"stale\r\n")
    stale_backup = mods / f".{MOD_NAME}.backup.20200101-000000000"
    stale_backup.mkdir()
    (stale_backup / "leftover.txt").write_bytes(b"stale\r\n")

    completed = run_installer(workspace, "-Uninstall", "-GameDir", game)
    output = combined_output(completed).lower()
    expect(completed.returncode == 0, f"uninstall exited {completed.returncode}")

    expect(not target.exists(), "uninstall left the mod folder in place")
    config_backup = mods / f"{MOD_NAME}.config.lua.bak"
    expect(config_backup.is_file(), "uninstall did not keep a config backup")
    expect(
        config_backup.read_bytes() == custom_config,
        "the kept config backup does not match the user's config",
    )
    expect_single_mods_entry(mods, 0)
    expect(
        (mods / f"mods.txt.{MOD_NAME}.bak").is_file(),
        "uninstall removed the mods.txt backup that the install created",
    )
    expect(not stale_staging.exists(), "uninstall did not remove a stale staging folder")
    expect(not stale_backup.exists(), "uninstall did not remove a stale backup folder")
    expect("stale transaction folder" in output, "uninstall did not report the stale transaction folders")
    expect(
        "observationtimeunlocker removed from" in output,
        f"the summary does not say what was removed; output:\n{combined_output(completed)}",
    )
    expect(
        "disabled" in output,
        f"the summary does not mention the disabled mods.txt entry; output:\n{combined_output(completed)}",
    )
    leftovers = transaction_leftovers(mods)
    expect(not leftovers, f"transaction folders left behind after uninstall: {leftovers}")


def scenario_uninstall_actual_folder(temporary):
    """l. -Uninstall acts on the folder holding the mod, not the first mods.txt (FIX-02)."""
    workspace, source = make_workspace(temporary)
    set_enabled_marker(source, False)
    game, priority = make_game(temporary, layout="ue4ss", entries=("WhistleMinimap : 1",))
    second = other_mods_folder(game, "ue4ss")
    second.mkdir(parents=True)
    write_mods_txt(second, ("SizeScoreMod : 1", f"{MOD_NAME} : 1"))
    custom_config = b"-- two-folder uninstall\r\ntarget_wait = 0.25\r\n"
    install_copy(second / MOD_NAME, source, custom_config)
    priority_before = (priority / "mods.txt").read_bytes()
    second_before = (second / "mods.txt").read_bytes()

    completed = run_installer(workspace, "-Uninstall", "-GameDir", game)
    expect(
        completed.returncode == 0,
        f"uninstall exited {completed.returncode}:\n{combined_output(completed)}",
    )

    expect(
        not (second / MOD_NAME).exists(),
        "the mod folder was not removed from the folder that actually had it",
    )
    expect(
        (priority / "mods.txt").read_bytes() == priority_before,
        "the mods.txt of the folder without the mod was changed",
    )
    expect(
        (second / "mods.txt").read_bytes() != second_before,
        "the mods.txt of the folder with the mod was not updated",
    )
    expect_single_mods_entry(second, 0)
    backup = second / f"{MOD_NAME}.config.lua.bak"
    expect(backup.is_file(), "the config backup was not created next to the actual mod folder")
    expect(
        backup.read_bytes() == custom_config,
        "the config backup does not match the user's config",
    )
    output = combined_output(completed).lower()
    expect(
        str(second).lower() in output,
        f"the summary does not name the folder it changed; output:\n{combined_output(completed)}",
    )


def scenario_uninstall_priority_folder(temporary):
    """m. Reverse arrangement: the other folder's mods.txt stays byte-identical."""
    workspace, source = make_workspace(temporary)
    set_enabled_marker(source, False)
    game, priority = make_game(
        temporary, layout="ue4ss", entries=("WhistleMinimap : 1", f"{MOD_NAME} : 1")
    )
    second = other_mods_folder(game, "ue4ss")
    second.mkdir(parents=True)
    write_mods_txt(second, ("SizeScoreMod : 1",))
    custom_config = b"-- priority-folder uninstall\r\ntarget_wait = 0.5\r\n"
    install_copy(priority / MOD_NAME, source, custom_config)
    second_before = (second / "mods.txt").read_bytes()

    completed = run_installer(workspace, "-Uninstall", "-GameDir", game)
    expect(
        completed.returncode == 0,
        f"uninstall exited {completed.returncode}:\n{combined_output(completed)}",
    )

    expect(not (priority / MOD_NAME).exists(), "the mod folder was not removed")
    expect_single_mods_entry(priority, 0)
    expect(
        (second / "mods.txt").read_bytes() == second_before,
        "the mods.txt of the folder without the mod was changed",
    )
    backup = priority / f"{MOD_NAME}.config.lua.bak"
    expect(backup.is_file(), "the config backup was not created next to the actual mod folder")
    expect(backup.read_bytes() == custom_config, "the config backup does not match the user's config")


def scenario_uninstall_ambiguous(temporary):
    """n. Two installed copies stop uninstall; -ModsDir resolves it (FIX-02)."""
    workspace, source = make_workspace(temporary)
    set_enabled_marker(source, False)
    game, priority = make_game(
        temporary, layout="ue4ss", entries=("WhistleMinimap : 1", f"{MOD_NAME} : 1")
    )
    second = other_mods_folder(game, "ue4ss")
    second.mkdir(parents=True)
    write_mods_txt(second, ("SizeScoreMod : 1", f"{MOD_NAME} : 1"))
    install_copy(priority / MOD_NAME, source, b"-- priority copy\r\n")
    install_copy(second / MOD_NAME, source, b"-- second copy\r\n")
    priority_tree = snapshot_tree(priority / MOD_NAME)
    second_tree = snapshot_tree(second / MOD_NAME)
    priority_mods = (priority / "mods.txt").read_bytes()
    second_mods = (second / "mods.txt").read_bytes()

    completed = run_installer(workspace, "-Uninstall", "-GameDir", game)
    output = combined_output(completed).lower()
    expect(
        completed.returncode != 0,
        "uninstall should refuse to guess between two installed copies",
    )
    expect(
        str(priority / MOD_NAME).lower() in output,
        f"the first ambiguous path is not reported; output:\n{combined_output(completed)}",
    )
    expect(
        str(second / MOD_NAME).lower() in output,
        f"the second ambiguous path is not reported; output:\n{combined_output(completed)}",
    )
    expect("-modsdir" in output, "the error does not ask for -ModsDir")
    expect(
        snapshot_tree(priority / MOD_NAME) == priority_tree,
        "the first copy changed after the ambiguous failure",
    )
    expect(
        snapshot_tree(second / MOD_NAME) == second_tree,
        "the second copy changed after the ambiguous failure",
    )
    expect((priority / "mods.txt").read_bytes() == priority_mods, "priority mods.txt changed")
    expect((second / "mods.txt").read_bytes() == second_mods, "second mods.txt changed")
    expect(
        not (priority / f"{MOD_NAME}.config.lua.bak").exists(),
        "a config backup was written before the folder was chosen",
    )
    expect(
        not (second / f"{MOD_NAME}.config.lua.bak").exists(),
        "a config backup was written before the folder was chosen",
    )

    resolved = run_installer(workspace, "-Uninstall", "-GameDir", game, "-ModsDir", second)
    expect(
        resolved.returncode == 0,
        f"-ModsDir uninstall exited {resolved.returncode}:\n{combined_output(resolved)}",
    )
    expect(not (second / MOD_NAME).exists(), "the chosen copy was not removed")
    expect((priority / MOD_NAME).is_dir(), "the copy that was not chosen was removed too")
    expect_single_mods_entry(second, 0)
    expect(
        (priority / "mods.txt").read_bytes() == priority_mods,
        "the mods.txt of the folder that was not chosen was changed",
    )


def scenario_uninstall_already_removed(temporary):
    """o. No folder: only a leftover entry is disabled; nothing else changes (FIX-02)."""
    workspace, _source = make_workspace(temporary)
    game, priority = make_game(
        temporary, layout="ue4ss", entries=("WhistleMinimap : 1", f"{MOD_NAME} : 1")
    )
    second = other_mods_folder(game, "ue4ss")
    second.mkdir(parents=True)
    write_mods_txt(second, ("SizeScoreMod : 1",))
    second_before = (second / "mods.txt").read_bytes()

    completed = run_installer(workspace, "-Uninstall", "-GameDir", game)
    output = combined_output(completed).lower()
    expect(
        completed.returncode == 0,
        f"uninstall exited {completed.returncode}:\n{combined_output(completed)}",
    )
    expect(not (priority / MOD_NAME).exists(), "uninstall created a mod folder")
    expect_single_mods_entry(priority, 0)
    expect(
        (second / "mods.txt").read_bytes() == second_before,
        "the mods.txt of the other folder was changed",
    )
    expect(
        "not installed" in output,
        f"the summary does not say the mod was already gone; output:\n{combined_output(completed)}",
    )
    expect(
        "leftover" in output,
        f"the summary does not explain the disabled leftover entry; output:\n{combined_output(completed)}",
    )
    expect(
        not (priority / f"{MOD_NAME}.config.lua.bak").exists(),
        "a config backup was created although there was no config",
    )

    # Nothing installed and no leftover entry: the run must change nothing.
    empty_root = temporary / "empty"
    empty_root.mkdir()
    empty_game, empty_mods = make_game(empty_root, layout="ue4ss", entries=("WhistleMinimap : 1",))
    empty_before = (empty_mods / "mods.txt").read_bytes()
    nothing = run_installer(workspace, "-Uninstall", "-GameDir", empty_game)
    expect(
        nothing.returncode == 0,
        f"uninstall on a clean tree exited {nothing.returncode}:\n{combined_output(nothing)}",
    )
    expect(
        (empty_mods / "mods.txt").read_bytes() == empty_before,
        "uninstall on a clean tree changed mods.txt",
    )
    expect(
        "nothing was changed" in combined_output(nothing).lower(),
        f"the clean-tree summary is wrong; output:\n{combined_output(nothing)}",
    )


SCENARIOS = [
    ("a. script parses under Windows PowerShell 5.1", scenario_parse),
    ("b. fresh install into a fake tree", scenario_fresh_install),
    ("c. update preserves config.lua and removes a stale enabled.txt", scenario_update_preserves_config),
    ("d. incomplete source tree fails without mutating the install", scenario_incomplete_source),
    ("e. missing game executable fails without mutation", scenario_missing_game_exe),
    ("f. missing loader proxy fails without mutation", scenario_missing_loader_proxy),
    ("g. missing UE4SS.dll fails without mutation", scenario_missing_ue4ss),
    ("h. alternate <Win64>\\Mods layout install works", scenario_alternate_layout),
    ("i. repeated install keeps one stable mods.txt entry", scenario_repeated_install),
    ("j. failed update rolls the installation back", scenario_rollback),
    ("k. uninstall removes the mod and keeps the config", scenario_uninstall),
    ("l. uninstall uses the folder that holds the mod", scenario_uninstall_actual_folder),
    ("m. uninstall leaves the other layout's mods.txt alone", scenario_uninstall_priority_folder),
    ("n. two installed copies require -ModsDir", scenario_uninstall_ambiguous),
    ("o. uninstall without a folder only cleans a leftover entry", scenario_uninstall_already_removed),
]


def main():
    if shutil.which(POWERSHELL) is None:
        print(f"FAIL  Windows PowerShell 5.1 was not found on PATH ({POWERSHELL})")
        print()
        print("0 passed, 1 failed")
        return 1

    passed = 0
    failed = 0
    for name, scenario in SCENARIOS:
        del RUNS[:]
        try:
            with temporary_directory() as temporary:
                scenario(temporary)
        except ScenarioFailure as error:
            failed += 1
            print(f"FAIL  {name}: {error}")
            print_runs()
        except Exception as error:  # noqa: BLE001 - the harness must report, not crash
            failed += 1
            print(f"FAIL  {name}: unexpected {type(error).__name__}: {error}")
            print_runs()
        else:
            passed += 1
            print(f"PASS  {name}")

    print()
    print(f"{passed} passed, {failed} failed")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
