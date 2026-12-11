local function equal(actual,expected,message)
    assert(actual==expected,(message or "Mismatch")..": "..tostring(actual).." ~= "..tostring(expected))
end
local who="Banker"
UnitGUID=function() return "Player-"..who end
UnitFullName=function() return who,"Realm" end
GetRealmName=function() return "Realm" end
GetMoney=function() return who=="Banker" and 123456 or 0 end
GetGuildInfo=function() return "Test Guild" end
GetInventoryItemID=function(_,slot) if slot==1 then return 101 end end
GetInventoryItemLink=function(_,slot) if slot==1 then return "item:101:5:0:0:0:0:17" end end
GetInventoryItemCount=function() return 1 end
FACTS[101]={name="Linen",class=7,subclass=5}
FACTS[102]={name="Helmet",class=4,subclass=1,quality=2}
local getInfo=C_Item.GetItemInfo
C_Item.GetItemInfo=function(id)
    local name,link,q,l,r,_,_,stack,equip,icon,sell,class,sub,bind=getInfo(id)
    if not name then return end
    return name,link,q,l,r,class==7 and "Trade Goods" or "Armor",class==7 and "Cloth" or "Cloth armor",stack,equip,icon,sell,class,sub,bind
end
Enum.BankType={Character=0,Account=2}
Enum.BagIndex={ReagentBag=5,Keyring=-1}
local containers={[0]={{itemID=101,hyperlink="item:101:0:0:0:0:0:17",stackCount=5}},[6]={{itemID=102,hyperlink="item:102:0:0:0:0:0:8",stackCount=2}},[15]={{itemID=101,hyperlink="item:101:0:0:0:0:0:17",stackCount=9}}}
local unloaded
C_Container={GetContainerNumSlots=function(bag) if unloaded==bag then return nil end; return containers[bag] and 2 or 0 end,
    GetContainerItemInfo=function(bag,slot) return containers[bag] and containers[bag][slot] end}
C_Bank={CanViewBank=function() return true end,FetchPurchasedBankTabIDs=function(t) return {t==0 and 6 or 15} end,
    DoesBankTypeSupportMoneyTransfer=function(t) return t==2 end,FetchDepositedMoney=function() return 50000 end}
