ForeverChatDB={accent="old",opacity=99,reloadPins={{data="spell:123",author="Not a trade",label="[Fake]"}}}
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD",true,false)
assert(C.db.opacity==.7 and C.db.accent==1 and not next(C.pins))
local chat=ChatFrame1
local ui=C.overlays[chat]
assert(ui and C.overlays[ChatFrame3] and not C.overlays[ChatFrame2])
assert(not ui.cover:IsShown() and ui.cover.passthrough[1]=="RightButton")
local prefix="|cffaaaaaa[13:21]|r |Hchannel:channel:2|h[2. Trade - City]|h "
local sender="|Hplayer:Lily-Other:22:CHANNEL:2|h[|cff67deffLily|r]|h: "
local data="trade:Player-111-000A:7411:333:ABcd+e/F="
local link="|cffffd000|H"..data.."|h[Enchanting]|h|r"
local link2="|Htrade:123:300:300:abc123:abcd|h[Tailoring]|h"
local msg=prefix..sender.."Oak, 25% off "..link.." and "..link2.." for |Hitem:684:2|h[Cloth]|h!"
local expected="[13:21] [2. Trade - City] [Lily]: Oak, 25% off [Enchanting] and [Tailoring] for [Cloth]!"
chat.visibleLines[1].messageInfo={message="Another line"}
chat.visibleLines[2].messageInfo={message=msg,extraData={[4]="CHAT_MSG_CHANNEL"}}
chat.visibleLines[3].messageInfo={message=secret}
local function ctrlClick(y)
    ctrl,cursorY=true,y
    fire("MODIFIER_STATE_CHANGED")
    assert(ui.cover:IsShown())
    Click(ui.cover)
    ctrl=false
    fire("MODIFIER_STATE_CHANGED")
    assert(not ui.cover:IsShown())
