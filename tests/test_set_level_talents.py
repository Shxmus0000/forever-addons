"""Independent legality, optimality and bracket regression checks."""
from pathlib import Path
from collections import Counter
from itertools import product
import sys
import unittest
import csv

ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(ROOT/'addons/tools'),str(ROOT/'work/lua-test-runtime')]
from lupa.lua51 import LuaRuntime
from build_set_level_talents import solve_tree, optimize, signature
from set_talent_policy import GATES, PROFILES


class LevelTalentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        lua=LuaRuntime(unpack_returned_tuples=True)
        cls.b=lua.table()
        for name in ('Profiles','TalentData','TalentEngine','LevelTalents','Recommendations'):
            lua.execute((ROOT/f'addons/ForeverSetBuilder/{name}.lua').read_text('utf-8'),'FSB',cls.b)
        cls.lua=lua

    def ranks(self,cls,level,mode,legacy=0,role=None):
        r=self.b.recommendation(cls,level,mode,role,legacy)
        return {t[2]:r.ranks[t[1]] for _,t in r.plan.data.talents.items() if r.ranks[t[1]]}

    def test_generated_snapshot_matches_inputs(self):
        self.assertEqual(signature(),self.b.LevelTalents.signature)

    def test_known_unlocks_match_client_data(self):
        with (ROOT/'work/set-builder-reference/SpellLevels-71037.csv').open(encoding='utf-8-sig') as f:
            levels={int(r['SpellID']):int(r['SpellLevel']) for r in csv.DictReader(f)}
        for cls,name,spell in [('HUNTER','Pathfinding',5118),('HUNTER','Deadly Aspects',13165),
                ('HUNTER','Improved Mend Pet',136),('HUNTER','Entrapment',13795),
                ('WARRIOR','Improved Berserker Rage',18499),('DRUID','Shredding Attacks',5221),
                ('PALADIN','Improved Righteous Fury',25780),('MAGE','Improved Blizzard',10),
                ('MAGE','Improved Counterspell',2139),('ROGUE','Improved Ambush',8676),
                ('PRIEST','Improved Mana Burn',8129),('SHAMAN','Improved Ghost Wolf',2645),
                ('WARLOCK','Improved Sayaad',712)]:
            self.assertEqual(GATES[cls][name],levels[spell],name)

    def test_all_21600_allocations(self):
        contexts=0
        for cls,profiles in PROFILES.items():
            talents={t[1]:[t[i] for i in range(1,8)] for _,t in self.b.TalentData.classes[cls].talents.items()}
            for role in range(1,len(profiles)+1):
                for mode in ('PvE','PvP'):
                    for level in range(1,61):
                        for legacy in range(6):
                            route=self.b.LevelTalents.classes[cls][role][mode][level][legacy+1]
                            expected=max(0,min(51,level-9+legacy))
                            self.assertEqual(len(route),expected,(cls,role,mode,level,legacy))
                            spent=[0,0,0]
                            ranks=Counter()
                            for c in route:
                                code,name,tree,cap,tier,dependency,required=talents[c]
                                self.assertGreaterEqual(spent[tree],tier)
                                self.assertLess(ranks[code],cap)
                                if dependency:self.assertGreaterEqual(ranks[dependency],required)
                                self.assertGreaterEqual(level,GATES.get(cls,{}).get(name,1),name)
                                ranks[code]+=1
                                spent[tree]+=1
                            rec=self.b.recommendation(cls,level,mode,role,legacy)
                            self.assertEqual(rec.points,expected)
                            self.assertEqual(dict(rec.ranks.items()),dict(ranks))
                            self.assertTrue(rec.optimized)
                            contexts+=1
        self.assertEqual(contexts,21600)

    def test_level_19_hunter_is_a_terminal_build(self):
        pvp=self.ranks('HUNTER',19,'PvP')
        self.assertEqual(pvp,{'Deadly Aspects':5,'Endurance Training':2,'Hawk Eye':3})
        self.assertEqual(self.ranks('HUNTER',19,'PvE'),{'Deadly Aspects':5,'Focused Fire':2,'Lethal Attacks':3})
        # The collector-backed 15-point BM utility reference, verified separately
        # from our 10-point range/pet-survival policy.
        self.assertEqual(self.ranks('HUNTER',19,'PvP',5),{'Deadly Aspects':5,'Endurance Training':3,
            'Focused Fire':2,'Bestial Swiftness':1,'Unleashed Fury':4})
        twenty=self.ranks('HUNTER',20,'PvP')
        self.assertNotIn('Hawk Eye',twenty)
        self.assertIn('Bestial Swiftness',twenty)
        self.assertNotIn('Pathfinding',self.ranks('HUNTER',19,'PvE',5))
        # Track Humanoids is available at 10 in Forever; ranged Survival can use it.
        self.assertEqual(self.ranks('HUNTER',19,'PvP',0,4)['Improved Tracking'],5)
        self.assertEqual(self.b.recommendedProfile('HUNTER',25,'PvP',5),2)
        self.assertIn('Scatter Shot',self.ranks('HUNTER',25,'PvP',5))
        old=next(b for _,b in self.b.TalentData.classes.HUNTER.builds.items() if b.name=='Beast Mastery Hunter PvP / World / Leveling Talent Build')
        old_plan=self.b.TalentPlan('HUNTER',old.id)
        old_ranks=self.b.TalentAllocation(old_plan,19)[0]
        self.assertNotEqual(dict(old_ranks.items()),dict(self.b.recommendation('HUNTER',19,'PvP',None,0).ranks.items()))

    def test_activity_changes_every_class(self):
        for cls in PROFILES:
            self.assertNotEqual(self.ranks(cls,19,'PvP'),self.ranks(cls,19,'PvE'),cls)
        self.assertEqual(self.ranks('MAGE',19,'PvP'),{'Improved Frostbolt':5,'Frostbite':3,'Improved Frost Nova':2})
        priest=self.ranks('PRIEST',19,'PvE')
        self.assertEqual(priest['Wand Specialization'],2)
        self.assertEqual(priest['Spirit Tap'],5)
        self.assertEqual(self.ranks('PRIEST',10,'PvE'),{'Wand Specialization':1})
        self.assertEqual(self.ranks('PRIEST',11,'PvE'),{'Wand Specialization':2})
        self.assertNotIn('Spirit Tap',self.ranks('PRIEST',19,'PvP'))

    def test_solver_matches_exhaustive_search(self):
        # Weak early points can unlock a large late reward; greedy selection fails.
        # The inactive ability and prerequisite further constrain the optimum.
        talents=[['a','Filler',0,3,0,None,0],['b','Immediate',0,3,0,None,0],
                 ['c','Payoff',0,1,3,'a',3],['d','Unavailable',0,2,0,None,0],
                 ['e','Off-tree',1,3,0,None,0],['f','Second payoff',1,1,3,None,0]]
        utilities={'a':((2,2,2),3),'b':((8,5,1),3),'c':((60,),1),'d':((100,100),0),
                   'e':((10,10,10),3),'f':((20,),1)}
        solved=optimize(talents,utilities,0,8)
        brute={}
        for ranks in product(*(range(utilities[t[0]][1]+1) for t in talents)):
            by_code=dict(zip((t[0] for t in talents),ranks))
            spent=[sum(n for t,n in zip(talents,ranks) if t[2]==tree) for tree in range(3)]
            n=sum(ranks)
            if n>8 or spent[0]<min(max(0,n-5),(n+1)//2):continue
            valid=True
            for t,count in zip(talents,ranks):
                if not count:continue
                earlier=sum(v for node,v in zip(talents,ranks) if node[2]==t[2] and node[4]<t[4])
                if earlier<t[4] or (t[5] and by_code[t[5]]<t[6]):valid=False;break
            if valid:
                score=sum(sum(utilities[t[0]][0][:count]) for t,count in zip(talents,ranks))
                brute[n]=max(score,brute.get(n,-1))
        self.assertEqual({n:v[0] for n,v in solved.items()},brute)
        self.assertIn('c',solved[4][1])
        self.assertNotIn('d',solved[8][1])


if __name__=='__main__':unittest.main()
