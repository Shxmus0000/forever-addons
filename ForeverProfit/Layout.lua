local _, FP = ...
local L = {panels = {}, dialogs = {}, native = {}, nextTick = 0}
FP.layout = L
local GAP = 10
local function visible(f) return f and f:IsVisible() end
local function scale(f) return f:GetEffectiveScale() / UIParent:GetEffectiveScale() end

-- All packing uses UIParent coordinates, independently of the player's UI scale.
function FP.FrameBounds(f, extraW, extraH)
    if not f or not f.GetRect then return nil end
    local x, y, w, h = f:GetRect()
    if not x then return nil end
    local s = scale(f)
    return {x = x * s, y = UIParent:GetHeight() - (y + h) * s,
        w = (w + (extraW or 0)) * s, h = (h + (extraH or 0)) * s}
end

function FP.LayoutOverlaps(a, b)
    return a.x < b.x + b.w + GAP and a.x + a.w + GAP > b.x and
        a.y < b.y + b.h + GAP and a.y + a.h + GAP > b.y
end

local function clear(r, obstacles, area)
    if r.x < area.x or r.y < area.y or r.x + r.w > area.x + area.w or r.y + r.h > area.y + area.h then return false end
    for _, other in ipairs(obstacles) do if FP.LayoutOverlaps(r, other) then return false end end
    return true
end

