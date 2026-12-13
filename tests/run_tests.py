"""Run with --luau <official luau.exe> to include the real Luau harness."""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--luau",type=Path)
args = parser.parse_args()
subprocess.run([sys.executable,"-m","unittest","discover","-s",str(ROOT/"tests"),"-v"],check=True)
if args.luau:
    with tempfile.TemporaryDirectory() as folder:
        for name,parts in (("probe",("tests/luau_harness_prefix.luau","scripts/vi_cinematic_probe.luau","tests/luau_harness_suffix.luau")),
            ("manual",("tests/manual_ui_prefix.luau","scripts/vi_cinematic.luau","tests/manual_ui_suffix.luau")),
            ("gamepad",("tests/gamepad_prefix.luau","extras/gamepad/vi_cinematic_pad.luau","tests/gamepad_suffix.luau")),
            ("gamepad_release",("tests/gamepad_prefix.luau","extras/gamepad/vi_cinematic_pad.luau","tests/gamepad_release_suffix.luau"))):
            harness = Path(folder)/(name+".luau")
            text = "\n".join((ROOT/path).read_text(encoding="utf-8") for path in parts)
            if name == "gamepad_release":
                text = text.replace('local RELEASE_BUTTON = ""','local RELEASE_BUTTON = "R3"',1)
            harness.write_text(text,encoding="utf-8")
            subprocess.run([str(args.luau),str(harness)],check=True)
