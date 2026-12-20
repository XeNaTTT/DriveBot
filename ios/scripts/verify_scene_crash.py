"""Cross-check a Room Rallye CoreRE export without printing private crash data."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile


def require(condition, message):
    if not condition:
        raise ValueError(message)


def uuid(value):
    return value.lower().replace("-", "")


def verify(report, archive=None):
    session = report["session"]
    meta = session["metadata"]
    text = session["crash"]["text"]
    pid = int(re.search(r"Process:\s+Runner \[(\d+)\]", text)[1])
    images = dict(re.findall(r"\s\+?(\w+) arm64\S*\s+<([0-9a-fA-F]{32})>", text))
    stack = text.split("Thread 0 Crashed:")[1].split("\n\n")[0]
    offsets = re.findall(r"^\d+\s+CoreRE\s+(0x\w+) (0x\w+) \+ (\d+)", stack, re.M)
    require(len(offsets) >= 3, "Missing CoreRE stack")
    for item in report["metricKit"]:
        for crash in item["payload"].get("crashDiagnostics", []):
            details = crash["diagnosticMetaData"]
            if int(details["pid"]) != pid or details["appBuildVersion"] != meta["build"]:
                continue
            for thread in crash["callStackTree"]["callStacks"]:
                if not thread.get("threadAttributed"):
                    continue
                frame = thread["callStackRootFrames"][0]
                for address, base, offset in offsets[:3]:
                    require(frame["binaryName"] == "CoreRE" and
                            uuid(frame["binaryUUID"]) == uuid(images["CoreRE"]) and
                            frame["address"] == int(address, 16) and
                            frame["offsetIntoBinaryTextSegment"] == int(offset) ==
                            int(address, 16) - int(base, 16), "Stack mismatch")
                    frame = frame["subFrames"][0]
                if archive:
                    check_archive(archive, meta, images)
                return {key: meta[key] for key in ("commit", "build")}, {
                    name: images[name] for name in ("Runner", "DriveBotJolt", "CoreRE")}
    raise ValueError("No matching attributed MetricKit thread")


def check_archive(archive, meta, images):
    with zipfile.ZipFile(archive) as source, tempfile.TemporaryDirectory() as folder:
        manifest = json.loads(source.read("manifest.json"))
        for key in ("commit", "build", "version"):
            require(meta[key] == manifest[key], key + " mismatch")
        for name in ("Runner", "DriveBotJolt"):
            entry = manifest["images"][name]
            expected = uuid(images[name])
            require(uuid(entry["uuidByArchitecture"]["arm64"]) == expected, name + " mismatch")
            member = entry["symbols"] + "/Contents/Resources/DWARF/" + name
            target = Path(folder) / name
            with source.open(member) as binary, target.open("wb") as handle:
                shutil.copyfileobj(binary, handle)
            output = subprocess.check_output(["xcrun", "dwarfdump", "--uuid", str(target)], text=True)
            require(expected in [uuid(v) for v in re.findall(r"UUID: (\S+) \(arm64\)", output)],
                    name + " DWARF mismatch")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--archive", type=Path)
    args = parser.parse_args()
    print(verify(json.loads(args.report.read_text(encoding="utf-8")), args.archive))
    print("Runner + DriveBotJolt DWARF verified" if args.archive else "No dSYM verified")
