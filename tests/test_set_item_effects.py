"""Effect parser regressions: conditional text must never masquerade as flat stats."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from set_item_effects import gear_attributes, effect, passive, set_bonus


class Effects(unittest.TestCase):
    def test_attack_power_spellings_and_conditional_base(self):
        for text in ("+14 Attack Power.", "Increases Attack Power by 14.",
                     "Increases your melee and ranged attack power by 14."):
            self.assertEqual(passive(text), {"ap": 14})
        self.assertEqual(passive("Increases your ranged attack power by 14."), {"rangedAP": 14})
        self.assertEqual(passive("Increases your melee attack power by 14."), {"meleeAP": 14})
        for text, amount in (("+14 Attack Power. This effect is tripled in Forest and Grassland areas.", 14),
                             ("+30 Attack Power, doubled against Mechanical units.", 30)):
            row = effect("Equip: " + text)
            self.assertEqual(row["stats"], {"ap": amount})
            self.assertEqual(row["unmodeled"], 1)
        self.assertEqual(effect("Equip: +45 Attack Power when fighting Undead.")["stats"], {})
        use = effect("Use: Increases your melee and ranged attack power by 280. Effect lasts for 20 sec.", 120)
        self.assertAlmostEqual(use["stats"]["ap"], 280*20/120, places=4)

    def test_combined_healing_and_damage(self):
        for text in (
            "Increases healing done by spells and effects by up to 44 and damage done by up to 15.",
            "Increases healing done by up to 44 and damage done by up to 15 for all magical spells and effects.",
        ):
            self.assertEqual(passive(text), {"heal": 44, "spell": 15})

    def test_conditional_effect_is_not_flat_crit(self):
        row = effect("Equip: Has a 10% chance to increase your chance to get a critical strike by 3% for 10 sec.")
        self.assertEqual(row["stats"], {})
        self.assertEqual(row["unmodeled"], 1)
        self.assertEqual(passive("+45 Attack Power when fighting Undead."), {})

    def test_passive_percent_and_regeneration(self):
        cases = {
            "Restores 6 health per 5 sec.": {"hp5": 6},
            "Restores 3 mana per 5 sec.": {"mp5": 3},
            "Increases your attack speed by 2%.": {"attackHaste": 2},
            "Increases your casting speed by 3%.": {"spellHaste": 3},
            "Improves your chance to get a critical strike with spells by 2%.": {"spellCrit": 2},
            "Increases damage done by Nature spells and effects by up to 7.": {"nature": 7},
            "-5 Stamina": {"sta": -5},
        }
        for text, stats in cases.items():
            self.assertEqual(passive(text), stats, text)

    def test_no_base_stats_needed_for_recombobulator(self):
        stats, effects = gear_attributes([["Use: Dispels Polymorph effects on a friendly target. Also restores 270 Health and 128 Mana."]],
                                        use_meta=(300, 10))
        self.assertEqual(stats, {})
        self.assertEqual(effects[0]["stats"], {"polyCleanse": 1, "useHealth": 270, "useMana": 128})
        self.assertEqual((effects[0]["cooldown"], effects[0]["charges"]), (300, 10))

    def test_proc_rate_and_channel_are_explicit(self):
        venom = effect("Chance on hit: Venom Shot the target for 28 Nature damage.")
        self.assertEqual(venom["stats"], {"weaponProc": 28})
        self.assertEqual(venom["estimated"], 1)
        pouch = effect("Use: Restores 100 health every 1 sec for 10 sec.", 1200)
        self.assertAlmostEqual(pouch["stats"]["hp5"], 1000*5/1200, places=4)
        self.assertNotIn("useHealth", pouch["stats"])

    def test_exact_weapon_damage_and_separate_effect(self):
        stats, effects = gear_attributes([["20 - 38 Damage", "w", "Speed 2.40"],
                                         ["(12.3 damage per second)"], ["Equip: Restores 3 mana per 5 sec."]])
        self.assertAlmostEqual(stats["dps"], 29/2.4, places=4)
        self.assertNotIn("mp5", stats)
        self.assertEqual(effects[0]["stats"], {"mp5": 3})

    def test_fang_emergency_effect_uses_verified_cooldown(self):
        row = set_bonus(1291796, "bad source cooldown 0 min")
        self.assertEqual(row["cooldown"], 300)
        self.assertEqual(row["stats"], {"reserveHealth": 100, "reserveMana": 100})


if __name__ == "__main__":
    unittest.main()
