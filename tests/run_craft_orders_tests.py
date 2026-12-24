"""Post, race two claims, craft, mail and reconcile using separate Lua 5.1 clients."""
from collections import deque
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

folder = root / "ForeverCraftOrders"
name = folder.name
tests = root / "tests"
clients = {}
wire = deque()
offline = set()


def transmit(sender, recipient, text):
    wire.append((sender, recipient, text))


def client(who):
    lua = LuaRuntime(unpack_returned_tuples=True)
    for file in ("wow_mock.lua", "craft_orders_mock.lua"):
        lua.execute((tests / file).read_text(encoding="utf-8"), name=file)
    lua.globals().WHO = who
    lua.globals().transmit = transmit
    ns = lua.table()
    lua.globals().O = ns
    for file in (folder / f"{name}.toc").read_text().splitlines():
        if file.endswith(".lua"):
            lua.execute((folder / file).read_text(encoding="utf-8"), name, ns, name=file)
    lua.execute("driver=FRAMES[#FRAMES]; tick=function() driver:GetScript('OnUpdate')(driver,.4) end; event('PLAYER_LOGIN')")
    clients[who] = lua
    return lua


def deliver():
    for _ in range(1000):
        for who, lua in clients.items():
            if who not in offline:
                lua.execute("O.Flush()")
        if not wire:
            return
        while wire:
            sender, target, msg = wire.popleft()
            if target == "channel":
                for who, lua in clients.items():
                    if who not in offline:
                        lua.globals().event("CHAT_MSG_CHANNEL", msg, sender, "", "", "", "", 0, 6, "ForeverCraftOrders")
            else:
                who = target.split("-")[0]
                if who not in offline:
                    clients[who].globals().event("CHAT_MSG_ADDON", "ForeverCO1", msg, "WHISPER", sender + "-Realm")
    raise AssertionError("Order channel did not settle")


buyer, tailor, other = (client(who) for who in ("Robin Reed", "Alex Oak", "Alex Pine"))
for crafter in (tailor, other):
    crafter.execute("event('TRADE_SKILL_SHOW'); tick(); O.Open(1); click('Recipes I know: off')")