B.events(nil,"PLAYER_LOGIN"); B.tick(nil,1)
local banker=B.current
assert(B.designate(B.currentKey)); equal(B.db.bankAlt,"Player-Banker")
equal(banker.locations.bags.items[1].count,5)
equal(banker.locations.equipment.items[1].key,"item:101:5:0:0:0:0:17")
assert(not banker.locations.bank,"No bank contents before visiting")
B.events(nil,"BANKFRAME_OPENED"); B.tick(nil,1)
equal(banker.locations.bank.items[1].id,102)
equal(B.db.shared.account.money,50000)
local saved=banker.locations.bank
NOW=NOW+60; unloaded=6
B.events(nil,"BAG_UPDATE_DELAYED"); B.tick(nil,1)
assert(saved==banker.locations.bank and saved.warning and saved.at==100000,"Failed read must preserve prior good bank snapshot")
unloaded=nil; containers[6]={}
B.tick(nil,1); equal(#banker.locations.bank.items,0,"Verified empty bank replaces prior contents")
assert(not banker.locations.bank.warning)
B.events(nil,"BANKFRAME_CLOSED"); containers[6]={{itemID=102,hyperlink="item:102",stackCount=10}}
B.events(nil,"BAG_UPDATE_DELAYED"); B.tick(nil,1); equal(#banker.locations.bank.items,0,"Closed bank never refreshed")
-- Missing links do not merge unknown variants into known ones or wipe good data.
local bags=banker.locations.bags
containers[0][1].hyperlink=nil
B.captureBags(); assert(bags==banker.locations.bags and bags.warning)
containers[0][1].hyperlink="item:101:0:0:0:0:0:17"
containers[0][2]={itemID=101,hyperlink="item:101:0:0:0:0:0:18",stackCount=7}
B.captureBags(); equal(#B.rows({kind="bags"}),2,"Variants remain separate")
equal(#B.rows({category="Trade Goods",subcategory="Cloth",search="linen",quality=1}),4)
equal(#B.rows({search="102"}),0)
equal(#B.rows({search="["}),0,"Literal query, not a Lua pattern")
equal(B.rows({kind="bags",sort="count",desc=true})[1].count,7)
-- Second character, zero money and shared-store deduplication.
who="Hero"; B.character(); B.captureBags()
equal(B.current.money,0,"Valid zero must not be missing")
local sources=B.sources(); local shared=0
for _,source in ipairs(sources) do if source.ownerKey=="account" then shared=shared+1 end end
equal(shared,1); equal(B.db.bankAlt,"Player-Banker")
equal(#B.rows({character="Player-Banker",kind="bags"}),2)
assert(not B.designate("missing"))
GetUnitName=function() return who.." Longsurname" end
B.character(); equal(B.current.name,"Hero Longsurname"); equal(B.current.realm,"Realm")
equal(B.current.guild,"Realm:Test Guild","A surname must not split guild storage into separate caches")
GetUnitName=nil
-- Mail snapshot only after inbox readiness, and never after closing.
local loaded,total=1,1
GetInboxNumItems=function() return loaded,total end
local cod=25000
GetInboxHeaderInfo=function() return nil,nil,"Sender","Supplies",100,cod,10,1 end
GetInboxItem=function(_,slot) if slot==1 then return "Linen",101,0,3 end end
GetInboxItemLink=function() return "item:101:0:0:0:0:0:17" end
B.events(nil,"MAIL_SHOW"); B.captureMail(); assert(not B.current.locations.mail)
B.events(nil,"MAIL_INBOX_UPDATE"); B.tick(nil,1)
local mail=B.current.locations.mail
equal(mail.money,100); equal(mail.items[1].cod,25000)
equal(#B.rows({kind="mail",available=true}),0)
loaded,total=0,2
B.events(nil,"MAIL_INBOX_UPDATE"); B.tick(nil,1)
assert(B.current.locations.mail==mail and mail.warning)
loaded,total=1,1; cod=0; B.tick(nil,1)
equal(#B.rows({kind="mail",available=true}),1)
NOW=NOW+11*86400; equal(#B.rows({kind="mail",available=true}),0)
assert(B.rows({kind="mail"})[1].expired)
B.events(nil,"MAIL_CLOSED"); loaded,total=0,0
B.events(nil,"MAIL_INBOX_UPDATE"); B.tick(nil,1); equal(#B.current.locations.mail.items,1)
B.events(nil,"MAIL_SHOW"); B.events(nil,"MAIL_INBOX_UPDATE"); B.tick(nil,1)
equal(#B.current.locations.mail.items,0,"Confirmed empty mailbox clears old attachments")
-- Guild tabs remain unvisited until selected and received, guild records dedup.
GetNumGuildBankTabs=function() return 2 end
local tab,viewable=1,true
GetCurrentGuildBankTab=function() return tab end
GetGuildBankTabInfo=function(t) return "Tab "..t,0,t==1 and viewable or false end
GetGuildBankItemInfo=function(_,slot) if slot==1 then return 123,20 end end
GetGuildBankItemLink=function() return "item:101:0:0:0:0:0:17" end
GetGuildBankMoney=function() return 1000000 end
B.events(nil,"GUILDBANKFRAME_OPENED")
local guild=B.db.guilds[B.current.guild]
assert(not guild.locations["1"].at and guild.locations["2"].warning)
B.events(nil,"GUILDBANKBAGSLOTS_CHANGED")
equal(guild.locations["1"].items[1].count,20)
equal(guild.locations.gold.money,1000000)
local guildRows=B.rows({kind="guild"}); equal(#guildRows,1,"One guild shared by two characters is counted once")
viewable=false; B.events(nil,"GUILDBANK_UPDATE_TABS"); assert(guild.locations["1"].warning:find("permission"))
B.events(nil,"GUILDBANKFRAME_CLOSED"); B.captureGuild(); equal(#guild.locations["1"].items,1)
-- Passive owned-auction observation: incomplete result sets preserve prior good data.
Enum.AuctionStatus={Active=0,Sold=1}
local full=true
C_AuctionHouse={GetOwnedAuctions=function() return {{auctionID=4,itemKey={itemID=101},itemLink="item:101:0:0:0:0:0:17",status=0,quantity=12,timeLeftSeconds=300},
    {auctionID=5,itemKey={itemID=101},itemLink="item:101",status=1,quantity=30}} end,HasFullOwnedAuctionResults=function() return full end,
    QueryOwnedAuctions=function() error("Must not take over the native/Profit query") end}
B.events(nil,"AUCTION_HOUSE_SHOW"); B.captureAuctions(); assert(not B.current.locations.auctions)
B.events(nil,"OWNED_AUCTIONS_UPDATED"); B.tick(nil,1)
local auctions=B.current.locations.auctions
equal(#auctions.items,1); equal(auctions.items[1].count,12)
full=false; B.events(nil,"OWNED_AUCTIONS_UPDATED"); B.tick(nil,1)
assert(B.current.locations.auctions==auctions and auctions.warning)
equal(#B.rows({kind="auctions",available=true}),0)
B.events(nil,"AUCTION_HOUSE_CLOSED"); B.tick(nil,1)
-- Unavailable, secret, uncached and older SavedVariables boundaries.
local secret={}; issecretvalue=function(v) return v==secret end
containers[0][1]=secret
B.captureBags(); assert(B.current.locations.bags.warning)
issecretvalue=nil
FACTS[101].loading=true
local old=B.current.locations.bags.items[1]
equal(B.info(old),"Linen","Keep last known item metadata")
local new={id=999,link="item:999"}; FACTS[999]={loading=true}
equal(B.info(new),"Item #999")
assert(B.requestedItems[999])
ForeverBankAltAccountDB={characters="invalid",guilds=false,shared={}}; ForeverBankAltDB=false
B.init(); B.character(); assert(type(B.db.characters)=="table" and type(B.settings)=="table")
GetMoney=function() error("Unavailable") end
B.current.money=18; B.character(); equal(B.current.money,18)
C_Container=nil; GetContainerNumSlots=nil
B.captureBags(); assert(not B.current.locations.bags.complete)
local partial=false
for _,row in ipairs(B.storageRows()) do
    if row[2]=="Bags & keyring" then partial=row[3]:find("Partial:",1,true) and row[4]:find("Check snapshot",1,true) end
end
assert(partial,"An unavailable first read cannot advertise a confirmed empty store")
print("PASS: Bank Alt storage, filters, variants, account scope, bank/mail/guild/auction lifecycle and incomplete reads")
