local pending={}
C_Timer.After=function(_,fn) pending[#pending+1]=fn end
local function flush()
    local callbacks=pending
    pending={}
    for _,cb in ipairs(callbacks) do cb() end
end
Enum.EditModeLayoutType={Preset=0,Account=1,Character=2}
HUD_EDIT_MODE_SETTING_CHAT_FRAME_WIDTH, HUD_EDIT_MODE_SETTING_CHAT_FRAME_HEIGHT = "Width", "Height"
HUD_EDIT_MODE_REVERT_CHANGES, HUD_EDIT_MODE_RESET_POSITION = "Revert Changes", "Reset To Default Position"
MinimalSliderWithSteppersMixin = {Label = {Right = 2}, Event = {OnValueChanged = "OnValueChanged"}}
local originalCreate=CreateFrame
local widgets=getmetatable(UIParent).__index
function widgets:SetPropagateKeyboardInput(v) self.propagate=v end
function widgets:SetMovable(v) self.movable=v end
local shift
function IsShiftKeyDown() return shift end
function CreateFrame(kind,name,parent,template)
    local f=originalCreate(kind,name,parent,template)
    if template=="EditModeSystemSelectionTemplate" then
        function f:SetSystem(system) self.system=system end
        function f:ShowHighlighted() self.selected=false; self:Show() end
        function f:ShowSelected() self.selected=true; self:Show() end
    elseif template=="MinimalSliderWithSteppersTemplate" then
        function f:Init(value,low,high,steps,formatters)
            assert(steps==high-low and formatters[2](300.7)==301)
            self.low,self.high,self.value=low,high,value
        end
        function f:SetValue(value)
            local old=self.value
            self.value=math.max(self.low,math.min(self.high,value))
            if old~=self.value then self:TriggerEvent("OnValueChanged",self.value) end
        end
    end
    return f
end
EventRegistry=CreateFrame("Frame")
local manager={}
function manager:IsInitialized() return self.layoutInfo~=nil end
function manager:IsEditModeActive() return self.editing end
function manager:GetLayouts() return self.layoutInfo.layouts end
function manager:SetHasActiveChanges(v) self.dirty=v end
function manager:UpdateLayoutInfo(v) self.layoutInfo=v; self.dirty=false end
function manager:CheckForSystemActiveChanges() self.dirty=self.nativeDirty or false end
function manager:ClearSelectedSystem() self.nativeSelected=false end
function manager:SelectSystem() self.nativeSelected=true end
function manager:SetSnapPreviewFrame(target) self.preview=target end
function manager:ClearSnapPreviewFrame() self.preview=nil end
function manager:IsSnapEnabled() return self.snap end
EditModeMagnetismManager={ApplyMagnetism=function(_,target)
    assert(target.Selection==L.preview.overlay and target:GetScale()==1)
    target:ClearAllPoints()
    target:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",0,100)
end}
function manager:ShowNewLayoutDialog() end
fire("PLAYER_LOGIN")
EditModeManagerFrame=manager
fire("ADDON_LOADED","Blizzard_EditMode")
events.dispatch(nil,"ADDON_LOADED","ForeverMeter")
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
local preview=assert(ForeverLifelineEditPreview)
local overlay,panel=preview.overlay,preview.controls
local party,raidPanel=unpack(L.panels)
local function run(frame,name,...)
    frame:GetScript(name)(frame,...)
end
local function selectPreview()
    run(overlay,"OnMouseDown","LeftButton")
    assert(panel:IsVisible() and overlay.selected and preview.grip:IsVisible())
    assert(panel.title.text==overlay.system:GetSystemName())
end
local function move(x,y,w,h)
    selectPreview()
    run(overlay,"OnDragStart")
    assert(manager.preview==preview.snapTarget and preview.movable)
    preview:ClearAllPoints()
    preview:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",x,y)
    run(overlay,"OnDragStop")
    assert(not manager.preview and not preview.movable)
    run(preview.grip,"OnMouseDown","LeftButton")
    assert(preview.resizable and preview.sizing=="BOTTOMRIGHT")
    preview:SetSize(w,h)
    run(preview,"OnSizeChanged",w,h)
    run(preview.grip,"OnMouseUp")
    assert(not preview.resizable and panel.widthSlider.value==w and panel.heightSlider.value==h)
end
assert(preview.index==1 and preview:IsShown() and preview.rows[5]:IsVisible() and not preview.rows[6]:IsVisible())
assert(party.driver:find("[nocombat] hide",1,true) and not panel:IsShown() and not preview.grip:IsShown())
assert(not preview.rows[1].protected and not preview.rows[1]:GetScript("OnClick"))
assert(overlay.template=="EditModeSystemSelectionTemplate")
run(overlay,"OnMouseDown","RightButton")
assert(not panel:IsVisible())
selectPreview()
assert(not manager.dirty and not panel.revert.enabled and not panel.reset.enabled)
assert(panel.widthSlider.value==360 and panel.heightSlider.value==284)
local x0,y0=preview:GetRect()
run(panel,"OnKeyDown","RIGHT")
shift=true
run(panel,"OnKeyDown","DOWN")
shift=false
local x1,y1=preview:GetRect()
assert(math.abs(x1-x0-1)<.001 and math.abs(y1-y0+10)<.001)
assert(panel.reset.enabled and manager.dirty and not panel.propagate)
run(panel,"OnKeyDown","F")
assert(panel.propagate)
local px,py=panel:GetRect()
panel.widthSlider:SetValue(515)
panel.heightSlider:SetValue(252)
local nx,ny=panel:GetRect()
assert(preview.width==515 and preview.height==252 and px==nx and py==ny,"slider stays under pointer")
Click(panel.reset)
assert(preview.geometry.x==.025 and preview.geometry.y==.56 and preview.width==515 and not panel.reset.enabled)
manager.nativeDirty=true
Click(panel.revert)
assert(manager.dirty and not panel.revert.enabled and preview.width==360,"native changes survive")
manager.nativeDirty=false
manager:CheckForSystemActiveChanges()
assert(not manager.dirty)
run(panel,"OnKeyDown","ESCAPE")
assert(not panel:IsShown() and preview:IsShown() and not overlay.selected)
selectPreview()
local meter=Meter.windows[1]
run(meter.editOverlay,"OnMouseDown","LeftButton")
assert(not panel:IsShown() and meter.editOverlay.selected)
selectPreview()
assert(not meter.editOverlay.selected,"selection is exclusive across addons")
manager:SelectSystem()
assert(not panel:IsShown())
selectPreview()
manager.snap=true
run(overlay,"OnDragStart")
run(overlay,"OnDragStop")
manager.snap=false
local sx,sy=preview:GetRect()
assert(math.abs(sx)<.001 and math.abs(sy-100)<.001)
Click(panel.revert)
move(270,220,411,306)
assert(manager.dirty and party.width==360 and ForeverLifelineLayouts.PvP[1].width==360)
manager:CheckForSystemActiveChanges(); assert(manager.dirty)
Click(panel.other)
assert(preview.index==2 and panel.widthSlider.low==150 and panel.heightSlider.high==900)
assert(preview.rows[40]:IsVisible() and not panel.revert.enabled and panel.other.text=="Edit party")
panel.widthSlider:SetValue(780)
Click(panel.revert)
assert(preview.width==692 and manager.dirty,"raid revert preserves party edits")
Click(panel.other)
assert(preview.width==411 and panel.widthSlider.low==150)
Click(panel.other)
move(80,120,782,538)
save()
assert(raidPanel.width==782 and party.width==411 and ForeverLifelineLayouts.PvP[2].height==538)
move(0,0,751,490)
selectLayout(2)
assert(preview.width==782,"Revert returns to saved layout")
move(0,0,800,500)
edit(false)
assert(not preview:IsShown() and not panel:IsShown() and raidPanel.width==782)
assert(not party.driver:find("nocombat",1,true))
run(overlay,"OnDragStart")
assert(not preview.movable and not manager.preview)
selectLayout(3)
assert(party.width==360 and raidPanel.width==692)
edit(true)
layouts[2].layoutName="Healing"
save()
assert(not ForeverLifelineLayouts.PvP and ForeverLifelineLayouts.Healing[1].width==411)
selectLayout(1)
selectPreview()
Click(panel.other)
move(40,50,812,550)
manager:ShowNewLayoutDialog()
manager:UpdateLayoutInfo(manager.layoutInfo)
table.insert(layouts,2,{layoutType=1,layoutName="Battleground"})
save(); selectLayout(2)
assert(raidPanel.width==812 and ForeverLifelineDB.layouts[1][2].width==692)
edit(false)
local x,y,w,h=raidPanel:GetRect()
for i,row in ipairs(raidPanel.rows) do
    local a,b,c,d=row:GetRect()
    assert(a>=x-.01 and b>=y-.01 and a+c<=x+w+.01 and b+d<=y+h-69+.01)
    for j=1,i-1 do
        local e,f,g,k=raidPanel.rows[j]:GetRect()
        assert(a+c<=e or e+g<=a or b+d<=f or f+k<=b)
    end
end
raid=true
edit(true)
assert(preview.index==2)
selectPreview()
panel.widthSlider:SetValue(999)
run(overlay,"OnDragStart")
selectLayout(1)
assert(not manager.preview and not preview.dragging and not panel:IsShown() and preview.width==692)
selectPreview()
run(overlay,"OnDragStart")
combat=true
fire("PLAYER_REGEN_DISABLED")
assert(not manager.preview and not preview:IsShown() and not panel:IsShown() and not L.editDraft)
edit(false)
combat=false
fire("PLAYER_REGEN_ENABLED")
assert(not raidPanel.driver:find("nocombat",1,true) and raidPanel.width==692)
L.place(raidPanel,L.geometry(2,{width=640,height=452}))
local small=raidPanel.rows[40]
assert(small.height>=34 and small.hot.width+small.cleanse.width+11<=small.width)
L.place(party,L.geometry(1,{width=300,height=252}))
assert(party.rows[1].height>=34 and party.rows[1].width==300)

-- Both HUD views use the same minimum via sliders, drag bounds and saved data.
local function checkCells(frame,count)
    local left,bottom,w,h=frame:GetRect()
    assert(w==150 and h==200 and frame.top.height==47)
    for i=1,count do
        local row=frame.rows[i]
        local x,y,rw,rh=row:GetRect()
        assert(row:IsShown() and rw>=36 and rh>=14)
        assert(x>=left-.01 and y>=bottom-.01 and x+rw<=left+w+.01 and y+rh<=bottom+h-49+.01)
        for j=1,i-1 do
            local a,b,c,d=frame.rows[j]:GetRect()
            assert(x+rw<=a or a+c<=x or y+rh<=b or b+d<=y,"overlapping compact cells")
        end
    end
end
raid=false
selectLayout(4)
edit(true)
selectPreview()
for index=1,2 do
    assert(preview.index==index and panel.widthSlider.low==150 and panel.heightSlider.low==200)
    assert(preview.bounds[1]==150 and preview.bounds[2]==200)
    local g=L.geometry(index,{width=10,height=-1})
    assert(g.width==150 and g.height==200)
    panel.widthSlider:SetValue(149)
    panel.heightSlider:SetValue(199)
    checkCells(preview,index==1 and 5 or 40)
    assert(L.panels[index].width>150,"live geometry changed before Save")
    if index==1 then Click(panel.other) end
end
Click(panel.revert)
move(25,30,150,200)
save()
edit(false)
selectLayout(1)
assert(party.width==360 and raidPanel.width==692)
selectLayout(4)
checkCells(party,5)
checkCells(raidPanel,40)
assert(party.buff.width+party.skipButton.width+12<party.width)
assert(raidPanel.buff.width+raidPanel.skipButton.width+12<raidPanel.width)
assert(party.rows[1].hp:IsShown() and party.rows[1].hot:IsShown())
assert(not raidPanel.rows[40].hp:IsShown() and not raidPanel.rows[40].cleanse:IsShown())
L.place(raidPanel,L.geometry(2,{width=692,height=200}))
assert(raidPanel.rows[1].hp:IsShown() and raidPanel.rows[1].compact)
L.place(raidPanel,L.geometry(2,{width=150,height=492}))
assert(raidPanel.rows[1].tiny and not raidPanel.rows[1].hp:IsShown())
L.selectColour("Violet")
assert(L.db.colour=="Violet" and ForeverMeterDB.colour=="Amber","standalone colour selection")
assert(#casts==0)
print("Passed Lifeline native controls, Meter coexistence, snap, 150 x 200 layouts, combat cancellation and 40 raid hit areas.")
