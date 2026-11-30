import importlib.util
import json
import os
import plistlib
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

script = Path(__file__).resolve().parents[1] / "ios/scripts/archive_symbols.py"
spec = importlib.util.spec_from_file_location("archive_symbols", script)
symbols = importlib.util.module_from_spec(spec)
spec.loader.exec_module(symbols)


class SymbolArchiveTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(tmp.name)
        archive = Path("build/ios/archive/Runner.xcarchive")
        app = archive / "Products/Applications/Runner.app"
        app.mkdir(parents=True)
        (app / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleExecutable": "Runner", "CFBundleVersion": "123",
            "CFBundleShortVersionString": "1", "DriveBotCommit": "test"
        }))
        (archive / "dSYMs/Runner.app.dSYM").mkdir(parents=True)

    def test_matches_binary_and_records_build(self):
        with patch.object(symbols, "uuids", return_value={"arm64": "UUID-A"}):
            symbols.main()
        with zipfile.ZipFile("build/native-symbols/Room-Rallye-123.zip") as artifact:
            manifest = json.loads(artifact.read("manifest.json"))
        self.assertEqual(manifest["images"]["Runner"]["symbols"], "Runner.app.dSYM")
        self.assertEqual(manifest["commit"], "test")

    def test_rejects_wrong_uuid(self):
        with patch.object(symbols, "uuids", side_effect=lambda p: {"arm64": "B" if p.is_dir() else "A"}):
            with self.assertRaisesRegex(RuntimeError, "Missing UUID-matched"):
                symbols.main()


if __name__ == "__main__":
    unittest.main()
