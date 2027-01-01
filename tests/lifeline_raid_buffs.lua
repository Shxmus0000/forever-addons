-- A battleground can hide the aura list while allowing specific spell queries.
raid=true
spells[1126],spells[21849],spells[467]="Mark of the Wild","Gift of the Wild","Thorns"
book={1126,21849,467,774}
for i=1,40 do
    units["raid"..i]={name="Raider"..i,hp=90,good={"Mark of the Wild","Thorns"},realm="Home"}
end
units.raid3.good={"Gift of the Wild","Thorns"}
units.raid40.good={"Thorns"}
local originalGUID=UnitGUID
function UnitGUID(unit)
    if units[unit].hideID then return opaqueValue end
    return originalGUID(unit)
end
function UnitFullName(unit) return units[unit].name,units[unit].realm end
local indexed=C_UnitAuras.GetAuraDataByIndex
C_UnitAuras.GetAuraDataByIndex=function(unit,i,filter)
    if filter=="HELPFUL" and unit:match("^raid") and not units[unit].readable then
        error("Cannot enumerate auras")
    end
    return indexed(unit,i,filter)
end
local requests,hidden=0,{}
C_Secrets={ShouldSpellAuraBeSecret=function(id) return hidden[spells[id]]==true end}
C_UnitAuras.GetAuraDataBySpellName=function(unit,name,filter)
    assert(filter=="HELPFUL")
    requests=requests+1
    local row=units[unit]
    if row.fails==name then error("Not available") end
    if row.secret==name then return opaqueValue end
    for _,buff in ipairs(row.good) do
        if name==buff then return {name=buff} end
    end
