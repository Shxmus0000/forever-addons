ForeverLifelineDB={bindings="broken",roles=false,colour="unknown"}
local proxy
Settings={
    VarType={String="string"},
    RegisterVerticalLayoutCategory=function(name) assert(name=="Forever Lifeline"); return {} end,
    RegisterProxySetting=function(category,key,kind,label,default,get,set)
        assert(key=="ForeverLifelineUIColor" and kind=="string" and get()==default and default=="Amber")
        proxy={GetValue=get,SetValue=function(_,value) set(value) end}
        return proxy
    end,
    CreateControlTextContainer=function()
        return {Add=function(self,key,text) assert(text:find(key)); self[#self+1]=key end,
            GetData=function(self) return self end}
    end,
    CreateDropdown=function(category,setting,options)
        assert(setting==proxy and #options()==7)
        category.dropdown=true
    end,
    RegisterAddOnCategory=function(category) assert(category.dropdown) end,
}
RAID_CLASS_COLORS={MAGE={r=.25,g=.78,b=.93}}
CLASS_ICON_TCOORDS={MAGE={.25,.5,0,.25}}
UnitClass=function(u) return "Mage",units[u].class end
units.party1.class="MAGE"
fire("PLAYER_LOGIN")
tick()
local party,team=unpack(L.panels)
local one,two=party.byToken.party1,party.byToken.party2
assert(#party.rows==5 and #team.rows==40)
assert(party.actions.driver=="[combat] hide; show")
assert(party.driver:find("group:party",1,true) and team.driver:find("group:raid",1,true))
assert(one.spell1==2061 and one.spell2==527 and one.spell3==6074 and one.unit=="party1")
assert(one.hotSpell.name=="Renew" and one.hot.alpha==1 and two.hot.alpha==0)
assert(one.hp.text=="78%" and one.bar.amount==78)
assert(one.icon:IsShown() and one.icon.texCoords[1]==.25 and one.bar.barColor[3]==.93)
assert(one.nameOffset==7 and two.nameOffset==0)
units.party1.class=opaqueValue
tick()
assert(not one.icon:IsShown() and one.bar.barColor[2]==.43,"restricted class falls back to green")
units.party1.class="MAGE"
assert(not party.byToken.party3.active and not party.byToken.party4.active)
assert(#casts==0 and party.buff.job.unit=="party1" and party.buff.job.spell.id==1244)
assert(party.nextName.text=="For River" and party.nextText.text:find("Fortitude"))
assert(party.buff.caption.text=="Buff next (2)" and party.idleText.text=="")
L.place(party,L.geometry(1,{width=150,height=200}))
tick()
assert(not party.nextName:IsShown() and party.buff.caption.text:find("River") and party.settings:IsShown())
party.buffTip(party.buff)
assert(GameTooltip.lines.River=="Fortitude")
GameTooltip:Hide()
party.buff:GetScript("OnMouseDown")(party.buff,"LeftButton")
units.party1.good={"Fortitude"}
fire("UNIT_AURA","party1"); tick()
hardware(party.buff,"LeftButton")
assert(#casts==0,"A held click must not cast a different buff on release")
units.party1.good={}; tick()
Click(party.skipButton)
assert(party.buff.job.spell.id==14752)
Click(party.skipButton)
hardware(party.buff,"LeftButton")
assert(#casts==1 and casts[1].unit=="party1" and casts[1].id==1244)
tick()
assert(not party.buff.job and party.pending)
hardware(party.buff,"LeftButton"); assert(#casts==1,"Do not cast twice while pending")
tick(2)
assert(party.buff.job.spell.id==1244,"Click alone never confirms the buff")
units.party1.good={"Fortitude"}
fire("UNIT_AURA","party1")
tick()
assert(party.buff.job.spell.id==14752 and not party.pending)
units.party1.name="Someone else"
hardware(party.buff,"LeftButton"); assert(#casts==1,"Roster changed before click")
fire("GROUP_ROSTER_UPDATE"); tick()
units.party1.good[2]="Divine Spirit"
hardware(party.buff,"LeftButton"); assert(#casts==1,"Already buffed before click")
tick()
assert(not party.buff.job,"Group equivalent covers single buff")
assert(party.idleText.text:find("covered") and party.nextName.text=="" and party.nextText.text=="")
units.party1.good={}
units.party1.far=true
fire("UNIT_IN_RANGE_UPDATE","party1"); tick()
assert(not one.active and not party.buff.job)
units.party1.far=false
units.party1.loading=true
fire("UNIT_AURA","party1"); tick()
assert(not party.buff.job and not one.hotSpell)
units.party1.loading=nil
units.party1.restricted=true
fire("UNIT_AURA","party1"); tick()
assert(not party.buff.job and not one.hotSpell)
units.party1.restricted=nil
tick(1.1)
assert(party.buff.job and one.hotSpell,"Retry an incomplete aura read if no second event arrives")
units.party1.bad={{name="Hex",dispelName="Magic"}}
fire("UNIT_AURA","party1"); tick()
assert(one.dispel.spell.name=="Dispel Magic" and one.hotSpell.name=="Renew")
assert(one.line:IsShown() and one.cleanse.text:find("Dispel R") and one.hot.text:find("HoT M"))
assert(one.bar.barColor[1]==.49 and one.icon:IsShown(),"dispel overrides class fill")
assert(one.hot:IsShown() and one.cleanse:IsShown() and not one.hotMark:IsShown())
L.place(party,L.geometry(1))
tick()
assert(party.nextName:IsShown() and party.buff.caption.text:find("Buff next"))
units.party1.good={"Renew"}
fire("UNIT_AURA","party1"); tick()
assert(not one.hotSpell and one.dispel)
units.party1.good={}
units.party1.bad={{name="Plague",dispelName="Disease"}}
fire("UNIT_AURA","party1"); tick()
assert(one.dispel.spell.id==528)
units.party1.hp=100
fire("UNIT_HEALTH","party1")
assert(one.hot.alpha==0)
units.party1.hp=opaqueValue
fire("UNIT_HEALTH","party1")
assert(one.bar.amount==opaqueValue and one.hp.text=="<restricted display>" and one.hot.alpha==opaqueValue)
units.party1.hp=55
units.party1.bad=nil
fire("UNIT_AURA","party1"); tick()
assert(not one.dispel and not one.line:IsShown())
assert(one.bar.barColor[3]==.93,"class fill restored")
cooling=1244; tick(); assert(party.buff.job.spell.id==14752)
unusable=14752; tick(); assert(not party.buff.job)
cooling,unusable=nil,nil
-- Configure through the visible picker, then exercise actual secure attributes.
SlashCmdList.FOREVERLIFELINE()
local settings=assert(ForeverLifelineSettings)
assert(settings.modifiers[1].selected and settings.binds[1].mark:IsShown())
assert(settings.binds[1].caption.text:find("Flash Heal") and settings.toggles[1].status.text=="On")
assert(settings.rows[6].pick.selected and settings.rows[6].role.caption.text=="Heal")
Click(settings.colours[2])
assert(proxy:GetValue()=="Blue" and L.db.colour=="Blue" and party.nextName.color[3]==1)
assert(settings.binds[1].mark.color[3]==1 and settings.colours[2].outline.color[1]==L.SuiteUI.colors.body[1])
proxy:SetValue("Rose")
assert(L.db.colour=="Rose" and settings.binds[1].caption.color[2]==.59)
settings.search:SetText("No matches"); settings.search:GetScript("OnTextChanged")(settings.search)
assert(settings.empty:IsShown() and not settings.rows[1].pick:IsShown() and settings.page.text=="")
Click(settings.modifiers[2]); Click(settings.binds[4])
settings.search:SetText("New Aid"); settings.search:GetScript("OnTextChanged")(settings.search)
Click(settings.rows[1].pick)
modifier="shift-"
hardware(one,"Button4"); assert(casts[#casts].id==90100 and casts[#casts].unit=="party1")
Click(settings.actions[1])
local before=#casts
hardware(one,"Button4"); assert(#casts==before)
Click(settings.rows[1].pick)
local buttons={}
MenuUtil={CreateContextMenu=function(_,fn)
    fn(nil,{CreateButton=function(_,name,cb) buttons[name]=cb end})
end}
Click(settings.rows[1].role); buttons["Group buff"]()
assert(L.byName["New Aid"].role=="buff")
Click(settings.rows[1].role); buttons["Clicks only"]()
assert(L.byName["New Aid"].role=="off")
modifier=nil
L.place(team,L.geometry(2,{width=150,height=200}))
combat=true; fire("PLAYER_REGEN_DISABLED")
assert(not settings.rows[1].pick.enabled)
assert(not settings.actions[1].enabled and not settings.rows[1].role.enabled)
Click(settings.colours[1])
assert(proxy:GetValue()=="Teal" and settings.assign.text:find("locked"))
fire("SPELLS_CHANGED"); tick()
hardware(one,"LeftButton"); hardware(one,"RightButton"); hardware(one,"MiddleButton")
assert(casts[#casts-2].id==2061 and casts[#casts-1].id==527 and casts[#casts].id==6074)
raid=true
for i=1,40 do units["raid"..i]={name="Raider "..i,good={},hp=100} end
units.raid40.hp=52
units.raid40.name="Élïsande"
units.raid40.class="MAGE"
units.raid40.bad={{name="Hex",dispelName="Magic"}}
fire("GROUP_ROSTER_UPDATE"); tick()
assert(team.rows[40].hotSpell and team.rows[40].bar.amount==52)
local last=team.rows[40]
assert(last.title.text=="Élï" and not last.icon:IsShown() and not last.hp:IsShown())
assert(last.title.font==GameFontHighlightSmall)
assert(last.line:IsShown() and last.hotMark:IsShown() and last.hotMark.alpha==1)
last:GetScript("OnEnter")(last)
assert(GameTooltip.title:find("Élïsande") and GameTooltip.lines.Health=="52%")
last:GetScript("OnLeave")(last)
units.raid40.hp=opaqueValue
fire("UNIT_HEALTH","raid40")
assert(last.hotMark.alpha==opaqueValue and last.healthText==nil)
units.raid40.hp=100
fire("UNIT_HEALTH","raid40")
assert(last.hotMark.alpha==0 and last.line:IsShown())
hardware(team.rows[40],"MiddleButton")
assert(casts[#casts].unit=="raid40" and casts[#casts].id==6074)
combat=false
fire("PLAYER_REGEN_ENABLED"); tick()
assert(last.title.text=="Élïsande" and last.hp:IsShown() and last.icon:IsShown())
assert(last.title.font==GameFontHighlight)
assert(not last.hotMark:IsShown() and last.cleanse:IsShown() and last.cleanse.text:find("Dispel R"))
assert(team.buff.job and team.buff.job.unit=="raid1" and team.rows[40]["shift-spell4"]==90100)
book={20217,19740,25898}
fire("SPELLS_CHANGED"); tick()
assert(team.buff.job.spell.id==25898 and not team.rows[1]["shift-spell4"])
unusable=25898; tick()
assert(team.buff.job.spell.id==20217)
units.raid1.good={"Greater Blessing of Kings"}
fire("UNIT_AURA","raid1"); tick()
assert(team.buff.job.unit=="raid2","Do not rotate incompatible blessings")
settings.search:SetText("Might"); settings.search:GetScript("OnTextChanged")(settings.search)
Click(settings.rows[1].role); buttons["Group buff"]()
tick()
assert(team.buff.job.spell.id==19740 and #L.buffs==1 and L.byName["Blessing of Kings"].role=="off")
book={2870,526}
units.raid1.bad={{name="Fever",dispelName="Disease"}}
fire("SPELLS_CHANGED"); tick()
assert(team.rows[1].dispel.spell.id==2870)
units.raid1.bad={{name="Venom",dispelName="Poison"}}
fire("UNIT_AURA","raid1"); tick()
assert(team.rows[1].dispel.spell.id==526)
book={2893,774,139}
units.raid1.hp=50; units.raid1.good={"Rejuvenation"}
fire("SPELLS_CHANGED"); tick()
assert(team.rows[1].dispel.spell.id==2893 and not team.rows[1].hotSpell)
units.raid1.good={}
fire("UNIT_AURA","raid1"); tick()
assert(team.rows[1].hotSpell and team.rows[1].hot.alpha==1)
Click(settings.toggles[3].button); Click(settings.toggles[4].button); tick()
assert(not team.rows[1].hotSpell and not team.rows[1].dispel)
print("Passed Lifeline party/raid health, restricted values, native dispels, HoT priority, secure mouse bindings, buff queue and combat checks.")
