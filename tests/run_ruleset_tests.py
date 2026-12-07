"""Exercise the shipped tooltip, character evidence and two-client group protocol."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime


def client():
    lua = LuaRuntime(unpack_returned_tuples=True)
    folder = root / "ForeverRuleset"
    lua.execute((root / "tests/wow_mock.lua").read_text("utf-8"))
    lua.globals().R = lua.table()
    lua.execute("""
        NOW=100000; time=function() return NOW end; GetTime=time
        world='none'; IsInInstance=function() return world~='none',world end
        Enum={GameRule={HardcoreRuleset=1,RPRuleset=2,PvPRuleset=3},TooltipDataType={Unit=2}}
        flags={false,false,false}; C_GameRules={IsGameRuleActive=function(k) return flags[k] end}
        names={player={'Taylor','Lake'}, party1={'Alex','Oak'},mouseover={'Alex','Pine'}}
        UnitNameUnmodified=function(u) if names[u] then return unpack(names[u]) end end
        secret={}; issecretvalue=function(v) return v==secret end
        UnitIsPlayer=function(u) return names[u]~=nil end
        UnitIsUnit=function(u,other) return u==other end
        UnitIsInMyGuild=function(u) return guild==u end
        UnitCanCooperate=function() return ally end; CheckInteractDistance=function() return near end
        LE_PARTY_CATEGORY_HOME=1; LE_PARTY_CATEGORY_INSTANCE=2
        IsInRaid=function() return false end
        IsInGroup=function(kind) return kind==2 and instanceGroup or (kind~=2 and grouped) end
        GetNumGroupMembers=function() return grouped and 2 or 0 end
        C_Timer={After=function(_,f) timer=f end}
        C_ChatInfo={RegisterAddonMessagePrefix=function(p) reg=p end, IsAddonMessagePrefixRegistered=function(p) return p==reg end,
            InChatMessagingLockdown=function() return locked==true end,
            SendAddonMessage=function(p,msg,dist) sent={p,msg,dist} end}
        TooltipDataProcessor={AddTooltipPostCall=function(t,fn) assert(t==2); callback=fn end}
        data={}; tip={GetUnit=function() return nil,hover or 'mouseover' end,GetPrimaryTooltipData=function() return data end,
            AddDoubleLine=function(_,key,val) assert(key=='Ruleset'); line=val end}
        function show() line=nil; callback(tip,data); return line end
        function fire(e,...) return events.dispatch(nil,e,...) end
    """)
    for file in (folder / "ForeverRuleset.toc").read_text().splitlines():
        if file.endswith(".lua"):
            lua.execute((folder / file).read_text("utf-8"), folder.name, lua.globals().R, name=file)
    return lua


a, b = client(), client()
a.execute("""
    ForeverRulesetDB={known={old={at=0,rule='x'},broken=8}}
    fire('PLAYER_LOGIN'); assert(not R.home() and not next(ForeverRulesetDB.known))
    fire('PLAYER_ENTERING_WORLD'); assert(R.home()=='normal' and show()=='Unknown')
    ally=true; near=true; fire('UPDATE_MOUSEOVER_UNIT'); assert(show()=='Seen on Normal')
    grouped=true; fire('GROUP_ROSTER_UPDATE'); timer()
    assert(sent[2]=='?normal' and sent[3]=='PARTY')
    world='pvp'; instanceGroup=true; fire('PLAYER_ENTERING_WORLD')
    hover='party1'; assert(show()=='Normal (same as you)')
    names.party1={'Alex','Stone'}; fire('GROUP_ROSTER_UPDATE'); assert(show()=='Unknown')
    fire('NAME_PLATE_UNIT_ADDED','party1'); assert(show()=='Unknown')
    guild='party1'; assert(show()=='Normal (same as you)'); guild=nil
    names.party1={'Alex','Slate'}
    fire('CHAT_MSG_ADDON',reg,'pvp','INSTANCE_CHAT','Alex'); assert(show()=='Unknown')
    fire('CHAT_MSG_ADDON',reg,'pvp','WHISPER','Alex Slate'); assert(show()=='Unknown')
    locked=true; fire('CHAT_MSG_ADDON',reg,'pvp','INSTANCE_CHAT','Alex Slate'); assert(show()=='Unknown')
    locked=false; fire('CHAT_MSG_ADDON',reg,secret,'INSTANCE_CHAT','Alex Slate'); assert(show()=='Unknown')
    hover='missing'; assert(show()==nil); hover='party1'; data.guid=secret; assert(show()==nil); data.guid=nil
    names.party1={secret,'Slate'}; assert(show()=='Unknown')
    names.party1={'Alex','Slate'}; timer(); assert(sent[2]=='?normal')