buyer.execute("form('12')")
deliver()
tailor.execute("assert(displayed('4 × Linen Bag') and displayed('12g total COD')); click('Take order')")
other.execute("click('Take order')")
deliver()
buyer.execute("_,request=next(O.db.requests); assert(request.confirmed and request.crafter=='Alex Oak' and request.cod==120000); O.Cancel(request); assert(request.state=='accepted')")
other.execute("assert(not next(O.db.jobs) and not next(O.db.pending) and not next(O.board))")
offline.add("Robin Reed")
tailor.execute("""
    _,job=next(O.db.jobs)
    assert(job.qty==4 and job.item==4238 and job.owner=='Robin Reed')
    O.Open(3); event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=4238,quantity=2})
    assert(displayed('2 of 4 crafted'))
    event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=4238,quantity=2})
    assert(displayed('Ready for mailbox'))
    -- Native and edited drafts must survive a mailbox open or a second prepare.
    MailFrame:Show(); SendMailBodyEditBox:SetText('My existing letter'); event('MAIL_SHOW'); tick()
    assert(job.state=='crafting' and SendMailBodyEditBox:GetText()=='My existing letter' and not next(attachments))
    ResetDraft(); event('MAIL_CLOSED'); event('MAIL_SHOW'); tick()
    assert(job.state=='prepared' and #attachments==4)
    click('Send for 12g total COD')
    assert(#sent==1 and sent[1].to=='Robin Reed' and sent[1].cod==120000 and sent[1].money==0)
    assert(#sent[1].items==4 and job.state=='sending')
    for _,a in ipairs(sent[1].items) do assert(a.itemID==4238 and a.stackCount==1) end
    assert(not O.Send(job)); event('MAIL_SUCCESS'); assert(job.state=='sending')
    event('MAIL_SEND_SUCCESS'); assert(job.state=='mailed')
    event('MAIL_SEND_SUCCESS'); event('MAIL_CLOSED'); assert(#sent==1)
""")
deliver()
offline.clear()
buyer.execute("click('Sync status')")
deliver()
buyer.execute("assert(request.state=='mailed'); form('0')")
deliver()
tailor.execute("O.Open(1); click('Take order')")
deliver()
tailor.execute("""
    for _,j in pairs(O.db.jobs) do if j.cod==0 then free=j end end
    assert(free and free.state=='crafting'); Restock(); ResetDraft()
    event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=4238,quantity=4})
    event('MAIL_SHOW'); tick(); assert(free.state=='prepared')
    SendMailNameEditBox:SetText('SomeoneElse')
    assert(not O.Send(free) and free.state=='review' and #sent==1)
    assert(not O.Reopen(free)); ResetDraft(); assert(O.Reopen(free)); Restock(); assert(O.Prepare(free))
    attachments[2].itemID=4306; assert(not O.Send(free) and #sent==1 and free.state=='review')
    ResetDraft(); assert(O.Reopen(free)); Restock(); assert(O.Prepare(free))
    attachments[2].stackCount=2; assert(not O.Send(free) and #sent==1)
    ResetDraft(); assert(O.Reopen(free)); Restock(); assert(O.Prepare(free))
    inputCopper=120000; assert(not O.Send(free) and #sent==1)
    ResetDraft(); assert(O.Reopen(free)); Restock(); assert(O.Prepare(free))
    assert(O.Send(free)); assert(#sent==2 and sent[2].cod==0 and sent[2].money==0)
    event('MAIL_CLOSED'); event('MAIL_SEND_SUCCESS')
    assert(free.state=='review' and not O.Send(free) and #sent==2)
    event('PLAYER_LOGIN'); assert(free.state=='review')
    free.state='sending'; O.Init(); assert(free.state=='review')
""")
buyer.execute("form('12'); for _,r in pairs(O.db.requests) do if r.state=='open' then latest=r end end; assert(latest); O.Cancel(latest)")
deliver()
buyer.execute("assert(latest.state=='cancelled' and not latest.crafter)")
buyer.execute("""
    -- The loser has the same first name. Only the confirmed tailor's actual parcel counts.
    GetInboxNumItems=function() return 1 end
    GetInboxHeaderInfo=function() return nil,nil,who,'Forever Craft Orders #'..request.id,0,120000 end
    GetInboxItem=function(_,slot) if slot<=4 then return 'Linen Bag',4238,1,1 end end
    O.mailOpen=true; request.state='accepted'; who='Alex Pine'
    event('MAIL_INBOX_UPDATE'); assert(request.state=='accepted')
    who='Alex Oak'; event('MAIL_INBOX_UPDATE'); assert(request.state=='mailed')
""")
print("Four Linen Bags, one 12g COD parcel, first-claim race, offline delivery status, free send, draft preservation and interrupted sends passed.")

