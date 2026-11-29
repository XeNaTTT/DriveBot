"""Archive dSYMs matching the binaries actually shipped in the Runner archive."""
import json
import os
import plistlib
import re
import shutil
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

UUID_LINE = re.compile(r"UUID: ([0-9a-fA-F-]+) \(([^)]+)\)")


def uuids(path):
    result = subprocess.run(["xcrun", "dwarfdump", "--uuid", str(path)],
                            capture_output=True, text=True, check=True)
    return {arch: uuid.upper() for uuid, arch in UUID_LINE.findall(result.stdout)}


def main():
    archive = Path("build/ios/archive/Runner.xcarchive")
    app = archive / "Products/Applications/Runner.app"
    with (app / "Info.plist").open("rb") as source:
        info = plistlib.load(source)
    manifest = {"build": info["CFBundleVersion"], "version": info["CFBundleShortVersionString"],
                "commit": info["DriveBotCommit"], "images": {}}
    binary_paths = [app / info["CFBundleExecutable"]]
    for framework in sorted((app / "Frameworks").glob("*.framework")):
        with (framework / "Info.plist").open("rb") as source:
            binary_paths.append(framework / plistlib.load(source)["CFBundleExecutable"])
    out = Path("build/native-symbols")
    out.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as staging:
        folder = Path(staging)
        for binary in binary_paths:
            ids = uuids(binary)
            if not ids:
                raise RuntimeError(f"No Mach-O UUID for {binary}")
            name = binary.name
            dsym_name = binary.parent.name + ".dSYM"
            candidates = list((archive / "dSYMs").glob(dsym_name))
            engine = Path(os.environ.get("FLUTTER_ROOT", "")) / "bin/cache/artifacts/engine/ios-release"
            if name == "Flutter" and engine.is_dir():
                candidates.extend(engine.rglob(dsym_name))
            match = next((p for p in candidates if ids.items() <= uuids(p).items()), None)
            if not match and name in {"Runner", "App", "Flutter", "DriveBotJolt"}:
                candidates = list(Path("build/ios").rglob(dsym_name))
                for products in (Path.home() / "Library/Developer/Xcode/DerivedData").glob("Runner-*/Build"):
                    candidates.extend(products.rglob(dsym_name))
                match = next((p for p in candidates if ids.items() <= uuids(p).items()), None)
            manifest["images"][name] = {"uuidByArchitecture": ids, "symbols": match.name if match else None}
            if match:
                shutil.copytree(match, folder / match.name)
            elif name in {"Runner", "DriveBotJolt"}:
                raise RuntimeError(f"Missing UUID-matched dSYM for {name}: {ids}")
        (folder / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
        shutil.make_archive(str(out / ("Room-Rallye-" + info["CFBundleVersion"])), "zip", folder)


if __name__ == "__main__":
    main()
