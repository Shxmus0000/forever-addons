"""Exercise guide imports, source restrictions, form estimates and the real planner UI."""
import sys
import unittest
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from compare_twink_survival import runtime,plan,RACES


class TwinkGuideTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.lua,cls.b=runtime()

    def test_all_allocations_obey_current_prerequisites(self):
        count=0
        for cls,builds in self.b.TwinkGuide.classes.items():
            for _,preset in builds.items():
                for legacy in range(6):
                    rec=self.b.twinkRecommendation(cls,preset.key,legacy)
                    self.assertFalse(isinstance(rec,tuple),(cls,preset.key,legacy,rec))
                    ranks={}; totals=[0,0,0]
                    for _,t in rec.plan.sequence.items():
                        self.assertGreaterEqual(totals[t[3]],t[5])
                        self.assertLess(ranks.get(t[1],0),t[4])
                        if t[6]: self.assertGreaterEqual(ranks.get(t[6],0),t[7])
                        ranks[t[1]]=ranks.get(t[1],0)+1; totals[t[3]]+=1
                    self.assertEqual(sum(totals),10+legacy)
                    self.assertEqual(self.b.TalentPlan(cls,rec.plan.build.id).build.id,rec.plan.build.id)
                    if legacy in (0,5):
                        actual={t[2]:ranks[t[1]] for _,t in rec.plan.data.talents.items() if t[1] in ranks}
                        expected={v[1]:v[2] for _,v in preset.talents[10+legacy].items()}
                        self.assertEqual(actual,expected)
                    count+=1
        self.assertEqual(count,144)

    def test_all_presets_keep_equipment_and_quest_restrictions(self):
        for cls,builds in self.b.TwinkGuide.classes.items():
            for _,preset in builds.items():
                for side,race in zip(("A","H"),RACES[cls]):
                    info,_=plan(self.lua,self.b,cls,preset,side,race,5)
                    previous=self.lua.table()
                    for slot,row in info.set.items():
                        self.assertTrue(self.b.canWear(row.item,info.ctx),(cls,preset.key,slot))
                        self.assertIsNotNone(self.b.routeFor(row,slot,previous),(cls,preset.key,slot))
                        if row.enchant: self.assertTrue(self.b.enchantAllowed(row.enchant,row.item,info.ctx))
                        previous[slot]=row
                    if preset.key in ("flag","armor","holyflag"):
                        self.assertEqual(len(self.b.twinkMissing(info.ctx,info.set,self.lua.table())),0,(cls,side))

    def test_hunter_presets_include_scored_necklace_enchant(self):
        for _,preset in self.b.TwinkGuide.classes.HUNTER.items():
            info,_=plan(self.lua,self.b,"HUNTER",preset,"A",4,5)
            neck=info.set[2]
            self.assertEqual(neck.enchant.spell,1249059,preset.key)
            self.assertEqual(neck.enchant.stats.agi,5)
            self.assertTrue(self.b.enchantAllowed(neck.enchant,neck.item,info.ctx))

    def test_bear_uses_identical_gear_and_armor_does_not_reduce_magic(self):
        preset=self.b.twinkPreset("DRUID","armor")
        info,_=plan(self.lua,self.b,"DRUID",preset,"H",32,5)
        bear=self.b.survivalEstimate(info,"Bear Form",1)
        caster=self.b.survivalEstimate(info,"Caster Form",1)
        self.assertEqual((bear.hp,bear.armor),(3370,1458))
        self.assertEqual((caster.hp,caster.armor),(2643,505))
        self.assertAlmostEqual(bear.effectiveHealth,3370*(1458+2015)/2015)
        self.assertEqual(self.b.survivalEstimate(info,"Bear Form",0).effectiveHealth,bear.hp)
        self.assertLess(self.b.survivalEstimate(info,"Bear Form",.5).effectiveHealth,bear.effectiveHealth)
        self.assertEqual(info.set[9].roll.name,"of Stamina")
        self.assertEqual(info.set[10].roll.name,"of Stamina")
        self.assertEqual(info.set[17].item.id,16768)
        self.assertEqual(info.set[8].enchant.spell,1328948)
        no_legacy,_=plan(self.lua,self.b,"DRUID",preset,"H",32,0)
        self.assertEqual(self.b.survivalEstimate(no_legacy,"Bear Form").armor,1298)

    def test_guide_boot_alternatives_preserve_fang_set_pairing(self):
        for cls,key,boots,belt in (("HUNTER","marks",10411,6468),("ROGUE","swords",19969,10412)):
            info,_=plan(self.lua,self.b,cls,self.b.twinkPreset(cls,key),"A",4,5)
            if cls=="HUNTER": info.ctx.skills[356]=0
            lists=self.b.rankItems(info.ctx,info.profile,"PvP")
            gear,_=self.b.buildSet(lists,self.lua.table_from({8:boots}))
            self.assertEqual(gear[8].item.id,boots)
            self.assertEqual(gear[6].item.id,belt)

    def test_override_filters_missing_choices_and_saved_ui(self):
        self.lua.execute('''
            local ctx={class="DRUID",level=19}
            assert(not B.twinkChoice(ctx,"PvP",{}),"existing automatic plans stay unchanged")
            assert(B.twinkChoice(ctx,"PvP",{guide19="armor"}).key=="armor")
            assert(not B.twinkChoice(ctx,"PvE",{guide19="armor"}))
            ctx.level=20; assert(not B.twinkChoice(ctx,"PvP",{guide19="armor"}))
            UnitClass=function() return "Druid","DRUID" end
            UnitLevel=function() return 19 end
            UnitRace=function() return "Tauren","Tauren",6 end
            UnitFactionGroup=function() return "Horde" end
            ForeverSetBuilderDB={groups={{mode="PvP",target=19,guide19="armor",override=4,
                legacy=5,professionIndex=2,sets={}}}}
            B.InitTalentGuide(ForeverSetBuilderDB)
            B.toggle()
            local f=ForeverSetBuilderFrame
            f.wizard.setStep(4)
            assert(f.planInfo.ctx.guide19=="armor" and f.planInfo.recommendation.plan.build.id=="twink19/armor/5")
            assert(f.planInfo.set[17].item.id==16768)
            assert(f.planInfo.set[9].roll.name=="of Stamina")
            f.stats:Show()
            assert(f.stats.currentForm=="Bear Form")
            f.stats.form:GetScript("OnClick")(f.stats.form)
            assert(f.stats.currentForm=="Caster Form")
            f.stats.form:GetScript("OnClick")(f.stats.form)
            assert(f.stats.currentForm=="Bear Form")
            f.stats:Hide()
            f.spec:GetScript("OnClick")(f.spec)
            local picker
            for _,child in ipairs(f.children or {}) do if child.entries then picker=child end end
            assert(picker and #picker.entries==8)
            local snap=B.snapshotSet(f.runWindow.info,"Guide snapshot")
            assert(snap.guide19=="armor")
            local shared=B.characterPreview({label="Example",groups={{guide19="armor",sets={}}}})
            assert(shared.groups[1].guide19=="armor")
            assert(B.FollowTalentBuild("DRUID","twink19/armor/0",1,true))
            B.db.talentedRank=5
            assert(B.FollowedTalentPlan(1).build.id=="twink19/armor/5")
            UnitLevel=function() return 20 end
            assert(B.FollowedTalentPlan(1).level==19)
            UnitLevel=function() return 19 end
            picker.buttons[2]:GetScript("OnClick")(picker.buttons[2])
            assert(not f.planInfo.ctx.guide19)
            f:Hide()
        ''')
        preset=self.b.twinkPreset("DRUID","armor")
        info,_=plan(self.lua,self.b,"DRUID",preset,"H",32,5)
        lists=self.b.rankItems(info.ctx,info.profile,"PvP")
        # Choosing an available alternative overrides the guide without rewriting it.
        chosen=next(row.item.id for _,row in lists[5].items() if row.item.id!=10399)
        pinned,locks=self.b.buildSet(lists,self.lua.table_from({5:chosen}))
        self.assertEqual(pinned[5].item.id,chosen)
        self.assertEqual(locks[5].item.id,chosen)
        # Two-handed user pins must prevent the guide adding its held off hand.
        weapon=next(row.item.id for _,row in lists[16].items() if row.item.slot==17)
        pinned,_=self.b.buildSet(lists,self.lua.table_from({16:weapon}))
        self.assertIsNone(pinned[17])
        info.ctx.filter="PvP"
        lists=self.b.rankItems(info.ctx,info.profile,"PvP")
        gear,_=self.b.buildSet(lists,self.lua.table())
        self.assertGreater(len(self.b.twinkMissing(info.ctx,gear,self.lua.table())),0)
        for _,row in gear.items(): self.assertTrue(row.source.label.startswith("PvP:"))


if __name__=="__main__": unittest.main()
