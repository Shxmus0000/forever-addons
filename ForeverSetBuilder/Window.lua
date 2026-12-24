local addon, B = ...
local panel, launcher, picker, levelPicker, group, active, ctx, profileID, lists, pins, set, locked, planState
local viewedClass, classPicker, preview
local slot = 1
local browsing,page=false,1
local buttons, cards = {},{}
local gearTipOwners = {}
local closedPlan,lootPlan
local colors = B.SuiteUI.colors
local gold, white, muted = colors.heading, colors.body, colors.muted
local unpack = unpack or table.unpack

local function saved()
    ForeverSetBuilderDB=ForeverSetBuilderDB or {}
    local db=ForeverSetBuilderDB
    if preview then
        db=preview
    elseif viewedClass then
        db.classPlans=db.classPlans or {}
        db.classPlans[viewedClass]=db.classPlans[viewedClass] or {}
        db=db.classPlans[viewedClass]
    end
    db.groups=db.groups or {}
    db.groups[group]=db.groups[group] or {}
    local pref=db.groups[group]
    pref.mode=pref.mode=="PvP" and "PvP" or "PvE"
    pref.sets=pref.sets or {}
    return pref
end

local function groupCount()
    if viewedClass then return preview and preview.groupCount or 2 end
    return B.groupCount()
end

local surface = B.SuiteUI.surface

local function label(parent,font,x,y,width,color)
    local t=parent:CreateFontString(nil,"OVERLAY",font)
    t:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    t:SetWidth(width)
    t:SetJustifyH("LEFT")
    t:SetTextColor(unpack(color or white))
    return t
end

local button = B.menuButton
local sourceIcons={Quest=B.menuIcons.quest,Craft=B.menuIcons.profession,Drop=B.menuIcons.pve,
    Vendor=B.menuIcons.profit,Buy=B.menuIcons.shopping,PvP=B.menuIcons.pvp}

local function singleLine(text)
    text:SetWordWrap(false)
    if text.SetMaxLines then text:SetMaxLines(1) end
end

local function qualityText(row)
    local item=row.item
    local name=B.gearItemName(row)
    local color=ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality]
    return color and "|c"..color.hex:gsub("^|c","")..name.."|r" or name
end

function B.tooltipPlanRow(tooltip,id)
    if tooltip~=GameTooltip or not tooltip.GetOwner then return end
    local owner=tooltip:GetOwner()
    if gearTipOwners[owner] and owner.row and owner.row.item.id==id then return owner.row end
end

function B.addPlanDetails(tip, row, displayed)
    local ui = B.SuiteUI
    if row.roll and row.roll.name and displayed == row.item.name then
        ui.tooltipBody(tip, B.gearItemName(row), "heading")
        B.addGearStats(tip,row.roll.stats)
    end
    if not (IsShiftKeyDown and IsShiftKeyDown()) then return end
    ui.tooltipBody(tip, row.source.label)
    if row.item.gate then ui.tooltipBody(tip, "Requires "..row.item.gate) end
    if row.enchant then
        ui.tooltipBody(tip, "Enchant: "..B.enchantLabel(row.enchant))
    end
    if row.roll and row.roll.name then ui.tooltipBody(tip, "Target random suffix: "..row.roll.name) end
    for _, source in ipairs(row.sources) do
        if source ~= row.source then ui.tooltipBody(tip, source.label, "muted") end
    end
    if row.enchant then ui.tooltipBody(tip, row.enchant.route, "muted") end
    ui.tooltipBody(tip, "Why this score", "heading")
    local draft=panel.custom.draft
    for _, line in ipairs(B.scoreExplanation(row, B.tooltipPlan(), draft and draft.set or set)) do ui.tooltipBody(tip, line, "muted") end
end

local function showTip(owner,row,loaded)
    if not row or not GameTooltip then return end
    GameTooltip:SetOwner(owner,"ANCHOR_RIGHT")
    local link=B.itemString(row.item.id,row.roll and row.roll.bonusID)
    GameTooltip:SetHyperlink(link)
    local displayed=GameTooltip:GetItem()
    if not displayed then
        if not B.SuiteUI.beginTooltip(owner) then return end
        B.SuiteUI.tooltipTitle(GameTooltip, qualityText(row), B.itemIcon(row.item.id, row.item.icon))
        B.addGearStats(GameTooltip,row.item.stats)
        if row.roll then B.addGearStats(GameTooltip,row.roll.stats) end
        B.addItemScore(GameTooltip,row.item.id,nil,nil,row)
        B.addPlanDetails(GameTooltip,row)
        if not loaded and Item and Item.CreateFromItemID then
            local item=Item:CreateFromItemID(row.item.id)
            if not item:IsItemDataCached() then
                item:ContinueOnItemLoad(function()
                    if owner.row==row and GameTooltip:IsOwned(owner) and owner:IsVisible() then showTip(owner,row,true) end
                end)
            end
        end
    end
    GameTooltip:Show()
end

local function equippedLink(slot)
    if viewedClass or not GetInventoryItemLink then return end
    if slot~=B.ammoBagSlot then return GetInventoryItemLink("player",slot) end
    for bag=1,NUM_BAG_SLOTS or 4 do
        local link=GetInventoryItemLink("player",19+bag)
        if link and C_Item and C_Item.GetItemInfoInstant then
            local _,_,_,_,_,classID=C_Item.GetItemInfoInstant(link)
            if classID==11 then return link end
        end
    end
end

