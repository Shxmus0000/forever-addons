local addon, B = ...
local frame=CreateFrame("Frame")
local pending, elapsed={},0
local captures={bags=B.captureBags,equipment=B.captureEquipment,bank=B.captureBank,mail=B.captureMail,auctions=B.captureAuctions}

local function tick(_,dt)
    elapsed=elapsed+dt
    if elapsed<.3 then return end
    elapsed=0
    for key,left in pairs(pending) do
        if captures[key]() or left<=1 then pending[key]=nil else pending[key]=left-1 end
    end
    B.refresh()
    if not next(pending) then frame:SetScript("OnUpdate",nil) end
end

local function queue(key)
    pending[key]=3
    frame:SetScript("OnUpdate",tick)
end

function B.refreshAccessible()
    if not B.current then return end
    B.character()
    queue("bags"); queue("equipment")
    if B.bankOpen then queue("bank") end
    if B.mailReady then queue("mail") end
    if B.auctionReady then queue("auctions") end
    -- Guild contents are read only on the native tab response, never guessed from an unqueried tab.
end

local function login()
    B.init(); B.character(); B.initWindow(); B.refreshAccessible()
end

local function event(_,e,a)
    if e=="PLAYER_LOGIN" then login(); return end
    if not B.db then return end
    if e=="PLAYER_ENTERING_WORLD" or e=="PLAYER_GUILD_UPDATE" then B.character(); B.refreshAccessible()
    elseif e=="PLAYER_MONEY" then B.character()
    elseif e=="BAG_UPDATE_DELAYED" then queue("bags"); if B.bankOpen then queue("bank") end
    elseif e=="PLAYER_EQUIPMENT_CHANGED" then queue("equipment")
    elseif e=="BANKFRAME_OPENED" then B.bankOpen=true; queue("bank")
    elseif e=="BANKFRAME_CLOSED" then B.bankOpen=false; pending.bank=nil
    elseif e=="PLAYERBANKSLOTS_CHANGED" or e=="BANK_TABS_CHANGED" or e=="PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED" or e=="ACCOUNT_MONEY" then
        if B.bankOpen then queue("bank") end
    elseif e=="MAIL_SHOW" then B.mailOpen=true; B.mailReady=false
    elseif e=="MAIL_CLOSED" then B.mailOpen=false; B.mailReady=false; pending.mail=nil
    elseif e=="MAIL_INBOX_UPDATE" then if B.mailOpen then B.mailReady=true; queue("mail") end
    elseif e=="GUILDBANKFRAME_OPENED" then B.guildOpen=true; B.character(); B.guildMetadata()
    elseif e=="GUILDBANKFRAME_CLOSED" then B.guildOpen=false
    elseif e=="GUILDBANK_UPDATE_TABS" then B.guildMetadata()
    elseif e=="GUILDBANK_UPDATE_MONEY" then B.captureGuildMoney()
    elseif e=="GUILDBANKBAGSLOTS_CHANGED" then B.captureGuild(); B.captureGuildMoney()
    elseif e=="AUCTION_HOUSE_SHOW" then B.auctionOpen=true; B.auctionReady=false
    elseif e=="AUCTION_HOUSE_CLOSED" then B.auctionOpen=false; B.auctionReady=false; pending.auctions=nil
    elseif e=="OWNED_AUCTIONS_UPDATED" then if B.auctionOpen then B.auctionReady=true; queue("auctions") end
    elseif e=="GET_ITEM_INFO_RECEIVED" then
        -- Successful metadata loads can complete pending snapshots, with the same bounded retry budget.
        if a and next(pending) then frame:SetScript("OnUpdate",tick) end
    elseif e=="PLAYER_LOGOUT" then
        B.character(); B.captureBags(); B.captureEquipment()
        for key in pairs(pending) do captures[key]() end
    end
    B.refresh()
end

for _,e in ipairs({"PLAYER_LOGIN","PLAYER_ENTERING_WORLD","PLAYER_GUILD_UPDATE","PLAYER_MONEY","BAG_UPDATE_DELAYED",
    "PLAYER_EQUIPMENT_CHANGED","BANKFRAME_OPENED","BANKFRAME_CLOSED","PLAYERBANKSLOTS_CHANGED","BANK_TABS_CHANGED",
    "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED","ACCOUNT_MONEY","MAIL_SHOW","MAIL_CLOSED","MAIL_INBOX_UPDATE",
    "GUILDBANKFRAME_OPENED","GUILDBANKFRAME_CLOSED","GUILDBANK_UPDATE_TABS","GUILDBANK_UPDATE_MONEY","GUILDBANKBAGSLOTS_CHANGED",
    "AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED","OWNED_AUCTIONS_UPDATED","GET_ITEM_INFO_RECEIVED","PLAYER_LOGOUT"}) do
    pcall(frame.RegisterEvent,frame,e)
end
frame:SetScript("OnEvent",event)
B.events, B.tick = event, tick
