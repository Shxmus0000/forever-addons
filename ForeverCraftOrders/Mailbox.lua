local _, O = ...
local active, started, submitting
local function atMailbox()
    return O.mailOpen and MailFrame and MailFrame:IsShown() and C_Mail and not C_Mail.IsCommandPending()
end

local function emptyDraft()
    if SendMailNameEditBox:GetText() ~= "" or SendMailSubjectEditBox:GetText() ~= ""
        or SendMailBodyEditBox:GetText() ~= "" or MoneyInputFrame_GetCopper(SendMailMoney) ~= 0
        or GetSendMailMoney() ~= 0 or GetSendMailCOD() ~= 0 or GetCursorInfo()
        or SendMailFrame.sendMode == "reply" or SendMailCODButton:GetChecked() then return false end
    for slot = 1, ATTACHMENTS_MAX_SEND do if HasSendMailItem(slot) then return false end end
    return true
end

local function plan(j)
    local stacks, chosen, left = {}, {}, j.qty
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == j.item and info.isBound == false and not info.isLocked and info.stackCount > 0 then
                stacks[#stacks+1] = {bag=bag, slot=slot, count=info.stackCount}
            end
        end
    end
    table.sort(stacks, function(a,b) return a.count > b.count end)
    for _, stack in ipairs(stacks) do
        stack.take = math.min(stack.count,left)
        chosen[#chosen+1], left = stack, left - stack.take
        if left == 0 then return chosen end
        if #chosen == ATTACHMENTS_MAX_SEND then break end
    end
end

local function exactAttachments(j)
    local total = 0
    for slot = 1, ATTACHMENTS_MAX_SEND do
        if HasSendMailItem(slot) then
            local _, id, _, n = GetSendMailItem(slot)
            if id ~= j.item or not O.Integer(n,1,j.qty) then return false end
            total = total + n
        end
    end
    return total == j.qty
end

local function subject(j) return "Forever Craft Orders #" .. j.id end

-- An offline crafter cannot answer a status whisper. The requester's own
-- unopened parcel is also positive game evidence of a successful send.
function O.ReadInbox()
    if not O.mailOpen or not GetInboxNumItems then return end
    for index = 1, GetInboxNumItems() do
        local _,_,sender,title,money,cod,_,_,_,returned = GetInboxHeaderInfo(index)
        local id = title and title:match("^Forever Craft Orders #(%d+%-%d+)$")
        local r = id and O.db.requests[id]
        if r and r.state == "accepted" and not returned and O.Character(sender) == r.crafter and money == 0 and cod == r.cod then
            local count = 0
            for slot = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
                local _,item,_,qty = GetInboxItem(index,slot)
                if item then
                    if item ~= r.item or not O.Integer(qty,1,r.qty) then count = -1; break end
                    count = count + qty
                end
            end
            if count == r.qty then r.state, r.confirmed, r.delivery = "mailed", true, "mailed" end
        end
    end
end

local function review(reason)
    if active then
        active.state, active.reason = "review", reason
        O.Report(active)
        active, started = nil, nil
    end
    O.notice = reason
    return nil, reason
end

function O.Interrupt(reason)
    if active then review(reason) end
end

function O.Prepare(j)
    if not atMailbox() then return nil, "Open a mailbox and finish any pending mail action." end
    if active or j.state ~= "crafting" or j.done ~= j.qty or O.db.jobs[j.key] ~= j then return nil, "This job is not ready." end
    if not emptyDraft() then return nil, "Finish or clear your existing mail draft first." end
    local stacks = plan(j)
    if not stacks then return nil, "Bring the exact quantity of unbound goods in at most 12 stacks." end
    if not SendMailFrame:IsShown() then MailFrameTab_OnClick(nil,2) end
    if not emptyDraft() then return nil, "The Send Mail tab contains a draft." end
    active, j.state = j, "prepared"
    -- Keep the draft intact on any interruption. Never clear or reuse unknown slots.
    SendMailNameEditBox:SetText(j.owner)
    SendMailSubjectEditBox:SetText(subject(j))
    for slot, stack in ipairs(stacks) do
        local info = C_Container.GetContainerItemInfo(stack.bag,stack.slot)
        if GetCursorInfo() or HasSendMailItem(slot) or not info or info.itemID ~= j.item
            or info.isBound ~= false or info.isLocked or info.stackCount ~= stack.count then
            return review("Bag contents changed while preparing the parcel. Check the draft.")
        end
        if stack.take == stack.count then
            C_Container.PickupContainerItem(stack.bag,stack.slot)
        else
            C_Container.SplitContainerItem(stack.bag,stack.slot,stack.take)
        end
        local kind, id = GetCursorInfo()
        if kind ~= "item" or id ~= j.item then return review("Check the cursor and parcel before trying again.") end
        ClickSendMailItemButton(slot)
        if GetCursorInfo() then return review("The game declined an attachment. Check the draft.") end
    end
    SendMailRadioButton_OnClick(j.cod > 0 and 2 or 1)
    MoneyInputFrame_SetCopper(SendMailMoney,j.cod)
    return true
end

function O.Send(j)
    if not atMailbox() or not SendMailFrame:IsShown() or active ~= j or j.state ~= "prepared" then
        return nil, "Prepare the order at an open mailbox first."
    end
    if SendMailNameEditBox:GetText() ~= j.owner or SendMailSubjectEditBox:GetText() ~= subject(j)
        or SendMailBodyEditBox:GetText() ~= "" or SendMailFrame.sendMode ~= "send"
        or GetCursorInfo() or not exactAttachments(j) or MoneyInputFrame_GetCopper(SendMailMoney) ~= j.cod
        or (not not SendMailCODButton:GetChecked()) ~= (j.cod > 0)
        or (not not SendMailSendMoneyButton:GetChecked()) ~= (j.cod == 0) then
        return review("Parcel details changed. Check the recipient, items and payment before retrying.")
    end
    if GetMoney() < GetSendMailPrice() then return nil, "You need more money for postage." end
    -- These are the native Send button's setters. Verify the actual copper values
    -- after setting them, in the same player click as the single SendMail call.
    SetSendMailMoney(0)
    SetSendMailCOD(j.cod)
    if GetSendMailMoney() ~= 0 or GetSendMailCOD() ~= j.cod then return review("The client could not verify the agreed COD.") end
    j.state, started, submitting = "sending", GetTime(), true
    local ok = pcall(SendMail,j.owner,subject(j),"")
    submitting = false
    if not ok then return review("The client could not confirm the send. Check delivery before retrying.") end
    return true
end

-- Native mail, another addon or a late event must never claim this order's receipt.
function O.OtherSend()
    if not submitting and active then review("Another send used this mailbox. Check delivery with the requester.") end
end

function O.MailSuccess()
    if active and active.state == "sending" then
        active.state = "mailed"
        O.Report(active)
        active, started = nil, nil
    end
end

function O.MailTick()
    if started and GetTime() - started > 30 then
        review("Mail confirmation timed out. Check delivery with the requester.")
        O.Draw()
    end
end

function O.Reopen(j)
    if j.state ~= "review" or not atMailbox() or not emptyDraft() then
        return nil, "Finish checking delivery and clear the mail draft at a mailbox first."
    end
    j.state, j.reason = "crafting", nil
    O.Report(j)
    return true
end
