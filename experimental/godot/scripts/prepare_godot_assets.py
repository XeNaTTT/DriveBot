#!/usr/bin/env python3
"""Copies compatible Classic assets into the isolated Godot project without mutating Classic files."""
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parents[3]
CLASSIC_ASSETS = ROOT / "ios" / "Runner" / "RallyAssets"
TARGET_AUDIO = ROOT / "experimental" / "godot" / "project" / "assets" / "audio"
TARGET_TEX = ROOT / "experimental" / "godot" / "project" / "assets" / "textures"

def main() -> int:
    if not CLASSIC_ASSETS.is_dir():
        print(f"Classic assets directory missing: {CLASSIC_ASSETS}", file=sys.stderr)
        return 1
    TARGET_AUDIO.mkdir(parents=True, exist_ok=True)
    TARGET_TEX.mkdir(parents=True, exist_ok=True)

    copied = 0
    for wav in sorted(CLASSIC_ASSETS.glob("*.wav")):
        shutil.copy2(wav, TARGET_AUDIO / wav.name)
        copied += 1

    tread = CLASSIC_ASSETS / "tread.png"
    if tread.is_file():
        shutil.copy2(tread, TARGET_TEX / tread.name)
        copied += 1

    print(f"Prepared {copied} compatible assets inside experimental/godot/project/assets/")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
