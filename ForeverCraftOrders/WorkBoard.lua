local _,O=...
local UI,art=O.SuiteUI,O.OrderIcons
local pins
local function say(text)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("Craft Orders · "..text) end
end

local function openJob(job)
    if job.state=="crafting" and job.done<job.qty then
        if InCombatLockdown and InCombatLockdown() then say("Open the recipe after combat."); return end
        if not ProfessionsUtil and ProfessionsFrame_LoadUI then ProfessionsFrame_LoadUI() end
        if ProfessionsUtil and ProfessionsUtil.OpenProfessionFrameToRecipe and ProfessionsUtil.OpenProfessionFrameToRecipe(job.recipe.id) then
            if ProfessionsFrame and ProfessionsFrame.CraftingPage then
                ProfessionsFrame.CraftingPage:Show(); ProfessionsFrame:RefreshRightTabs()
            end
            return
        end
        say("Open your profession to view this recipe.")
    end
    O.focusOrder=job; O.Open(3)
end

function O.DrawPins()
    if not O.db then return end
    local jobs={}
    for _,j in pairs(O.db.jobs) do
        if j.state=="mailed" then j.pinned=nil end
        if j.pinned then jobs[#jobs+1]=j end
    end
    if #jobs==0 then if pins then pins:Hide() end; return end
    table.sort(jobs,function(a,b) return a.key<b.key end)
    if not pins then
        pins=CreateFrame("Frame","ForeverCraftOrdersPins",UIParent,"BackdropTemplate")
        local tracker=ObjectiveTrackerFrame or WatchFrame
        if tracker then pins:SetPoint("TOPRIGHT",tracker,"TOPLEFT",-4,0)
        else pins:SetPoint("RIGHT",UIParent,"RIGHT",-28,0) end
        pins:SetClampedToScreen(true); UI.surface(pins); UI.heading(pins,"Pinned crafting jobs",art.crafting)
        pins.rows={}
        for i=1,4 do
            pins.rows[i]=O.OrderButton(pins,"",5,-34-(i-1)*26,268,function(self) openJob(self.job) end,art.crafting)
        end
    end
    pins:SetSize(278,36+math.min(#jobs,4)*26); pins:Show()
    for i,b in ipairs(pins.rows) do
        local j=jobs[i]
        b:SetShown(j~=nil); b.job=j
        if j then
            local name=O.ItemName(j.item)
            local caption=("%s · %d/%d"):format(name,j.done,j.qty)
            if j.state=="crafting" and j.done==j.qty then caption=("Take %d × %s to a mailbox"):format(j.qty,name)
            elseif j.state~="crafting" then caption=name.." · "..({review="Review delivery",sending="Sending",prepared="Parcel ready"})[j.state] end
            b:SetText(caption); b.menuIcon:SetTexture(O.ItemIcon(j.item) or art.crafting)
        end
    end
end

function O.TogglePin(job)
    if job.pinned then job.pinned=nil
    else
        local count=0
        for _,j in pairs(O.db.jobs) do if j.pinned then count=count+1 end end
        if count>=4 then return nil,"Unpin a job first (four pins maximum)." end
        job.pinned=true
    end
    return true
end

function O.CreateWatchEditor(parent,back)
    local f=CreateFrame("Frame",nil,parent)
    f:SetPoint("TOPLEFT",12,-75); f:SetSize(664,408)
    local function label(text,x,y,w)
        local l=f:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        l:SetPoint("TOPLEFT",x,y); l:SetWidth(w); l:SetJustifyH("LEFT"); l:SetText(text); return l
    end
    label("Watch for work",2,0,640)
    label("Profession",2,-34,170); label("Recipe category",184,-34,226); label("Minimum total COD (gold)",426,-34,210)
    local prof,category,offset=O.professions[1],nil,0
    local categoryButton
    O.OrderButton(f,prof[1],0,-53,177,function(self)
        MenuUtil.CreateContextMenu(self,function(_,menu)
            for _,p in ipairs(O.professions) do
                menu:CreateRadio(p[1],function() return prof==p end,function()
                    prof,category=p,nil; self:SetText(p[1]); categoryButton:SetText("Any category")
                end)
            end
        end)
    end,art.crafting)
    categoryButton=O.OrderButton(f,"Any category",182,-53,230,function(self)
        MenuUtil.CreateContextMenu(self,function(_,menu)
            menu:CreateRadio("Any category",function() return not category end,function() category=nil; self:SetText("Any category") end)
            for _,value in ipairs(O.NeedOptions(prof).category) do
                menu:CreateRadio(value,function() return category==value end,function() category=value; self:SetText(value) end)
            end
        end)
    end,art.filter)
    local gold=CreateFrame("EditBox","ForeverCraftOrdersWatchGold",f,"InputBoxTemplate")
    gold:SetPoint("TOPLEFT",432,-53); gold:SetSize(115,23); gold:SetAutoFocus(false); gold:SetText("0")
    gold:SetScript("OnEscapePressed",gold.ClearFocus); gold:SetScript("OnEnterPressed",gold.ClearFocus)
    local notice=label("",2,-116,644)
    local rows,refresh={},nil
    O.OrderButton(f,"Add watch",0,-85,154,function()
        local min=O.Integer(O.GoldValue(gold:GetText()),0,100000000)
        if not min then notice:SetText("Enter a minimum from zero to 10,000 gold."); return end
        for _,w in ipairs(O.db.watches) do
            if w.name==prof[1] and w.category==category and w.min==min then notice:SetText("You already watch for this work."); return end
        end
        if #O.db.watches>=12 then notice:SetText("Remove a watch first (12 maximum)."); return end
        table.insert(O.db.watches,{name=prof[1],profession=prof[2],category=category,min=min})
        notice:SetText("New matching orders will appear quietly in chat.")
        offset=math.floor((#O.db.watches-1)/5)*5; refresh()
    end,art.new)
    for i=1,5 do
        local y=-159-(i-1)*30
        local caption=label("",4,y-4,502)
        local remove=O.OrderButton(f,"Remove watch",512,y,143,function()
            table.remove(O.db.watches,offset+i); refresh()
        end,art.remove)
        rows[i]={caption,remove}
    end
    local prev=O.OrderButton(f,"Previous",0,-317,110,function() offset=offset-5; refresh() end,art.previous)
    local nextPage=O.OrderButton(f,"Next",118,-317,89,function() offset=offset+5; refresh() end,art.next)
    refresh=function()
        offset=math.min(offset,math.max(0,math.floor((#O.db.watches-1)/5)*5))
        for i,row in ipairs(rows) do
            local w=O.db.watches[offset+i]
            row[1]:SetShown(w~=nil); row[2]:SetShown(w~=nil)
            if w then row[1]:SetText(w.name.." · "..(w.category or "Any category").." · "..O.Money(w.min).." minimum") end
        end
        prev:SetEnabled(offset>0); nextPage:SetEnabled(offset+5<#O.db.watches)
    end
    O.OrderButton(f,"Back to orders",0,-361,155,back,art.previous)
    f:SetScript("OnShow",refresh); refresh()
    return f
end