end
fire("PLAYER_LOGIN"); tick()
local team=L.panels[2]
local b=team.buff
assert(b.job and b.unit=="raid40" and b.spell1==21849,team.idleText.text)
assert(b.caption.text=="Buff next (1)" and not team.rows[40].hotSpell)
local reads=requests
tick(.5)
assert(requests==reads and reads<=120,"Do not repeat every query while rendering")
units.raid40.good[2]="Mark of the Wild"
hardware(b,"LeftButton")
assert(#casts==0,"A single-target aura landed while the group buff was queued")
tick()
assert(not b.job and team.idleText.text:find("covered"))

-- A hidden GUID can still have a public, realm-qualified identity.
local last=units.raid40
last.hideID=true
last.good={}
last.secret="Thorns"
fire("UNIT_AURA","raid40"); tick()
assert(b.unit=="raid40" and b.spell1==21849 and b.caption.text=="Buff next (1)")
last.realm="Other"
hardware(b,"LeftButton")
assert(#casts==0,"Same display name on another realm must cancel the click")
tick()
hardware(b,"LeftButton")
assert(#casts==1 and casts[1].unit=="raid40" and casts[1].id==21849)
tick()
assert(team.pending and not b.job)
last.good={"Gift of the Wild","Thorns"}
last.secret=nil
fire("UNIT_AURA","raid40"); tick()
assert(not team.pending and not b.job and team.idleText.text:find("covered"))
last.realm=opaqueValue
last.good={}
fire("GROUP_ROSTER_UPDATE"); tick()
assert(not b.job and not team.manualButton:IsShown(),"Never queue an unidentified raid slot")
last.realm="Home"
last.good={"Thorns"}
last.fails="Mark of the Wild"
fire("UNIT_AURA","raid40"); tick()
assert(not b.job and team.manualButton:IsShown(),"An unreadable alternate rank or version is not a miss")
last.fails=nil
hidden["Gift of the Wild"]=true
fire("UNIT_AURA","raid40"); tick()
assert(not b.job and team.manualButton:IsShown(),"Restricted nil cannot confirm a missing aura")
hidden["Gift of the Wild"]=nil
fire("UNIT_AURA","raid40"); tick()
assert(b.job and not team.manualButton:IsShown())
last.secret="Mark of the Wild"
hardware(b,"LeftButton")
assert(#casts==1,"A verified click cannot turn into a manual one")
tick()
assert(not b.job and not b.type1)

-- Manual review is opt-in, still one click per cast, and never reports coverage.
units.raid25.good={"Gift of the Wild"}
units.raid25.secret="Thorns"
units.raid26.offline=true
units.raid26.good={}
units.raid27.dead=true
units.raid27.good={}
units.raid28.far=true
units.raid28.good={}
fire("GROUP_ROSTER_UPDATE"); tick()
Click(team.manualButton)
assert(#casts==1 and b.job.manual and b.unit=="raid25" and b.spell1==467)
assert(b.caption.text:find("Manual") and team.skipButton.enabled)
Click(team.skipButton)
assert(b.unit=="raid40" and b.job.manual and #casts==1)
hardware(b,"LeftButton")
assert(#casts==2 and casts[2].unit=="raid40")
tick()
assert(team.pending and not b.job)
tick(2)
assert(not b.job and team.manualButton:IsShown() and not team.idleText.text:find("covered"))
Click(team.manualButton)
units.raid25.secret=nil
units.raid25.good[2]="Thorns"
hardware(b,"LeftButton")
assert(#casts==2,"Newly covered manual recipient")
tick()
assert(b.job.manual and b.unit=="raid40")
combat=true; fire("PLAYER_REGEN_DISABLED"); tick()
combat=false; fire("PLAYER_REGEN_ENABLED"); tick()
assert(not b.job and team.manualButton:IsShown(),"Manual review does not persist through combat")
L.place(team,L.geometry(2,{width=150,height=200}))
tick()
Click(team.manualButton)
assert(b.caption.text:find("Manual") and b.unit=="raid40")
last.readable=true
last.good={"Mark of the Wild","Thorns"}
fire("UNIT_AURA","raid40"); tick()
assert(not b.job and not team.manualButton:IsShown() and b.caption.text:find("covered"))

-- Unit events for the player or their subgroup can use a party alias.
function UnitInRaid(unit) return ({player=40,party1=3})[unit] end
last.good={"Mark of the Wild"}
fire("UNIT_AURA","player"); tick(.08)
assert(b.unit=="raid40" and b.spell1==467)
last.good[2]="Thorns"
units.raid3.good={"Thorns"}
local normalRange=UnitInRange
function UnitInRange(unit)
    if unit=="raid3" then return false,false end
    return normalRange(unit),true
end
fire("UNIT_AURA","player"); fire("UNIT_AURA","party1"); tick(.08)
assert(b.unit=="raid3" and b.spell1==21849,"Unknown generic range must allow a successful spell range check")

-- All 40 lists and individual queries can be unavailable for the entire match.
book={1126}
for i=1,40 do
    local row=units["raid"..i]
    row.readable,row.dead,row.offline,row.far=nil,nil,nil,nil
end
C_UnitAuras.GetAuraDataBySpellName=nil
fire("SPELLS_CHANGED"); tick()
assert(team.manualButton:IsShown() and not b:IsShown() and not b.type1)
team.manualButton:GetScript("OnEnter")(team.manualButton)
assert(GameTooltip.title:find("Manual") and GameTooltip.lines[2]:find("without casting"))
GameTooltip:Hide()
Click(team.manualButton)
assert(b:IsShown() and b.unit=="raid1" and b.spell1==1126)
team.skipButton:GetScript("OnClick")(team.skipButton,"RightButton")
assert(team.manualButton:IsShown() and not b.type1 and #casts==2)
Click(team.manualButton)
hardware(b,"LeftButton")
fire("GROUP_ROSTER_UPDATE"); tick()
assert(team.pending and not b.type1 and #casts==3)
tick(2)
for i=2,40 do
    assert(b.unit=="raid"..i and b.job.manual)
    Click(team.skipButton)
end
assert(team.manualButton:IsShown() and not b.type1 and #casts==3)
-- A hidden aura in slot one must not obscure a readable buff in slot two.
units.raid1.readable=true
units.raid1.good={opaqueValue,"Gift of the Wild"}
fire("UNIT_AURA","raid1"); tick()
Click(team.manualButton)
assert(b.unit=="raid2")
C_UnitAuras.GetUnitAuraBySpellID=function(unit,id)
    if unit=="raid2" and id==21849 then return {isHelpful=true} end
end
fire("UNIT_AURA","raid2"); tick()
assert(b.unit=="raid3","A readable group buff ID confirms coverage even without its name")
C_Secrets.ShouldAurasBeSecret=function() return true end
C_Secrets.ShouldSpellAuraBeSecret=nil
units.raid1.good={}
fire("UNIT_AURA","raid1"); tick()
assert(b.unit=="raid1" and b.job.manual,"A restricted empty list cannot prove a buff is missing")
C_Secrets=nil
raid=false
fire("GROUP_ROSTER_UPDATE"); tick()
assert(not team.reviewed and L.panels[1].buff.job and not L.panels[1].buff.job.manual)
print("Passed Lifeline restricted raid buff lists, family queries, recipient checks and manual review.")
