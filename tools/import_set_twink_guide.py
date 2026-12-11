"""Extract item/spell identities and talent ranks, not article prose, from Mocha's guide.

Usage: python tools/import_set_twink_guide.py <saved HTML>
The source snapshot is local research only; the addon ships factual selections.
"""
import argparse
import json
import re
from pathlib import Path

from bs4 import BeautifulSoup

ROOT = Path(__file__).resolve().parents[1]
URL = "https://xpoff.com/threads/mochas-all-classes-level-19-forever-twink-master-guide.103698/"
CLASSES = "DRUID HUNTER MAGE PALADIN PRIEST ROGUE SHAMAN WARLOCK WARRIOR".split()
SLOTS = dict(Head=1, Neck=2, Shoulders=3, Back=15, Chest=5, Wrist=9,
             Gloves=10, Belt=6, Legs=7, Feet=8, Weapon=16, Ranged=18,
             Relic=18, Quiver=20, Ammo=0)
SLOTS.update({"Ring 1":11,"Ring 2":12,"Trinket 1":13,"Trinket 2":14,"Main Hand":16,"Off Hand":17})

# Our labels and explicit mappings to the guide's gear, enchant and talent sections.
PRESETS = {
 "DRUID":[("healer","Restoration",3,0,0,0),("flag","Flag carrier: shifting",4,1,1,1),("armor","Flag carrier: armour",4,1,1,2)],
 "HUNTER":[("marks","Marksmanship",2,0,0,0),("flag","Flag carrier",2,1,1,0)],
 "MAGE":[("frost","Frost",3,0,0,0),("flag","Flag carrier",3,1,1,0)],
 "PALADIN":[("ret","Retribution",3,0,0,0),("holy","Holy",1,1,1,1),("flag","Flag carrier: Retribution",2,2,2,2),("holyflag","Flag carrier: Holy",1,2,3,1)],
 "PRIEST":[("holy","Holy",2,0,0,0),("disc","Discipline",1,0,0,1)],
 "ROGUE":[("swords","Combat swords",2,0,0,0),("flag","Flag carrier",2,1,1,0),("dagger","Dagger hybrid",2,0,0,1)],
 "SHAMAN":[("elemental","Elemental",1,0,0,0),("enhance","Enhancement",2,1,1,1),("resto","Restoration",3,2,2,2),("flag","Flag carrier",4,3,3,2)],
 "WARLOCK":[("durable","Affliction: survival",1,0,0,0),("damage","Affliction: damage",1,0,0,1)],
 "WARRIOR":[("combat","Combat: shield",3,0,0,0),("flag","Flag carrier",3,1,1,1)],
}


def lua(value):
    if isinstance(value, dict):
        return "{" + ",".join("["+lua(k)+"]="+lua(v) for k,v in value.items()) + "}"
    if isinstance(value, list):
        return "{" + ",".join(map(lua,value)) + "}"
    if isinstance(value, str):
        return json.dumps(value,ensure_ascii=False)
    return str(value)


def sections(html):
    soup=BeautifulSoup(html,"html.parser")
    posts=soup.select_one(".message-body").select(".bbCodeSpoiler-content")[:9]
    assert len(posts)==9, "Guide class structure changed"
    result=[]
    for post in posts:
        for a in post.select("a[href]"):
            m=re.search(r"(item|spell)=(\d+)",a["href"])
            if m: a.replace_with(a.get_text(" ",strip=True)+" {"+m[1]+":"+m[2]+"}")
        for br in post.select("br"): br.replace_with("\n")
        result.append([s.strip() for s in post.get_text().splitlines() if s.strip()])
    return result


def choices(text,kind):
    result=[]
    faction=None
    for match in re.finditer(r"\b([AH]):|\[([^\]]+)\]\s*\{item:(\d+)\}|\{spell:(\d+)\}",text):
        side,name,item,spell=match.groups()
        if side: faction=side; continue
        if (kind=="gear" and not item) or (kind=="enchants" and not spell): continue
        entry={"id":int(item or spell)}
        if faction: entry["faction"]=faction
        suffix=name and re.search(r"\b(of (?:Stamina|the Eagle|Shadow Wrath))$",name)
        if suffix: entry["suffix"]=suffix[1]
        if entry not in result: result.append(entry)
    return result


