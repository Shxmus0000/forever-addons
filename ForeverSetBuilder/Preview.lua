local _, B = ...

local armorSlots={1,3,15,5,9,10,6,7,8}

-- The model's weapon display uses two hands even on clients with a ranged
-- equipment slot. Preview ranged separately so a bow cannot replace the
-- planned melee weapon (or be replaced by it) according to TryOn call order.
function B.previewItems(set,equipped,ranged)
    local items={}
    local function add(slot)
        local row=set and set[slot]
        local link=equipped and GetInventoryItemLink and GetInventoryItemLink("player",slot)
        if equipped then
            if link then items[#items+1]={slot=slot,link=link} end
        elseif row and row.item.slot~=28 then
            items[#items+1]={slot=slot,link=B.itemString(row.item.id,row.roll and row.roll.bonusID),id=row.item.id,name=B.gearItemName(row),icon=row.item.icon}
        end
    end
    for _,slot in ipairs(armorSlots) do add(slot) end
    if equipped then add(4);add(19) end -- Keep the equipped shirt and tabard for comparison.
    if ranged then add(18)
    else
        add(16)
        if equipped or not (set and set[16] and set[16].item.slot==17) then add(17) end
    end
    return items
end

function B.createPreview(parent,label,button,surface)
    local f=CreateFrame("Frame",nil,parent,"BackdropTemplate")
    f:SetPoint("TOPLEFT",parent,"TOPLEFT",12,-96)
    f:SetSize(786,474)
    f:SetFrameLevel(parent:GetFrameLevel()+10)
    f:EnableMouse(true)
    surface(f,"panel")
    f:Hide()
    f.equipped,f.rotation,f.zoom=false,0,0
    f.heading=label(f,"GameFontNormalLarge",18,16,440)
    f.hint=label(f,"GameFontHighlightSmall",18,390,445,B.SuiteUI.colors.muted)
    f.hint:SetText("Drag to rotate. Mouse wheel to zoom.")
    f.status=label(f,"GameFontHighlightSmall",18,410,750,B.SuiteUI.colors.heading)
    f.status:SetHeight(26)
    f.status:SetJustifyV("TOP")
    f.rows={}
    for i=1,13 do
        local y=94+(i-1)*22
        local row=CreateFrame("Button",nil,f)
        row:SetPoint("TOPLEFT",477,4-y); row:SetSize(291,22)
        row.icon=B.SuiteUI.icon(row,nil,18,0,-1)
        row.slot=label(row,"GameFontHighlightSmall",22,4,63,B.SuiteUI.colors.muted)
        row.name=label(row,"GameFontHighlightSmall",89,4,201)
        row:SetScript("OnClick",function()
            local item=f.items[i]
            if item then B.modifiedItemClick(item.link,item.name or item.link:match("%[(.-)%]")) end
        end)
        row.slot:SetWordWrap(false);row.name:SetWordWrap(false)
        f.rows[i]=row
    end
    local function camera()
        f.model:SetRotation(f.rotation)
        f.model:SetPortraitZoom(f.zoom)
    end
    local function zoom(delta)
        f.zoom=math.max(0,math.min(.9,f.zoom+delta))
        camera()
    end
    local function apply()
        if not f:IsVisible() or not f.model or not f.info or f.applying then return end
        f.applying=true
        local model=f.model
        local pending,failed=0,0
        if model.IsGeoReady and not model:IsGeoReady() then
            pending=1
        else
            model:Undress()
            for index,item in ipairs(f.items or {}) do
                local getInfo=C_Item and C_Item.GetItemInfo or GetItemInfo
                local name,_,_,_,_,_,_,_,equip=getInfo(item.link)
                if name and not item.name and f.rows[index] then f.rows[index].name:SetText(name) end
                if not name then
                    pending=pending+1
                    local id=item.id or tonumber(item.link:match("item:(%d+)"))
                    if id and not f.requested[id] and C_Item and C_Item.RequestLoadItemDataByID then
                        f.requested[id]=true
                        C_Item.RequestLoadItemDataByID(id)
                    end
                elseif equip=="INVTYPE_RELIC" and item.slot==18 then
                    -- An uncached equipped relic can only be identified after
                    -- loading. Fall back to the melee view once it is known.
                    f.ranged=false
                    f.applying=false
                    f.render()
                    return
                elseif equip~="INVTYPE_RELIC" then
                    local hand=item.slot==17 and "SECONDARYHANDSLOT" or
                        ((item.slot==16 or item.slot==18) and "MAINHANDSLOT" or nil)
                    local result=model:TryOn(item.link,hand)
                    local reasons=Enum and Enum.ItemTryOnReason
                    if result==(reasons and reasons.DataPending or 3) then pending=pending+1
                    elseif result~=nil and result~=(reasons and reasons.Success or 0) then failed=failed+1 end
                end
            end
            model:SetSheathed(false)
            camera()
        end
        f.needsRetry=pending>0
        local note="Gear appearance only; jewelry and enchant glows are not shown."
        if pending>0 then
            note=(f.retryTime>=10 and "Some appearances are still unavailable. Click Retry. " or "Loading appearances... ")..note
        elseif failed>0 then
            note=failed.." appearance(s) could not be displayed by the client. "..note
        end
        f.status:SetText(note)
        f.applying=false
    end
    local function ensureModel()
        if f.model then return end
        local model=CreateFrame("DressUpModel",nil,f)
        f.model=model
        model:SetPoint("TOPLEFT",f,"TOPLEFT",18,-52)
        model:SetSize(440,332)
        model:SetAutoDress(false)
        model:EnableMouse(true)
        model:EnableMouseWheel(true)
        model:SetScript("OnModelLoaded",apply)
        model:SetScript("OnMouseDown",function(_,key)
            if key=="LeftButton" then f.dragX=GetCursorPosition() end
        end)
        model:SetScript("OnMouseUp",function() f.dragX=nil end)
        model:SetScript("OnMouseWheel",function(_,delta) zoom(delta*.1) end)
    end
    function f.render(resetModel)
        if not f:IsVisible() or not f.info then return end
        local info=f.info
        if info.ctx.foreign then f.equipped=false end
        f.current:SetEnabled(not info.ctx.foreign)
        if f.class~=info.ctx.class then
            f.class=info.ctx.class
            f.ranged=f.class=="HUNTER"
        end
        local row=info.set[18]
        local hasRanged
        if f.equipped then
            local link=GetInventoryItemLink and GetInventoryItemLink("player",18)
            local getInfo=C_Item and C_Item.GetItemInfo or GetItemInfo
            local equip=link and select(9,getInfo(link))
            hasRanged=link and equip~="INVTYPE_RELIC"
        else hasRanged=row and row.item.slot~=28 end
        local ranged=f.ranged and hasRanged
        f.items=B.previewItems(info.set,f.equipped,ranged)
        B.SuiteUI.selectButton(f.planned, not f.equipped)
        B.SuiteUI.selectButton(f.current, f.equipped)
        B.SuiteUI.selectButton(f.melee, not ranged)
        B.SuiteUI.selectButton(f.range, ranged)
        f.range:SetEnabled(not not hasRanged)
        f.heading:SetText(f.equipped and "Preview: equipped gear" or ("Set preview: level %d %s"):format(info.ctx.level,info.mode))
        for i,display in ipairs(f.rows) do
            local item=f.items[i]
            display.icon:SetTexture(item and B.itemIcon(item.id or item.link,item.icon))
            display.slot:SetText(item and (item.slot==18 and "Ranged" or B.slotName[item.slot] or
                (item.slot==4 and "Shirt" or "Tabard")) or "")
            local getInfo=C_Item and C_Item.GetItemInfo or GetItemInfo
            display.name:SetText(item and (item.name or getInfo(item.link) or "Loading item...") or "")
        end
        ensureModel()
        f.requested,f.retryTime,f.tick={},0,0
        if resetModel or not f.unitSet then
            f.unitSet=true
            -- Native form keeps a druid's character visible while shapeshifted.
            f.model:SetUnit("player",false,true)
        end
        apply()
    end
    f.planned=button(f,"Planned set",480,12,140,"gear",function() f.equipped=false;f.render() end)
    f.current=button(f,"Equipped gear",626,12,142,"equipped",function() f.equipped=true;f.render() end)
    f.melee=button(f,"Melee weapons",480,52,140,"melee",function() f.ranged=false;f.render() end)
    f.range=button(f,"Ranged weapon",626,52,142,"ranged",function() f.ranged=true;f.render() end)
    f.left=button(f,"Rotate left",18,440,100,"previous",function() f.rotation=f.rotation-.4;camera() end)
    f.right=button(f,"Rotate right",124,440,100,"next",function() f.rotation=f.rotation+.4;camera() end)
    f.out=button(f,"Zoom -",230,440,80,"zoomOut",function() zoom(-.1) end)
    f.into=button(f,"Zoom +",316,440,80,"zoomIn",function() zoom(.1) end)
    f.reset=button(f,"Reset view",402,440,100,"reset",function() f.rotation,f.zoom=0,0;camera() end)
    f.retry=button(f,"Retry",508,440,80,"reset",function() f.render(true) end)
    f.back=button(f,"Back to gear",626,440,142,"gear",function() f:Hide() end)
    f:SetScript("OnShow",function() f.render(true) end)
    f:SetScript("OnHide",function() f.dragX=nil;f.needsRetry=false;f.unitSet=nil end)
    f:SetScript("OnUpdate",function(_,elapsed)
        if f.dragX then
            if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then f.dragX=nil;return end
            local x=GetCursorPosition()
            f.rotation=f.rotation+(x-f.dragX)/f:GetEffectiveScale()*.01
            f.dragX=x
            camera()
        end
        if f.needsRetry and f.retryTime<10 then
            f.tick=f.tick+elapsed
            f.retryTime=f.retryTime+elapsed
            if f.tick>=.25 then f.tick=0;apply() end
        end
    end)
    return f
end
