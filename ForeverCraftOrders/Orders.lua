local _, O = ...
O.channel, O.prefix = "ForeverCraftOrders", "ForeverCO1"
O.refreshText = "Looking for open orders on the Forever Craft Orders noticeboard."
O.postText = "I have a request on the Forever Craft Orders noticeboard."
O.offerText = "I am offering crafts on the Forever Craft Orders noticeboard."
O.findOffersText = "Looking for crafters offering goods on the Forever Craft Orders noticeboard."

function O.Integer(value, min, max)
    local n = tonumber(value)
    if n and n == math.floor(n) and n >= min and n <= max then return n end
end

-- The server supplies the sender. Forever's surname is part of the address.
function O.Character(name)
    if type(name) ~= "string" or name == "" or #name > 96 or name:find("[%c|/]") then return end
    if GetUnitName then
        local first, realm = name:match("^(.+)%-([^%-]+)$")
        if realm and GetNormalizedRealmName and realm == GetNormalizedRealmName() then return first end
        return name
    end
    local first, realm = name:match("^([^%-]+)%-(.+)$")
    first = first or name
    if first:find("[%c%s%d%p]") then return end
    realm = realm or (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName()
    realm = realm and realm:gsub("[%s%-']", "")
    if not realm or realm == "" or realm:find("[%c%p]") then return end
    return first .. "-" .. realm
end

function O.Init()
    ForeverCraftOrdersDB = ForeverCraftOrdersDB or {}
    O.db = ForeverCraftOrdersDB
    for _, key in ipairs({"requests", "jobs", "pending", "recipes","offers","watches"}) do O.db[key] = O.db[key] or {} end
    local name, realm = UnitFullName("player")
    O.me = O.Character((GetUnitName and GetUnitName("player",true)) or (realm and realm ~= "" and (name .. "-" .. realm) or name))
    O.board, O.viewers, O.outbox = {}, {}, {}
    O.offers, O.alerted = {}, {}
    for _, j in pairs(O.db.jobs) do
        if j.state == "sending" or j.state == "prepared" then
            j.state, j.reason = "review", "The previous mail session closed. Check delivery before retrying."
        end
    end
end

local function key(sender, serial) return sender .. "/" .. serial end
local function same(a, item, qty, cod)
    return a and a.item == item and a.qty == qty and a.cod == cod
end
local function message(verb, order)
    return table.concat({verb, order.id, order.item, order.qty, order.cod}, " ")
end
local function queue(target, msg)
    for _, p in ipairs(O.outbox) do if p.to == target and p.msg == msg then return end end
    O.outbox[#O.outbox+1] = {to = target, msg = msg, since = GetTime()}
end

function O.Flush()
    local p = O.outbox[1]
    if not p then return end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, O.prefix, p.msg, "WHISPER", p.to)
    if ok and (result == 3 or result == 8) and GetTime() - p.since < 30 then return end
    table.remove(O.outbox, 1)
end

local function advertise(r, target)
    if r.state == "open" then
        if r.seller then
            if r.seller == target then queue(target,message("ASK",r) .. " " .. r.offerID) end
            return
        end
        O.viewers[target] = GetTime()
        queue(target, message("OPEN", r))
    elseif r.crafter == target then
        queue(target, message("WON", r))
    else
        queue(target, "CLOSED " .. r.id)
    end
end

local function close(r)
    for target, seen in pairs(O.viewers) do
        if GetTime() - seen < 300 then advertise(r, target) else O.viewers[target] = nil end
    end
end

function O.Announce(text)
    local channel = GetChannelName(O.channel)
    if not channel or channel == 0 then
        O.Join()
        return nil, "Joining the order channel. Try again when it is available."
    end
    local send = C_ChatInfo.SendChatMessage or SendChatMessage
    local ok, sent = pcall(send, text, "CHANNEL", nil, tostring(channel))
    if not ok or sent == false then return nil, "The order channel could not send this announcement." end
    return true
end

function O.Join()
    if JoinTemporaryChannel then JoinTemporaryChannel(O.channel) end
end

local function post(lines, offering)
    if #lines == 0 then return nil, "Select an item first." end
    local open = 0
    for _, r in pairs(offering and O.db.offers or O.db.requests) do if r.state == "open" then open = open + 1 end end
    if open + #lines > 24 then return nil, "These items would exceed the limit of 24 open requests." end
    local orders = {}
    for _,line in ipairs(lines) do
        local info, reason = O.Item(line.item)
        if not info then return nil, (line.name or "Item") .. " — " .. (reason or "unavailable.") end
        local qty = O.Integer(line.qty, 1, 100000)
        local cod = O.Integer(line.cod, 0, 100000000)
        if not qty or qty > info.stack * 12 then return nil, info.name .. " — choose a quantity that fits in one parcel (12 stacks)." end
        if not cod then return nil, info.name .. " — enter a total from zero to 10,000 gold, with up to four decimal places." end
        if offering and not O.Known(line.item) then return nil,"Open your profession to record the recipe for "..info.name.."." end
        local r = {owner=O.me, item=line.item, qty=qty, cod=cod, state="open"}
        if offering then
            local fee=O.Integer(line.deliveryFee or 0,0,100000000-cod)
            if not fee then return nil,info.name.." — craft price plus delivery must fit within 10,000 gold." end
            r.deliveryFee,r.cod=fee,cod+fee
        end
        if line.offer then
            local ad = O.offers[line.offer.key]
            if offering or not ad or ad.owner==O.me or GetTime()-ad.seen>180 or not same(ad,line.item,qty,cod)
                or ad.deliveryFee~=line.offer.deliveryFee then
                return nil,"The advertised terms are unavailable. Refresh Offering crafts."
            end
            r.seller,r.offerID,r.deliveryFee = ad.owner,ad.id,ad.deliveryFee
        end
        orders[#orders+1] = r
    end
    local announce
    for _,r in ipairs(orders) do if not r.seller then announce=true end end
    if announce then
        local ok,err = O.Announce(offering and O.offerText or O.postText)
        if not ok then return nil,err end
    end
    local now = time()
    for _,r in ipairs(orders) do
        O.db.sequence = (O.db.sequence or 0) + 1
        r.id = now .. "-" .. O.db.sequence
        if offering then
            r.key=key(O.me,r.id)
            O.db.offers[r.id]=r
        else
            O.db.requests[r.id] = r
            if r.seller then advertise(r,r.seller) end
        end
    end
    return orders
end

function O.PostRequests(lines) return post(lines,false) end
function O.PostOffers(lines) return post(lines,true) end

function O.Withdraw(r)
    if O.db.offers[r.id]~=r then return end
    O.db.offers[r.id]=nil
    for viewer,seen in pairs(O.viewers) do
        if GetTime()-seen<300 then queue(viewer,"WITHDRAW "..r.id) end
    end
    for k,b in pairs(O.board) do
        if b.offerID==r.id and not O.db.pending[k] then
            queue(b.owner,"UNAVAILABLE "..b.id); O.board[k]=nil
        end
    end
end

function O.Post(item, qty, cod)
    local orders, err = O.PostRequests({{item=item, qty=qty, cod=cod}})
    return orders and orders[1], err
end

function O.Cancel(r)
    if O.db.requests[r.id] ~= r or r.state ~= "open" then return end
    r.state = "cancelled"
    if r.seller then queue(r.seller,"CLOSED "..r.id) end
    close(r)
end

function O.Claim(r)
    if O.board[r.key] ~= r or GetTime() - r.seen > 180 then return nil, "Refresh the listing first." end
    local recipe = O.Known(r.item)
    if not recipe then return nil, "Open your profession to record the matching learned recipe." end
    local p = O.db.pending[r.key] or {id=r.id, item=r.item, qty=r.qty, cod=r.cod, owner=r.owner, recipe=recipe,deliveryFee=r.deliveryFee}
    if not same(p, r.item, r.qty, r.cod) then return nil, "The offer changed. Refresh the board." end
    O.db.pending[r.key] = p
    queue(p.owner, message("CLAIM", p))
    return true
end

function O.ChannelMessage(text, sender, channel)
    -- Restricted chat values must be rejected before comparison or name parsing.
    if issecretvalue and (issecretvalue(text) or issecretvalue(sender) or issecretvalue(channel)) then return end
    if type(channel) ~= "string" or channel:lower() ~= O.channel:lower() then return end
    sender = O.Character(sender)
    if not sender or sender == O.me then return end
    if text == O.refreshText then
        for _, r in pairs(O.db.requests) do if r.state == "open" and not r.seller then advertise(r, sender) end end
    elseif text == O.offerText then queue(sender,"OFFERS")
    elseif text == O.findOffersText then O.ShareOffers(sender)
    elseif text == O.postText then queue(sender, "LIST") end
end

function O.ShareOffers(target)
    if not next(O.db.offers) then return end
    O.viewers[target]=GetTime()
    for _,r in pairs(O.db.offers) do
        -- Older buyers understand the all-inclusive COD in OFFER and can claim it normally.
        if r.deliveryFee~=nil then queue(target,message("OFFERPRICE",r).." "..r.deliveryFee) end
        queue(target,message("OFFER",r))
    end
end

function O.ExpireListings()
    local now=GetTime()
    local changed
    for _,list in ipairs({O.offers,O.board}) do
        for key,r in pairs(list) do
            if now-r.seen>180 then list[key]=nil; changed=true end
        end
    end
    for key,seen in pairs(O.alerted) do if now-seen>86400 then O.alerted[key]=nil end end
    for target,seen in pairs(O.viewers) do if now-seen>300 then O.viewers[target]=nil end end
    if changed then O.Draw() end
end

function O.Sync()
    for _, r in pairs(O.db.requests) do
        if r.state == "accepted" then
            if not r.confirmed then advertise(r,r.crafter) end
            queue(r.crafter, "STATUS " .. r.id)
        elseif r.state=="open" and r.seller then advertise(r,r.seller)
        end
    end
    for _, p in pairs(O.db.pending) do queue(p.owner, message("CLAIM", p)) end
end

function O.Report(j)
    queue(j.owner, "STATE " .. j.id .. " " .. j.state)
end

function O.Receive(prefix, msg, channel, sender)
    if issecretvalue and (issecretvalue(prefix) or issecretvalue(msg)
        or issecretvalue(channel) or issecretvalue(sender)) then return end
    if prefix ~= O.prefix or channel ~= "WHISPER" or type(msg) ~= "string" or #msg > 160 then return end
    sender = O.Character(sender)
    if not sender or sender == O.me then return end
    if msg == "LIST" then
        for _, r in pairs(O.db.requests) do if r.state == "open" and not r.seller then advertise(r, sender) end end
        return
    end
    if msg=="OFFERS" then O.ShareOffers(sender); return end
    local verb, id, tail = msg:match("^(%u+) (%d+%-%d+)(.*)$")
    if not id or #id > 30 then return end
    local k = key(sender, id)
    local r, p, j = O.db.requests[id], O.db.pending[k], O.db.jobs[k]
    if verb=="WITHDRAW" and tail=="" then O.offers[k]=nil
    elseif verb=="UNAVAILABLE" and tail=="" and r and r.state=="open" and r.seller==sender then
        r.state,r.reason="cancelled","The crafter withdrew this offer."
    elseif verb == "STATUS" and tail == "" and j then
        O.Report(j)
    elseif verb == "ACK" and tail == "" and r and r.crafter == sender then
        r.confirmed = true
    elseif verb == "STATE" and r and r.crafter == sender and r.state == "accepted" then
        if tail == " mailed" then r.state, r.delivery = "mailed", "mailed"
        elseif tail == " review" or tail == " crafting" or tail == " sending" then r.delivery = tail:sub(2) end
    elseif verb == "CLOSED" and tail == "" then
        O.board[k], O.db.pending[k] = nil, nil
    else
        local offerID,feeText
        if verb=="ASK" then
            tail,offerID=tail:match("^( %d+ %d+ %d+) (%d+%-%d+)$")
            if not offerID or #offerID>30 then return end
        elseif verb=="OFFERPRICE" then
            tail,feeText=tail:match("^( %d+ %d+ %d+) (%d+)$")
            if not feeText then return end
        end
        local a,b,c = tail:match("^ (%d+) (%d+) (%d+)$")
        local item, qty, cod = O.Integer(a,1,10000000), O.Integer(b,1,100000), O.Integer(c,0,100000000)
        if not item or not qty or not cod then return end
        if verb=="OFFER" or verb=="OFFERPRICE" then
            local fee=O.Integer(feeText,0,cod)
            if feeText and not fee then return end
            local previous=O.offers[k]
            if not feeText and same(previous,item,qty,cod) then fee=previous.deliveryFee end
            O.offers[k]={key=k,id=id,owner=sender,item=item,qty=qty,cod=cod,seen=GetTime(),deliveryFee=fee}
        elseif (verb=="OPEN" or verb=="ASK") and not j then
            if offerID and not same(O.db.offers[offerID],item,qty,cod) then queue(sender,"UNAVAILABLE "..id); return end
            O.board[k] = {key=k, id=id, owner=sender, item=item, qty=qty, cod=cod, seen=GetTime(),offerID=offerID,
                deliveryFee=offerID and O.db.offers[offerID].deliveryFee}
            O.CheckWatches(O.board[k])
        elseif verb == "CLAIM" then
            if not same(r,item,qty,cod) or (r.seller and r.seller~=sender) then queue(sender, "CLOSED " .. id); return end
            if r.state == "open" then
                r.state, r.crafter = "accepted", sender
                close(r)
            end
            advertise(r, sender)
        elseif verb == "WON" then
            if not j and same(p,item,qty,cod) then
                p.key, p.crafter, p.state, p.done = k, O.me, "crafting", 0
                O.db.jobs[k], O.board[k], O.db.pending[k] = p, nil, nil
                j = p
            end
            if same(j,item,qty,cod) then queue(sender, "ACK " .. id) end
        end
    end
end

function O.Crafted(result)
    if type(result) ~= "table" or result.isEnchant or not O.Integer(result.quantity,1,100000) then return end
    local jobs = {}
    for _, j in pairs(O.db.jobs) do
        if j.item == result.itemID and j.state == "crafting" and j.done < j.qty then jobs[#jobs+1] = j end
    end
    table.sort(jobs, function(a,b) return a.key < b.key end)
    local left = result.quantity
    for _, j in ipairs(jobs) do
        local use = math.min(j.qty-j.done, left)
        j.done, left = j.done + use, left - use
        if left == 0 then break end
    end
end
