#!/usr/bin/env python3
"""Builds the starter settlement and puts its save in the game's Load list.

The starter settlement (doc 13, "The starter settlement") is a small colony already standing:
rooms dug into the mountain beside the river, furnished and stocked, with a dwarf of every trade.
Development saves are not kept across changes that end them, so its save is never kept either: this
tool makes it again from tools/starter_settlement.json, in the game as it is now. Run it after any
change that ends saves, or after editing the plan.
    python3 tools/build_starter_settlement.py [--pictures] [--no-install] [--draw-last]
  --pictures    also draw the colony (on the hidden screen) into tmp/starter_settlement/pictures/
  --no-install  build and check only; leave the Load list alone
  --draw-last   only draw the colony the last run built, again

It runs tools/StarterSettlement.gd three times at most, in a profile of its own under
tmp/starter_settlement/: headless to build and save, headless again to load that save as the game
does and play it for a while, and on the hidden screen to draw it when asked. Only then is the save
copied to the player's named saves as "Starter settlement"; the one it replaces is kept in
tmp/starter_settlement/replaced/. Each run's log is beside the profile (build.log, check.log,
pictures.log); build.log also draws the camp as it was laid.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

from run_job_reliability import PROJECT, TMP, find_godot, isolated_env

SCRIPT = "res://tools/StarterSettlement.gd"
OUT = TMP / "starter_settlement"
USER_DATA = "data/godot/app_userdata/Deepdraft"
PLAYER_DATA = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "godot/app_userdata/Deepdraft"
STILL_IN_USE = "still in use at exit"


def run_headless(label: str, marker: str, arguments: list[str], timeout: float = 900) -> str:
    """Runs the builder headless in the tool's profile. Returns its output, or exits with what failed."""
    command = [find_godot(), "--headless", "--path", str(PROJECT), "--script", SCRIPT, "--", *arguments]
    began = time.time()
    try:
        done = subprocess.run(command, cwd=PROJECT, env=isolated_env(OUT / "profile"), stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout)
        output, code = done.stdout.decode("utf-8", errors="replace"), done.returncode
    except subprocess.TimeoutExpired as late:
        output, code = (late.stdout or b"").decode("utf-8", errors="replace") + f"\nTIMED OUT after {timeout:.0f} s", -9
    return finish(label, marker, output, code, time.time() - began)


def run_drawn(label: str, marker: str, arguments: list[str], timeout: float = 900) -> str:
    """The same on the hidden screen, for the run that has to draw."""
    from run_offscreen import run
    command = [find_godot(), "--audio-driver", "Dummy", "--accessibility", "disabled", "--windowed", "--resolution", "1920x1200",
               "--path", str(PROJECT), "--script", SCRIPT, "--", *arguments]
    began = time.time()
    code, output = run(command, isolated_env(OUT / "profile"), timeout=timeout)
    return finish(label, marker, output, code, time.time() - began)


def finish(label: str, marker: str, output: str, code: int, seconds: float) -> str:
    (OUT / f"{label}.log").write_text(output, encoding="utf-8")
    lines = output.splitlines()
    errors = [line for line in lines if "SCRIPT ERROR" in line or "Parse Error" in line]
    if code == 0 and not errors and any(line.startswith(marker) for line in lines):
        print(f"{label}: done in {seconds:.0f} s")
        return output
    print(f"{label}: FAILED after {seconds:.0f} s (exit {code}); log: {(OUT / f'{label}.log').relative_to(PROJECT)}")
    told = [line for line in lines if line.startswith("STARTER_SETTLEMENT_") or "ERROR" in line and STILL_IN_USE not in line]
    print("\n".join("    " + line for line in (told or lines)[-30:]))
    sys.exit(1)


def marked(output: str, marker: str) -> dict:
    line = next(line for line in output.splitlines() if line.startswith(marker))
    return json.loads(line[len(marker):])


def install(save: Path) -> Path:
    """Copies the built save to the player's named saves, keeping aside what it replaces."""
    folder = PLAYER_DATA / "saves/named"
    folder.mkdir(parents=True, exist_ok=True)
    kept = OUT / "replaced"
    shutil.rmtree(kept, ignore_errors=True)
    for old in (folder / save.name, folder / save.name.replace(".json", ".backup.json")):
        if old.exists():
            kept.mkdir(parents=True, exist_ok=True)
            shutil.move(str(old), str(kept / old.name))
    target = folder / save.name
    shutil.copy2(save, target)
    return target


def draw() -> None:
    pictures = OUT / "pictures"
    shutil.rmtree(pictures, ignore_errors=True)
    run_drawn("pictures", "STARTER_SETTLEMENT_DRAWN", [f"--pictures={pictures}"])
    print(f"pictures: {pictures.relative_to(PROJECT)}/")


def main() -> int:
    arguments = sys.argv[1:]
    if set(arguments) - {"--pictures", "--no-install", "--draw-last"}:
        print(__doc__)
        return 2
    OUT.mkdir(parents=True, exist_ok=True)
    if "--draw-last" in arguments:
        draw()
        return 0
    shutil.rmtree(OUT / "profile", ignore_errors=True)

    built = marked(run_headless("build", "STARTER_SETTLEMENT_BUILT", []), "STARTER_SETTLEMENT_BUILT ")
    checked = marked(run_headless("check", "STARTER_SETTLEMENT_OK", ["--check"]), "STARTER_SETTLEMENT_OK ")
    if "--pictures" in arguments:
        draw()

    save = OUT / "profile" / USER_DATA / "saves/named" / (built["save"]["id"].removeprefix("named_") + ".json")
    if not save.is_file():
        print(f"The build reported a save that is not there: {save}")
        return 1
    site, settlement = built["site"], built["settlement"]
    trades = ", ".join(f"{dwarf['name']} ({dwarf['trade']})" for dwarf in built["dwarves"])
    rooms = ", ".join(f"{room['name']} {room['temperature']:.0f}°C" for room in checked["rooms"] if room["is"])
    print(f"\n{settlement['name']}: world {built['seed']}, entrance at {site['anchor']} facing {site['faces']}, flag at {settlement['flag']}.")
    print(f"  {len(built['dwarves'])} dwarves: {trades}")
    print(f"  {len(checked['rooms'])} rooms sealed; typed: {rooms}")
    print(f"  camp: a field of {built['field']['tiles']} tiles, {built['fishing']['spots']} fishing spots on the {built['fishing']['water']}; "
          f"{sum(built['pieces'].values())} pieces indoors")
    print(f"  loaded again and played {checked['played_game_hours']} game hours: {checked['tasks_completed']} jobs done, no errors.")
    if "--no-install" in arguments:
        print(f"Not installed (--no-install). The save: {save.relative_to(PROJECT)}")
        return 0
    target = install(save)
    print(f"Saved as \"{built['save']['name']}\" in the Load list: {target} ({target.stat().st_size / 1e6:.1f} MB)")
    if (OUT / "replaced").exists():
        print(f"  The save it replaced is kept in {(OUT / 'replaced').relative_to(PROJECT)}/")
    return 0


if __name__ == "__main__":
    sys.exit(main())
