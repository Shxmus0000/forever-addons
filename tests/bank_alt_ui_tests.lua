local function click(b) local fn=b:GetScript("OnClick"); assert(fn); fn(b) end
local options
MenuUtil={CreateContextMenu=function(owner,generate)
    options={}
    generate(owner,{SetScrollMode=function() end,CreateButton=function(_,title,fn) options[title]=fn end})
end}
GetMoney=function() return 0 end
B.events(nil,"PLAYER_LOGIN")
B.current.locations.bags={label="Bags & keyring",kind="bags",at=time(),complete=true,items={
    {id=100,name="Copper Ore",link="item:100",key="item:100",count=5,quality=1,category="Trade Goods",subcategory="Metal",place="Backpack slot 1"}}}
FACTS[100]={loading=true}
SlashCmdList.FOREVERBANKALT()
local f=assert(ForeverBankAltFrame)
assert(f:IsShown() and f:GetWidth()==900 and f:GetHeight()==570)
assert(f.rows[1].cells[1]:GetText()=="Copper Ore")
click(f.current); assert(B.db.bankAlt==B.currentKey)
click(f.character); assert(options["All recorded characters"]); options["All recorded characters"]()
f.search:SetText("not present"); f.search:GetScript("OnTextChanged")(f.search)
assert(f.empty:IsShown())
click(f.reset); assert(not f.empty:IsShown())
click(f.category); assert(options["Trade Goods"]); options["Trade Goods"]()
click(f.subcategory); assert(options.Metal); options.Metal()
assert(f.rows[1]:IsShown())
click(f.quality); options["Quality 0"](); assert(f.empty:IsShown(),"Poor quality 0 is a real filter")
click(f.reset)
click(f.storage); assert(not f.search:IsShown() and f.rows[1]:IsShown())
assert(f.summary:GetText():find("0g 00s 00c",1,true))
click(f.items); assert(f.search:IsShown())
-- Pagination and sort controls operate on the saved model.
for i=101,125 do
    FACTS[i]={loading=true}
    table.insert(B.current.locations.bags.items,{id=i,name="Ore "..i,link="item:"..i,key="item:"..i,count=i,place="Backpack"})
end
B.refresh(); assert(f.next:IsEnabled()); click(f.next); assert(f.prev:IsEnabled())
click(f.headers[2]); click(f.headers[2]); assert(f.rows[1].cells[2]:GetText()~="")
click(f.bankAlt); local n=B.ownerName(B.current).." (bank alt)"; assert(options[n]); options[n]()
click(f.refresh); B.tick(nil,1)
SlashCmdList.FOREVERBANKALT(); assert(not f:IsShown())
local launcher=assert(ForeverBankAltMinimapButton)
launcher:GetScript("OnClick")(launcher,"RightButton"); assert(f:IsShown())
print("PASS: Bank Alt window, bank-alt selection, filters, gold view, pagination, sorting and launcher")
