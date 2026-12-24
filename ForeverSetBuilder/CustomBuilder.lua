local _,B=...
local ui=B.SuiteUI
local gold,muted=ui.colors.heading,ui.colors.muted

local function single(text)
    text:SetWordWrap(false)
    if text.SetMaxLines then text:SetMaxLines(1) end
    return text
end

local function enchantIcon(e)
    return B.SpellIcon(e.spell) or (e.kit and B.itemIcon(e.kit)) or B.menuIcons.enchant
end

local function showEnchant(owner,e)
    local tip=ui.beginTooltip(owner)
    if not tip then return end
    ui.tooltipTitle(tip,B.enchantLabel(e),enchantIcon(e))
    ui.tooltipBody(tip,e.route)
    tip:Show()
end

-- A single gear edit only needs the enchant choice. Keep the caller's slot,
-- search results and scroll position while the choice is pending.
function B.createEnchantPicker(parent,label,button,commit)
    local f=CreateFrame("Frame",nil,parent)
    f:SetAllPoints(); f:SetFrameLevel(parent:GetFrameLevel()+60)
    f:EnableMouse(true)
    local shade=f:CreateTexture(nil,"BACKGROUND")
    shade:SetAllPoints(); shade:SetColorTexture(0,0,0,.62)
    local box=CreateFrame("Frame",nil,f,"BackdropTemplate")
    box:SetSize(558,432); box:SetPoint("CENTER")
    ui.surface(box,"panel")
    ui.heading(box,"Choose an enchant",B.menuIcons.enchant,34)
    f.icon=ui.icon(box,nil,28,15,-46)
    f.name=single(label(box,"GameFontNormal",53,44,485,gold))
    f.note=single(label(box,"GameFontHighlightSmall",53,63,485,muted))
    local page,options,current,edit
    local function finish(enchant)
        local change=edit
        f:Hide()
        if change then commit(change,enchant) end
    end
    f.rows={}
    for i=1,6 do
        local b=CreateFrame("Button",nil,box,"BackdropTemplate")
        b:SetSize(530,43); b:SetPoint("TOPLEFT",14,-(86+(i-1)*45))
        ui.surface(b,"row")
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        b.icon=ui.icon(b,nil,28,8,-7)
        b.name=single(label(b,"GameFontHighlight",46,6,389))
        b.score=single(label(b,"GameFontNormalSmall",437,7,83,gold))
        b.score:SetJustifyH("RIGHT")
        b.detail=single(label(b,"GameFontHighlightSmall",46,25,473,muted))
        b:SetScript("OnEnter",function() if b.option then showEnchant(b,b.option.enchant) end end)
        b:SetScript("OnLeave",ui.hideTooltip)
        b:SetScript("OnClick",function() if b.option then finish(b.option.enchant) end end)
        f.rows[i]=b
    end
    local function render()
        local pages=math.ceil(#options/#f.rows)
        f.previous:SetEnabled(page>1); f.next:SetEnabled(page<pages)
        f.page:SetText(("Page %d / %d"):format(page,pages))
        f.previous:SetShown(pages>1); f.next:SetShown(pages>1); f.page:SetShown(pages>1)
        for i,b in ipairs(f.rows) do
            local index=(page-1)*#f.rows+i
            local option=options[index]
            b.option=option
            b:SetShown(option~=nil)
            if option then
                local e=option.enchant
                local tag=index==1 and option.score>0 and "Recommended  •  " or ""
                if current==e.spell then tag="Selected  •  "..tag end
                b.icon:SetTexture(enchantIcon(e))
                b.name:SetText(B.enchantLabel(e))
                b.score:SetText(("%+.1f pts"):format(option.score))
                b.detail:SetText(tag..(e.route or ""))
                ui.surface(b,current==e.spell and "selected" or "row")
            end
        end
    end
    f.previous=button(box,"Previous",14,362,107,"previous",function() page=page-1; render() end)
    f.next=button(box,"Next",437,362,107,"next",function() page=page+1; render() end)
    f.page=label(box,"GameFontHighlightSmall",125,368,308,muted)
    f.page:SetJustifyH("CENTER")
    f.cancel=button(box,"Cancel",14,395,112,"remove",function() f:Hide() end)
    f.none=button(box,"No enchant",390,395,154,"gear",function() finish() end)
    function f.open(change,choices,spell,name)
        if #choices==0 then commit(change); return end
        edit,options,page,current=change,choices,1,spell
        f.name:SetText(B.gearItemName(change.row))
        f.icon:SetTexture(B.itemIcon(change.row.item.id,change.row.item.icon))
        f.note:SetText(name and "Choosing saves to "..name or "Choosing updates your active plan.")
        render(); f:Show()
    end
    f:SetScript("OnHide",function()
        edit,options=nil,nil
        for _,b in ipairs(f.rows) do ui.hideTooltip(b); b.option=nil end
    end)
    f:Hide()
    return f
end

-- Only the item + enchant pair is committed to the draft. Walking back from
-- an unfinished enchant choice keeps the previous item in that slot.
function B.createCustomBuilder(parent,label,button,seed,rank,apply,showTip,owners,prepare)
    local f=CreateFrame("Frame",nil,parent,"BackdropTemplate")
    f:SetPoint("TOPLEFT",8,-8); f:SetSize(794,566)
    f:SetFrameLevel(parent:GetFrameLevel()+60)
    f:EnableMouse(true)
    ui.surface(f,"panel")
    ui.heading(f,"Custom set",B.menuIcons.gear,34)
    f.context=single(label(f,"GameFontHighlight",175,14,477))
    local setup=CreateFrame("Frame",nil,f)
    local gear=CreateFrame("Frame",nil,f)
    setup:SetAllPoints(); gear:SetAllPoints()
    local choice=CreateFrame("Frame",nil,gear)
    choice:SetAllPoints()
    local draft,step,index,pending,options,previousStep,reviewFrom
    local page,browsing,itemPage=1,false,1
    local render,showSetup

    local function context()
        local parts={}
        if draft then
            parts[1]=B.TalentData.classes[draft.class].name
            if draft.profileID then parts[#parts+1]=B.profiles[draft.class][draft.profileID][1] end
            if draft.mode then parts[#parts+1]=draft.mode end
            if draft.level then parts[#parts+1]="Level "..draft.level end
        end
        f.context:SetText(table.concat(parts,"  •  "))
    end

    local function jump(i)
        reviewFrom=i>draft.count and index or nil
        index,pending,options=i,nil,nil
        page,browsing=1,false
        f.search:ClearFocus(); f.search:SetText("")
        render()
    end

    local function change(row,spell)
        local slot=B.slots[index]
        B.changePiece(draft.set,draft.pins,draft.state,slot,row,spell)
        draft.set=B.selectedOutfit(draft.lists,draft.pins,draft.state)
        draft.lastSlot=slot
        jump(row and index+1 or index)
    end

    local function selectItem(row)
        f.search:ClearFocus()
        options=B.pieceEnchants(row,B.slots[index],draft.lists.context)
        if #options==0 then change(row,0); return end
        pending,itemPage,page=row,page,1
        render()
    end

    local function start()
        draft.lists=rank(draft)
        if not draft.lists then f.note:SetText("Waiting for character data. Try the level again."); return end
        draft.set=B.selectedOutfit(draft.lists,draft.pins,draft.state)
        draft.count=draft.class=="HUNTER" and #B.slots or #B.slots-1
        step=5
        setup:Hide(); gear:Show()
        context()
        jump(1)
    end

    f.title=label(setup,"GameFontNormalLarge",70,85,654,gold)
    f.note=label(setup,"GameFontHighlight",70,120,654,muted)
    f.title:SetJustifyH("CENTER"); f.note:SetJustifyH("CENTER")
    local pages={}
    for i=1,4 do
        pages[i]=CreateFrame("Frame",nil,setup)
        pages[i]:SetAllPoints()
    end
    local classes={}
    for class in pairs(B.profiles) do classes[#classes+1]=class end
    table.sort(classes)
    f.classes,f.builds,f.levels={},{},{}
    for i,class in ipairs(classes) do
        local b=button(pages[1],B.TalentData.classes[class].name,75+(i-1)%3*218,193+math.floor((i-1)/3)*69,206,"talents",function()
            draft=seed(class)
            showSetup(2)
        end)
        b.menuIcon:SetTexture(B.profileIcon(class))
        f.classes[class]=b
    end
    for i=1,4 do
        f.builds[i]=button(pages[2],"",237,180+(i-1)*56,320,"talents",function()
            draft.profileID=i
            showSetup(3)
        end)
    end
    for i,mode in ipairs({"PvE","PvP"}) do
        f[mode]=button(pages[3],mode,125+(i-1)*282,230,262,mode:lower(),function()
            draft.mode=mode
            showSetup(4)
        end)
    end
    for level=1,60 do
        f.levels[level]=button(pages[4],tostring(level),90+(level-1)%10*62,168+math.floor((level-1)/10)*40,56,nil,function()
            draft.level=level
            start()
        end)
    end
    f.profession=button(pages[4],"",247,425,300,"profession",function()
        draft.professionIndex=draft.professionIndex%#B.professions+1
        showSetup(4)
    end)
    showSetup=function(n)
        f.draft=nil
        setup:Show(); gear:Hide()
        step=n
        if n==1 then draft=nil
        elseif n==2 then
            draft.profileID=nil
            for i,b in ipairs(f.builds) do
                local profile=B.profiles[draft.class][i]
                b:SetShown(profile~=nil)
                if profile then b:SetText(profile[1]); b.menuIcon:SetTexture(B.profileIcon(draft.class,i)) end
            end
        elseif n==3 then draft.mode=nil
        else
            draft.level,draft.lists=nil,nil
            local p=B.professions[draft.professionIndex]
            f.profession:SetText(p[2])
            f.profession.menuIcon:SetTexture(B.professionIcon(p[1]))
        end
        context()
        for i,frame in ipairs(pages) do frame:SetShown(i==n) end
        f.title:SetText(n.." / 4    "..({"Choose a class","Choose a build","Choose your activity","Choose a level"})[n])
        f.note:SetText(({"Start with empty slots. Your current plan stays active until you use the new set.",
            (draft and draft.preview and draft.preview.label.."  •  " or "").."Your build determines which gear and enchants score highest.",
            "Gear from all sources is available for both activities.",
            "You can change the planned profession below before picking a level."})[n])
        f.back:SetEnabled(n>1)
    end

    f.slots={}
    for i,slot in ipairs(B.slots) do
        local b=CreateFrame("Button",nil,gear)
        b:SetSize(269,23); b:SetPoint("TOPLEFT",12,-(70+(i-1)*24))
        b.bg=ui.region(b,0,0,269,23,"row")
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        b.icon=ui.icon(b,nil,19,3,-2)
        single(label(b,"GameFontHighlightSmall",26,6,80,muted)):SetText(B.slotName[slot])
        b.item=single(label(b,"GameFontHighlightSmall",108,6,157))
        b:SetScript("OnClick",function()
            if not B.modifiedGearClick(b.row) then jump(i) end
        end)
        b:SetScript("OnEnter",function() showTip(b,b.row) end)
        b:SetScript("OnLeave",ui.hideTooltip)
        f.slots[slot]=b
        owners[b]=true
    end
    f.progress=label(gear,"GameFontNormal",16,50,262,gold)
    f.prompt=single(label(gear,"GameFontNormal",297,50,480,gold))
    f.selected=single(label(choice,"GameFontHighlight",297,81,478))
    f.browse=button(choice,"Browse all",296,74,166,"browse",function()
        browsing=not browsing; page=1
        f.search:ClearFocus(); f.search:SetText("")
        render()
    end)
    f.searchLabel=label(choice,"GameFontHighlightSmall",479,81,75,muted)
    f.searchLabel:SetText("Name or ID")
    f.search=CreateFrame("EditBox",nil,choice,"InputBoxTemplate")
    f.search:SetPoint("TOPLEFT",560,-74); f.search:SetSize(210,24)
    f.search:SetAutoFocus(false); f.search:SetMaxLetters(80)
    f.search:SetScript("OnTextChanged",function(_,typed)
        if typed then page=1; browsing=true; render() end
    end)
    f.search:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    f.search:SetScript("OnEscapePressed",function(self)
        self:ClearFocus(); self:SetText(""); page=1; browsing=false; render()
    end)
    f.empty=label(choice,"GameFontHighlight",312,158,443,muted)
    f.cards={}
    for i=1,3 do
        local b=CreateFrame("Button",nil,choice,"BackdropTemplate")
        b:SetPoint("TOPLEFT",296,-(111+(i-1)*100)); b:SetSize(481,94)
        ui.surface(b,"row")
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        b.icon=ui.icon(b,nil,35,10,-10)
        b.name=single(label(b,"GameFontHighlight",54,10,333))
        b.score=label(b,"GameFontNormalSmall",390,11,80,gold)
        b.score:SetJustifyH("RIGHT")
        b.detail=single(label(b,"GameFontHighlightSmall",54,31,414,muted))
        b.bonus=single(label(b,"GameFontHighlightSmall",10,53,458,gold))
        b.route=single(label(b,"GameFontHighlightSmall",10,73,458))
        b:SetScript("OnClick",function()
            if b.option then change(pending,b.option.enchant.spell)
            elseif b.row and not B.modifiedGearClick(b.row) then selectItem(b.row) end
        end)
        b:SetScript("OnEnter",function()
            if b.row then showTip(b,b.row)
            elseif b.option then showEnchant(b,b.option.enchant) end
        end)
        b:SetScript("OnLeave",ui.hideTooltip)
        owners[b]=true
        f.cards[i]=b
    end

    f.previous=button(choice,"Previous",296,415,120,"previous",function() page=page-1; render() end)
    f.next=button(choice,"Next",657,415,120,"next",function() page=page+1; render() end)
    f.page=label(choice,"GameFontHighlightSmall",418,421,237,muted)
    f.page:SetJustifyH("CENTER")
    f.hint=label(choice,"GameFontHighlightSmall",297,454,477,muted)
    f.hint:SetHeight(46); f.hint:SetJustifyV("TOP")
    f.changeEnchant=button(choice,"Edit enchant",147,520,134,"enchant",function()
        selectItem(draft.set[B.slots[index]])
    end)
    f.clear=button(choice,"Clear slot",296,520,126,"remove",function() change(nil) end)
    f.skip=button(choice,"Skip slot",434,520,166,"next",function()
        if pending then change(pending,0) else jump(index+1) end
    end)
    f.review=button(choice,"Review set",612,520,165,"stats",function() jump(draft.count+1) end)

    local summary=CreateFrame("Frame",nil,gear)
    summary:SetAllPoints()
    f.lines={}
    for i,slot in ipairs(B.slots) do
        f.lines[slot]=single(label(summary,"GameFontHighlightSmall",297,76+(i-1)*24,478))
    end
    f.name=CreateFrame("EditBox",nil,summary,"InputBoxTemplate")
    f.name:SetPoint("TOPLEFT",148,-520); f.name:SetSize(250,24)
    f.name:SetMaxLetters(48); f.name:SetAutoFocus(false)
    f.nameLabel=label(summary,"GameFontHighlightSmall",144,504,420,muted)
    local function finish(save)
        if not next(draft.set) then return end
        local name
        if save then
            local message
            name,message=parent.savedSets.checkName(f.name:GetText(),draft.level,draft.lists.context.profile[1],draft.mode)
            if not name then f.nameLabel:SetText(message); f.name:SetFocus(); return end
        end
        local result=draft
        f:Hide()
        apply(result,name)
    end
    f.name:SetScript("OnEnterPressed",function() finish(true) end)
    f.name:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    f.use=button(summary,"Use set",430,520,146,"apply",function() finish(false) end)
    f.save=button(summary,"Save & use",588,520,189,"saved",function() finish(true) end)
    f.back=button(f,"Back",14,520,124,"previous",function()
        if step<5 then showSetup(step-1)
        elseif pending then
            pending,options,page=nil,nil,itemPage
            render()
        elseif index>1 then jump(reviewFrom or index-1)
        else showSetup(4) end
    end)
    f.cancel=button(f,"Cancel",661,9,116,"remove",function()
        f:Hide()
        parent.wizard.setStep(previousStep)
    end)
    local function renderCards(slot)
        local set,lists=draft.set,draft.lists
        local enchant=pending~=nil
        f.prompt:SetText(B.slotName[slot]..(enchant and "  •  Choose an enchant" or "  •  Choose an item"))
        f.selected:SetShown(enchant)
        f.selected:SetText(enchant and B.gearItemName(pending) or "")
        f.browse:SetShown(not enchant); f.search:SetShown(not enchant); f.searchLabel:SetShown(not enchant)
        f.browse:SetText(browsing and "Recommendations" or "Browse all")
        f.changeEnchant:SetShown(not enchant and set[slot]~=nil and #B.pieceEnchants(set[slot],slot,lists.context)>0)
        f.clear:SetShown(not enchant); f.clear:SetEnabled(draft.pins[slot]~=nil)
        f.review:SetShown(not enchant)
        f.skip:SetText(enchant and "No enchant" or set[slot] and "Next slot" or "Skip slot")
        local rows,total=nil,1
        if enchant then total=math.max(1,math.ceil(#options/3))
        elseif browsing then rows,page,total=B.browseOptions(lists,slot,set,page,set,f.search:GetText())
        else rows=B.options(lists,slot,set,set) end
        f.previous:SetShown(total>1); f.next:SetShown(total>1)
        f.previous:SetEnabled(page>1); f.next:SetEnabled(page<total)
        f.page:SetText(total>1 and ("Page %d / %d"):format(page,total) or "")
        for i,b in ipairs(f.cards) do
            ui.hideTooltip(b)
            local n=(page-1)*3+i
            local option=options and options[n]
            local row=rows and rows[i]
            b.option,b.row=option,row
            b:SetShown(row~=nil or option~=nil)
            if row then
                local item=row.item
                b.icon:SetTexture(B.itemIcon(item.id,item.icon))
                b.name:SetText(B.gearItemName(row))
                b.score:SetText(("%.1f pts"):format(row.score))
                local tag=not browsing and i==1 and "Recommended" or item.review and "Manual pick" or "Alternative"
                if set[slot] and set[slot].item.id==item.id then tag=tag.."  •  Selected" end
                b.detail:SetText(("%s  •  Level %d"):format(tag,math.max(item.level,row.source.level)))
                b.bonus:SetText(B.ammoBagDetails(item) or (row.enchant and B.enchantLabel(row.enchant)) or "No scored enchant")
                b.route:SetText(row.source.label)
            elseif option then
                local e=option.enchant
                b.icon:SetTexture(enchantIcon(e))
                b.name:SetText(e.name)
                b.score:SetText(("%+.1f pts"):format(option.score))
                local tag=n==1 and option.score>0 and "Recommended" or "Alternative"
                local current=set[slot] and set[slot].enchant
                if current==e and set[slot].item.id==pending.item.id then tag=tag.."  •  Selected" end
                b.detail:SetText(tag)
                b.bonus:SetText(B.enchantLabel(e))
                b.route:SetText(e.route)
            end
        end
        local empty=""
        if not enchant and #rows==0 then
            if slot==B.ammoBagSlot and not (set[18] and B.ammoSubclass(set[18].item)) then
                empty="Choose a bow, crossbow or gun first to see compatible ammo bags."
            elseif slot==17 and set[16] and set[16].item.slot==17 then
                empty="Your two-handed weapon uses both hands. Change the main hand or skip this slot."
            else empty=browsing and "No eligible items match your search or current choices."
                or "No scored picks. Browse all eligible items or skip this slot." end
        end
        f.empty:SetText(empty)
        local hint="Points include the suggested enchant. Select an item to choose its enchant. Click a slot on the left to revisit it."
        if enchant then hint="Choose an enchant or keep this item unenchanted. Back returns to the item list without changing this slot."
        elseif slot==16 then hint=set[17] and "Clear the off hand first to see compatible two-handed weapons."
            or "Main hand recommendations also consider a possible off hand. Points shown are for the main hand with its suggested enchant." end
        if slot==18 and set[B.ammoBagSlot] then hint="Changing ammunition type also clears the incompatible ammo bag." end
        f.hint:SetText(hint)
    end

    render=function()
        local review=index>draft.count
        local chosen=0
        f.draft=draft
        choice:SetShown(not review); summary:SetShown(review)
        for i,slot in ipairs(B.slots) do
            local b,row=f.slots[slot],draft.set[slot]
            b:SetShown(i<=draft.count)
            b.row=row
            b.bg:SetColorTexture(unpack(ui.colors[i==index and "selected" or i%2==0 and "stripe" or "row"]))
            b.icon:SetTexture(row and B.itemIcon(row.item.id,row.item.icon) or B.slotIcon(slot) or B.menuIcons.gear)
            local blocked=slot==17 and draft.set[16] and draft.set[16].item.slot==17
            b.item:SetText(row and B.gearItemName(row) or blocked and "Two-handed" or "—")
            if row then chosen=chosen+1 end
            if review then
                f.lines[slot]:SetText(i>draft.count and "" or row and (row.enchant and B.enchantLabel(row.enchant) or "No enchant")
                    or blocked and "Both hands in use" or "—")
            end
        end
        f.progress:SetText(("%d / %d selected  •  %.1f pts"):format(chosen,draft.count,B.setScore(draft.set,draft.lists.context)))
        f.back:SetEnabled(pending~=nil or index>1 or chosen==0)
        if review then
            f.prompt:SetText("Enchants  •  Click a slot on the left to edit it")
            f.nameLabel:SetText("Set name for Save & use")
            f.use:SetEnabled(chosen>0); f.save:SetEnabled(chosen>0)
        else renderCards(B.slots[index]) end
    end
    function f.open()
        previousStep=parent.wizard.step
        prepare()
        f:Show()
        f.name:SetText("")
        showSetup(1)
    end
    f:SetScript("OnHide",function()
        f.search:ClearFocus(); f.name:ClearFocus()
        f.draft,draft,pending,options=nil,nil,nil,nil
        for _,card in ipairs(f.cards) do ui.hideTooltip(card); card.row,card.option=nil,nil end
        for _,b in pairs(f.slots) do ui.hideTooltip(b); b.row=nil end
    end)
    f:Hide()
    return f
end