""")
b.execute("""
    names.player={'Alex','Slate'}; flags={false,true,true}; fire('PLAYER_LOGIN'); fire('PLAYER_ENTERING_WORLD')
    assert(R.home()=='rppvp'); grouped=true; instanceGroup=true; world='pvp'
    fire('GROUP_ROSTER_UPDATE'); timer(); assert(sent[2]=='?rppvp' and sent[3]=='INSTANCE_CHAT')
""")
prefix, message, channel = (b.globals().sent[i] for i in (1, 2, 3))
a.globals().fire("CHAT_MSG_ADDON", prefix, message, channel, "Alex Slate")
a.execute("""
    assert(show()=='Not on your ruleset (RP-PvP) · shared')
    timer(); assert(sent[2]=='normal' and sent[3]=='INSTANCE_CHAT')
    timer=nil; fire('PLAYER_REGEN_ENABLED'); assert(timer==nil)
    NOW=NOW+31*86400; assert(show()=='Unknown')
    world='none'; flags={false,true,false}; fire('PLAYER_ENTERING_WORLD'); assert(R.home()=='rp')
    flags={true,true,true}; fire('PLAYER_ENTERING_WORLD'); assert(R.home()=='hardcore')
    SlashCmdList.FOREVERRULESET('normal'); assert(R.home()=='normal')
    SlashCmdList.FOREVERRULESET('auto'); assert(R.home()=='hardcore')
    tip.IsForbidden=function() return true end; assert(show()==nil); tip.IsForbidden=nil
    line=nil; callback(tip,{}); assert(line==nil)
""")
b.execute("""
    ForeverRulesetDB={}; world='pvp'; flags={false,false,false}; fire('PLAYER_LOGIN'); fire('PLAYER_ENTERING_WORLD')
    assert(R.home()==nil); timer(); assert(sent[2]=='?' and sent[3]=='INSTANCE_CHAT')
    guild='mouseover'; assert(show()=='Same as you (guildmate)'); guild=nil
    world='none'; flags[2]=nil; fire('PLAYER_ENTERING_WORLD'); assert(R.home()==nil)
""")
c = client()
c.execute("""
    fire('PLAYER_LOGIN'); fire('PLAYER_ENTERING_WORLD')
    world='pvp'; grouped=true; instanceGroup=true; fire('PLAYER_ENTERING_WORLD')
    Enum.PhaseReason={RuleSet=5,WarMode=2,Sharding=1}
    UnitPhaseReason=function(unit) assert(unit=='mouseover'); return reason end
    local guid='Player-1-example'
    UnitGUID=function() return guid end
    local premade=false
    C_PartyInfo={IsGUIDInGroup=function(id,category)
        assert(id~=secret and category==LE_PARTY_CATEGORY_HOME)
        return premade
    end}
    assert(show()=='Unknown')
    reason=Enum.PhaseReason.RuleSet; assert(show()=='Not on your ruleset')
    for _,other in ipairs({Enum.PhaseReason.WarMode,Enum.PhaseReason.Sharding,secret}) do
        reason=other; assert(show()=='Unknown')
    end
    reason=nil; premade=true; assert(show()=='Normal (same as you)')
    premade=false; assert(show()=='Normal (same as you)')
    reason=Enum.PhaseReason.RuleSet; assert(show()=='Not on your ruleset')
    reason=nil; assert(show()=='Unknown')
    UnitPhaseReason=function() error('unavailable') end; assert(show()=='Unknown')
    UnitPhaseReason=function() return reason end
    reason=Enum.PhaseReason.RuleSet; Enum.PhaseReason={}; assert(show()=='Unknown')
    reason=nil; assert(show()=='Unknown')
    guid=secret; premade=true; assert(show()=='Unknown')
    ForeverRulesetDB.home=nil; guid='Player-1-example'; assert(show()=='Same as you (premade group)')
    premade=false; Enum.PhaseReason.RuleSet=5; reason=5; assert(show()=='Not on your ruleset')
""")
print("Passed Forever Ruleset tooltip, native mismatch, premade membership, restrictions, expiry and two-client sharing checks.")
