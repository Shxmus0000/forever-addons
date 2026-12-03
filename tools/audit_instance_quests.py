"""Run the real addon index against the installed Forever QuestieDB baked facts.

Read-only. Produces a per-instance coverage report, without copying the database
into the addon. Runtime/player-specific Questie corrections are not emulated.
"""
from pathlib import Path
from functools import lru_cache
import base64
import json
import re
import struct
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
DB = Path('C:/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/QuestieDB')
sys.path.insert(0, str(ROOT / 'work/lua-test-runtime'))
from lupa.lua51 import LuaRuntime


def cbor(data):
    offset = 0
    def read(size):
        nonlocal offset
        value = data[offset:offset+size]; offset += size
        assert len(value) == size
        return value
    def value():
        byte = read(1)[0]; major, info = byte >> 5, byte & 31
        if major == 7:
            if info in (20,21): return info == 21
            if info in (22,23): return None
            if info in (25,26,27): return struct.unpack({25:'>e',26:'>f',27:'>d'}[info],read({25:2,26:4,27:8}[info]))[0]
            raise ValueError(('CBOR simple', info))
        length = info if info < 24 else int.from_bytes(read({24:1,25:2,26:4,27:8}[info]),'big')
        if major == 0: return length
        if major == 1: return -1-length
        if major == 2: return read(length)
        if major == 3: return read(length).decode('utf-8')
        if major == 4: return [value() for _ in range(length)]
        if major == 5: return {value():value() for _ in range(length)}
        if major == 6: return value()
        raise ValueError(('CBOR major', major))
    result = value(); assert offset == len(data)
    return result


