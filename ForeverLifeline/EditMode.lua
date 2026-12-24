local _, L=...
local manager,roster,draft,copySource,dirty,queued,preview
local defaults={
    {width=360,height=284,x=.025,y=.56},
    {width=692,height=492,x=.025,y=.56},
}

local function clamp(n,lo,hi,fallback)
    if type(n)~="number" or n~=n then return fallback end
    return math.max(lo,math.min(hi,n))
end

local function snapshot(source)
    local result={}
    for i,d in ipairs(defaults) do
        local g=source and type(source[i])=="table" and source[i] or {}
        result[i]={
            width=clamp(g.width,i==1 and 300 or 640,i==1 and 600 or 1200,d.width),
            height=clamp(g.height,i==1 and 252 or 452,i==1 and 510 or 900,d.height),
            x=clamp(g.x,0,1,d.x), y=clamp(g.y,0,1,d.y),
        }
    end
    return result
end

local function ref(info)
    local types=Enum.EditModeLayoutType
    if not info then return end
    if info.layoutType==types.Preset then return L.db.layouts,info.layoutIndex end
    if info.layoutType==types.Account then return ForeverLifelineLayouts,info.layoutName end
    if info.layoutType==types.Character then return L.db.layouts,info.layoutName end
end

local function activeInfo()
    if manager and manager:IsInitialized() then return manager:GetLayouts()[manager.layoutInfo.activeLayout] end
end

local function profile(info)
    local store,key=ref(info)
    if not store or not key then return defaults end
    if type(store[key])~="table" then store[key]=snapshot() end
    return store[key]
end

local function stop()
    if not preview or not preview.dragging then return end
    preview.dragging=nil
    preview:StopMovingOrSizing()
    preview:SetUserPlaced(false)
    local x,y,w,h=preview:GetRect()
    local sw,sh=UIParent:GetWidth(),UIParent:GetHeight()
    if not x or not y or not draft then return end
    draft[preview.index]={width=w,height=h,x=x/math.max(1,sw-w),y=y/math.max(1,sh-h)}
    draft=snapshot(draft)
    dirty=true
    manager:SetHasActiveChanges(true)
    L.showPreview(preview.index)
end

local function makePreview()
    -- Keep the draggable overlay independent of the secure buttons. The
    -- native manager can cancel an edit even as combat lockdown starts.
    local f=CreateFrame("Frame","ForeverLifelineEditPreview",UIParent,"BackdropTemplate")
    f:SetMovable(true)
    f:SetResizable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetFrameStrata("DIALOG")
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",function(self) self.dragging=true; self:StartMoving() end)
    f:SetScript("OnDragStop",stop)
    L.SuiteUI.surface(f,"header")
    f.title=L.label(f,"GameFontNormal",10,-10,240)
    f.switch=CreateFrame("Button",nil,f,"UIPanelButtonTemplate")
    f.switch:SetSize(94,24)
    f.switch:SetPoint("TOPRIGHT",-6,-5)
    f.switch:SetScript("OnClick",function() L.showPreview(3-f.index) end)
    f.hint=L.label(f,"GameFontHighlightSmall",10,-33,283)
    f.hint:SetText("Drag to move  ·  Drag the corner to resize")
    f.cells={}
    for i=1,40 do
        local bg=L.SuiteUI.region(f,0,0,1,1,"panel")
        bg:SetColorTexture(.065,.36,.31,.88)
        f.cells[i]=bg
    end
    f.grip=CreateFrame("Button",nil,f)
    f.grip:SetSize(28,28)
    f.grip:SetPoint("BOTTOMRIGHT",-1,1)
    f.grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    f.grip:SetScript("OnMouseDown",function(_,mouse)
        if mouse=="LeftButton" then f.dragging=true; f:StartSizing("BOTTOMRIGHT") end
    end)
    f.grip:SetScript("OnMouseUp",stop)
    return f
end

