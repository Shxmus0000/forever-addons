local _, O = ...
local frame, elapsed, refreshBook, checkMailbox = CreateFrame("Frame"), 0
local nextExpiry=0
local events = {"PLAYER_LOGIN","CHAT_MSG_CHANNEL","CHAT_MSG_ADDON","TRADE_SKILL_SHOW","TRADE_SKILL_LIST_UPDATE",
    "TRADE_SKILL_DATA_SOURCE_CHANGED","TRADE_SKILL_CLOSE","TRADE_SKILL_ITEM_CRAFTED_RESULT",
    "MAIL_SHOW","MAIL_CLOSED","MAIL_SEND_SUCCESS","MAIL_FAILED","MAIL_INBOX_UPDATE","PLAYER_LOGOUT"}
for _,e in ipairs(events) do frame:RegisterEvent(e) end
frame:SetScript("OnEvent",function(_,e,...)
    if e == "PLAYER_LOGIN" then
        O.Init(); O.Launcher()
        C_ChatInfo.RegisterAddonMessagePrefix(O.prefix)
        O.Join(); O.Sync()
        if hooksecurefunc and SendMail then hooksecurefunc("SendMail",O.OtherSend) end
    elseif not O.db then return
    elseif e == "CHAT_MSG_CHANNEL" then
        local msg, sender = ...
        if issecretvalue and issecretvalue(msg) then return end
        if msg ~= O.refreshText and msg ~= O.postText and msg~=O.offerText and msg~=O.findOffersText then return end
        O.ChannelMessage(msg,sender,select(9,...))
    elseif e == "CHAT_MSG_ADDON" then
        if issecretvalue and issecretvalue((...)) then return end
        if (...) ~= O.prefix then return end
        O.Receive(...)
    elseif e == "TRADE_SKILL_ITEM_CRAFTED_RESULT" then O.Crafted(...)
    elseif e == "TRADE_SKILL_CLOSE" then refreshBook = nil
    elseif e:find("^TRADE_SKILL_") then refreshBook = true
    elseif e == "MAIL_SHOW" then O.mailOpen, checkMailbox = true,true
    elseif e == "MAIL_INBOX_UPDATE" then O.ReadInbox()
    elseif e == "MAIL_SEND_SUCCESS" then O.MailSuccess()
    elseif e == "MAIL_FAILED" then O.Interrupt("The game reported a mail failure. Check delivery before retrying.")
    elseif e == "MAIL_CLOSED" or e == "PLAYER_LOGOUT" then
        O.mailOpen,checkMailbox = nil,nil
        O.Interrupt("The mailbox closed before confirmation. Check the draft and delivery before retrying.")
    end
    O.Draw()
end)
frame:SetScript("OnUpdate",function(_,dt)
    elapsed = elapsed + dt
    if elapsed < .3 or not O.db then return end
    elapsed = 0
    if GetTime()>=nextExpiry then O.ExpireListings(); nextExpiry=GetTime()+30 end
    if refreshBook then refreshBook = nil; O.ScanRecipes(); O.Draw() end
    if checkMailbox and MailFrame and MailFrame:IsShown() then
        checkMailbox = nil; O.ReadInbox(); O.MailboxReady()
    end
    O.Flush(); O.MailTick()
end)