def run():
    metadata={}
    for line in (DB/'QuestieDB_Forever.toc').read_text(encoding='utf-8-sig').splitlines():
        if line.startswith('## '):
            key,sep,val=line[3:].partition(': ')
            if sep: metadata[key]=val
    lua=LuaRuntime(unpack_returned_tuples=True)
    for name in ('wow_mock.lua','party_quest_mock.lua'):
        lua.execute((ROOT/'addons/tests'/name).read_text(encoding='utf-8'))
    for name in (ROOT/'addons/ForeverPartyQuest/ForeverPartyQuest.toc').read_text().splitlines():
        if name.endswith('.lua'):
            lua.execute('assert(loadstring(...))("ForeverPartyQuest",PQ)',(ROOT/'addons/ForeverPartyQuest'/name).read_text(encoding='utf-8'))
    def table(obj):
        if isinstance(obj,(dict,list)):
            return lua.table_from({k:table(v) for k,v in (obj.items() if isinstance(obj,dict) else enumerate(obj,1)) if v is not None})
        return obj
    schema={}
    for kind in ('Quest','Npc','Object','Item'):
        holder=lua.table()
        lua.execute('assert(loadstring((...)))("QuestieDB",select(2,...))',(DB/f'src/meta/{kind.lower()}Meta.lua').read_text(encoding='utf-8'),holder)
        schema[kind]=dict(holder.Meta[kind]['keys'].items())
    @lru_cache(None)
    def decode(key):
        val=metadata.get(key)
        if val is None: return None
        if val.startswith('~'):
            val=''.join(metadata[key+'-'+str(i)] for i in range(1,int(val.strip('~'))+1))
        return cbor(base64.b64decode(val))
    @lru_cache(None)
    def field(kind,id,name):
        index=schema[kind].get(name)
        if index is None: return None
        prefix=f'X-{kind}-{int(id)}-'
        stored=decode(prefix+str(index))
        if stored is not None: return table(stored)
        row=decode(prefix+'S')
        scalar = row.get(index) if isinstance(row,dict) else row[index-1] if row and index<=len(row) else None
        return table(scalar)
    ids=sorted(int(m[1]) for key in metadata if (m:=re.fullmatch(r'X-Quest-(\d+)-S',key)))
    lua.globals().AuditField=field
    lua.globals().AuditIDs=table(ids)
    lua.execute('''
        resetPQ(); PQ.providerReady=true
        PQ.QuestField=function(id,name) return AuditField('Quest',id,name) end
        PQ.QuestIDs=function() return AuditIDs end
        PQ.EntityField=function(kind,id,name) return AuditField(kind,id,name) end
        PQ.MapForArea=function(id) return id end
        AuditZones={private={}}
        QuestieLoader={ImportModule=function(_,name)
            if name=='ZoneDB' then return AuditZones end
            return {Current=1,Wotlk=3,Cata=4}
        end}
    ''')
    lua.execute((DB/'support/Forever/Zones/dungeons.lua').read_text(encoding='utf-8'))
    lua.execute((DB/'support/Forever/Zones/subZoneToParentZone.lua').read_text(encoding='utf-8'))
    lua.execute('''
        local p=AuditZones.private
        local parents=type(p.subZoneToParentZone)=='string' and assert(loadstring(p.subZoneToParentZone))() or p.subZoneToParentZone or {}
        local overrides=type(p.subZoneToParentZoneOverride)=='string' and assert(loadstring(p.subZoneToParentZoneOverride))() or p.subZoneToParentZoneOverride or {}
        for id,parent in pairs(overrides) do parents[id]=parent end
        PQ.ParentArea=function(area) return parents[area] end
    ''')
    lua.execute('PQ.DungeonRecords=function() return AuditZones.private.dungeons end')
    start=time.perf_counter()
    lua.execute('PQ.StartDungeonIndex(); while PQ.dungeonScan do PQ.AdvanceDungeonIndex() end; assert(not PQ.dungeonError,PQ.dungeonError)')
    rows=[]
    for id,d in lua.globals().PQ.dungeons.items():
        qids=sorted(d.quests.keys())
        direct=sorted(d.directQuests.keys()) if d.directQuests is not None else qids
        rows.append(dict(id=id,name=d.name,kind=d.kind or 'unclassified',count=len(qids),directCount=len(direct),quests=qids))
    rows.sort(key=lambda d:(d['kind'],d['name']))
    issues=list(lua.globals().PQ.dungeonIssues.values()) if lua.globals().PQ.dungeonIssues is not None else []
    assert not issues, issues[:3]
    # Every directly categorized quest must survive indexing regardless of player eligibility.
    for quest in ids:
        area=field('Quest',quest,'zoneOrSort')
        instance=lua.globals().PQ.InstanceForArea(area)
        if instance: assert lua.globals().PQ.dungeons[instance].quests[quest], (quest,area)
    report=dict(providerVersion=metadata.get('Version'),questsRead=len(ids),elapsedSeconds=round(time.perf_counter()-start,2),
                instancesWithQuests=sum(d['count']>0 for d in rows),indexErrors=issues,
                scope='Installed baked facts and support catalog; excludes dynamic player corrections and server-only quests.',instances=rows)
    baseline=ROOT/'outputs/ForeverPartyQuest-0.3.3-instance-audit.json'
    if baseline.exists():
        old=json.loads(baseline.read_text())
        if old['providerVersion']==report['providerVersion'] and old['questsRead']==len(ids):
            by_id={d['id']:set(d['quests']) for d in rows}
            for d in old['instances']:
                assert set(d['quests'])<=by_id[d['id']], ('Lost earlier associations',d['name'])
            report['baselineAssociationsPreserved']=True
    out=ROOT/'outputs'/f'ForeverPartyQuest-{lua.globals().PQ.version}-instance-audit.json'
    out.write_text(json.dumps(report,indent=2),encoding='utf-8')
    print(f"Audited {len(ids)} quests across {len(rows)} instances in {report['elapsedSeconds']}s")
    for d in rows: print(f"{d['id']:5} {d['kind']:12} {d['count']:4} {d['name']}")
    print(out)
    return report


if __name__=='__main__': run()
