"""Reproduce level-19 guide health/armour comparisons using the shipping Lua model.

Not a PvP win-rate simulator. No heals, avoidance, absorbs, consumables or cooldowns.
"""
import argparse
import json
import sys
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT.parent/"work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

# Representative legal race choices. These are disclosed, not an exhaustive racial ranking.
RACES={"DRUID":(8,32),"WARRIOR":(4,32),"PALADIN":(4,16),"SHAMAN":(4,32),
       "HUNTER":(4,32),"ROGUE":(4,2),"PRIEST":(4,16),"MAGE":(64,2),"WARLOCK":(64,2)}


def runtime():
    lua=LuaRuntime(unpack_returned_tuples=True)
    lua.execute((ROOT/"tests/wow_mock.lua").read_text("utf8"))
    lua.execute((ROOT/"tests/set_builder_model_mock.lua").read_text("utf8"))
    b=lua.table()
    for name in (ROOT/"ForeverSetBuilder/ForeverSetBuilder.toc").read_text().splitlines():
        if name.endswith(".lua"):
            lua.execute((ROOT/"ForeverSetBuilder"/name).read_text("utf8"),"ForeverSetBuilder",b)
    lua.globals().B=b
    return lua,b


def plan(lua,b,cls,preset,faction,race,legacy):
    # Two actual professions per character, plus fishing. Crafted sets requiring
    # more are intentionally incomplete and explicitly reported below.
    skills={202:150,356:150}
    skills[197 if cls in ("MAGE","PRIEST","WARLOCK") else 165]=150
    ctx=lua.table_from(dict(class_=cls))
    ctx["class"]=cls; ctx.bit=b.classBits[cls]; ctx.level=19; ctx.faction=faction
    ctx.race=race; ctx.foreign=True; ctx.dual=cls=="ROGUE"; ctx.guide19=preset.key
    ctx.legacy=legacy; ctx.skills=lua.table_from(skills)
    rec=b.twinkRecommendation(cls,preset.key,legacy)
    assert not isinstance(rec,tuple),(cls,preset.key,rec)
    ctx.statTalents=b.statTalentRanks(rec)
    profile=b.profiles[cls][preset.profile]
    lists=b.rankItems(ctx,profile,"PvP")
    gear,locked=b.buildSet(lists,lua.table())
    info=lua.table_from(dict(ctx=ctx,profile=profile,mode="PvP",state=lua.table_from({"enchants":lua.table()}),set=gear))
    return info,rec


def main():
    parser=argparse.ArgumentParser(); parser.add_argument("--output",type=Path,default=ROOT/"outputs/twink19-survival.json")
    args=parser.parse_args(); lua,b=runtime(); rows=[]
    for cls in sorted(RACES):
        for _,preset in b.TwinkGuide.classes[cls].items():
            for side,race in zip(("A","H"),RACES[cls]):
                for legacy in (0,5):
                    info,rec=plan(lua,b,cls,preset,side,race,legacy)
                    forms=("Bear Form","Caster Form") if cls=="DRUID" else (None,)
                    for form in forms:
                        stats=b.survivalEstimate(info,form,1); mixed=b.survivalEstimate(info,form,.5)
                        row=dict(class_=cls,preset=preset.key,build=preset.name,faction=side,race=b.raceStats[race][1],
                                 points=10+legacy,form=form,health=stats.hp,armor=stats.armor,
                                 physicalReduction=stats.reduction,physicalEHP=round(stats.effectiveHealth),
                                 mixedEHP=round(mixed.effectiveHealth),magicEHP=stats.hp,
                                 alternatives=list(b.twinkMissing(info.ctx,info.set,lua.table()).values()),items=[])
                        for slot,piece in sorted(info.set.items()):
                            row["items"].append(dict(slot=slot,id=piece.item.id,name=piece.item.name,
                                suffix=piece.roll.name if piece.roll else None,
                                enchant=piece.enchant.spell if piece.enchant else None))
                        rows.append(row)
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps({"source":b.TwinkGuide.source,"guideUpdated":b.TwinkGuide.updated,
        "assumptions":["Level-19 attacker; Classic armour formula capped at 75% (estimate for Forever)",
            "Unbuffed, permanent gear and enchants; no heals, avoidance, blocks, absorbs, stance, cooldowns or pets",
            "Mixed incoming damage is 50% armour-reduced physical / 50% magic before mitigation",
            "Classic reference base health/attributes with Forever stamina and talents; live client confirmation needed",
            "Representative legal races; Engineering plus Tailoring for cloth, Leatherworking otherwise, Fishing trained",
            "Guide items must satisfy catalogue restrictions; unavailable slots use labelled eligible alternatives"],
        "rows":rows},indent=2),encoding="utf8")
    best=[r for r in rows if r["points"]==15 and r["faction"]=="H" and r["preset"] in ("flag","armor","durable","holy")]
    for r in sorted(best,key=lambda r:r["physicalEHP"],reverse=True):
        print(r["class_"],r["preset"],r["form"],r["health"],r["armor"],r["physicalEHP"],r["mixedEHP"],r["alternatives"])
    print(f"Wrote {len(rows)} scenarios to {args.output}")


if __name__=="__main__": main()