shopper = client("Oak Birch")
shopper.execute("""
    local function control(text)
        for _,f in ipairs(FRAMES) do
            if f.kind=="Button" and f:IsVisible() and f:GetText()==text then return f end
        end
    end
    local function countRequests()
        local n=0; for _ in pairs(O.db.requests) do n=n+1 end; return n
    end
    local np=0
    for prof,items in pairs(O.Catalog) do
        np=np+1; assert(#items>0); local ids={}
        for _,entry in ipairs(items) do
            assert(type(entry[1])=='number' and not ids[entry[1]] and #entry[2]>0,prof)
            ids[entry[1]]=true
        end
    end
    assert(np==12 and not next(O.db.recipes))
    O.Open(2)
    for _,name in ipairs({'Browse orders','My requests','My crafting','New request','Sync status'}) do
        assert(control(name).menuIcon.texture and control(name):GetFontString():GetText()==name)
    end
    click('New request')
    for name in pairs(O.Catalog) do assert(control(name).menuIcon.texture) end
    assert(not ForeverCraftOrdersSearch:IsVisible() and not control('Post request'):IsEnabled())
    click('Tailoring')
    assert(control('Next'):IsEnabled()); click('Next'); click('Previous')
    typeIn(ForeverCraftOrdersSearch,'  LiNeN BaG  '); click('Trainer')
    assert(control('Linen Bag') and not control('Red Linen Bag'))
    local bag=control('Linen Bag')
    GameTooltip={SetOwner=function(self,b) self.owner=b end, GetOwner=function(self) return self.owner end,
        SetHyperlink=function(self,link) self.link=link end, AddLine=function(self,text) self.hint=text end,
        Show=function(self) self.visible=true end, Hide=function(self) self.visible=false end,
        IsShown=function(self) return self.visible end}
    bag:GetScript('OnEnter')(bag)
    assert(GameTooltip.visible and GameTooltip.link=='item:4238' and not GameTooltip.hint)
    bag:GetScript('OnLeave')(bag); assert(not GameTooltip.visible)
    click('Vendor'); assert(control('Red Linen Bag') and not control('Linen Bag'))
    assert(not GameTooltip.visible, 'recycling a hidden hover cannot reopen it')
    click('All'); click('Linen Bag'); click('Linen Bag')
    assert(displayed('Selected items (1)') and control('Linen Bag').selected)
    local draftOwner=ForeverCraftOrdersQuantity1:GetParent().itemHover
    draftOwner:GetScript('OnEnter')(draftOwner)
    assert(GameTooltip:GetOwner()==draftOwner and GameTooltip.link=='item:4238')
    draftOwner:GetScript('OnLeave')(draftOwner)
    typeIn(ForeverCraftOrdersQuantity1,'4'); typeIn(ForeverCraftOrdersGold1,'12')
    click('Red Linen Bag'); typeIn(ForeverCraftOrdersGold2,'0.0001')
    click('Tailoring'); click('First Aid'); typeIn(ForeverCraftOrdersSearch,'Linen Bandage')
    click('Linen Bandage'); click('Heavy Linen Bandage')
    assert(displayed('Selected page 2 of 2')); click('Remove'); assert(displayed('Selected items (3)'))
    typeIn(ForeverCraftOrdersSearch,'[%]'); assert(displayed('No matching items'))
    click('Back to requests'); click('Browse orders'); click('My requests'); click('New request')
    assert(ForeverCraftOrdersGold1:GetText()=='12' and ForeverCraftOrdersQuantity1:GetText()=='4')
    typeIn(ForeverCraftOrdersQuantity1,'13')
    click('Post 3 requests'); assert(displayed('12 stacks') and countRequests()==0)
    typeIn(ForeverCraftOrdersQuantity1,'4'); typeIn(ForeverCraftOrdersGold2,'0.00001')
    click('Post 3 requests'); assert(displayed('decimal places') and countRequests()==0)
    typeIn(ForeverCraftOrdersGold2,'0.0001')
    FACTS[1251]={loading=true}
    click('Post 3 requests'); assert(displayed('waiting for item data') and countRequests()==0)
    FACTS[1251]={bind=1}
    click('Post 3 requests'); assert(displayed('cannot be mailed') and countRequests()==0)
    FACTS[1251]={name='Linen Bandage'}
    for i=1,22 do O.db.requests[i]={state='open'} end
    click('Post 3 requests'); assert(displayed('24 open requests') and countRequests()==22)
    for i=1,22 do O.db.requests[i]=nil end
    GetChannelName=function() return 0 end
    click('Post 3 requests'); assert(displayed('Joining the order channel') and countRequests()==0)
    GetChannelName=function() return 6 end
    click('Post 3 requests'); assert(countRequests()==3 and displayed('3 requests posted'))
    assert(not control('Post 3 requests')); click('New request'); assert(not control('Post request'):IsEnabled())
    local expected={[4238]={4,120000},[5762]={1,1},[1251]={1,0}}
    for _,r in pairs(O.db.requests) do
        assert(r.qty==expected[r.item][1] and r.cod==expected[r.item][2])
        expected[r.item]=nil
    end
    assert(not next(expected) and not O.Known(4238))
""")
assert list(wire) == [("Oak Birch", "channel", shopper.globals().O.postText)], list(wire)
print("Profession-first browsing, source filters, icon controls, selected-item editing and atomic multi-item posting passed.")

