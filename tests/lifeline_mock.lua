local widgets=getmetatable(UIParent).__index
GameFontHighlightSmall,GameFontHighlight="GameFontHighlightSmall","GameFontHighlight"
local set=widgets.SetAttribute
function widgets:SetAttribute(k,v)
    assert(not combat,"Protected attribute changed in combat")
    set(self,k,v)
end
local size=widgets.SetSize
function widgets:SetSize(w,h)
    assert(not combat or not self.protected,"Protected geometry changed in combat")
    size(self,w,h)
end
InCombatLockdown=function() return combat end
IsInRaid=function() return raid end
IsInGroup=function() return true end
function RegisterStateDriver(frame,k,driver)
    assert(not combat and k=="visibility")
    frame.driver=driver
    frame.protected=true
end
function RegisterUnitWatch(row)
    assert(not combat and row.unit)
    row.protected=true
end
casts={}
-- Only this simulated native OnClick may issue a cast in these fixtures.
function SecureActionButton_OnClick(self,mouse)
    local i=({LeftButton=1,RightButton=2,MiddleButton=3,Button4=4,Button5=5})[mouse]
    local prefix=modifier or ""
    if self:GetAttribute(prefix.."type"..i)=="spell" then
        table.insert(casts,{unit=self:GetAttribute("unit"),id=assert(self:GetAttribute(prefix.."spell"..i))})
    end
end
function hardware(b,mouse)
    if b:GetScript("PreClick") then b:GetScript("PreClick")(b,mouse) end
    assert(b:GetScript("OnClick")==SecureActionButton_OnClick,"Secure handler replaced")
    b:GetScript("OnClick")(b,mouse)
    if b:GetScript("PostClick") then b:GetScript("PostClick")(b,mouse) end
end
Enum.SpellBookSpellBank={Player=0}
Enum.SpellBookItemType={Spell=1}
spells={
    [1243]="Fortitude",[1244]="Fortitude",[21562]="Prayer of Fortitude",[14752]="Divine Spirit",
    [139]="Renew",[6074]="Renew",[2061]="Flash Heal",[527]="Dispel Magic",[528]="Cure Disease",
    [90100]="New Aid",[90101]="New Ward",[90102]="New Cleanse",[90103]="New Salve",
    [19740]="Blessing of Might",[20217]="Blessing of Kings",[25898]="Greater Blessing of Kings",
    [2893]="Abolish Poison",[2870]="Cure Disease",[526]="Cure Poison",[774]="Rejuvenation",
}
book={1243,1244,139,6074,2061,527,528,14752,90100,90101,90102,90103}
local function knows(id)
    for _,value in ipairs(book) do if id==value then return true end end
    return false
end
C_SpellBook={
    GetNumSpellBookSkillLines=function() return 1 end,
    GetSpellBookSkillLineInfo=function() return {itemIndexOffset=0,numSpellBookItems=#book} end,
    GetSpellBookItemInfo=function(i,bank)
        assert(bank==0)
        local id=book[i]
        return {name=spells[id],spellID=id,itemType=1,iconID=id+1000,subName=(id==1244 or id==6074) and "Rank 2" or "Rank 1"}
    end,
    IsSpellKnown=knows,
}
C_Spell={
    GetSpellInfo=function(id) if spells[id] then return {name=spells[id],iconID=id+1000} end end,
    IsSpellInRange=function(id,unit) return not units[unit].far and not (blocked==unit and id==1244) end,
    IsSpellUsable=function(id) return id~=unusable end,
    GetSpellCooldown=function(id) return {startTime=CLOCK,duration=id==cooling and 5 or 0} end,
}
units={
    player={name="Self",hp=100,good={"Fortitude","Divine Spirit"}},
    party1={name="River",hp=78,good={}},
    party2={name="Ash",hp=100,good={"Prayer of Fortitude","Divine Spirit"}},
    party3={name="Ember",hp=80,offline=true,good={}},
    party4={name="Rain",hp=0,dead=true,good={}},
}
function UnitName(u) return units[u] and units[u].name end
function UnitGUID(u) return units[u] and "guid:"..units[u].name end
function UnitHealth(u) return units[u].hp end
function UnitHealthMax(u) return 100 end
function UnitExists(u) return units[u]~=nil end
function UnitIsDeadOrGhost(u) return units[u].dead==true end
function UnitIsConnected(u) return not units[u].offline end
function UnitIsVisible(u) return not units[u].away end
function UnitCanAssist(_,u) return not units[u].enemy end
function UnitInRange(u) return not units[u].far end
C_UnitAuras={GetAuraDataByIndex=function(u,i,filter)
    if filter=="HELPFUL" then
        if units[u].loading then error("incomplete") end
        if units[u].restricted then return {name=opaqueValue} end
        local name=units[u].good[i]
        if name then return {name=name} end
    else
        assert(filter=="HARMFUL|RAID")
        return units[u].bad and units[u].bad[i]
    end
end}
local originalSecret=issecretvalue
opaqueValue=setmetatable({},{__tostring=function() error("secret formatted") end})
issecretvalue=function(v) return rawequal(v,opaqueValue) or originalSecret(v) end
function UnitHealthPercent(u,_,curve) assert(curve); return opaqueValue end
C_CurveUtil={CreateCurve=function() return {AddPoint=function() end} end}
function fire(event,arg)
    assert(L.events:IsEventRegistered(event),event)
    L.events:GetScript("OnEvent")(L.events,event,arg)
end
function tick(dt)
    CLOCK=CLOCK+(dt or .5)
    L.events:GetScript("OnUpdate")(L.events,dt or .5)
end
