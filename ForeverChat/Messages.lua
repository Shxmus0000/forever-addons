local _, C = ...
local function readable(v)
    if issecretvalue and issecretvalue(v) then return nil end
    if type(v)=="table" and canaccesstable and not canaccesstable(v) then return nil end
    return v
end
C.readable=readable

local function text(v)
    v=readable(v)
    if type(v)=="string" and #v<=16384 then return v end
end

-- Only read the formatted line that Blizzard chose to display. In particular
-- the original event payload may contain a message awaiting moderation.
local function plain(s)
    return (s:gsub("||","\1"):gsub("|cn[%w_]+:",""):gsub("|c%x%x%x%x%x%x%x%x","")
        :gsub("|r",""):gsub("|H[^|]-|h(.-)|h","%1")
        :gsub("|T[^|]-UI%-RaidTargetingIcon_(%d)[^|]-|t","{rt%1}")
        :gsub("|T.-|t",""):gsub("|A.-|a",""):gsub("|n","\n")
        :gsub("|K.-|k",""):gsub("\1","|"):match("^%s*(.-)%s*$"))
end

local channels={
    SAY="Say",YELL="Yell",WHISPER="Whisper",WHISPER_INFORM="To",BN_WHISPER="Whisper",
    BN_WHISPER_INFORM="To",GUILD="Guild",OFFICER="Officer",PARTY="Party",PARTY_LEADER="Party Leader",
    RAID="Raid",RAID_LEADER="Raid Leader",RAID_WARNING="Raid Warning",INSTANCE_CHAT="Instance",
    INSTANCE_CHAT_LEADER="Instance Leader",BATTLEGROUND="Battleground",BATTLEGROUND_LEADER="Battleground Leader",
}
local function cleanName(s)
    s=text(s)
    if s and #s>0 and #s<=120 and not s:find("[|%c]") then return s end
end

local function trade(data,label,author)
    if not cleanName(author) or not text(data) or #data>4096 or
        not data:match("^trade:[%w%-]+:[%w%-%+%/=:_.]+$") then return end
    if not cleanName(label) then return end
    local name=cleanName(label:match("^%[(.+)%]$") or label)
    if not name then return end
    -- Keep every byte of the supplied trade payload. Regenerating a link
    -- from a skill ID would lose the crafter and their recipe selection.
    local key=name:gsub("%s*%(%d+/%d+%)$",""):lower()
    if key=="" then return end
    return {key=key,author=author,profession=name,data=data,label=label}
end

function C.parse(raw,event,args)
    raw=text(raw)
    if not raw or raw=="" or raw:find("|K",1,true) then return end
    local line=plain(raw)
    if line=="" then return end
    local markup=raw:gsub("||","\1")
    local kind=(text(event) or ""):match("^CHAT_MSG_(.+)$")
    local channel=channels[kind]
    local sender,body
    for link,label,pos in markup:gmatch("|H([^|]+)|h(.-)|h()") do
        local who=link:match("^player:([^:]+)") or link:match("^playerCommunity:([^:]+)")
        if who and not sender then
            sender=cleanName(who)
            body=plain(markup:sub(pos))
        end
    end
    -- Some chat formats show a plain sender. Use only a name visible on
    -- this line, never the original message in args[1].
    if not sender and kind and type(readable(args))=="table" then
        local candidate=cleanName(args[2])
        local short=candidate and candidate:match("^[^-]+")
        if short then
            local _,last=line:find("["..candidate.."]",1,true)
            if not last then _,last=line:find("["..short.."]",1,true) end
            if not last and line:sub(1,#candidate+1)==candidate..":" then last=#candidate end
            if last then sender=candidate; body=line:sub(last+1) end
        end
    end
    if channel and not markup:find("|Hchannel:",1,true) then
        -- Say and whisper, for example, normally use a verb instead of a channel tag.
        local prefix=plain(markup:match("^(.-)|Hplayer") or "")
        if not line:find("["..channel.."]",1,true) and not prefix:find("%[[^%]]*%a[^%]]*%]") then
            line="["..channel.."] "..line
        end
    end
    local entry={line=line,author=sender,links={}}
    if sender then
        local seen={}
        for data,label in markup:gmatch("|H(trade:[^|]+)|h(.-)|h") do
            local item=trade(data,plain(label),sender)
            if item and not seen[data] then
                entry.links[#entry.links+1]=item
                seen[data]=true
            end
        end
        local me=UnitName and text(UnitName("player"))
        if me and me~="" and (sender:match("^[^-]+") or ""):lower()~=me:lower() then
            local pattern=me:lower():gsub("([^%w\128-\255])","%%%1")
            entry.mention=body:lower():find("%f[%w\128-\255]"..pattern.."%f[^%w\128-\255]")~=nil
        end
    end
    return entry
end

function C.history(chat)
    local result={}
    if not chat or chat==ChatFrame2 or not chat.GetMessageInfo or not chat.GetNumMessages then return result end
    if chat.IsForbidden and chat:IsForbidden() then return result end
    local valid,count=pcall(chat.GetNumMessages,chat)
    if not valid or type(readable(count))~="number" then return result end
    for i=count,math.max(1,count-499),-1 do
        local ok,raw,_,_,_,_,_,_,event,args=pcall(chat.GetMessageInfo,chat,i)
        if ok then
            local entry=C.parse(raw,event,args)
            if entry then result[#result+1]=entry end
        end
    end
    return result
end

function C.filtered(list,mode,query)
    local result={}
    query=query:lower()
    for _,entry in ipairs(list) do
        local match=mode=="history" or (mode=="mentions" and entry.mention) or (mode=="links" and #entry.links>0)
        if match and (entry.line:lower():find(query,1,true) or
            (entry.author and entry.author:lower():find(query,1,true))) then result[#result+1]=entry end
    end
    return result
end

C.pins={}
function C.pin(item)
    item=trade(item.data,item.label,item.author)
    if item then C.pins[item.key]=item end
end

function C.restorePins(saved)
    if type(saved)~="table" then return end
    local count=0
    for _,item in pairs(saved) do
        if type(item)=="table" then C.pin(item) end
        count=count+1
        if count>=64 then break end
    end
end

function C.pinList(query)
    local result={}
    for _,item in pairs(C.pins) do
        if (item.author.." "..item.profession):lower():find(query:lower(),1,true) then
            result[#result+1]=item
        end
    end
    table.sort(result,function(a,b) return a.key<b.key end)
    return result
end

function C.openPin(item)
    if not item or C.pins[item.key]~=item or not SetItemRef then return false end
    if IsModifiedClick and IsModifiedClick() then return false end
    local link="|H"..item.data.."|h"..item.label.."|h"
    local ok,opened=pcall(SetItemRef,item.data,link,"LeftButton",C.activeChat())
    return ok and opened~=false
end