# Fresh clients exercise the optional integrations, public offers and directed claims.
clients.clear()
wire.clear()
buyer, tailor, other = (client(who) for who in ("Robin Reed", "Alex Oak", "Alex Pine"))
buyer.execute("""
    local listeners={}
    ForeverProfitPlansAPI={RegisterPriceListener=function(callback) listeners[#listeners+1]=callback end}
    O.Open(2); click('New request'); click('Tailoring')
    click('Shop by need'); activeMenu['Recipe category']['Bags'].click()
    click('Shop by need (filtered)'); activeMenu['Bag capacity']['At least 14 slots'].click()
    typeIn(ForeverCraftOrdersSearch,'Linen Bag'); assert(displayed('No matching items'))
    typeIn(ForeverCraftOrdersSearch,'Runecloth Bag'); click('Runecloth Bag'); click('Remove')
    click('Tailoring'); click('Blacksmithing')
    click('Shop by need'); activeMenu['Crafted item type']['Plate'].click()
    click('Shop by need (filtered)'); activeMenu['Equipment slot']['Head'].click()
    click('Shop by need (filtered)'); activeMenu['Usable at level']['40'].click()
    assert(displayed('Steel Plate Helm') and not displayed('Heavy Mithril Helm'))
    assert(not next(O.db.recipes) and ForeverCraftOrdersAPI.CanRequest(4238))
    ForeverProfitPlansAPI.MaterialCost=function(id,n)
        if n~=12 or not pricesReady then return end
        return ({[2996]=84000,[2320]=1000})[id]
    end
    assert(ForeverCraftOrdersAPI.Request(4238,3755))
    typeIn(ForeverCraftOrdersQuantity1,'4'); click('Materials + tip')
    typeIn(ForeverCraftOrdersTip,'3.5'); assert(displayed('quote for this quantity is unavailable'))
    local before=ForeverCraftOrdersGold1:GetText()
    pricesReady=true
    for _,callback in ipairs(listeners) do callback() end
    assert(displayed('8g 50s estimated materials + 3g 50s tip = 12g total COD'))
    assert(ForeverCraftOrdersTip:GetText()=='3.5' and ForeverCraftOrdersGold1:GetText()==before)
    click('Use total'); assert(ForeverCraftOrdersGold1:GetText()=='12')
    typeIn(ForeverCraftOrdersGold1,'13'); assert(ForeverCraftOrdersGold1:GetText()=='13')
    typeIn(ForeverCraftOrdersGold1,'12')
""")
tailor.execute("""
    event('TRADE_SKILL_SHOW'); tick(); O.Open(1); click('Watch for work')
    click('Alchemy'); activeMenu['Tailoring'].click()
    click('Any category'); activeMenu['Bags'].click()
    typeIn(ForeverCraftOrdersWatchGold,'10'); click('Add watch'); click('Back to orders')
    messages={}; DEFAULT_CHAT_FRAME={AddMessage=function(_,s) messages[#messages+1]=s end}
    O.Open(4); click('New offer'); click('Tailoring'); click('Linen Bag')
    typeIn(ForeverCraftOrdersQuantity1,'4'); typeIn(ForeverCraftOrdersGold1,'12'); click('Post offer')
    assert(displayed('Free delivery') and displayed('12g total COD') and displayed('Alex Oak'))
""")
deliver()
buyer.execute("O.Open(4); click('Refresh offers')")
deliver()
buyer.execute("""
    click('Request this offer')
    assert(displayed('Request from Alex Oak') and not ForeverCraftOrdersQuantity2:IsEnabled())
    click('Post 2 requests')
    for _,r in pairs(O.db.requests) do if r.seller then directed=r else public=r end end
    assert(directed.seller=='Alex Oak' and directed.qty==4 and directed.cod==120000 and public.cod==120000)
""")
deliver()
tailor.execute("assert(#messages==2); O.Open(1); click('Refresh orders')")
deliver()
tailor.execute("assert(#messages==2)")
other.execute("assert(next(O.board)); for _,r in pairs(O.board) do assert(not r.offerID) end")
buyer.execute("""
    O.Receive(O.prefix,'CLAIM '..directed.id..' 4238 4 120000','WHISPER','Alex Pine-Realm')
    assert(directed.state=='open' and not directed.crafter)
""")
tailor.execute("""
    for _,r in pairs(O.board) do if r.offerID then O.focusOrder=r end end
    O.Open(1); assert(displayed('Requested from your offer')); click('Take order')
""")
deliver()
buyer.execute("assert(directed.confirmed and directed.crafter=='Alex Oak')")
tailor.execute("""
    _,job=next(O.db.jobs); O.Open(3); click('Pin job')
    local pins=ForeverCraftOrdersPins
    assert(pins:IsVisible() and job.pinned)
    ProfessionsUtil={OpenProfessionFrameToRecipe=function(id) assert(id==3755); opened=true; return true end}
    ForeverCraftOrdersFrame:Hide(); Click(pins.rows[1]); assert(opened)
    event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=4238,quantity=2})
    assert(pins.rows[1]:GetText():find('2/4',1,true))
    event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=4238,quantity=2})
    assert(pins.rows[1]:GetText():find('Take 4',1,true))
    Click(pins.rows[1]); assert(ForeverCraftOrdersFrame:IsShown())
    MailFrame:Show(); event('MAIL_SHOW'); tick(); click('Send for 12g total COD'); event('MAIL_SEND_SUCCESS')
    assert(#sent==1 and #sent[1].items==4 and sent[1].cod==120000 and not pins:IsVisible())
""")
deliver()
buyer.execute("""
    assert(directed.state=='mailed')
    O.focusOrder=directed; O.Open(2); click('Order again')
    assert(ForeverCraftOrdersQuantity1:GetText()=='4' and ForeverCraftOrdersGold1:GetText()=='12')
    assert(ForeverCraftOrdersQuantity1:IsEnabled()); click('Remove'); click('Back to requests')
    O.Open(4); click('Request this offer')
""")
tailor.execute("O.Open(4); click('Withdraw offer'); assert(not next(O.db.offers))")
deliver()
buyer.execute("""
    assert(not next(O.offers)); click('Post request')
    assert(displayed('advertised terms are unavailable') and ForeverCraftOrdersQuantity1:GetText()=='4')
""")
tailor.execute("""
    local before=#messages
    O.Receive(O.prefix,'OPEN 1-8 4238 4 90000','WHISPER','Robin Reed')
    O.Receive(O.prefix,'OPEN 1-9 1251 4 120000','WHISPER','Robin Reed')
    assert(#messages==before)
    O.Open(1); click('Watch for work'); click('Remove watch'); assert(#O.db.watches==0)
""")
print("Need filters, whole-order pricing, repeat drafts, watches, pinned recipes and seller-specific offers passed across three clients.")