end
ctrlClick(8)
local sheet=C.sheet
assert(sheet:IsShown() and sheet.box.focus and sheet.box.highlighted and sheet.box:GetText()==expected)
assert(#sheet.links==2 and #opened==0 and sheet.links[1].author=="Lily-Other")
Click(sheet.next); assert(sheet.index==2 and sheet.pin.caption.text:find("Tailoring"))
Click(sheet.previous); Click(sheet.pin)
local f=C.main
assert(not sheet:IsShown() and f.mode=="pins" and f.rows[1].entry.author=="Lily-Other")
assert(ui.pins.caption.text=="Pins 1" and C.pins.enchanting.data==data)
chat.visibleLines[2].messageInfo=nil
Click(f.rows[1])
assert(#opened==1 and opened[1][1]==data and opened[1][2]=="|H"..data.."|h[Enchanting]|h")
assert(opened[1][3]=="LeftButton" and opened[1][4]==chat)
assert(chat.editBox:GetText()=="Keep this draft" and chat:GetScript("OnHyperlinkClick")==nativeClick)
chat:GetScript("OnHyperlinkClick")()
assert(clicks==1)
f:Hide()
ctrlClick(-6)
assert(not sheet:IsShown() and notice:find("No readable message"))
ctrlClick(119)
assert(not sheet:IsShown())
chat.visibleLines[1]:Hide()
ctrlClick(76)
assert(not sheet:IsShown(),"Faded lines must not be copied")
shift,ctrl=true,true; fire("MODIFIER_STATE_CHANGED")
assert(not ui.cover:IsShown())
shift,ctrl=false,false
local replacement=C.parse("|Hplayer:Finn:2|h[Finn]|h: "..link:gsub("000A","000B"),"CHAT_MSG_WHISPER")
assert(replacement.line=="[Whisper] [Finn]: [Enchanting]")
C.copy(replacement)
assert(sheet.pin.caption.text:find("Replace Lily-Other with Finn",1,true))
assert(C.pins.enchanting.author=="Lily-Other")
Click(sheet.pin)
assert(#C.pinList("")==1 and C.pins.enchanting.author=="Finn")
local new=C.pins.enchanting
assert(not C.parse(secret) and not C.parse("|Kaccount|k"))
assert(#C.parse(sender.."||Htrade:1:2||h[Spoof]||h").links==0)
assert(#C.parse(sender.."|Hitem:77|h[Items]|h |Htrade:bad|h[Oops]|h").links==0)
assert(#C.parse(sender..link..link).links==1)
assert(not C.parse(sender.."oakwood").mention)
assert(C.parse(sender.."Hi OAK!").mention)
assert(not C.parse("|Hplayer:Oak:2|h[Oak]|h: Oak").mention)
assert(C.parse("[Guild] "..sender.."Hello","CHAT_MSG_GUILD").line=="[Guild] [Lily]: Hello")
local plain=C.parse("[Guild] [Ash]: "..link,"CHAT_MSG_GUILD",{secret,"Ash-Realm"})
assert(plain.links[1].author=="Ash-Realm" and plain.line=="[Guild] [Ash]: [Enchanting]")
assert(#C.parse("[Guild] [Ash]: "..link,"CHAT_MSG_GUILD",{secret,secret}).links==0)
assert(not C.parse(secret,"CHAT_MSG_GUILD",{"Hidden","Ash-Realm"}))
assert(#C.parse("[Guild] [Ash]: "..link,"CHAT_MSG_GUILD",{inaccessible=true}).links==0)
assert(C.parse(sender.."|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:0|t || 3").line=="[Lily]: {rt8} | 3")
chat.history={{message=msg,event="CHAT_MSG_CHANNEL"},{message=secret},{failing=true},{message=sender.."Hello"}}
Click(ui.find)
assert(f.mode=="history" and #f.history==2 and f.rows[2].entry.line==expected)
Click(f.tabs.mentions)
assert(f.rows[1].entry.line==expected and not f.rows[2]:IsShown())
Click(f.tabs.links)
f.search:SetText("25%")
f.search:GetScript("OnTextChanged")()
assert(f.rows[1].entry.line==expected)
Click(f.rows[1].action); Click(sheet.next); Click(sheet.pin)
assert(C.pins.tailoring and C.pins.enchanting==new)
Click(f.rows[1].action)
assert(not C.pins.enchanting and C.pins.tailoring)
assert(not C.openPin(new))
Click(f.tint); Click(f.opacity); Click(f.skin); Click(f.tools)
assert(C.db.accent==2 and C.db.opacity==.94 and C.db.skin==false and not ui.tools:IsShown())
Click(f.tools)
local before=#chat.children
fire("UPDATE_CHAT_WINDOWS"); assert(#chat.children==before)
combat=true; makeChat("ChatFrame4"); fire("UPDATE_CHAT_WINDOWS")
assert(not C.overlays[ChatFrame4])
combat=false; fire("PLAYER_REGEN_ENABLED"); assert(C.overlays[ChatFrame4])
SELECTED_CHAT_FRAME=ChatFrame3
for i=1,512 do ChatFrame3.history[i]={message="line "..i} end
SlashCmdList.FOREVERCHAT("")
assert(#f.history==500 and f.history[1].line=="line 512" and f.history[500].line=="line 13")
Click(f.next); assert(f.rows[1].entry.line=="line 504")
f:Hide()
assert(#f.history==0 and not f.rows[1].entry)
fire("PLAYER_LOGOUT")
assert(not next(C.pins) and C.db.reloadPins.tailoring)
local saved=C.db.reloadPins
C.db=nil
fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD",false,true)
assert(C.pins.tailoring and not C.db.reloadPins)
fire("PLAYER_ENTERING_WORLD",false,false)
assert(C.pins.tailoring)
leaving=true; fire("PLAYER_LOGOUT")
assert(not next(C.pins) and not C.db.reloadPins)
ForeverChatDB.reloadPins=saved
C.db=nil; fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD",true,false)
assert(not next(C.pins))
print("Passed native chat, Ctrl-click copy, restricted data, multiple trade links, pin replacement, exact reopening, search, mentions, UI reload and logout.")
