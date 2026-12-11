local _, B = ...

function B.public(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

function B.number(v)
    v = B.public(v)
    if type(v) == "number" and v == v and v >= 0 and v < math.huge then return v end
end

function B.text(v)
    v = B.public(v)
    if type(v) == "string" then return v end
end

function B.table(v)
    v = B.public(v)
    if type(v) == "table" and (not canaccesstable or canaccesstable(v)) then return v end
end

-- Keep a successful nil distinct from an API that is absent or throws.
function B.read(fn, ...)
    if type(fn) ~= "function" then return nil end
    local r = {pcall(fn, ...)}
    if r[1] then return r end
end

function B.value(fn, ...)
    local r = B.read(fn, ...)
    return r and B.public(r[2])
end

function B.init()
    if type(ForeverBankAltAccountDB) ~= "table" then ForeverBankAltAccountDB = {} end
    if type(ForeverBankAltDB) ~= "table" then ForeverBankAltDB = {} end
    B.db, B.settings = ForeverBankAltAccountDB, ForeverBankAltDB
    for _, key in ipairs({"characters", "guilds", "shared"}) do
        if type(B.db[key]) ~= "table" then B.db[key] = {} end
    end
    B.db.version = 1
end

function B.character()
    local r = B.read(UnitFullName, "player")
    -- Forever's second UnitFullName return is a surname, not a realm.
    local name = B.text(B.value(GetUnitName,"player",false)) or (r and B.text(r[2])) or B.text(B.value(UnitName, "player"))
    if not name or name == "" then return end
    local realm = B.text(B.value(GetRealmName)) or "Unknown realm"
    local key = B.text(B.value(UnitGUID, "player")) or (name .. "-" .. realm)
    local c = B.db.characters[key]
    if type(c) ~= "table" then c = {}; B.db.characters[key] = c end
    c.name, c.realm, c.faction, c.seen = name, realm, B.text(B.value(UnitFactionGroup, "player")), time()
    if type(c.locations) ~= "table" then c.locations = {} end
    B.currentKey, B.current = key, c
    local money = B.number(B.value(GetMoney))
    if money ~= nil then c.money, c.moneyAt = money, time() end
    local guild = B.text(B.value(GetGuildInfo, "player"))
    if guild and guild ~= "" then
        c.guild = realm .. ":" .. guild
        local g = B.db.guilds[c.guild]
        if type(g) ~= "table" then g = {name=guild, realm=realm, locations={}}; B.db.guilds[c.guild] = g end
        if type(g.locations) ~= "table" then g.locations = {} end
    else c.guild = nil end
    return c
end

function B.designate(key)
    if type(B.db.characters[key]) ~= "table" then return false end
    B.db.bankAlt = key
    return true
end

function B.newSnapshot()
    return {items={}, at=time(), complete=true}
end

function B.item(s, id, link, count, extra)
    id, link, count = B.number(id), B.text(link), B.number(count)
    id = id or (link and tonumber(link:match("item:(%d+)")))
    local variant = link and link:match("(item:[^|]+)")
    -- A bare item ID cannot identify enchantments or random suffixes.
    if not id or id<1 or id~=math.floor(id) or not variant or not count or count<1 or count~=math.floor(count) then s.complete=false; return end
    local row = {id=id, link=link, key=variant, count=count}
    for k,v in pairs(extra or {}) do row[k]=v end
    B.info(row)
    s.items[#s.items+1] = row
end

function B.save(locations, key, s, label, kind)
    local previous = locations[key]
    if s.complete then
        s.label, s.kind = label, kind
        locations[key] = s
    elseif type(previous) == "table" then
        previous.attempt, previous.warning = time(), "Incomplete read; showing last saved contents"
    else
        s.label, s.kind, s.warning = label, kind, "Incomplete snapshot"
        locations[key] = s
    end
end

function B.info(item)
    local api = C_Item and C_Item.GetItemInfo or GetItemInfo
    local r = B.read(api, item.link)
    if r and B.text(r[2]) then
        item.name, item.quality = B.text(r[2]), B.number(r[4])
        item.category, item.subcategory = B.text(r[7]), B.text(r[8])
        item.icon, item.classID, item.subclassID = B.public(r[11]), B.number(r[13]), B.number(r[14])
    elseif C_Item and C_Item.RequestLoadItemDataByID then
        B.requestedItems=B.requestedItems or {}
        if not B.requestedItems[item.id] then
            B.requestedItems[item.id]=true
            B.read(C_Item.RequestLoadItemDataByID,item.id)
        end
    end
    return item.name or ("Item #"..item.id), item.category and item.category ~= "" and item.category or "Uncached items"
end

B.kinds = {{false,"All storage"},{"bags","Bags & keyring"},{"equipment","Equipped"},{"bank","Character bank"},
    {"account","Account bank"},{"guild","Guild bank"},{"mail","Mailbox"},{"auctions","Owned auctions"}}

function B.ownerName(c)
    return (c.name or "Unknown") .. (c.realm and (" - "..c.realm) or "")
end

-- Shared stores are included once, even when several saved characters belong to the guild.
function B.sources(selection)
    local out, guilds = {}, {}
    local function add(locations, owner, key)
        for id,s in pairs(locations or {}) do
            if type(s) == "table" and type(s.items) == "table" then
                out[#out+1] = {snapshot=s, owner=owner, ownerKey=key, id=id}
            end
        end
    end
    for key,c in pairs(B.db.characters) do
        if type(c) == "table" and (not selection or selection == key) then
            add(c.locations, B.ownerName(c), key)
            if c.guild then guilds[c.guild]=true end
        end
    end
    add(B.db.shared, "Account shared", "account")
    for key,g in pairs(B.db.guilds) do
        if type(g) == "table" and (not selection or guilds[key]) then add(g.locations, B.ownerName(g), "guild:"..key) end
    end
    table.sort(out, function(a,b) return a.owner..a.id < b.owner..b.id end)
    return out
end

function B.rows(filters)
    filters = filters or {}
    local rows, groups = {}, {}
    local query = (filters.search or ""):lower():match("^%s*(.-)%s*$")
    for _,source in ipairs(B.sources(filters.character)) do
        local s = source.snapshot
        if not filters.kind or s.kind == filters.kind then
            for _,item in ipairs(s.items) do
                if type(item)=="table" and B.number(item.id) and B.number(item.count) and B.text(item.key) then
                    local name, category = B.info(item)
                    local expired = item.expires and item.expires <= time()
                    if (query=="" or name:lower():find(query,1,true) or tostring(item.id)==query)
                        and (not filters.category or category==filters.category)
                        and (not filters.subcategory or item.subcategory==filters.subcategory)
                        and (filters.quality==nil or item.quality==filters.quality)
                        and (not filters.available or (not item.cod and not expired and s.kind~="auctions")) then
                        local key = source.ownerKey.."/"..source.id.."/"..item.key.."/"..(item.cod and "cod" or "free").."/"..(expired and "expired" or "live")
                        local row = groups[key]
                        if not row then
                            row={item=item, name=name, category=category, count=0, source=source, expired=expired, details={}}
                            groups[key]=row; rows[#rows+1]=row
                        end
                        row.count=row.count+item.count
                        row.details[#row.details+1]=item
                    end
                end
            end
        end
    end
    local sort = filters.sort or "name"
    table.sort(rows,function(a,b)
        local av,bv
        if sort=="count" then av,bv=a.count,b.count
        elseif sort=="owner" then av,bv=a.source.owner,b.source.owner
        elseif sort=="location" then av,bv=a.source.snapshot.label,b.source.snapshot.label
        else av,bv=a.name:lower(),b.name:lower() end
        if av==bv then av,bv=a.source.owner..a.source.id..a.item.key,b.source.owner..b.source.id..b.item.key end
        if filters.desc then return av>bv end
        return av<bv
    end)
    return rows
end

function B.money(n)
    if n==nil then return "Unknown" end
    return ("%dg %02ds %02dc"):format(math.floor(n/10000),math.floor(n/100)%100,n%100)
end

function B.age(at)
    if not at then return "Not visited" end
    local seconds=math.max(0,time()-at)
    if seconds<60 then return "Just now" end
    if seconds<3600 then return math.floor(seconds/60).."m ago" end
    if seconds<86400 then return math.floor(seconds/3600).."h ago" end
    return math.floor(seconds/86400).."d ago"
end

function B.storageRows(selection)
    local rows={}
    for key,c in pairs(B.db.characters) do
        if type(c)=="table" and (not selection or selection==key) then
            rows[#rows+1]={B.ownerName(c),"Character gold",B.money(c.money),B.age(c.moneyAt),"Personal funds"}
            for _,location in ipairs({{"bags","Bags"},{"equipment","Equipped"},{"bank","Character bank"},{"mail","Mailbox"},{"auctions","Owned auctions"}}) do
                if not (c.locations and c.locations[location[1]]) then
                    rows[#rows+1]={B.ownerName(c),location[2],"Unknown","Not visited","Log in and open this storage"}
                end
            end
        end
    end
    local hasAccount=false
    for _,source in ipairs(B.sources(selection)) do
        local s=source.snapshot
        local count=0
        for _,item in ipairs(s.items) do count=count+(B.number(item.count) or 0) end
        local amount=(s.complete and "" or "Partial: ")..count.." items"
        if s.money~=nil then amount=source.id=="gold" and B.money(s.money) or (amount.." · "..B.money(s.money)) end
        local note=s.warning or (s.complete and "Saved snapshot" or "Incomplete snapshot")
        if s.kind=="guild" then note=note.." · Guild property" end
        if s.kind=="mail" then note=note.." · Money awaiting collection; COD costs excluded" end
        rows[#rows+1]={source.owner,s.label,amount,(s.warning and "Check snapshot · " or "")..B.age(s.at),note}
        if s.kind=="account" then hasAccount=true end
    end
    if not hasAccount then rows[#rows+1]={"Account shared","Account bank","Unknown","Not visited","Open the account bank to record it"} end
    table.sort(rows,function(a,b) return a[1]..a[2]<b[1]..b[2] end)
    return rows
end
