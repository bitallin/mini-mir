import json
import struct
import unittest
from pathlib import Path

from minimap import BACKGROUND, render_minimap_png, world_to_px


class MinimapTests(unittest.TestCase):
    def setUp(self):
        repo = Path(__file__).resolve().parents[2]
        self.record = json.loads((repo / "content/maps/nightfall_ashroad.json").read_text(encoding="utf-8"))
        self.layout = self.record["layout"]
        self.bounds = self.record["bounds_m"]

    def test_png_is_deterministic_and_matches_declared_size(self):
        first = render_minimap_png(self.layout, self.bounds)
        second = render_minimap_png(self.layout, self.bounds)
        self.assertEqual(first, second)
        self.assertEqual(first[:8], b"\x89PNG\r\n\x1a\n")
        width, height = struct.unpack(">II", first[16:24])
        self.assertEqual((width, height), (768, 576))

    def test_four_bearing_anchors_follow_world_transform(self):
        minimap = self.layout["minimap"]
        expected = {
            "north": [0.0, -36.0],
            "south": [0.0, 36.0],
            "west": [-48.0, 0.0],
            "east": [48.0, 0.0],
        }
        for name, world in expected.items():
            anchor = minimap["bearing_anchors"][name]
            self.assertEqual(anchor["world_xz"], world)
            px = world_to_px(self.layout, world)
            self.assertAlmostEqual(px[0], anchor["px"][0], places=6)
            self.assertAlmostEqual(px[1], anchor["px"][1], places=6)
        self.assertEqual(BACKGROUND[0], 28)

    def test_spawn_and_landmark_pixels_are_inside_canvas(self):
        for entry in [{"position_xz": self.record["spawn_xz_m"]}] + self.layout["landmarks"] + self.layout["slots"]:
            px = world_to_px(self.layout, entry["position_xz"])
            self.assertTrue(0 <= px[0] <= 768 and 0 <= px[1] <= 576)


if __name__ == "__main__":
    unittest.main()