clients.clear()
wire.clear()
buyer, tailor = (client(who) for who in ("Robin Reed", "Alex Oak"))
tailor.execute("""
    event('TRADE_SKILL_SHOW'); tick(); O.Open(4); click('New offer'); click('Tailoring'); click('Linen Bag')
    typeIn(ForeverCraftOrdersQuantity1,'4'); typeIn(ForeverCraftOrdersGold1,'12')
    click('Free delivery'); activeMenu['Paid delivery'].click()
    for _,bad in ipairs({'','0','-1','1.234','abc'}) do
        typeIn(ForeverCraftOrdersDeliveryFee1,bad); click('Post offer')
        assert(not next(O.db.offers) and displayed('positive fee'))
    end
    typeIn(ForeverCraftOrdersDeliveryFee1,'1.20')
    typeIn(ForeverCraftOrdersGold1,'10000'); click('Post offer')
    assert(not next(O.db.offers) and displayed('10,000 gold'))
    typeIn(ForeverCraftOrdersGold1,'12')
    assert(displayed('12g craft · 1s 20c delivery · 12g 1s 20c total COD'))
    click('Paid delivery'); activeMenu['Free delivery'].click()
    assert(not ForeverCraftOrdersDeliveryFee1:IsVisible() and displayed('12g craft · Free delivery · 12g total COD'))
    click('Free delivery'); activeMenu['Paid delivery'].click()
    click('Post offer'); _,ad=next(O.db.offers); assert(ad.deliveryFee==120 and ad.cod==120120)
""")
deliver()
buyer.execute("""
    O.Open(4); assert(displayed('1s 20c delivery') and displayed('12g 1s 20c total COD'))
    click('Request this offer'); assert(ForeverCraftOrdersGold1:GetText()=='12.012')
    assert(displayed('12g craft · 1s 20c delivery · 12g 1s 20c total COD'))
    click('Post request'); _,order=next(O.db.requests)
    assert(order.deliveryFee==120 and order.cod==120120)
""")
deliver()
tailor.execute("""
    O.Open(1); click('Take order')
""")
deliver()
tailor.execute("""
    _,job=next(O.db.jobs); assert(job.deliveryFee==120 and job.cod==120120)
    O.Open(3); event('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=4238,quantity=4})
    -- The native postage on the prepared draft must never change the advertised COD.
    GetSendMailPrice=function() return 180 end
    MailFrame:Show(); event('MAIL_SHOW'); tick(); click('Send for 12g 1s 20c total COD')
    assert(#sent==1 and #sent[1].items==4 and sent[1].cod==120120)
    event('MAIL_SEND_SUCCESS')
""")
deliver()
buyer.execute("""
    assert(order.state=='mailed')
    O.Receive(O.prefix,'OFFER 1-2 4238 1 750','WHISPER','Old Tailor')
    assert(O.offers['Old Tailor/1-2'].deliveryFee==nil and O.offers['Old Tailor/1-2'].cod==750)
    O.Receive(O.prefix,'OFFERPRICE 1-2 4238 1 750 20','WHISPER','Old Tailor')
    O.Receive(O.prefix,'OFFER 1-2 4238 1 750','WHISPER','Old Tailor')
    O.Receive(O.prefix,'OFFERPRICE 1-2 4238 1 750 751','WHISPER','Old Tailor')
    assert(O.offers['Old Tailor/1-2'].deliveryFee==20)
""")
tailor.execute("""
    assert(O.PostOffers({{item=4238,qty=4,cod=0,deliveryFee=120}})[1].cod==120)
    assert(O.PostOffers({{item=4238,qty=4,cod=0,deliveryFee=0}})[1].cod==0)
    for _,recipe in ipairs({{6686,5762,'Red Linen Bag'},{18405,14046,'Runecloth Bag'}}) do
        local id,item,name=unpack(recipe)
        FACTS[item]={name=name,stackSize=1}
        O.db.recipes[id]={id=id,item=item,name=name,profession=197,mats={},yield=1}
    end
    O.Open(4); click('New offer'); click('Tailoring'); typeIn(ForeverCraftOrdersSearch,'Linen Bag')
    click('Linen Bag'); click('Red Linen Bag'); typeIn(ForeverCraftOrdersGold2,'2')
    typeIn(ForeverCraftOrdersSearch,'Runecloth Bag'); click('Runecloth Bag')
    assert(displayed('Selected page 2 of 2')); click('Free delivery'); activeMenu['Paid delivery'].click()
    typeIn(ForeverCraftOrdersGold1,'3'); typeIn(ForeverCraftOrdersDeliveryFee1,'0.01')
    typeIn(ForeverCraftOrdersSearch,'Red Linen Bag'); click('Red Linen Bag')
    assert(displayed('Selected page 1 of 2') and ForeverCraftOrdersGold2:GetText()=='2')
    assert(not ForeverCraftOrdersDeliveryFee2:IsVisible()); click('Post 3 offers')
    local found={}
    for _,r in pairs(O.db.offers) do
        if r.item==5762 or r.item==14046 then found[r.item]=r end
    end
    assert(found[5762].deliveryFee==0 and found[5762].cod==20000)
    assert(found[14046].deliveryFee==1 and found[14046].cod==30001)
""")
print("Paid and free delivery offers, legacy totals, and four bags in one fee-inclusive COD parcel passed.")

