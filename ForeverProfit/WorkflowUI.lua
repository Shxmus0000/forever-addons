local _, FP = ...
local muted = FP.Palette.muted

local function createGuide()
    local f = CreateFrame("Frame", "ForeverProfitNextStep", UIParent, "BackdropTemplate")
    FP.workflowFrame = f
    f:SetSize(374, 264); f:SetFrameStrata("DIALOG"); f:SetClampedToScreen(true)
    f:SetScale(math.min(1, UIParent:GetWidth() / 410, UIParent:GetHeight() / 310))
    FP.WindowBackground(f); f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton")
    local pos = FP.db.workflowPosition
    if pos and type(pos.point) == "string" and type(pos.relativePoint) == "string" and type(pos.x) == "number" and type(pos.y) == "number" then
        f:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
    else f:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -24, 180) end
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint(1)
        FP.db.workflowPosition = {point = point, relativePoint = relativePoint, x = x, y = y}
    end)
    FP.PageTitle(f, "Next step", "planning", 280)
    FP.Surface(f, 8, -64, 358, 132)
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); f.close:SetPoint("TOPRIGHT", -2, -2)
    f.close:SetScript("OnClick", function() FP.db.settings.workflowVisible = false; FP.LayoutSetShown(f, false) end)
    f.stages = FP.Label(f, "", 12, -42, 350)
    f.title = FP.Label(f, "", 12, -68, 350, "GameFontNormal"); f.title:SetHeight(30)
    f.detail = FP.Label(f, "", 12, -102, 350); f.detail:SetHeight(61)
    f.progress = FP.Label(f, "", 12, -168, 350, "GameFontDisableSmall", muted); f.progress:SetHeight(29)
    f.primary = FP.Button(f, "Next step", 12, -201, 350, function() FP.WorkflowAction(f.state) end)
    FP.Emphasize(f.primary)
    f.keep = FP.Button(f, "Keep instead", 248, -201, 114, function() FP.WorkflowAction(f.state, true) end)
    f.shopping = FP.Button(f, "Shopping", 12, -233, 111, function()
        if f.state.checkout then FP.WorkflowAction(f.state, false, "pause") else FP.ShowWindow("shopping") end
    end)
    f.queue = FP.Button(f, "Craft queue", 131, -233, 111, function()
        if f.state.checkout then FP.WorkflowAction(f.state, false, "skip") else FP.ShowTools("queue") end
    end)
    f.history = FP.Button(f, "Profit history", 250, -233, 112, function() FP.ShowTools("profit") end)
    FP.RegisterLayoutPanel(f, "workflow", "Next step")
    return f
end

function FP.RefreshWorkflowUI()
    if not FP.db then return end
    local f = FP.workflowFrame
    if FP.db.settings.workflowVisible == false then if f then FP.LayoutSetShown(f, false) end; return end
    -- Explicit bag/mail/price/craft events refresh immediately. The fallback
    -- handles time-dependent hints without rebuilding the plan every second.
    FP.workflowNextUpdate = GetTime() + 5
    if not f and FP.Call(InCombatLockdown) then return end
    local state = FP.WorkflowState()
    if not f and FP.db.settings.workflowVisible ~= true and state.stage == "Plan" then return end
    f = f or createGuide()
    FP.db.settings.workflowVisible = true
    f.state = state
    local stages = {}
    for _, stage in ipairs({"Scan", "Buy", "Collect", "Craft", "Sell"}) do
        stages[#stages + 1] = (state.stage == stage and "|cffdfb66b" or "|cffabb5bf") .. stage .. "|r"
    end
    f.stages:SetText(table.concat(stages, " > "))
    f.title:SetText(state.title)
    local recipe = state.recipeID and FP.db.recipes[state.recipeID]
    local icon = state.itemID and FP.ItemIcon(state.itemID) or (recipe and FP.RecipeIcon(recipe))
    f.detail:SetText(icon and not state.vendor and FP.IconText(icon, state.message) or state.message)
    f.progress:SetText(FP.workflowNotice or state.progress)
    f.shopping:SetText(state.checkout and (state.itemID and "Pause checkout" or "Back to guide") or "Shopping")
    f.shopping:SetEnabled(not state.checkout or state.canPause)
    f.queue:SetText(state.checkout and "Skip material" or "Craft queue")
    f.queue:SetShown(not state.checkout or state.itemID ~= nil)
    f.queue:SetEnabled(not state.checkout or state.canSkip)
    f.history:SetShown(not state.checkout)
    -- Allow long localized item/character names to wrap without hiding the action.
    local y = 68
    for _, text in ipairs({f.title, f.detail, f.progress}) do
        text:SetHeight(0)
        local height = math.max(text == f.detail and 52 or 18, text:GetStringHeight())
        text:ClearAllPoints(); text:SetPoint("TOPLEFT", 12, -y); text:SetHeight(height)
        y = y + height + 9
    end
    for _, button in ipairs({f.primary, f.keep}) do
        button:ClearAllPoints(); button:SetPoint("TOPLEFT", button == f.keep and 248 or 12, -y)
    end
    y = y + 32
    for i, button in ipairs({f.shopping, f.queue, f.history}) do
        button:ClearAllPoints(); button:SetPoint("TOPLEFT", 12 + (i - 1) * 119, -y)
    end
    f:SetHeight(y + 32)
    if FP.db.settings.automaticLayout == false then
        f:SetScale(math.min(1, UIParent:GetWidth() / 410, UIParent:GetHeight() / (f:GetHeight() + 45)))
    end
    f.primary:SetText(state.label); f.primary:SetEnabled(state.enabled and not FP.Call(InCombatLockdown))
    f.primary:SetWidth(state.canKeep and 228 or 350); f.keep:SetShown(state.canKeep == true)
    f.keep:SetEnabled(not FP.Call(InCombatLockdown))
    FP.LayoutSetShown(f, true)
end

function FP.ShowWorkflow()
    FP.db.settings.workflowVisible = true; FP.workflowNotice = nil; FP.RefreshWorkflowUI()
    if FP.workflowFrame and FP.workflowFrame.fpLayoutFolded then
        FP.layout.expanded = FP.workflowFrame.fpLayoutPanel; FP.RequestLayout()
    end
end

function FP.WorkflowTick()
    if not FP.db or FP.db.settings.workflowVisible == false then return end
    if GetTime() < (FP.workflowNextUpdate or 0) then return end
    FP.workflowNextUpdate = GetTime() + 5
    FP.RefreshWorkflowUI()
end
