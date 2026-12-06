local name = "ForeverMinimapMenu"
local outsider = CreateFrame("Button", "OtherMapMinimapButton", Minimap)
local lookalike = CreateFrame("Button", "ForeverUnrelatedMinimapButton", Minimap)
local function click(button, mouse)
    button:GetScript("OnClick")(button, mouse or "LeftButton")
end
local function rows(menu)
    local result = {}
    for _, frame in ipairs(menu.children) do
        if frame.source then result[#result + 1] = frame end
    end
    return result
end
local scheduled = {}
C_Timer.After = function(_, fn) scheduled[#scheduled + 1] = fn end
local function tick()
    local batch = scheduled
    scheduled = {}
    for _, fn in ipairs(batch) do fn() end
end
menuEvent(nil, "ADDON_LOADED", "ForeverProfit")
tick()
assert(not ForeverMinimapMenuMinimapButton)
menuEvent(nil, "ADDON_LOADED", name)
local map = Minimap
Minimap = nil; tick(); Minimap = map
assert(not ForeverMinimapMenuMinimapButton)
Minimap:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -30, -30)
ForeverMinimapMenuDB = {minimapX=-1, minimapY=0}
menuEvent(nil, "PLAYER_LOGIN"); tick()
local hub, menu = ForeverMinimapMenuMinimapButton, ForeverMinimapMenuDropdown
assert(hub:IsVisible() and not menu:IsVisible())
click(hub); assert(menu:IsShown() and #rows(menu)==0)
assert(menu.children[1]:IsShown() and menu.children[1]:GetText():find("No other"))
local source = CreateFrame("Button", "ForeverProfitMinimapButton", Minimap)
source.icon = source:CreateTexture(); source.icon:SetTexture(511)
source:SetPoint("CENTER", Minimap, "CENTER", 34, 31)
local count, last, receiver = 0
source:SetScript("OnClick", function(self, button) count=count+1; last=button; receiver=self end)
menuEvent(nil, "ADDON_LOADED", "ForeverProfit")
menuEvent(nil, "PLAYER_ENTERING_WORLD")
assert(#scheduled == 1); tick()
assert(not source:IsShown() and not menu.children[1]:IsShown() and #rows(menu)==1)
assert(rows(menu)[1].children[1]:GetTexture() == 511)
assert(outsider:IsVisible() and lookalike:IsVisible())
source:Show(); assert(not source:IsShown())
click(rows(menu)[1],"RightButton")
assert(not menu:IsShown() and count==1 and last=="RightButton" and receiver==source)
SlashCmdList.FOREVERMINIMAPMENU()
click(rows(menu)[1]); assert(not menu:IsShown() and count==2 and last=="LeftButton")
click(hub); menu.mouseOver=true; menu:GetScript("OnEvent")(menu); assert(menu:IsShown())
menu.mouseOver=false; hub.mouseOver=true; menu:GetScript("OnEvent")(menu); assert(menu:IsShown())
hub.mouseOver=false; menu:GetScript("OnEvent")(menu); assert(not menu:IsShown())
assert(not menu:IsEventRegistered("GLOBAL_MOUSE_DOWN"))
assert(UISpecialFrames[#UISpecialFrames]=="ForeverMinimapMenuDropdown")
click(hub,"RightButton"); assert(menu:IsShown())
GetCursorPosition = function() local x,y=map:GetCenter(); return x+48,y end
hub:GetScript("OnDragStart")(hub); hub:GetScript("OnDragStop")(hub)
click(hub); assert(not menu:IsShown() and ForeverMinimapMenuDB.minimapX==1)
local _,parent,_,x,y=source:GetPoint(1)
assert(parent==Minimap and x==34 and y==31)
CLOCK=CLOCK+1; click(hub); assert(menu:IsShown() and #rows(menu)==1)
click(hub); assert(not menu:IsShown() and outsider:IsShown() and lookalike:IsShown())
print("Minimap menu passed empty, late load, exact roster, shortcuts, dismissal and saved-position checks.")
