import unittest

import endgame
import run


class EndgameTests(unittest.TestCase):
    def setUp(self):
        self.spec = run.read(endgame.HERE/"endgame.json")
        self.base = run.read(endgame.HERE/"legacy.json")
        self.opts = run.read(endgame.HERE/"economy.json")

    def test_source_and_cost_validation(self):
        endgame.validate(self.spec, self.base)
        self.spec["Contracts"][0]["Slots"][0] = "weapon"
        with self.assertRaises(ValueError):
            endgame.validate(self.spec, self.base)
        self.spec = run.read(endgame.HERE/"endgame.json")
        self.spec["Perfect"]["Gold"] = -1
        with self.assertRaises(ValueError):
            endgame.validate(self.spec, self.base)

    def test_tail_and_income(self):
        event = dict(At=22*3600, Slot="weapon", Boss=self.spec["Contracts"][-1]["Boss"],
                     Rank=0, End="clear", Salvaged=True, IncomeGold=20, IncomeMoon=2)
        row = dict(Start=18*3600, End=60*3600, StartGold=300, Gold=320, StartMoon=0, Moon=2,
                   Profile="auto", Family="set.redwake", Seed=42, Events=[event],
                   Final=[dict(DPS=100, End="clear")]*6)
        result = endgame.measure(row, self.spec, self.opts)
        self.assertEqual(result["longest"], 40)
        self.assertEqual(result["recovered"], dict(gold=20, moon=2))
        self.assertTrue(all(not w["effective"] for w in result["windows"]))
        row["Moon"] = 1
        with self.assertRaises(ValueError):
            endgame.measure(row, self.spec, self.opts)
        event.update(End="death", Drop="illegal")
        with self.assertRaises(ValueError):
            endgame.measure(row, self.spec, self.opts)

    def test_small_steps_accumulate_on_matched_seeds(self):
        def fight(seconds):
            return dict(Name="", End="clear", Seconds=seconds, HP=50, EHP=300, Healed=0,
                        Incoming=12, DPS=55, Budget=11)
        events = [dict(At=h*3600, Fights=[dict(Encounter=e, Seed=1, Before=fight(b), After=fight(a))
                                        for e in ("boss", "pack")])
                  for h, b, a in [(21, 10, 9.7), (22, 9.7, 9.4), (23, 9.4, 9.3)]]
        opts = dict(self.opts, Trials=1)
        self.assertFalse(any(endgame.economy.judge(e["Fights"], opts)["effective"] for e in events))
        self.assertEqual(endgame.cumulative(events, opts), [22*3600])
        events[-1]["Fights"][0]["Seed"] = 3
        with self.assertRaises(ValueError):
            endgame.cumulative(events, opts)
