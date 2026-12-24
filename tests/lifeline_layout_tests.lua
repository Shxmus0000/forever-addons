local pending={}
C_Timer.After=function(_,fn) pending[#pending+1]=fn end
local function flush()
    local callbacks=pending
    pending={}
    for _,cb in ipairs(callbacks) do cb() end
end
Enum.EditModeLayoutType={Preset=0,Account=1,Character=2}
EventRegistry=CreateFrame("Frame")
local manager={}
function manager:IsInitialized() return self.layoutInfo~=nil end
function manager:IsEditModeActive() return self.editing end
function manager:GetLayouts() return self.layoutInfo.layouts end
function manager:SetHasActiveChanges(v) self.dirty=v end
function manager:UpdateLayoutInfo(v) self.layoutInfo=v; self.dirty=false end
function manager:CheckForSystemActiveChanges() self.dirty=false end
function manager:ShowNewLayoutDialog() end
fire("PLAYER_LOGIN")
EditModeManagerFrame=manager
fire("ADDON_LOADED","Blizzard_EditMode")
local layouts={{layoutType=0,layoutIndex=1},{layoutType=1,layoutName="PvP"},{layoutType=2,layoutName="Character"}}
manager:UpdateLayoutInfo({layouts=layouts,activeLayout=2}); flush()
local function edit(on)
    manager.editing=on
    EventRegistry:TriggerEvent(on and "EditMode.Enter" or "EditMode.Exit")
end
local function save()
    manager:UpdateLayoutInfo(manager.layoutInfo)
    EventRegistry:TriggerEvent("EditMode.SavedLayouts")
    flush()
end
local function selectLayout(i)
    manager.layoutInfo.activeLayout=i
    manager:UpdateLayoutInfo(manager.layoutInfo)
    flush()
end
edit(true)
local overlay=assert(ForeverLifelineEditPreview)
local party,raid=unpack(L.panels)
local function move(x,y,w,h)
    overlay:GetScript("OnDragStart")(overlay)
    overlay:ClearAllPoints()
    overlay:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",x,y)
    overlay:GetScript("OnDragStop")(overlay)
    overlay.grip:GetScript("OnMouseDown")(overlay.grip,"LeftButton")
    overlay:SetSize(w,h)
    overlay.grip:GetScript("OnMouseUp")(overlay.grip)
end
assert(overlay.index==1 and overlay:IsShown())
move(270,220,411,306)
assert(manager.dirty and party.width==360 and ForeverLifelineLayouts.PvP[1].width==360)
manager:CheckForSystemActiveChanges(); assert(manager.dirty)
Click(overlay.switch); move(80,120,782,538)
save()
assert(raid.width==782 and party.width==411 and ForeverLifelineLayouts.PvP[2].height==538)
move(0,0,751,490)
selectLayout(2)
assert(overlay.width==782,"Revert returns to saved layout")
move(0,0,800,500)
edit(false)
assert(not overlay:IsShown() and raid.width==782)
selectLayout(3)
assert(party.width==360 and raid.width==692)
edit(true)
layouts[2].layoutName="Healing"
save()
assert(not ForeverLifelineLayouts.PvP and ForeverLifelineLayouts.Healing[1].width==411)
selectLayout(1)
move(40,50,812,550)
manager:ShowNewLayoutDialog()
manager:UpdateLayoutInfo(manager.layoutInfo)
table.insert(layouts,2,{layoutType=1,layoutName="Battleground"})
save(); selectLayout(2)
assert(raid.width==812 and ForeverLifelineDB.layouts[1][2].width==692)
edit(false)
local x,y,w,h=raid:GetRect()
for i,row in ipairs(raid.rows) do
    local a,b,c,d=row:GetRect()
    assert(a>=x-.01 and b>=y-.01 and a+c<=x+w+.01 and b+d<=y+h-52)
    for j=1,i-1 do
        local e,f,g,k=raid.rows[j]:GetRect()
        assert(a+c<=e or e+g<=a or b+d<=f or f+k<=b)
    end
end
print("Passed Lifeline native Edit Mode drag, resize, layout switch, discard, rename, Save As and all 40 raid hit areas.")
