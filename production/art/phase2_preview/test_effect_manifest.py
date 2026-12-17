import copy
import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from effect_manifest import EffectError, parse_shader, read_json, validate_effects

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]

GLOW_SHADER = """shader_type spatial;
render_mode unshaded, blend_add;
// uniform float ghost = 1.0;
uniform float age : hint_range(0, 1) = 0.0;
uniform bool lit = false;
void fragment() {
	ALBEDO = vec3(age);
}
"""

TINT_SHADER = """/* shader_type spatial; */
shader_type canvas_item;
render_mode unshaded;
uniform vec4 tint : source_color = vec4(1.0);
void fragment() {
	COLOR = tint;
}
"""

VIEW_SCRIPT = """const GLOW = preload("res://glow.gdshader")
func apply(material):
\tmaterial.set_shader_parameter("age", 0.5)
"""

TINT_VIEW_SCRIPT = """const TINT = load("res://tint.gdshader")
func paint(material):
\tmaterial.set_shader_parameter("tint", Color.WHITE)
"""

INDIRECT_SCRIPT = """func hint(material):
\tmaterial.set_shader_parameter("age", 0.0)
"""


class EffectManifestTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.directory = self.root / "godot"
        self.directory.mkdir()
        self.write("glow.gdshader", GLOW_SHADER)
        self.write("tint.gdshader", TINT_SHADER)
        self.write("view.gd", VIEW_SCRIPT)
        self.write("tint_view.gd", TINT_VIEW_SCRIPT)
        self.write("indirect.gd", INDIRECT_SCRIPT)
        self.spec = {
            "schema_version": 1,
            "status": "candidate",
            "rights": "internal test",
            "directory": "godot",
            "bundle_budget": {"shaders": 3, "uniforms": 4, "bytes": 1024},
            "shaders": {
                "fx.glow": self.entry("godot/glow.gdshader", "vfx", "test glow",
                                      ["blend_add", "unshaded"], ["view.gd"]),
                "fx.tint": self.entry("godot/tint.gdshader", "hud", "test tint",
                                      ["unshaded"], ["tint_view.gd"]),
            },
        }

    def write(self, name, text):
        path = self.directory / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def entry(self, rel, category, role, modes, consumers, budget=512):
        data = (self.root / rel).read_bytes()
        parsed = parse_shader(data.decode("utf-8"), rel)
        return {
            "path": rel,
            "category": category,
            "role": role,
            "shader_type": parsed["shader_type"],
            "render_modes": parsed["render_modes"],
            "uniforms": parsed["uniforms"],
            "consumers": consumers,
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
            "budget": {"bytes": budget},
        }

    def validate(self, spec=None):
        path = self.root / "effects.json"
        path.write_text(json.dumps(spec if spec is not None else self.spec), encoding="utf-8")
        return validate_effects(path, self.root)

    def refresh(self, spec, shader_id):
        entry = spec["shaders"][shader_id]
        spec["shaders"][shader_id] = self.entry(
            entry["path"], entry["category"], entry["role"],
            entry["render_modes"], entry["consumers"], entry["budget"]["bytes"])

    def test_valid_ledger_returns_shader_metadata(self):
        result = self.validate()
        glow = result["outputs"]["fx.glow"]
        self.assertEqual(glow["shader_type"], "spatial")
        self.assertEqual(glow["render_modes"], ["blend_add", "unshaded"])
        self.assertEqual(glow["uniforms"], {"age": "float", "lit": "bool"})
        self.assertEqual(glow["consumers"], ["view.gd"])
        self.assertEqual(result["bundle"], {
            "shaders": 2, "uniforms": 3,
            "bytes": len(GLOW_SHADER.encode()) + len(TINT_SHADER.encode()),
        })

    def test_checked_in_ledger_matches_godot_sources(self):
        result = validate_effects(HERE / "effects.json", REPO)
        self.assertEqual(len(result["outputs"]), 10)
        self.assertEqual(result["bundle"], {"shaders": 10, "uniforms": 19, "bytes": 8198})
        for shader_id, info in result["outputs"].items():
            self.assertTrue(info["consumers"], shader_id)
            self.assertEqual(info["path"],
                             f"production/art/phase2_preview/godot/{shader_id.split('.', 1)[1]}.gdshader")

    def test_parse_shader_rejects_malformed_sources(self):
        bad_shaders = {
            "empty": "  \n",
            "missing type": "uniform float age = 0.0;\nvoid fragment() {}\n",
            "duplicate type": "shader_type spatial;\nshader_type spatial;\n",
            "unsupported type": "shader_type particles;\n",
            "missing type semicolon": "shader_type spatial\n",
            "bad render token": "shader_type spatial;\nrender_mode unshaded, Bad-Mode;\n",
            "duplicate render mode": "shader_type spatial;\nrender_mode unshaded, unshaded;\n",
            "missing uniform semicolon": "shader_type spatial;\nuniform float age = 0.0\n",
            "unsupported uniform type": "shader_type spatial;\nuniform samplerX tex;\n",
            "duplicate uniform": "shader_type spatial;\nuniform float age;\nuniform float age;\n",
            "unbalanced braces": "shader_type spatial;\nvoid fragment() {\n",
        }
        for label, text in bad_shaders.items():
            with self.subTest(label=label), self.assertRaises(EffectError):
                parse_shader(text, label)
        parsed = parse_shader(GLOW_SHADER, "glow")
        self.assertEqual(parsed["uniforms"], {"age": "float", "lit": "bool"})
        self.assertEqual(parsed["render_modes"], ["blend_add", "unshaded"])

    def test_metadata_mismatches_and_budgets_are_rejected(self):
        cases = [
            ("shader_type", lambda s: s["shaders"]["fx.glow"].update(shader_type="canvas_item")),
            ("render_modes", lambda s: s["shaders"]["fx.glow"].update(render_modes=["unshaded"])),
            ("uniforms", lambda s: s["shaders"]["fx.glow"]["uniforms"].update(age="vec2")),
            ("category", lambda s: s["shaders"]["fx.glow"].update(category="ui")),
            ("role", lambda s: s["shaders"]["fx.glow"].update(role=" ")),
            ("bytes", lambda s: s["shaders"]["fx.glow"].update(bytes=s["shaders"]["fx.glow"]["bytes"] + 1)),
            ("sha256", lambda s: s["shaders"]["fx.glow"].update(sha256="0" * 64)),
            ("budget", lambda s: s["shaders"]["fx.glow"].update(budget={"bytes": 10})),
            ("bundle uniforms", lambda s: s["bundle_budget"].update(uniforms=2)),
            ("bundle bytes", lambda s: s["bundle_budget"].update(bytes=100)),
        ]
        for label, mutate in cases:
            with self.subTest(label=label):
                spec = copy.deepcopy(self.spec)
                mutate(spec)
                with self.assertRaisesRegex(EffectError, label if label in ("budget", "bytes", "sha256") else ""):
                    self.validate(spec)

    def test_unregistered_orphan_missing_and_duplicate_sources_are_rejected(self):
        self.write("extra.gdshader", "shader_type spatial;\n")
        with self.assertRaisesRegex(EffectError, "unregistered shader source"):
            self.validate()
        (self.directory / "extra.gdshader").unlink()
        (self.directory / "glow.gdshader").unlink()
        with self.assertRaisesRegex(EffectError, "missing shader source"):
            self.validate()
        self.write("glow.gdshader", GLOW_SHADER)
        spec = copy.deepcopy(self.spec)
        spec["shaders"]["fx.glow_alias"] = copy.deepcopy(spec["shaders"]["fx.glow"])
        with self.assertRaisesRegex(EffectError, "duplicate shader path"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["shaders"]["fx.glow"]["path"] = "../glow.gdshader"
        with self.assertRaisesRegex(EffectError, "invalid shader path"):
            self.validate(spec)

    def test_consumer_references_are_checked(self):
        self.write("extra_view.gd", 'const G = preload("res://glow.gdshader")\n')
        with self.assertRaisesRegex(EffectError, "consumers"):
            self.validate()
        (self.directory / "extra_view.gd").unlink()
        self.write("broken_view.gd", 'const G = preload("res://missing.gdshader")\n')
        with self.assertRaisesRegex(EffectError, "missing or invalid shader reference"):
            self.validate()
        self.write("broken_view.gd", 'const G = preload("res://../glow.gdshader")\n')
        with self.assertRaisesRegex(EffectError, "missing or invalid shader reference"):
            self.validate()
        (self.directory / "broken_view.gd").unlink()
        spec = copy.deepcopy(self.spec)
        spec["shaders"]["fx.glow"]["consumers"] = ["ghost.gd"]
        with self.assertRaisesRegex(EffectError, "missing consumer script"):
            self.validate(spec)

    def test_shader_parameter_usage_is_checked(self):
        self.write("view.gd", VIEW_SCRIPT + '\tmaterial.set_shader_parameter("tint", Color.WHITE)\n')
        with self.assertRaisesRegex(EffectError, "not declared by referenced shaders"):
            self.validate()
        self.write("view.gd", VIEW_SCRIPT + '\tmaterial.set_shader_parameter("ghost", 1.0)\n')
        with self.assertRaisesRegex(EffectError, "not declared by referenced shaders"):
            self.validate()
        self.write("view.gd", VIEW_SCRIPT)
        self.write("indirect.gd", INDIRECT_SCRIPT + '\tmaterial.set_shader_parameter("ghost", 1.0)\n')
        with self.assertRaisesRegex(EffectError, "not declared by any shader"):
            self.validate()

    def test_shape_duplicate_keys_and_invalid_entries_are_rejected(self):
        spec = copy.deepcopy(self.spec)
        spec["extra"] = True
        with self.assertRaisesRegex(EffectError, "top-level keys"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["shaders"]["fx.glow"]["unknown"] = 1
        with self.assertRaisesRegex(EffectError, "invalid shader entry"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["shaders"]["fx.glow"]["consumers"] = ["view.gd", "view.gd"]
        with self.assertRaisesRegex(EffectError, "invalid consumers"):
            self.validate(spec)
        spec = copy.deepcopy(self.spec)
        spec["bundle_budget"]["shaders"] = True
        with self.assertRaisesRegex(EffectError, "invalid bundle_budget"):
            self.validate(spec)
        path = self.root / "effects.json"
        path.write_text('{"schema_version": 1, "schema_version": 1}', encoding="utf-8")
        with self.assertRaisesRegex(EffectError, "duplicate JSON property"):
            read_json(path)

    def test_source_edit_requires_ledger_refresh(self):
        self.write("glow.gdshader", GLOW_SHADER.replace("0.0", "0.5", 1))
        with self.assertRaisesRegex(EffectError, "sha256 mismatch|uniforms do not match|bytes"):
            self.validate()
        self.refresh(self.spec, "fx.glow")
        self.assertEqual(self.validate()["outputs"]["fx.glow"]["uniforms"]["age"], "float")


if __name__ == "__main__":
    unittest.main()
