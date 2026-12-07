-- Native Forever mail APIs as consumed by Blizzard_MailFrame/MailFrame.lua.
FACTS[4238] = {name="Linen Bag",stackSize=1}
FACTS[2996] = {name="Bolt of Linen Cloth"}
FACTS[2320] = {name="Coarse Thread"}
PROFESSION_ROWS[1] = {id=197,name="Tailoring"}
C_TradeSkillUI = {
    GetBaseProfessionInfo=function() return {professionID=197} end,
    GetAllRecipeIDs=function() return {3755} end,
    GetRecipeInfo=function() return {name="Linen Bag",learned=true} end,
    GetRecipeSchematic=function() return {outputItemID=4238,quantityMin=1,reagentSlotSchematics={
        {required=true,quantityRequired=3,reagents={{itemID=2996}}},
        {required=true,quantityRequired=3,reagents={{itemID=2320}}}}} end,
}
GetUnitName=function(unit,full) return WHO end
UnitFullName=function() return WHO:match("^(%S+) (%S+)$") end
GetNormalizedRealmName=function() return "Realm" end
GetChannelName=function() return 6 end
JoinTemporaryChannel=function(channel) assert(channel=="ForeverCraftOrders") end
C_ChatInfo = {
    RegisterAddonMessagePrefix=function(prefix) assert(prefix=="ForeverCO1") end,
    SendChatMessage=function(text,channel,language,id)
        assert(channel=="CHANNEL" and id=="6"); transmit(WHO,"channel",text)
    end,
    SendAddonMessage=function(prefix,msg,channel,target)
        assert(prefix=="ForeverCO1" and channel=="WHISPER"); transmit(WHO,target,msg); return 0
    end,
}

MailFrame=CreateFrame("Frame"); MailFrame:Hide()
SendMailFrame=CreateFrame("Frame",nil,MailFrame); SendMailFrame:Hide()
SendMailNameEditBox=CreateFrame("EditBox"); SendMailSubjectEditBox=CreateFrame("EditBox")
SendMailBodyEditBox=CreateFrame("EditBox"); SendMailCODButton=CreateFrame("Button")
SendMailSendMoneyButton=CreateFrame("Button"); SendMailMoney={}
ATTACHMENTS_MAX_SEND, NUM_BAG_SLOTS = 12,4
C_Mail={IsCommandPending=function() return commandPending end}
function ResetDraft()
    attachments,actualCOD,actualMoney,inputCopper,cursor={},0,0,0,nil
    SendMailNameEditBox:SetText(""); SendMailSubjectEditBox:SetText(""); SendMailBodyEditBox:SetText("")
    SendMailFrame.sendMode="send"; SendMailRadioButton_OnClick(1)
end
function SendMailRadioButton_OnClick(i)
    SendMailCODButton:SetChecked(i==2); SendMailSendMoneyButton:SetChecked(i==1)
end
function MailFrameTab_OnClick(_,index) assert(index==2); SendMailFrame:Show(); SendMailFrame.sendMode="send" end
GetMoney=function() return 999999 end
GetSendMailPrice=function() return 120 end
GetSendMailMoney=function() return actualMoney end
SetSendMailMoney=function(n) actualMoney=n end
GetSendMailCOD=function() return actualCOD end
SetSendMailCOD=function(n) actualCOD=n end
MoneyInputFrame_GetCopper=function() return inputCopper end
MoneyInputFrame_SetCopper=function(_,n) inputCopper=n end
HasSendMailItem=function(i) return attachments[i] ~= nil end
GetSendMailItem=function(i)
    local a=attachments[i]; if a then return "item",a.itemID,100,a.stackCount,1 end
end
GetCursorInfo=function() if cursor then return "item",cursor.itemID end end
ClickSendMailItemButton=function(i) assert(cursor and not attachments[i]); attachments[i],cursor=cursor,nil end
local function split(bag,slot,n)
    local info=slots[slot]
    assert(bag==0 and not cursor and info.stackCount>=n)
    cursor={itemID=info.itemID,stackCount=n}
    info.stackCount=info.stackCount-n
    if info.stackCount==0 then slots[slot]=nil end
end
C_Container={
    GetContainerNumSlots=function(bag) return bag==0 and 16 or 0 end,
    GetContainerItemInfo=function(bag,slot) return slots[slot] end,
    PickupContainerItem=function(bag,slot) split(bag,slot,slots[slot].stackCount) end,
    SplitContainerItem=split,
}
function Restock()
    slots={}
    for i=1,4 do slots[i]={itemID=4238,isBound=false,stackCount=1,isLocked=false} end
end
ResetDraft(); Restock()
sent={}
SendMail=function(to,subject,body)
    table.insert(sent,{to=to,subject=subject,body=body,cod=actualCOD,money=actualMoney,items=attachments})
end
hooksecurefunc=function(name,after)
    local native=_G[name]
    _G[name]=function(...) native(...); after(...) end
end
function event(e,...) events.dispatch(nil,e,...) end
function click(text)
    for _,f in ipairs(FRAMES) do
        if f.kind=="Button" and f:GetText()==text and f:IsVisible() then Click(f); return end
    end
    error("Missing visible control: "..text)
end
function displayed(text)
    for _,f in ipairs(FRAMES) do
        if f:IsVisible() and f:GetText() and f:GetText():find(text,1,true) then return true end
    end
end
function typeIn(box,value)
    assert(box:IsVisible())
    box:SetText(value)
    local changed=box:GetScript("OnTextChanged")
    if changed then changed(box,true) end
end
function form(price)
    O.Open(2); click("New request"); click("Tailoring")
    typeIn(ForeverCraftOrdersSearch,"linen bag"); click("Linen Bag")
    typeIn(ForeverCraftOrdersQuantity1,"4"); typeIn(ForeverCraftOrdersGold1,price)
    click("Post request")
end

MenuUtil={CreateContextMenu=function(owner,build)
    local function menu()
        local m={}
        function m:CreateButton(name,fn)
            local child=menu(); child.click=fn; self[name]=child; return child
        end
        function m:CreateRadio(name,checked,fn) self[name]={checked=checked,click=fn} end
        function m:SetScrollMode() end
        return m
    end
    activeMenu=menu(); build(owner,activeMenu)
end}