function FP.LayoutSpace(w, h, obstacles, area, preferred)
    local xs, ys = {area.x, area.x + area.w - w}, {area.y, area.y + area.h - h}
    if preferred then xs[#xs + 1], ys[#ys + 1] = preferred.x, preferred.y end
    for _, r in ipairs(obstacles) do
        xs[#xs + 1], xs[#xs + 2] = r.x + r.w + GAP, r.x - w - GAP
        ys[#ys + 1], ys[#ys + 2] = r.y + r.h + GAP, r.y - h - GAP
    end
    local best, score
    for _, x in ipairs(xs) do for _, y in ipairs(ys) do
        local r = {x = x, y = y, w = w, h = h}
        if clear(r, obstacles, area) then
            local distance = math.abs(x - (preferred and preferred.x or area.x)) + math.abs(y - (preferred and preferred.y or area.y))
            if not score or distance < score then best, score = r, distance end
        end
    end end
    return best
end

local function place(f, r, s)
    local parent = f:GetParent() or UIParent
    local localScale = s / scale(parent)
    local old = FP.FrameBounds(f)
    if math.abs(f:GetScale() - localScale) > .001 then f:SetScale(localScale); old = nil end
    if not old or math.abs(old.x - r.x) > .5 or math.abs(old.y - r.y) > .5 then
        f:ClearAllPoints(); f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", r.x / s, -r.y / s)
    end
end

local function capture(f)
    local points = {}
    for i = 1, f:GetNumPoints() do points[i] = {f:GetPoint(i)} end
    return {scale = f:GetScale(), points = points, rootScale = scale(f)}
end

local function restore(f, original)
    f:SetScale(original.scale); f:ClearAllPoints()
    for _, point in ipairs(original.points) do f:SetPoint(unpack(point)) end
end

function FP.RequestLayout() L.nextTick, L.signature = 0, nil end

function FP.LayoutSetShown(f, wanted)
    local previous = f.fpLayoutWanted
    f.fpLayoutWanted = wanted == true
    local shown = f.fpLayoutWanted and not f.fpLayoutFolded
    if f:IsShown() ~= (shown == true) then f:SetShown(shown); FP.RequestLayout()
    elseif previous ~= f.fpLayoutWanted then FP.RequestLayout() end
end

function FP.RegisterLayoutPanel(f, id, title, owner, resize, minHeight)
    f:SetFrameStrata("DIALOG")
    local panel = {frame = f, id = id, title = title, owner = owner, resize = resize,
        height = f:GetHeight(), minHeight = minHeight or f:GetHeight(), original = capture(f)}
    L.panels[#L.panels + 1] = panel
    f.fpLayoutPanel = panel
    f:HookScript("OnDragStart", function() L.dragging = f end)
    f:HookScript("OnDragStop", function()
        L.dragging = nil
        local r = FP.FrameBounds(f)
        if r then FP.db.layoutPositions = FP.db.layoutPositions or {}; FP.db.layoutPositions[id] = {x = r.x, y = r.y} end
        FP.RequestLayout()
    end)
    FP.RequestLayout()
end

function FP.RegisterLayoutDialog(f)
    L.dialogs[#L.dialogs + 1] = f
    local function focus()
        if f.fpDocked then return end
        if FP.db.settings.automaticLayout == false then return end
        for _, other in ipairs(L.dialogs) do
            if other ~= f and not other.fpDocked and other:IsVisible() and not (other.fpSecureDialog and FP.Call(InCombatLockdown)) then other:Hide() end
        end
        L.dialog = f; FP.RequestLayout()
    end
    f:SetMovable(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if self.fpSecureDialog and FP.Call(InCombatLockdown) then return end
        L.dragging = self; self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        if not self.fpSecureDialog or not FP.Call(InCombatLockdown) then self:StopMovingOrSizing() end
        L.dragging = nil; FP.RequestLayout()
    end)
    f:HookScript("OnShow", focus); f:HookScript("OnHide", FP.RequestLayout)
    focus()
end

local function obstacles()
    local out, seen = {}, {}
    local function add(f)
        if visible(f) and not seen[f] then
            local r = FP.FrameBounds(f)
            if r and r.w > 0 and r.h > 0 then out[#out + 1] = r; seen[f] = true end
        end
    end
    for _, name in ipairs({"BankFrame", "MailFrame", "MerchantFrame", "CharacterFrame", "WorldMapFrame", "ContainerFrameCombinedBags"}) do add(_G[name]) end
    for i = 1, 13 do add(_G["ContainerFrame" .. i]) end
    return out
end

local function primaryWindows(area, blocked)
    local first = visible(AuctionHouseFrame) and AuctionHouseFrame or (visible(FP.frame) and FP.frame)
    local tabHeight = first and first == AuctionHouseFrame and (first.fpTabsHeight or 32) or 32
    local second = visible(ProfessionsFrame) and ProfessionsFrame
    for f, original in pairs(L.native) do
        if f ~= first and f ~= second then restore(f, original); L.native[f] = nil end
    end
    if not first or not second then
        for f, original in pairs(L.native) do restore(f, original); L.native[f] = nil end
    else
        for _, f in ipairs({first, second}) do if not L.native[f] then L.native[f] = capture(f) end end
        local a, b = L.native[first].rootScale, L.native[second].rootScale
        local aw, ah = first:GetWidth() * a, (first:GetHeight() + tabHeight) * a
        local bw, bh = (second:GetWidth() + 38) * b, second:GetHeight() * b
        local chosen
        for _, vertical in ipairs({false, true}) do
            local w, h = vertical and math.max(aw, bw) or aw + bw, vertical and ah + bh or math.max(ah, bh)
            local maximum = math.min(1, (area.w - GAP) / w, (area.h - GAP) / h)
            for step = 0, 8 do
                local ratio = maximum - step * .04
                if ratio >= .65 then
                    local r = FP.LayoutSpace(w * ratio + (vertical and 0 or GAP), h * ratio + (vertical and GAP or 0), blocked, area)
                    if r and (not chosen or ratio > chosen.ratio) then chosen = {r = r, ratio = ratio, vertical = vertical} end
                    if r then break end
                end
            end
        end
        if chosen then
            local r, ratio = chosen.r, chosen.ratio
            place(first, r, a * ratio)
            place(second, {x = r.x + (chosen.vertical and 0 or aw * ratio + GAP),
                y = r.y + (chosen.vertical and ah * ratio + GAP or 0)}, b * ratio)
        end
    end
    for _, f in ipairs({first or false, second or false}) do
        if f then local r = FP.FrameBounds(f, f == second and 38 or 0, f == first and tabHeight or 0); if r then blocked[#blocked + 1] = r end end
    end
end

local function foldButton(p, index, area)
    if not p.button then
        p.button = FP.Button(UIParent, p.title, 0, 0, 166, function()
            if L.expanded == p then L.expanded = nil else L.expanded = p end
            FP.RequestLayout()
        end)
        p.button:SetFrameStrata("DIALOG")
    end
    p.button:SetText((L.expanded == p and "Hide " or "") .. p.title)
    p.button:ClearAllPoints(); p.button:SetPoint("TOPLEFT", UIParent, "TOPLEFT", area.x + (index - 1) * 174, -(area.y + area.h + 10))
    p.button:Show()
end

function FP.ResetLayout()
    if FP.Call(InCombatLockdown) then FP.Say("Reset window positions after combat."); return end
    FP.db.layoutPositions, FP.db.workflowPosition = nil, nil
    L.expanded = nil
    for _, p in ipairs(L.panels) do restore(p.frame, p.original) end
    FP.RequestLayout()
end

local function layoutSignature()
    local parts = {UIParent:GetWidth(), UIParent:GetHeight(), UIParent:GetEffectiveScale(),
        tostring(FP.db.settings.automaticLayout), tostring(L.expanded)}
    local function add(f)
        parts[#parts + 1] = tostring(f)
        if not visible(f) then parts[#parts + 1] = "hidden"; return end
        local r = FP.FrameBounds(f)
        if r then
            for _, n in ipairs({r.x, r.y, r.w, r.h}) do parts[#parts + 1] = math.floor(n * 2 + .5) end
        end
    end
    add(AuctionHouseFrame); add(ProfessionsFrame); add(FP.frame); add(L.dialog)
    for _, name in ipairs({"BankFrame", "MailFrame", "MerchantFrame", "CharacterFrame", "WorldMapFrame", "ContainerFrameCombinedBags"}) do add(_G[name]) end
    for i = 1, 13 do add(_G["ContainerFrame" .. i]) end
    for _, p in ipairs(L.panels) do
        add(p.frame); add(p.owner); add(p.frame:GetParent())
        parts[#parts + 1] = tostring(p.frame.fpLayoutWanted)
        parts[#parts + 1] = p.frame:GetHeight()
    end
    return table.concat(parts, ":")
end

function FP.LayoutTick()
    if not FP.db or GetTime() < L.nextTick or L.dragging or FP.Call(IsMouseButtonDown, "LeftButton") or FP.Call(InCombatLockdown) then return end
    L.nextTick = GetTime() + .25
    if L.signature == layoutSignature() then return end
    local enabled = FP.db.settings.automaticLayout ~= false
    if not enabled then
        if L.active then
            for f, original in pairs(L.native) do restore(f, original); L.native[f] = nil end
            for _, p in ipairs(L.panels) do
                restore(p.frame, p.original); if p.resize then p.resize(p.height) end
                p.frame.fpLayoutFolded = nil; p.frame:SetShown(p.frame.fpLayoutWanted == true)
                if p.button then p.button:Hide() end
            end
        end
        L.active = false; L.signature = layoutSignature(); return
    end
    L.active = true
    local area = {x = 16, y = 28, w = UIParent:GetWidth() - 32, h = UIParent:GetHeight() - 110}
    local blocked = obstacles()
    primaryWindows(area, blocked)
    -- The main menu may already have been packed beside the profession window.
    if visible(L.dialog) and not (L.dialog == FP.frame and not visible(AuctionHouseFrame) and visible(ProfessionsFrame)) then
        local f = L.dialog
        local s = math.min(1, area.w / f:GetWidth(), area.h / f:GetHeight())
        local r = FP.FrameBounds(f)
        place(f, {x = math.max(area.x, math.min(r and r.x or area.x, area.x + area.w - f:GetWidth() * s)),
            y = math.max(area.y, math.min(r and r.y or area.y, area.y + area.h - f:GetHeight() * s))}, s)
        blocked[#blocked + 1] = FP.FrameBounds(f)
    end
    local folded = 0
    for _, p in ipairs(L.panels) do
        local f = p.frame
        local wanted = f.fpLayoutWanted and visible(f:GetParent()) and (not p.owner or visible(p.owner))
        if wanted then
            local owner = p.owner and FP.FrameBounds(p.owner, p.owner == ProfessionsFrame and 38 or 0)
            local preferred = FP.db.layoutPositions and FP.db.layoutPositions[p.id] or
                (owner and {x = owner.x + owner.w + GAP, y = owner.y + (p.topOffset or 28)} or {x = area.x + area.w - f:GetWidth(), y = area.y + area.h - f:GetHeight()})
            local height = p.resize and p.height or f:GetHeight()
            local found, factor, chosenHeight
            for _, s in ipairs({1, .9, .8}) do
                for _, h in ipairs({height, p.resize and p.minHeight or height}) do
                    found = FP.LayoutSpace(f:GetWidth() * s, h * s, blocked, area, preferred)
                    if found then factor, chosenHeight = s, h; break end
                end
                if found then break end
            end
            f.fpLayoutFolded = not found
            if p.button then p.button:Hide() end
            if not found then
                folded = folded + 1; foldButton(p, folded, area)
                if L.expanded == p then
                    chosenHeight = p.resize and p.minHeight or height
                    factor = math.min(1, area.w / f:GetWidth(), area.h / chosenHeight)
                    found = {x = area.x + area.w - f:GetWidth() * factor, y = area.y + area.h - chosenHeight * factor}
                    f.fpLayoutFolded = false
                end
            elseif L.expanded == p then L.expanded = nil end
            if found then
                if p.resize then p.resize(chosenHeight) end
                place(f, found, factor); f:Show()
                blocked[#blocked + 1] = FP.FrameBounds(f)
            else f:Hide() end
        else
            f.fpLayoutFolded = nil; f:Hide()
            if p.button then p.button:Hide() end
            if L.expanded == p then L.expanded = nil end
        end
    end
    L.signature = layoutSignature()
end
