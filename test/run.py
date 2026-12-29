#!/usr/bin/env python3
"""Runs Huntwell's real code against a small stand-in for the game.

    python3 test/run.py            every group
    python3 test/run.py target     just one, with its output

Needs lua5.1. Blizzard's secure code isn't ours to share, so the first run
downloads the files the tests need into test/blizzard/.
"""
import pathlib
import subprocess
import sys
import tempfile
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
BLIZZARD = ROOT / "test" / "blizzard"
SOURCE = ("https://raw.githubusercontent.com/Gethe/wow-ui-source/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/"
          "Interface/AddOns/Blizzard_RestrictedAddOnEnvironment/")
FILES = ["RestrictedInfrastructure", "RestrictedEnvironment", "RestrictedExecution", "RestrictedFrames",
         "SecureHandlers"]
GROUPS = """hunter feed potion warrior foreign saved saved2 stock swipeblock ammo cheetah
petkey food vendor hide german bars arc badge target target2 picker traps dungeon training""".split()

BLIZZARD.mkdir(exist_ok=True)
for name in FILES:
    path = BLIZZARD / f"{name}.lua"
    if not path.exists():
        path.write_bytes(urllib.request.urlopen(f"{SOURCE}{name}.lua", timeout=60).read())

one = sys.argv[1:]
failed = 0
with tempfile.TemporaryDirectory() as tmp:
    # One file, because the tests use the stand-in's locals.
    script = pathlib.Path(tmp) / "test.lua"
    script.write_text((ROOT / "test/game.lua").read_text() + "\n" + (ROOT / "test/huntwell.lua").read_text())
    for group in one or GROUPS:
        run = subprocess.run(["lua5.1", str(script), group], cwd=ROOT, stdin=subprocess.DEVNULL,
                             capture_output=True, text=True, timeout=120)
        out = run.stdout + run.stderr
        good = run.returncode == 0 and out.rstrip().endswith("PASS")
        failed += not good
        print(f"{'ok  ' if good else 'FAIL'} {group}")
        if one or not good:
            print(out)
sys.exit(1 if failed else 0)