def extract(lines):
    groups={"gear":[],"enchants":[],"talents":[]}
    section=None
    for line in lines:
        header=re.match(r"^([1-5])\. ",line)
        if header:
            section={"1":"gear","2":"enchants","4":"talents"}.get(header[1]); continue
        if not section: continue
        if section=="talents":
            match=re.match(r"(10|15) points(?: \([^)]*\))?:\s*(.*)",line)
            if match:
                count,body=match.groups()
                ranks=[[name.strip(),int(n)] for name,n in re.findall(r"([^;{}]+?)\s*\{spell:\d+\}\s*(\d+)/\d+",body)]
                if not ranks and "above" in body: ranks=groups[section][0][10]
                assert sum(n for _,n in ranks)==int(count),(line,ranks)
                groups[section][-1][int(count)]=ranks
            elif (not groups[section] or 15 in groups[section][-1]) and line in {
                "Resto healer","FC: Stamina / shifting","FC alternative: armor / Bash","Marksman utility",
                "Frost control / FC","Ret combat","Holy healer / Holy FC","Ret FC alternative",
                "Holy healing / support","Discipline support alternative","Mocha's best swords build: Riposte",
                "Dagger hybrid","Elemental","Enhancement","Restoration","Affliction: durable pressure",
                "Affliction damage alternative","Combat: Piercing Howl","FC: Last Stand"}:
                groups[section].append({})
            continue
        key,sep,body=line.partition(":")
        if key in SLOTS:
            slot=SLOTS[key]
            if slot and groups[section]:
                # Retain the primary hand/shield pair when the guide also lists a 2H swap.
                if slot==16 and key=="Weapon" and slot in groups[section][-1]: continue
                groups[section][-1][slot]=choices(body,section)
        elif line.endswith(":") and "{" not in line and key!="Weapon swaps":
            groups[section].append({})
    return groups


def main():
    parser=argparse.ArgumentParser(); parser.add_argument("html",type=Path)
    args=parser.parse_args()
    result={}
    for cls,lines in zip(CLASSES,sections(args.html.read_text("utf8"))):
        data=extract(lines)
        result[cls]=[]
        for key,label,profile,g,e,t in PRESETS[cls]:
            result[cls].append(dict(key=key,name=label,profile=profile,gear=data["gear"][g],
                                    enchants=data["enchants"][e],talents=data["talents"][t]))
    # Context-dependent references in the source are not additional slot choices.
    for cls in ("HUNTER","ROGUE"):
        for build in result[cls]:
            for slot,other in ((6,19969),(8,10412)):
                build["gear"][slot]=[o for o in build["gear"][slot] if o["id"]!=other]
    # Explicitly withdrawn by the author; let the ordinary eligible ranking fill it.
    result["SHAMAN"][1]["gear"][16]=[]
    for option in result["WARRIOR"][1]["gear"][17]:
        if option["id"]==5443: option.pop("faction",None)
    # The dagger variant uses the guide's named Ambush weapon swap.
    result["ROGUE"][2]["gear"]=dict(result["ROGUE"][2]["gear"])
    result["ROGUE"][2]["gear"][16]=[{"id":1935}]
    result["ROGUE"][2]["gear"][17]=[{"id":5191}]
    result["ROGUE"][2]["enchants"]=dict(result["ROGUE"][2]["enchants"])
    result["ROGUE"][2]["enchants"][16]=[{"id":20031}]
    out=ROOT/"ForeverSetBuilder/TwinkGuideData.lua"
    out.write_text("-- Generated factual selections; see tools/import_set_twink_guide.py and DataNotices.txt.\nlocal _, B = ...\nB.TwinkGuide={source="+lua(URL)+',updated="2026-12-07",classes={\n'+
                   "\n".join(cls+"="+lua(builds)+"," for cls,builds in result.items())+"\n}}\n"+SUPPLEMENTS,encoding="utf8",newline="\n")
    print(f"Imported {sum(map(len,result.values()))} level-19 presets across {len(result)} classes")


SUPPLEMENTS='''
-- Verified missing catalogue facts: EverlookDB 71309 / ForeverDB 71346.
local found=false
for _,item in ipairs(B.items) do if item.id==6332 then found=true end end
if not found then
    local source=#B.sources+1
    B.sources[source]={label="Drop: Lady Vespira • Darkshore (BoE; also traded on the AH)",level=19}
    B.items[#B.items+1]={id=6332,name="Black Pearl Ring",level=19,ilvl=24,quality=3,slot=11,
        cls=4,sub=0,icon=133347,limit=-6332,stats={sta=2,int=2,spi=6},effects={},sources={source}}
    B.binding[6332]=2
end
-- The proc has no assumed uptime or health contribution in the durability model.
found=false
for _,enchant in ipairs(B.enchants) do if enchant.spell==20032 then found=true end end
if not found then
    B.enchants[#B.enchants+1]={spell=20032,enchant=1898,name="Enchant Weapon - Lifestealing",
        cls=2,sub=189939,stats={},mats={14344,6,12808,6,12803,6},
        route="Enchanter • provide reagents and use the trade window; proc excluded from stat estimates"}
end
'''

if __name__=="__main__": main()
