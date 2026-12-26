import copy
from pathlib import Path
import shutil
import sys
import tempfile
from unittest.mock import patch
import unittest

from jsonschema import ValidationError
import library


class LibraryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.index = library.build()
        cls.rows = cls.index["rows"]

    def test_index_is_repeatable(self):
        self.assertEqual(self.index, library.build())

    def test_all_physical_runtime_files(self):
        files = set()
        for path in [library.CLIENT/"assets", library.CLIENT/"generated", library.CLIENT/"combat"]:
            for file in path.rglob("*"):
                if file.suffix in (".png", ".glb", ".wav", ".svg", ".gdshader"):
                    files.add("res://"+file.relative_to(library.CLIENT).as_posix())
        self.assertFalse(files-{row["path"] for row in self.rows.values()})

    def test_source_and_usage(self):
        hero = self.rows["asset.waywatcher"]
        self.assertIn("CC0", hero["rights"])
        self.assertIn("weapon_r", self.rows["rig.waywatcher"]["tags"])
        self.assertTrue(any("combat_stage.gd:" in ref for ref in hero["refs"]))
        self.assertTrue(self.rows["icon.items.eclipse_shardblade"]["same"])
        self.assertEqual(self.rows["candidate.cinder_wolf"]["status"], "candidate")
        self.assertNotIn("candidate.", (library.CLIENT/"generated/assets.json").read_text(encoding="utf-8"))

    def test_cross_slot_and_missing_action(self):
        for key, value in [("weapon","asset.ash_hound"),("action","bad"),("monster","asset.waywatcher"),
                           ("gear",["asset.gear_ember_plate","asset.gear_moon_plate"])]:
            with self.subTest(key=key):
                looks = copy.deepcopy(self.index["looks"])
                looks[0][key] = value
                with self.assertRaises(ValueError):
                    library.validate(self.rows, looks)

    def test_missing_dependency(self):
        with self.assertRaisesRegex(ValueError,"missing"):
            library.validate({"test":{"deps":["absent"]}},self.index["looks"])

    def test_unknown_fields_and_invalid_ranges(self):
        for key in ["approved","light","finish"]:
            with self.assertRaises(ValidationError):
                library.validate(self.rows,[dict(self.index["looks"][0], **{key:42})])

    def test_damage_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/"bad.glb"
            path.write_bytes(bytes(24))
            with self.assertRaisesRegex(ValueError,"bad GLB"):
                library.gltf(path)
            with self.assertRaisesRegex(ValueError,"corrupted"):
                library.verify(path,"wrong")

    def test_intake_revisions_and_evidence(self):
        from intake import register
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            image = library.SOURCE/"paving.png"
            evidence = folder/"terms.txt"
            fields = dict(id="source.stone", name="Paving", kind="参考图", license="review-only",
                          usage="unit test", author="test", url="https://example.org/", version=1,tags=[])
            evidence.write_text("")
            with self.assertRaises(ValueError):
                register(image,evidence,fields,folder)
            evidence.write_text("local test")
            with self.assertRaises(ValidationError):
                register(image,evidence,dict(fields,kind="字体"),folder)
            dest = register(image,evidence,fields,folder)
            self.assertTrue((dest/"record.json").is_file())
            with self.assertRaisesRegex(ValueError,"reuse"):
                register(image,evidence,dict(fields,version=2),folder)
            with self.assertRaises(ValidationError):
                register(image,evidence,dict(fields,id="../outside"),folder)

    def test_indexed_intake_and_tampered_license(self):
        import intake
        # Exercise the same entry point as the workbench in a private source tree.
        with tempfile.TemporaryDirectory(dir=library.ROOT/"build") as tmp:
            source = Path(tmp)/"atelier"
            source.mkdir()
            for name in ["SOURCE.json","paving.png","looks.json","kit.json"]:
                shutil.copyfile(library.SOURCE/name,source/name)
            evidence = source/"terms.txt"
            evidence.write_text("internal test only")
            output = Path(tmp)/"output"
            args = ["intake.py","--index",str(source/"paving.png"),str(evidence),
                    "--id=source.rock","--name=岩石","--kind=参考图","--author=fixture",
                    "--url=https://example.org/","--license=review-only","--usage=unit test"]
            with patch.object(library,"SOURCE",source), patch.object(intake,"SOURCE",source), \
                    patch.object(intake,"OUT",output), patch.object(sys,"argv",args):
                intake.main()
                row = library.read_json(output/"library.json")["rows"]["source.rock.v1"]
                self.assertEqual((row["name"],row["status"]),("岩石","candidate"))
                with self.assertRaisesRegex(ValueError,"reuse"):
                    intake.main()
                (source/"incoming/source.rock/1/LICENSE.txt").write_text("different text")
                with self.assertRaisesRegex(ValueError,"corrupted"):
                    library.build()