local function draw()
    set,locked=B.selectedOutfit(lists,pins,planState)
    if not viewedClass then
        lootPlan={set=set,state=planState,group=group}
        B.syncLootInventory(lootPlan)
        ForeverSetBuilderDB.lootGroup=group
        ForeverSetBuilderDB.lootActiveGroup=B.activeGroup()
    end
    local className=B.TalentData.classes[ctx.class].name
    panel.classButton:SetText(className.."  v")
    panel.classButton.menuIcon:SetTexture(B.profileIcon(ctx.class))
    local pref=saved()
    local profile=B.profiles[ctx.class][profileID]
    local guide=B.twinkPreset(ctx.class,ctx.guide19)
    local detection=guide and "Mocha 19 • "..guide.name or (pref.override and "Selected role" or "Recommended build")
    if planState.custom then detection="Custom set" end
    panel.context:SetText(("Level %d  •  %s  •  %s"):format(ctx.level,className,detection))
    if viewedClass then
        panel.context:SetText(("%s • Level %d • %s"):format(preview and preview.label or className.." preview",ctx.level,detection))
    elseif ctx.planning then
        panel.context:SetText(("Target level %d • Character level %d • %s • %s"):format(
            ctx.level,ctx.currentLevel,UnitClass("player"),detection))
    end
    panel.target:SetText(ctx.planning and ("Level "..ctx.level.." v") or "Current v")
    panel.spec:SetText((guide and guide.name or profile[1]).."  v")
    panel.spec.menuIcon:SetTexture(B.profileIcon(ctx.class,profileID))
    B.SuiteUI.selectButton(panel.primary, group == 1)
    B.SuiteUI.selectButton(panel.secondary, group == 2)
    panel.secondary:SetEnabled(groupCount()>1)
    B.SuiteUI.selectButton(panel.pve, pref.mode == "PvE")
    B.SuiteUI.selectButton(panel.pvp, pref.mode == "PvP")
    panel.filter:SetText(ctx.filter=="All" and "All sources" or ctx.filter.." sources")
    panel.filter.menuIcon:SetTexture(B.menuIcons[ctx.filter:lower()] or B.menuIcons.browse)
    if slot==B.ammoBagSlot and ctx.class~="HUNTER" then slot=18; page=1 end
    for _,index in ipairs(B.slots) do
        local b,row=buttons[index],set[index]
        b:SetShown(index~=B.ammoBagSlot or ctx.class=="HUNTER")
        b.row=row
        b.icon:SetTexture(row and B.itemIcon(row.item.id,row.item.icon) or B.slotIcon(index))
        b.bg:SetColorTexture(unpack(colors[index==slot and "selected" or index%2==0 and "stripe" or "row"]))
        local name=row and qualityText(row) or "—"
        if index==17 and set[16] and set[16].item.slot==17 then name="Two-handed weapon" end
        local acquired=row and planState.done and planState.done[B.gearKey(index,row)]
        b.item:SetText((acquired and "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t " or "")..
            (locked[index] and "|cffffcf66* |r" or "")..name)
    end
    panel.slot:SetText(B.slotName[slot])
    local selected=set[slot]
    panel.enchantButton:SetEnabled(selected~=nil and #B.pieceEnchants(selected,slot,lists.context)>0)
    panel.release:SetText(planState.custom and "Clear slot" or "Unpin slot")
    panel.release:SetEnabled(pins[slot]~=nil)
    panel.reset:SetText(planState.custom and "Auto set" or "Reset picks")
    panel.reset:SetEnabled(planState.custom or next(pins)~=nil or next(planState.enchants or {})~=nil)
    local opts,pages
    if browsing then opts,page,pages=B.browseOptions(lists,slot,locked,page,set,panel.itemSearch:GetText())
    elseif planState.custom then opts=B.options(lists,slot,locked,set)
    else opts=B.planOptions(lists,slot,locked,set,planState) end
    panel.browse:SetText(browsing and "Recommended picks" or "Browse all items")
    panel.previous:SetShown(browsing); panel.next:SetShown(browsing)
    panel.previous:SetEnabled(page>1)
    panel.next:SetEnabled(browsing and page<(pages or 1))
    local total,bonus=B.setScore(set,lists.context)
    panel.itemSearch:SetShown(browsing)
    panel.searchLabel:SetShown(browsing)
    panel.explanation:SetWidth(browsing and 178 or 427)
    panel.explanation:SetText(browsing and ("All eligible items • Page %d/%d"):format(page,pages) or
        ("Plan %.1f pts (%.1f from set bonuses). Alternatives compare complete plans. Hover for score details and assumptions."):format(total,bonus))
    if planState.custom and not browsing then
        panel.explanation:SetText(("Custom set • %.1f pts. Choose a piece to replace it, or click Enchant to keep the current item."):format(total))
    elseif guide and not browsing then
        local missing=B.twinkMissing(ctx,set,pins)
        panel.explanation:SetText("Mocha 19 • "..B.TwinkGuide.updated.." • Guide choices; your pins override them.\n"..
            (#missing>0 and "Eligible alternatives used: "..table.concat(missing,", ") or "Level, profession and quest-choice restrictions apply."))
    end
    panel.empty:SetText("")
    if #opts==0 then
        panel.empty:SetText(slot==B.ammoBagSlot and not set[18] and "Choose a ranged weapon to see compatible quivers or ammo pouches."
            or slot==17 and locked[16] and locked[16].item.slot==17
            and "Your pinned two-handed weapon uses both hands. Unpin it to browse off-hands."
            or (browsing and "No matching item qualifies for this slot at your level with the current filters."
                or "No scored recommendation for this slot. Browse all items to review eligible effects."))
    end
    for i,card in ipairs(cards) do
        local row=opts[i]
        local inSet=row and selected and selected.item.id==row.item.id
        if inSet and (planState.custom or browsing) then row=selected end
        card.row=row
        if row then
            local item=row.item
            card.icon:SetTexture(B.itemIcon(item.id,item.icon))
            card.name:SetText(qualityText(row))
            local status=locked[slot] and locked[slot].item.id==item.id and "Pinned" or
                (set[slot] and set[slot].item.id==item.id and "In set" or "")
            card.score:SetText(row.planDelta and ("%+.1f set"):format(row.planDelta) or ("%.1f pts"):format(row.score))
            card.detail:SetText(("Level %d • %.1f item pts%s%s%s"):format(math.max(item.level,row.source.level),row.score,
                item.review and " • Manual pick only" or row.breakdown and row.breakdown.uncertain and " • Effect estimate/review" or "",
                status~="" and "   •   " or "",status))
            card.source:SetText(row.source.label..(item.gate and "   •   Requires "..item.gate or ""))
            card.sourceIcon:SetTexture(sourceIcons[row.source.label:match("^([^:]+):")] or B.menuIcons.route)
            card.enchantIcon:SetTexture(item.capacity and item.icon or row.enchant and (B.SpellIcon(row.enchant.spell) or (row.enchant.kit and B.itemIcon(row.enchant.kit)) or "Interface\\Icons\\Trade_Engraving"))
            card.enchant:SetText(B.ammoBagDetails(item) or (row.enchant and B.enchantLabel(row.enchant))
                or (inSet and "No enchant" or "No scored permanent enchant"))
            card:Show()
        else card:Hide() end
    end
    local equipped=equippedLink(slot)
    panel.equippedButton.link=equipped
    panel.equippedIcon:SetTexture(equipped and B.itemIcon(equipped) or B.slotIcon(slot))
    panel.equipped:SetText(viewedClass and ("Planning gear for "..className) or ("Equipped   "..(equipped or "Empty")))
    local ammoOptions,ammoIndex=B.ammoOptions(ctx,set,planState.ammoID)
    local ammo=ammoOptions[ammoIndex]
    panel.ammo:SetShown(ammo~=nil)
    panel.explanation:SetHeight(ammo and 28 or 48)
    if ammo then
        panel.ammo:SetText(("Ammo • %s (+%g ranged DPS)"):format(ammo.name,ammo.dps))
        panel.ammo.menuIcon:SetTexture(ammo.icon)
    end
    panel.runWindow.info={set=set,ctx=ctx,profile=profile,mode=pref.mode,state=planState,
        professionIndex=pref.professionIndex or 1,profileID=profileID,group=group,legacy=pref.legacy,guide19=ctx.guide19}
    local named=B.activeGearSet(panel.runWindow.info)
    if named then
        panel.context:SetText(("Level %d  •  %s  •  Gear auto-saves to %s"):format(ctx.level,preview and preview.label or className,named.name))
        panel.reset:SetText("Auto set")
        panel.reset:SetEnabled(true)
    elseif planState.stockOrigin then
        panel.context:SetText(("Level %d  •  %s  •  Preview of %s  •  Save a copy to keep edits"):format(ctx.level,className,planState.stockOrigin))
    elseif B.stockSet(panel.runWindow.info) then
        panel.context:SetText(("Level %d  •  %s  •  Plan settings differ from the saved set. Edits apply to this plan only."):format(ctx.level,className))
    end
    panel.preview.info=panel.runWindow.info
    B.refreshLootRolls()
    panel.planInfo={ctx=ctx,pref=pref,mode=pref.mode,group=group,groupCount=groupCount(),set=set,state=planState,profile=profile,weights=lists.context.weights,
        recommendation=B.recommendation(ctx.class,ctx.level,pref.mode,profileID,ctx.legacy,ctx.guide19)}
    if panel.wizard:IsShown() then panel.wizard.render() end
    if panel.runWindow:IsShown() then panel.runWindow.render() end
    if panel.preview:IsShown() then panel.preview.render() end
    if panel.savedSets:IsShown() then panel.savedSets.render() end
    if panel.stats:IsShown() then panel.stats.render() end
end

local function planContext(pref,class,spec,record)
    local character=B.character()
    if not character or character.level<1 or character.level>60 then return end
    local followed=not class and B.FollowedTalentPlan(spec)
    local profession=B.professions[pref.professionIndex or 1] or B.professions[1]
    local snapshot=class and pref.character
    local owner=class and record and record.character
    local source=snapshot or owner or {}
    local target=pref.target
    if class then
        character={class=class,bit=B.classBits[class],level=source.level or character.level,
            faction=source.faction or character.faction,owner=record and record.label,race=source.race,dual=source.dual,knownSkills=source.skills,
            completedQuests=source.completedQuests or (owner and owner.completedQuests),
            ownedRewards=source.ownedRewards or (owner and owner.ownedRewards),
            abilities=source.abilities or (owner and owner.abilities),foreign=true}
        if not owner and not target then target=character.level end
    end
    local ctx=B.targetContext(character,target,profession[1])
    if snapshot and snapshot.level==ctx.level then
        ctx.skills=ctx.skills or {}
        if source.dual~=nil then ctx.dual=source.dual end
        if source.profession==ctx.plannedProfession then
            for skill,rank in pairs(source.skills or {}) do ctx.skills[skill]=rank end
        end
    end
    local mode=pref.mode=="PvP" and "PvP" or "PvE"
    ctx.filter=pref.filters and pref.filters[mode] or "All"
    ctx.legacy=pref.legacy or source.legacy or (not class and B.characterTalentedRank()) or 0
    local id=pref.override
    local guide=B.twinkChoice(ctx,mode,pref)
    if guide then ctx.guide19=guide.key; id=guide.profile end
    if followed and followed.mode==mode and followed.level==ctx.level and not pref.target then
        id=id or followed.profileID
    end
    if not B.profiles[ctx.class][id] then id=B.recommendedProfile(ctx.class,ctx.level,mode,ctx.legacy) end
    local rec=B.recommendation(ctx.class,ctx.level,mode,id,ctx.legacy,ctx.guide19)
    if followed and followed.build.id==rec.plan.build.id then
        ctx.statTalents=B.statTalentRanks({plan=followed,ranks=followed.target})
    else
        ctx.statTalents=B.statTalentRanks(rec)
    end
    local profile=B.profiles[ctx.class][id]
    return {ctx=ctx,profile=profile,mode=mode,weights=B.scoreWeights(profile,mode,ctx.level,ctx)},id
end

local function planKey(plan,id,pref)
    local key=plan.ctx.class.."/"..id.."/"..plan.mode
    key=pref.target and key.."/"..plan.ctx.level or key
    if plan.ctx.guide19 then return key.."/twink19/"..plan.ctx.guide19 end
    return pref.custom==key and key.."/custom" or key
end

-- Keep the selected group when the planner closes. Older profiles only have
-- pins and settings, so reconstruct their set with the normal planner once.
function B.currentLootPlan()
    local db=ForeverSetBuilderDB
    local selected=db and db.lootGroup or B.activeGroup()
    if lootPlan and lootPlan.group==selected then return lootPlan end
    local pref=db and db.groups and db.groups[selected]
    if not pref then return end
    local plan,id=planContext(pref,nil,selected)
    if not plan then return end
    local key=planKey(plan,id,pref)
    pref.plans=pref.plans or {}
    pref.plans[key]=pref.plans[key] or {}
    local ranked=B.rankItems(plan.ctx,plan.profile,plan.mode,plan.weights,pref.plans[key].custom)
    lootPlan={group=selected,set=B.selectedOutfit(ranked,pref.sets and pref.sets[key] or {},pref.plans[key]),state=pref.plans[key]}
    B.syncLootInventory(lootPlan)
    return lootPlan
end

function B.refreshAcquiredGear()
    if panel and panel:IsShown() and lists then draw() else B.refreshLootRolls() end
end

function B.tooltipPlan()
    local draft=panel and panel.custom and panel.custom.draft
    if draft and draft.lists then return draft.lists.context end
    if lists and panel and panel:IsShown() then return lists.context end
    if not closedPlan then
        local groups=ForeverSetBuilderDB and ForeverSetBuilderDB.groups
        closedPlan=planContext(groups and groups[B.activeGroup()] or {})
    end
    return closedPlan
end

local function rebuild()
    B.refreshEquippedScores()
    if not panel or not panel:IsShown() then return end
    closedPlan=nil
    group=math.min(group or B.activeGroup(),groupCount())
    local pref=saved()
    local plan,id=planContext(pref,viewedClass,group,preview)
    if not plan then
        lists=nil
        panel.planInfo=nil
        panel.stats:Hide()
        panel.context:SetText("Waiting for character data…")
        return
    end
    ctx,profileID=plan.ctx,id
    if pref.override and not B.profiles[ctx.class][pref.override] then pref.override=nil end
    local key=planKey(plan,profileID,pref)
    pref.plans=pref.plans or {}
    pref.plans[key]=pref.plans[key] or {}
    planState=pref.plans[key]
    pref.sets[key]=pref.sets[key] or {}
    pins=pref.sets[key]
    lists=B.rankItems(ctx,plan.profile,plan.mode,plan.weights,planState.custom)
    draw()
end

local function selectGroup(n)
    group=n
    picker:Hide()
    rebuild()
end

local function chooseMode(mode)
    saved().mode=mode
    picker:Hide()
    rebuild()
end

-- Drafts do not change the active group, loot tracker or saved choices until applied.
local function customDraft(class)
    local draft={class=class,pins={},state={custom=true,enchants={}},professionIndex=1}
    if class~=B.TalentClass() then
        draft.viewedClass=class
        draft.preview=viewedClass==class and preview or B.characterPreview(B.recordedCharacters(class)[1])
        draft.group=draft.preview and draft.preview.group or 1
    else
        draft.group=not viewedClass and group or B.activeGroup()
    end
    return draft
end

local function rankCustom(draft)
    local pref={override=draft.profileID,mode=draft.mode,target=draft.level,professionIndex=draft.professionIndex}
    local plan=planContext(pref,draft.viewedClass,draft.group,draft.preview)
    if plan then return B.rankItems(plan.ctx,plan.profile,plan.mode,plan.weights,true) end
end

local function applyCustom(draft,name)
    viewedClass,preview,group=draft.viewedClass,draft.preview,draft.group
    local pref=saved()
    pref.override,pref.mode,pref.target,pref.guide19=draft.profileID,draft.mode,draft.level,nil
    pref.professionIndex,pref.legacy,pref.character=draft.professionIndex,nil,nil
    pref.filters=pref.filters or {}
    pref.filters[draft.mode]="All"
    pref.custom=table.concat({draft.class,draft.profileID,draft.mode,draft.level},"/")
    local key=pref.custom.."/custom"
    pref.sets[key]=draft.pins
    pref.plans=pref.plans or {}
    pref.plans[key]=draft.state
    slot,page,browsing=draft.lastSlot or 1,1,false
    rebuild()
    if name then panel.savedSets.saveNew(name) end
end

local function commitGear(change,enchant)
    -- A group change or reload can replace the plan while the picker is open.
    if not lists or planState~=change.state or planState.stockSet~=change.id then return end
    local index,row=change.slot,change.row
    if row and lists~=change.lists then
        -- Bag updates also rebuild the catalogue. Recheck this choice against
        -- the refreshed plan without cancelling an otherwise valid edit.
        local matches=B.browseOptions(lists,index,locked,1,set,tostring(row.item.id))
        local valid=false
        for _,candidate in ipairs(matches) do
            if B.gearKey(index,candidate)==B.gearKey(index,row) then valid=true; break end
        end
        if not valid or (enchant and not B.enchantAllowed(enchant,row.item,ctx)) then
            panel.context:SetText("This choice is no longer available. Choose another item or enchant.")
            return
        end
    end
    B.changePiece(set,pins,planState,index,row,enchant and enchant.spell or 0)
    draw()
    B.saveGearEdit(panel.runWindow.info)
end

local function chooseGear(index,row)
    if not lists then return end
    picker:Hide(); levelPicker:Hide(); classPicker:Hide(); panel.itemSearch:ClearFocus()
    local change={slot=index,row=row,state=planState,id=planState.stockSet,lists=lists}
    if not row then commitGear(change); return end
    local options=B.pieceEnchants(row,index,lists.context)
    local previous=set[index]
    local current=previous and previous.item.id==row.item.id and previous.enchant
    local named=B.activeGearSet(panel.runWindow.info)
    panel.enchantPicker.open(change,options,current and current.spell,named and named.name)
end

local function selectProfile()
    if not ctx then return end
    if picker:IsShown() then picker:Hide(); return end
    local profiles=B.profiles[ctx.class]
    picker.entries={{name="Recommended build"}}
    for i,entry in ipairs(profiles) do picker.entries[#picker.entries+1]={name=entry[1],profile=i} end
    if ctx.level==19 and saved().mode=="PvP" then
        for _,entry in ipairs(B.TwinkGuide.classes[ctx.class]) do
            picker.entries[#picker.entries+1]={name="19 • "..entry.name,profile=entry.profile,guide19=entry.key}
        end
    end
    for i,b in ipairs(picker.buttons) do
        local entry=picker.entries[i]
        if entry then
            b:SetText(entry.name)
            b.menuIcon:SetTexture(B.profileIcon(ctx.class,entry.profile))
            b:Show()
        else b:Hide() end
    end
    picker:SetHeight(#picker.entries*25+8)
    picker:Show()
end

local function createPanel()
    panel=CreateFrame("Frame","ForeverSetBuilderFrame",UIParent,"BackdropTemplate")
    panel:Hide()
    panel:SetSize(810,582)
    panel:SetPoint("CENTER")
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart",panel.StartMoving)
    panel:SetScript("OnDragStop",panel.StopMovingOrSizing)
    surface(panel,"window")
    table.insert(UISpecialFrames,"ForeverSetBuilderFrame")
    local close=CreateFrame("Button",nil,panel,"UIPanelCloseButton")
    close:SetPoint("TOPRIGHT",-3,-3)
    close:SetScript("OnClick",function() panel:Hide() end)
    B.SuiteUI.heading(panel, "Forever Set Builder", B.SuiteUI.logo, 34)
    panel.context=label(panel,"GameFontHighlightSmall",18,43,765,muted)
    panel.primary=button(panel,"Primary",16,66,90,"primary",function() selectGroup(1) end)
    panel.secondary=button(panel,"Secondary",106,66,95,"secondary",function() selectGroup(2) end)
    panel.spec=button(panel,"Specialization",213,66,200,"talents",selectProfile)
    panel.filter=button(panel,"All sources",421,66,136,"browse",function()
        if not ctx then return end
        local pref=saved()
        pref.filters=pref.filters or {}
        pref.filters[pref.mode]=({All="PvE",PvE="PvP",PvP="All"})[ctx.filter]
        picker:Hide()
        rebuild()
    end)
    panel.target=button(panel,"Current v",562,66,96,"level",function()
        picker:Hide()
        levelPicker:SetShown(not levelPicker:IsShown())
    end)
    panel.pve=button(panel,"PvE",664,66,60,"pve",function() chooseMode("PvE") end)
    panel.pvp=button(panel,"PvP",725,66,60,"pvp",function() chooseMode("PvP") end)
    panel.refreshGear=draw
    panel.enchantPicker=B.createEnchantPicker(panel,label,button,commitGear)
    panel.customButton=button(panel,"New set",15,98,94,"gear",function() panel.custom.open() end)
    for i,index in ipairs(B.slots) do
        local b=CreateFrame("Button",nil,panel)
        b:SetPoint("TOPLEFT",panel,"TOPLEFT",16,-(126+(i-1)*25))
        b:SetSize(314,24)
        b.bg=b:CreateTexture(nil,"BACKGROUND")
        b.bg:SetAllPoints()
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        label(b,"GameFontHighlightSmall",6,6,79,muted):SetText(B.slotName[index])
        b.icon=B.SuiteUI.icon(b,nil,20,77,-2)
        b.item=label(b,"GameFontHighlightSmall",102,6,209)
        singleLine(b.item)
        b:SetScript("OnClick",function()
            if B.modifiedGearClick(b.row) then return end
            slot=index; page=1; picker:Hide()
            panel.itemSearch:SetText("")
            if lists then draw() end
        end)
        b:SetScript("OnEnter",function(self) showTip(self,self.row) end)
        b:SetScript("OnLeave",B.SuiteUI.hideTooltip)
        buttons[index]=b
        gearTipOwners[b]=true
    end
    panel.slot=label(panel,"GameFontNormal",350,104,105,gold)
    function panel.editEnchant(index)
        if set and set[index] then chooseGear(index,set[index]) end
    end
    panel.enchantButton=button(panel,"Enchant",457,98,90,"enchant",function() panel.editEnchant(slot) end)
    panel.statsButton=button(panel,"Set stats",551,98,122,"stats",function()
        picker:Hide(); levelPicker:Hide(); classPicker:Hide()
        panel.wizard.setStep(4)
        if panel.planInfo then panel.stats:Show() end
    end)
    panel.release=button(panel,"Unpin slot",682,98,105,"reset",function()
        if pins then chooseGear(slot,nil) end
    end)
    panel.reset=button(panel,"Reset picks",218,98,110,"reset",function()
        if planState and planState.custom then saved().custom=nil; rebuild(); return end
        if pins then
            for index in pairs(pins) do pins[index]=nil end
            planState.stockSet,planState.enchants=nil,{}
            draw()
        end
    end)
    panel.equippedButton=CreateFrame("Button",nil,panel)
    panel.equippedButton:SetPoint("TOPLEFT",351,-128); panel.equippedButton:SetSize(437,24)
    panel.equippedButton:SetScript("OnClick",function(self) B.modifiedItemClick(self.link) end)
    panel.equippedIcon=B.SuiteUI.icon(panel.equippedButton,nil,21,0,0)
    panel.equipped=label(panel.equippedButton,"GameFontHighlightSmall",26,5,410,muted)
    singleLine(panel.equipped)
    panel.empty=label(panel,"GameFontHighlight",352,188,423,muted)
    for i=1,3 do
        local card=CreateFrame("Button",nil,panel,"BackdropTemplate")
        card:SetPoint("TOPLEFT",panel,"TOPLEFT",347,-(158+(i-1)*107))
        card:SetSize(444,100)
        surface(card,"row")
        card:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        card.icon=card:CreateTexture(nil,"ARTWORK")
        card.icon:SetSize(33,33)
        card.icon:SetPoint("TOPLEFT",9,-10)
        card.name=label(card,"GameFontHighlight",52,10,302)
        singleLine(card.name)
        card.score=label(card,"GameFontNormalSmall",353,12,80,gold)
        card.score:SetJustifyH("RIGHT")
        card.detail=label(card,"GameFontHighlightSmall",53,30,366,muted)
        card.sourceIcon=B.SuiteUI.icon(card,nil,16,12,-47)
        card.source=label(card,"GameFontHighlightSmall",33,49,398)
        card.source:SetHeight(28)
        if card.source.SetMaxLines then card.source:SetMaxLines(2) end
        card.enchantIcon=B.SuiteUI.icon(card,nil,16,12,-78)
        card.enchant=label(card,"GameFontHighlightSmall",33,81,398,gold)
        singleLine(card.enchant)
        card:SetScript("OnClick",function(self)
            if B.modifiedGearClick(self.row) then return end
            if self.row then chooseGear(slot,self.row) end
        end)
        card:SetScript("OnEnter",function(self) showTip(self,self.row) end)
        card:SetScript("OnLeave",B.SuiteUI.hideTooltip)
        cards[i]=card
        gearTipOwners[card]=true
    end
    panel.browse=button(panel,"Browse all items",350,483,148,"browse",function()
        browsing=not browsing; page=1
        panel.itemSearch:ClearFocus(); panel.itemSearch:SetText("")
        draw()
    end)
    panel.searchLabel=label(panel,"GameFontHighlightSmall",532,522,75,muted)
    panel.searchLabel:SetText("Name or ID")
    panel.itemSearch=CreateFrame("EditBox",nil,panel,"InputBoxTemplate")
    panel.itemSearch:SetPoint("TOPLEFT",608,-517)
    panel.itemSearch:SetSize(175,23); panel.itemSearch:SetAutoFocus(false); panel.itemSearch:SetMaxLetters(80)
    panel.itemSearch:SetScript("OnTextChanged",function(_,typed)
        if typed and browsing and lists then page=1; draw() end
    end)
    panel.itemSearch:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    panel.itemSearch:SetScript("OnEscapePressed",function(self)
        self:ClearFocus(); self:SetText(""); page=1; draw()
    end)
    panel.previous=button(panel,"Previous",502,483,80,"previous",function() page=page-1; draw() end)
    panel.next=button(panel,"Next",586,483,67,"next",function() page=page+1; draw() end)
    panel.consumablesButton=button(panel,"Consumables",657,483,130,"consumables",function()
        picker:Hide(); levelPicker:Hide()
        panel.wizard.setStep(5)
    end)
    panel.explanation=label(panel,"GameFontHighlightSmall",351,521,427,muted)
    panel.explanation:SetHeight(48)
    panel.explanation:SetJustifyV("TOP")
    panel.ammo=button(panel,"Ammunition",350,550,436,"ranged",function()
        panel.runWindow.showAmmo()
    end)
    picker=CreateFrame("Frame",nil,panel,"BackdropTemplate")
    surface(picker,"inset")
    picker:SetWidth(280)
    picker:SetPoint("TOPLEFT",panel.spec,"BOTTOMLEFT",0,-1)
    picker:SetFrameLevel(panel:GetFrameLevel()+12)
    picker:EnableMouse(true)
    picker.buttons={}
    for i=1,10 do
        picker.buttons[i]=button(picker,"",3,4+(i-1)*25,274,"talents",function()
            local entry=picker.entries and picker.entries[i]
            if not entry then return end
            saved().override=entry.profile
            saved().guide19=entry.guide19
            picker:Hide()
            rebuild()
        end)
    end
    picker:Hide()
    levelPicker=CreateFrame("Frame",nil,panel,"BackdropTemplate")
    surface(levelPicker,"inset")
    levelPicker:SetSize(298,211)
    levelPicker:SetPoint("TOPRIGHT",panel.target,"BOTTOMRIGHT",0,-1)
    levelPicker:SetFrameLevel(panel:GetFrameLevel()+15)
    levelPicker:EnableMouse(true)
    levelPicker.levels={}
    levelPicker.current=button(levelPicker,"Follow current level",7,7,284,"level",function()
        saved().target=nil
        levelPicker:Hide()
        rebuild()
    end)
    for n=1,60 do
        levelPicker.levels[n]=button(levelPicker,tostring(n),7+((n-1)%10)*28,38+math.floor((n-1)/10)*28,28,nil,function()
            saved().target=n
            levelPicker:Hide()
            rebuild()
        end)
    end
    levelPicker:Hide()
    panel.levelPicker=levelPicker
    panel.runWindow=B.createRunWindow(panel,label,button,surface,function()
        local pref=saved()
        pref.professionIndex=(pref.professionIndex or 1)%#B.professions+1
        rebuild()
    end)
    panel.savedSets=B.createSavedSets(panel,label,button,surface,function(s,otherCharacter,editSlot)
        if editSlot then
            slot,page,browsing=editSlot,1,false
            panel.itemSearch:SetText("")
            if B.activeGearSet(panel.runWindow.info)==s then draw(); return end
        end
        local class=s.class or B.TalentClass()
        viewedClass=(otherCharacter or class~=B.TalentClass()) and class or nil
        preview=nil
        if viewedClass then
            for _,record in ipairs(B.recordedCharacters(class)) do
                if record.label==(s.owner or otherCharacter) then preview=B.characterPreview(record); break end
            end
            preview=preview or {label=s.owner or otherCharacter or B.TalentData.classes[class].name.." preview",groups={},groupCount=2}
            preview.groupCount=math.max(preview.groupCount,s.group)
        end
        group=math.min(s.group,groupCount())
        local pref=saved()
        if viewedClass then pref.character=s.character end
        pref.target,pref.override,pref.mode,pref.legacy=s.level,s.profileID,s.mode,s.legacy
        pref.guide19=s.guide19
        pref.professionIndex=s.professionIndex
        pref.filters=pref.filters or {}; pref.filters[s.mode]=s.filter
        local key=table.concat({class,s.profileID,s.mode,s.level},"/")
        if s.guide19 then key=key.."/twink19/"..s.guide19 end
        pref.custom=s.custom and key or nil
        if s.custom then key=key.."/custom" end
        pref.sets[key]={}
        for _,r in ipairs(s.pieces) do pref.sets[key][r.slot]=r.id end
        local state={custom=s.custom,ammoID=s.ammoID,buyFinished=s.buyFinished,useOwned=s.useOwned,enchants={},done={},
            stock=B.copyStock(s.stock),stockSet=not otherCharacter and B.stockSetID(s) or nil,
            stockOrigin=otherCharacter and s.name or nil}
        for k,v in pairs(s.enchants or {}) do state.enchants[k]=v end
        for k,v in pairs(s.done or {}) do state.done[k]=v end
        local previous=not otherCharacter and pref.plans and pref.plans[key]
        if previous then state.gearGUIDs=previous.gearGUIDs end
        for k,v in pairs(previous and previous.done or {}) do
            if k:match("^%d+/%d+[^/]*$") then state.done[k]=v end
        end
        pref.plans=pref.plans or {}; pref.plans[key]=state
        rebuild()
    end)
    panel.savedButton=button(panel,"Saved sets",112,98,102,"saved",function()
        picker:Hide(); levelPicker:Hide(); panel.savedSets:Show()
    end)
    panel.classButton=button(panel,"Class",232,12,124,"talents",function()
        picker:Hide(); levelPicker:Hide()
        classPicker:SetShown(not classPicker:IsShown())
    end)
    classPicker=CreateFrame("Frame",nil,panel,"BackdropTemplate")
    surface(classPicker,"inset")
    classPicker:SetSize(154,235)
    classPicker:SetPoint("TOPLEFT",panel.classButton,"BOTTOMLEFT",0,-1)
    classPicker:SetFrameLevel(panel:GetFrameLevel()+50)
    classPicker:EnableMouse(true)
    local classes={}
    for class in pairs(B.profiles) do classes[#classes+1]=class end
    table.sort(classes)
    local function selectClass(class,record)
        viewedClass=class~=B.TalentClass() and class or nil
        preview=B.characterPreview(record)
        group=viewedClass and (preview and preview.group or 1) or ForeverSetBuilderDB.lootGroup or B.activeGroup()
        classPicker:Hide()
        panel.wizard.setStep(4)
        slot,page,browsing=1,1,false
        rebuild()
    end
    for i,class in ipairs(classes) do
        local choice=button(classPicker,B.TalentData.classes[class].name,4,4+(i-1)*25,146,"talents",function()
            local records=class~=B.TalentClass() and B.recordedCharacters(class) or {}
            if #records>1 and MenuUtil and MenuUtil.CreateContextMenu then
                classPicker:Hide()
                MenuUtil.CreateContextMenu(panel.classButton,function(_,menu)
                    for _,record in ipairs(records) do
                        menu:CreateButton(record.label,function() selectClass(class,record) end)
                    end
                end)
            else selectClass(class,records[1]) end
        end)
        choice.menuIcon:SetTexture(B.profileIcon(class))
    end
    classPicker:Hide()
    panel.stats=B.createStatOverview(panel,label,button,surface)
    panel.preview=B.createPreview(panel,label,button,surface)
    panel.previewButton=button(panel,"Preview set",362,12,112,"preview",function()
        picker:Hide();levelPicker:Hide()
        local show=not panel.preview:IsShown()
        panel.wizard.setStep(4)
        if show then panel.preview.equipped=false end
        panel.preview:SetShown(show)
    end)
    panel.runButton=button(panel,"Gear runs + costs",571,12,185,"route",function()
        picker:Hide()
        levelPicker:Hide()
        local show=not panel.runWindow:IsShown()
        panel.wizard.setStep(4)
        panel.runWindow:SetShown(show)
    end)
    panel.wizard=B.createWizard(panel,label,button,surface,function() return panel.planInfo end,function(key,value)
        if key=="group" then
            group=math.min(value,groupCount())
        else
            saved()[key]=value
            if key=="override" then saved().guide19=nil end
        end
        rebuild()
    end)
    panel.setup=button(panel,"Setup",480,12,85,"setup",function()
        panel.runWindow:Hide()
        picker:Hide()
        levelPicker:Hide()
        panel.wizard.setStep(1)
    end)
    panel.custom=B.createCustomBuilder(panel,label,button,customDraft,rankCustom,applyCustom,showTip,gearTipOwners,function()
        picker:Hide(); levelPicker:Hide(); classPicker:Hide()
        panel.itemSearch:ClearFocus()
        panel.wizard.setStep(4)
    end)
    panel:SetScript("OnShow",function()
        local scale=math.min(1,(UIParent:GetWidth()-12)/810,(UIParent:GetHeight()-12)/582)
        panel:SetScale(math.max(.3,scale))
        rebuild()
        panel.runWindow:Hide()
        local resume=lists and (planState.custom or B.activeGearSet(panel.runWindow.info))
        panel.wizard.setStep(resume and 4 or 1)
    end)
    panel:SetScript("OnHide",function()
        panel.enchantPicker:Hide()
        panel.custom:Hide()
        local owner=GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner()
        if gearTipOwners[owner] then B.SuiteUI.hideTooltip(owner) end
        classPicker:Hide(); picker:Hide(); levelPicker:Hide(); panel.preview:Hide(); panel.savedSets:Hide(); panel.stats:Hide(); lists=nil end)
end

function B.openTalentStep()
    if not panel then createPanel() end
    panel.enchantPicker:Hide()
    panel.custom:Hide()
    viewedClass,preview=nil,nil
    active=B.activeGroup(); group=active
    if panel:IsShown() then rebuild() else panel:Show() end
    panel.wizard.setStep(3)
end

function B.toggle()
    if not panel then createPanel() end
    if panel:IsShown() then panel:Hide() else
        active=B.activeGroup()
        if not viewedClass then group=ForeverSetBuilderDB.lootGroup or active end
        panel:Show()
    end
end

local function makeLauncher()
    local db = ForeverSetBuilderDB
    if db.minimapX == nil and db.minimapY == nil and type(db.angle) == "number" and math.abs(db.angle) < math.huge then
        db.minimapX, db.minimapY = math.cos(db.angle), math.sin(db.angle)
    end
    launcher = launcher or B.SuiteUI.launcher({
        title = "Forever Set Builder", icon = B.SuiteUI.logo, x = -1, y = 0,
        settings = function() return ForeverSetBuilderDB end, target = "Set planner", click = B.toggle,
        rightTarget = "Live talent guide", rightClick = B.OpenTalents,
    })
end

SLASH_FOREVERSETBUILDER1="/fsb"
SLASH_FOREVERSETBUILDER2="/foreverset"
SlashCmdList.FOREVERSETBUILDER=function(message)
    if (message or ""):lower():match("^%s*talents%s*$") then B.OpenTalents(); return end
    if (message or ""):lower():match("^%s*custom%s*$") then
        if not panel or not panel:IsShown() then B.toggle() end
        panel.enchantPicker:Hide()
        if not panel.custom:IsShown() then panel.custom.open() end
        return
    end
    local level=tonumber(message)
    if level and level>=1 and level<=60 and level==math.floor(level) then
        if not panel then createPanel() end
        group=group or B.activeGroup()
        saved().target=level
        panel:Show()
        rebuild()
    else B.toggle() end
end
local events=CreateFrame("Frame")
local pending=false
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LOGOUT")
events:RegisterEvent("MODIFIER_STATE_CHANGED")
for _,ev in ipairs({"PLAYER_LEVEL_UP","PLAYER_EQUIPMENT_CHANGED","PLAYER_TALENT_UPDATE","ACTIVE_TALENT_GROUP_CHANGED",
    "TRAIT_CONFIG_LIST_UPDATED","TRAIT_CONFIG_UPDATED","QUEST_TURNED_IN","SKILL_LINES_CHANGED","PLAYER_ENTERING_WORLD",
    "BAG_UPDATE_DELAYED","BANKFRAME_CLOSED"}) do
    events:RegisterEvent(ev)
end
events:SetScript("OnEvent",function(_,event,key)
    if event=="MODIFIER_STATE_CHANGED" then
        if (key=="LSHIFT" or key=="RSHIFT") and GameTooltip and GameTooltip:IsShown() and not GameTooltip:IsForbidden() then
            local owner=GameTooltip:GetOwner()
            if gearTipOwners[owner] then showTip(owner,owner.row) end
        end
        return
    end
    if event=="PLAYER_LOGOUT" then B.shareSavedSets(); return end
    if event~="BAG_UPDATE_DELAYED" and event~="BANKFRAME_CLOSED" and event~="QUEST_TURNED_IN" then closedPlan=nil end
    if (event=="ACTIVE_TALENT_GROUP_CHANGED" or event=="PLAYER_ENTERING_WORLD") and ForeverSetBuilderDB then
        local now=B.activeGroup()
        if ForeverSetBuilderDB.lootActiveGroup~=now then ForeverSetBuilderDB.lootGroup=now end
        ForeverSetBuilderDB.lootActiveGroup=now
    end
    if event~="BAG_UPDATE_DELAYED" and event~="BANKFRAME_CLOSED" and event~="PLAYER_EQUIPMENT_CHANGED"
        and event~="PLAYER_ENTERING_WORLD" then lootPlan=nil end
    if event=="PLAYER_LOGIN" then
        ForeverSetBuilderDB=ForeverSetBuilderDB or {}
        B.shareSavedSets()
        B.InitTalentGuide(ForeverSetBuilderDB, ForeverPartyQuestDB)
        makeLauncher()
    end
    if not panel or not panel:IsShown() or viewedClass then
        if event=="BAG_UPDATE_DELAYED" or event=="PLAYER_EQUIPMENT_CHANGED" then B.syncLootInventory(B.currentLootPlan()) end
        if event=="PLAYER_ENTERING_WORLD" and not lootPlan then C_Timer.After(.5,B.currentLootPlan) end
        B.refreshLootRolls()
        if not panel or not panel:IsShown() then return end
    end
    if pending then return end
    pending=true
    C_Timer.After(.15,function()
        pending=false
        local now=B.activeGroup()
        if not viewedClass and active and active~=now then group=now end
        active=now
        rebuild()
    end)
end)