function L.showPreview(index)
    if not draft or L.locked() then return end
    preview=preview or makePreview()
    preview.index=index
    local g=draft[index]
    local sw,sh=UIParent:GetWidth(),UIParent:GetHeight()
    local w,h=math.min(sw,g.width),math.min(sh,g.height)
    preview:SetResizeBounds(math.min(sw,index==1 and 300 or 640),math.min(sh,index==1 and 252 or 452),
        math.min(sw,index==1 and 600 or 1200),math.min(sh,index==1 and 510 or 900))
    preview:ClearAllPoints()
    preview:SetSize(w,h)
    preview:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",(sw-w)*g.x,(sh-h)*g.y)
    preview.title:SetText(index==1 and "Forever Lifeline · Party" or "Forever Lifeline · Raid")
    preview.switch:SetText(index==1 and "Edit raid" or "Edit party")
    local lines=index==1 and 5 or 10
    local cw,ch=(w+3)/(index==1 and 1 or 4),(h-52)/lines
    for i,cell in ipairs(preview.cells) do
        cell:SetShown(index==2 or i<=5)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT",preview,"TOPLEFT",math.floor((i-1)/lines)*cw,-55-((i-1)%lines)*ch)
        cell:SetSize(cw-3,ch-3)
    end
    preview:Show()
end

function L.applyLayout()
    if L.locked() then return end
    local saved=snapshot(profile(activeInfo()))
    for i,panel in ipairs(L.panels) do L.place(panel,saved[i]) end
end

local function reset()
    if preview then
        if preview.dragging then preview:StopMovingOrSizing(); preview.dragging=nil end
        preview:Hide()
    end
    draft,dirty=nil,nil
    L.applyLayout()
    if manager:IsInitialized() and manager:IsEditModeActive() and not L.locked() then
        draft=snapshot(profile(activeInfo()))
        L.showPreview(preview and preview.index or (L.read(IsInRaid) and 2 or 1))
    end
end

local function refs()
    local list={}
    for i,info in ipairs(manager:GetLayouts()) do
        local store,key=ref(info)
        list[i]={store=store,key=key}
    end
    return list
end

local function contains(list,entry)
    for _,v in ipairs(list) do
        if v.store==entry.store and v.key==entry.key then return true end
    end
end

local function save()
    local now=refs()
    for i,old in ipairs(roster) do
        if old.store and old.key and not contains(now,old) then
            local new=now[i]
            if new and new.store==old.store and #now==#roster and not contains(roster,new) then
                new.store[new.key]=old.store[old.key]
            end
            old.store[old.key]=nil
        end
    end
    if copySource then
        for _,v in ipairs(now) do
            if v.store and v.key and not contains(roster,v) then v.store[v.key]=snapshot(copySource) end
        end
    elseif dirty and draft and #roster==#now then
        local store,key=ref(activeInfo())
        if store and key then store[key]=snapshot(draft) end
    end
    roster,copySource=now,nil
    reset()
end

function L.bindEditMode()
    if manager or not (EditModeManagerFrame and EditModeManagerFrame.GetLayouts and EventRegistry and Enum.EditModeLayoutType) then return end
    manager=EditModeManagerFrame
    roster=manager:IsInitialized() and refs() or {}
    EventRegistry:RegisterCallback("EditMode.Enter",reset,L)
    EventRegistry:RegisterCallback("EditMode.Exit",function()
        copySource,draft,dirty=nil,nil,nil
        if preview then
            if preview.dragging then preview:StopMovingOrSizing(); preview.dragging=nil end
            preview:Hide()
        end
        L.applyLayout()
    end,L)
    EventRegistry:RegisterCallback("EditMode.SavedLayouts",save,L)
    EventRegistry:RegisterCallback("EditMode.NewLayoutCancel",function() copySource=nil end,L)
    hooksecurefunc(manager,"ShowNewLayoutDialog",function(_,info)
        local from=profile(info or activeInfo())
        copySource=snapshot(from==profile(activeInfo()) and draft or from)
    end)
    hooksecurefunc(manager,"CheckForSystemActiveChanges",function()
        if dirty then manager:SetHasActiveChanges(true) end
    end)
    -- Save can rebuild the list before SavedLayouts. Defer revert/switch
    -- handling until after the native save callbacks have used the draft.
    hooksecurefunc(manager,"UpdateLayoutInfo",function()
        if queued then return end
        queued=true
        C_Timer.After(0,function()
            queued=nil
            if manager:IsInitialized() then roster=refs(); reset() end
        end)
    end)
    reset()
end