guarded = client("Guard Tester")
guarded.execute("""
    local oldSecret = issecretvalue
    local restricted
    -- Secret strings retain their string type in WoW. Mark otherwise valid traffic.
    issecretvalue = function(value) return restricted ~= nil and rawequal(value, restricted) end
    local announcements = {O.postText, 'Robin Reed', O.channel}
    for index = 1, #announcements do
        restricted = announcements[index]
        event('CHAT_MSG_CHANNEL', announcements[1], announcements[2], '', '', '', '', 0, 6, announcements[3])
        O.ChannelMessage(unpack(announcements))
        assert(#O.outbox == 0 and not next(O.viewers), 'restricted announcement field '..index)
    end
    restricted = nil
    event('CHAT_MSG_CHANNEL', announcements[1], announcements[2], '', '', '', '', 0, 6, announcements[3])
    assert(#O.outbox == 1 and O.outbox[1].msg == 'LIST' and O.outbox[1].to == 'Robin Reed')
    O.outbox = {}
    local packet = {O.prefix, 'OPEN 1-2 4238 4 120000', 'WHISPER', 'Robin Reed'}
    for index = 1, #packet do
        restricted = packet[index]
        event('CHAT_MSG_ADDON', unpack(packet))
        O.Receive(unpack(packet))
        assert(not next(O.board) and #O.outbox == 0, 'restricted addon field '..index)
    end
    restricted = nil
    event('CHAT_MSG_ADDON', unpack(packet))
    assert(O.board['Robin Reed/1-2'].qty == 4 and O.board['Robin Reed/1-2'].cod == 120000)
    issecretvalue = nil
    event('CHAT_MSG_ADDON', O.prefix, 'OPEN 1-3 4238 2 0', 'WHISPER', 'Robin Reed')
    assert(O.board['Robin Reed/1-3'].qty == 2 and O.board['Robin Reed/1-3'].cod == 0)
    issecretvalue = oldSecret
""")
print("Restricted announcement and addon fields are ignored, and public order traffic resumes with legacy API support.")
