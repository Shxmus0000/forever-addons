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
