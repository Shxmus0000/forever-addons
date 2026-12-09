"""Exercise the shipped tooltip, character evidence and two-client group protocol."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime


def client(whisper=False, missing_player_format="No player named '%s' is currently playing."):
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
        local makeFrame, frames = CreateFrame, {}
        function CreateFrame(...)
            local f=makeFrame(...); frames[#frames+1]=f; return f
        end
        function fire(e,...)
            for _,f in ipairs(frames) do
                if f:IsEventRegistered(e) then f:GetScript('OnEvent')(f,e,...) end
            end
        end
    """)
    if whisper:
        lua.globals().ERR_CHAT_PLAYER_NOT_FOUND_S = missing_player_format
        lua.execute("""
            GameTooltip=tip; visible=true; refreshes=0; sentMessages=0; requests={}
            tip.IsShown=function() return visible end
            tip.RefreshDataNextUpdate=function() refreshes=refreshes+1; show() end
            tip.AddDoubleLine=function(_,key,val)
                if key=='Ruleset' then line=val
                else assert(key=='Whisper'); whisperLine=val end
            end
            function show() line=nil; whisperLine=nil; callback(tip,data); return line end
            ids={mouseover='Player-A',party1='Player-B',player='Player-Self'}
            UnitGUID=function(unit) return ids[unit] end
            members={mouseover=1,party1=2,player=3}
            UnitInBattleground=function(unit) return members[unit] end
            states={CanWhisper=0, CanWhisperGuild=1, Offline=2, WrongFaction=3}
            Enum.ChatWhisperTargetStatus=states
            C_ChatInfo.RequestCanLocalWhisperTarget=function(guid)
                assert(type(guid)=='string')
                requests[#requests+1]=guid
                if failRequest then error('restricted') end
            end
            local function sent() sentMessages=sentMessages+1 end
            SendChatMessage=sent; C_ChatInfo.SendChatMessage=sent; C_ChatInfo.SendAddonMessage=sent
            C_PartyInfo={InviteUnit=sent,RequestInviteFromUnit=sent}
            local timers={}
            function C_Timer.NewTimer(delay,fn)
                local timer={due=NOW+delay,fn=fn,Cancel=function(self) self.cancelled=true end}
                timers[#timers+1]=timer; return timer
            end
            C_Timer.After=C_Timer.NewTimer
            function advance(seconds)
                local stop=NOW+seconds
                while true do
                    local which
                    for i,t in ipairs(timers) do
                        if t.due<=stop and (not which or t.due<timers[which].due) then which=i end
                    end
                    if not which then break end
                    local t=table.remove(timers,which); NOW=t.due
                    if not t.cancelled then t.fn() end
                end
                NOW=stop
            end
            function reply(guid,status) fire('CAN_LOCAL_WHISPER_TARGET_RESPONSE',guid,status) end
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

# Ordinary tooltips can be built before UPDATE_MOUSEOVER_UNIT. Nobody here
# is in trade range, grouped, or running a second copy of the addon.
d = client()
d.execute("""
    ForeverRulesetDB={home="normal",known={["Old Ally"]={rule="rp",source="peer",at=NOW}}}
    fire('PLAYER_LOGIN'); fire('PLAYER_ENTERING_WORLD')
    assert(ForeverRulesetDB.known["Old Ally"].rule=="rp")
    Enum.PhaseReason={RuleSet=5,Sharding=1}
    UnitPhaseReason=function() return reason end
    UnitIsVisible=function() return visible end
    GetGuildInfo=function() return badge end
    InCombatLockdown=function() return combat end
    near=false; ally=false; badge='Autumn Watch'; visible=false
    assert(show()=='Unknown')
    visible=true; reason=1; assert(show()=='Unknown')
    reason=secret; fire('NAME_PLATE_UNIT_ADDED','mouseover'); assert(show()=='Unknown')
    reason=nil; combat=true; assert(show()=='Unknown')
    combat=false; assert(show()=='Seen on Normal')
    assert(ForeverRulesetDB.guilds[badge].rule=='normal')
    names.mouseover={'Robin'}; UnitGUID=function() return 'Player-1-partial' end
    assert(show()=='Seen on Normal' and not ForeverRulesetDB.known.Robin)
    UnitGUID=nil
    names.mouseover={'Robin','Elm'}; badge='Wanderers'
    fire('NAME_PLATE_UNIT_ADDED','mouseover')
    world='pvp'; fire('PLAYER_ENTERING_WORLD'); assert(show()=='Seen on Normal')
    names.mouseover={'Robin','Ash'}; assert(show()=='Guild seen on Normal')
    assert(not ForeverRulesetDB.known['Robin Ash'])
    badge='Unseen'; fire('UPDATE_MOUSEOVER_UNIT'); assert(show()=='Unknown')
    assert(not ForeverRulesetDB.guilds.Unseen)
    badge=secret; assert(show()=='Unknown')
    badge='Wanderers'; reason=5; assert(show()=='Not on your ruleset')
    reason=nil; assert(show()=='Unknown')
    badge='Autumn Watch'; assert(show()=='Guild seen on Normal')
    NOW=NOW+31*86400; assert(show()=='Unknown')
    world='none'; fire('PLAYER_ENTERING_WORLD'); assert(show()=='Seen on Normal')
    SlashCmdList.FOREVERRULESET('pvp')
    assert(not next(ForeverRulesetDB.guilds))
""")

e = client()
e.execute("""
    fire('PLAYER_LOGIN'); fire('PLAYER_ENTERING_WORLD')
    world='pvp'; fire('PLAYER_ENTERING_WORLD')
    WOW_PROJECT_ID=18; guid='Player-1-friend'
    UnitGUID=function() return guid end
    Enum.PhaseReason={RuleSet=5}; UnitPhaseReason=function() return reason end
    local account={playerGuid=guid, clientProgram='WoW', wowProjectID=18, isOnline=true}
    C_BattleNet={GetGameAccountInfoByGUID=function(key)
        assert(key=='Player-1-friend'); return account
    end}
    for _,status in ipairs({'Forever · Roleplay PvP · A - B','WoW: Forever - RP-PvP'}) do
        account.richPresence=status
        assert(show()=='Not on your ruleset (RP-PvP) · Battle.net')
    end
    reason=5; assert(show()=='Not on your ruleset (RP-PvP) · Battle.net')
    account.richPresence=nil; assert(show()=='Not on your ruleset (RP-PvP) · Battle.net')
    names.mouseover={'Other','Player'}; account.richPresence='Forever - Normal - A'
    assert(show()=='Not on your ruleset')
    reason=nil; account.playerGuid='Player-1-another'; assert(show()=='Unknown')
    account.playerGuid=secret; assert(show()=='Unknown')
    account.playerGuid=guid; account.isOnline=false; assert(show()=='Unknown')
    account.isOnline=true; account.wowProjectID=1; assert(show()=='Unknown')
    account.wowProjectID=18; account.richPresence=secret; assert(show()=='Unknown')
    for _,status in ipairs({'Forever - New Mode - PvP','Retail - PvP - X','Friendly PvP','Forever · PvP practice'}) do
        account.richPresence=status; assert(show()=='Unknown')
    end
    account.richPresence='Forever · PvE · Warsong Gulch'
    canaccesstable=function(t) return t~=account end; assert(show()=='Unknown')
    canaccesstable=nil; guid=secret; assert(show()=='Unknown')
    guid=account.playerGuid; account.wowProjectID=0; assert(show()=='Normal (same as you) · Battle.net')
    C_BattleNet=nil; assert(show()=='Normal (same as you) · Battle.net')
    NOW=NOW+31*86400; assert(show()=='Unknown')
""")

w = client(whisper=True)
w.execute("""
    fire('PLAYER_LOGIN'); fire('PLAYER_ENTERING_WORLD')
    for _,zone in ipairs({'none','party','raid','arena'}) do
        world=zone; show(); assert(not whisperLine)
    end
    world='pvp'; hover='player'; show(); assert(not whisperLine)
    hover='mouseover'; members.mouseover=nil; show(); assert(not whisperLine)
    members.mouseover=secret; show(); assert(not whisperLine)
    members.mouseover=1; ids.mouseover=secret; show(); assert(whisperLine=='Unknown')
    advance(1); assert(#requests==0); ids.mouseover='Player-A'

    assert(show()=='Unknown' and whisperLine=='Checking…')
    advance(0.1); hover='party1'; show(); show()
    advance(0.5); assert(#requests==1 and requests[1]=='Player-B')
    hover='mouseover'; show(); reply('Player-B',states.Offline)
    assert(refreshes==0 and whisperLine=='Checking…')
    advance(0.5); assert(#requests==2 and requests[2]=='Player-A')
    reply(secret,states.CanWhisper); reply('Player-Z',states.CanWhisper); assert(refreshes==0)
    reply('Player-A',states.CanWhisper)
    assert(refreshes==1 and whisperLine=='Unconfirmed (check passed)' and line=='Unknown')
    reply('Player-A',states.WrongFaction); assert(refreshes==1)
    hover='party1'; guild=hover; assert(show()=='Normal (same as you)' and whisperLine=='Unavailable (offline)')
    advance(6); assert(#requests==2 and refreshes==1)
    guild=nil; Enum.PhaseReason={RuleSet=5}; UnitPhaseReason=function() return 5 end
    hover='mouseover'; assert(show()=='Not on your ruleset' and whisperLine=='Unconfirmed (check passed)')

    advance(20); show(); advance(0.5); assert(#requests==3)
    advance(5); assert(whisperLine=='Unknown' and refreshes==2)
    reply('Player-A',states.CanWhisper); assert(refreshes==2)
    for _,case in ipairs({{states.WrongFaction,'Unavailable (wrong faction)'},{states.CanWhisperGuild,'Unconfirmed (guild check)'},
                          {secret,'Unknown'},{23,'Unknown'}}) do
        advance(21); show(); advance(0.5); reply('Player-A',case[1]); assert(whisperLine==case[2])
    end
    advance(21); failRequest=true; show(); advance(0.5); assert(whisperLine=='Unknown'); failRequest=false
    local count=#requests
    advance(21); show(); visible=false; advance(1); assert(#requests==count)
    visible=true; show(); data.guid=secret; advance(1); assert(#requests==count); data.guid=nil
    show(); fire('PLAYER_LEAVING_WORLD'); advance(1); assert(#requests==count)
    show(); advance(0.5); fire('PLAYER_LEAVING_WORLD')
    local previous=refreshes; reply('Player-A',states.CanWhisper); advance(6); assert(refreshes==previous)
    C_SocialRestrictions={CanSendChat=function() return false end}
    show(); assert(whisperLine=='Unavailable (chat restricted)')
    C_SocialRestrictions=nil; C_ChatInfo.RequestCanLocalWhisperTarget=nil
    show(); assert(whisperLine=='Unknown' and sentMessages==0)
""")

# The GUID check succeeds, but WoW cannot resolve the same character's full
# name for a real whisper. Exercise both orderings and a different hover.
for localized in ("No player named '%s' is currently playing.", "[Aucun joueur] (%1$s)."):
    chat = client(whisper=True, missing_player_format=localized)
    chat.execute("""
        fire('PLAYER_LOGIN'); fire('PLAYER_ENTERING_WORLD'); world='pvp'
        local function failure(name)
            local fmt=ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("%%1%$s","%%s")
            fire('CHAT_MSG_SYSTEM',string.format(fmt,name))
        end
        hover='mouseover'; show(); advance(0.5); reply('Player-A',states.CanWhisper)
        assert(whisperLine=='Unconfirmed (check passed)')
        failure('Alex'); failure('Alex Other'); failure('Alex Pine-Realm'); fire('CHAT_MSG_SYSTEM',secret)
        fire('CHAT_MSG_WHISPER_INFORM','manual message',secret)
        assert(whisperLine=='Unconfirmed (check passed)')
        failure('alex pine'); assert(whisperLine=='Player not found' and line=='Unknown')
        advance(21); show(); assert(whisperLine=='Player not found' and #requests==1)
        advance(40); show(); advance(0.5); failure('Alex Pine')
        reply('Player-A',states.CanWhisper); advance(5)
        assert(whisperLine=='Player not found' and #requests==2)

        grouped=true; names.party1={'Alex','Oak'}
        failure('Alex Oak'); hover='party1'; show(); assert(whisperLine=='Player not found')
        GetUnitName=function(u) if u=='party1' then return 'Alex Oak-Realm' end end
        fire('CHAT_MSG_WHISPER_INFORM',secret,'Alex Oak-Other'); assert(whisperLine=='Player not found')
        fire('CHAT_MSG_WHISPER_INFORM',secret,'Alex Oak-Realm'); assert(whisperLine=='Sent recently')
        hover='mouseover'; show(); assert(whisperLine=='Player not found')
        fire('CHAT_MSG_WHISPER_INFORM','hello','Alex'); assert(whisperLine=='Player not found')
        failure('Alex Oak'); hover='party1'; show(); assert(whisperLine=='Player not found')

        fire('PLAYER_LEAVING_WORLD'); show(); failure('Alex Oak'); advance(0.5)
        assert(whisperLine=='Player not found' and #requests==2)
        fire('PLAYER_LEAVING_WORLD'); world='none'; failure('Alex Oak')
        world='pvp'; show(); advance(0.5); assert(#requests==3 and whisperLine=='Checking…')
        reply('Player-B',states.CanWhisperGuild); assert(whisperLine=='Unconfirmed (guild check)')
        assert(sentMessages==0)
    """)
print("Passed Forever Ruleset tooltip, whisper preflight and actual chat outcomes, restrictions, expiry and sharing checks.")
