"""Regression for the duplicate provider authorities seen in Godot's prebuilt APK."""

import importlib.util
import unittest
from pathlib import Path


spec = importlib.util.spec_from_file_location("android_debug_export", Path(__file__).with_name("android-debug-export.py"))
export = importlib.util.module_from_spec(spec)
spec.loader.exec_module(export)

MAIN = 'A: android:name(0x01010003)="android.intent.action.MAIN"\n'
LAUNCHER = 'A: android:name(0x01010003)="android.intent.category.LAUNCHER"\n'
PROVIDER = 'A: android:authorities(0x01010018)="{}" (Raw: "{}")\n'


class AndroidManifestTest(unittest.TestCase):
    def test_rejects_duplicate_authorities_from_prebuilt_template(self):
        broken = MAIN + LAUNCHER + PROVIDER.format("app.fileprovider", "app.fileprovider") * 2
        with self.assertRaisesRegex(RuntimeError, "duplicate provider"):
            export.validate_manifest(broken)

    def test_accepts_distinct_providers_from_gradle_manifest(self):
        valid = MAIN + LAUNCHER + PROVIDER.format("app.fileprovider", "app.fileprovider")
        valid += PROVIDER.format("app.androidx-startup", "app.androidx-startup")
        export.validate_manifest(valid)

    def test_rejects_missing_launcher(self):
        with self.assertRaisesRegex(RuntimeError, "launcher"):
            export.validate_manifest(MAIN + PROVIDER.format("app.fileprovider", "app.fileprovider"))


if __name__ == "__main__":
    unittest.main()
