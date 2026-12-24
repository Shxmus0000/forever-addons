local _, L = ...
local function public(v)
    if issecretvalue and issecretvalue(v) then return nil end
    if type(v) == "table" and canaccesstable and not canaccesstable(v) then return nil end
    return v
end
L.public = public

function L.read(fn, ...)
    if not fn then return nil end
    local ok, result = pcall(fn, ...)
    if ok then return public(result) end
    return nil
end

local read = L.read
function L.locked()
    return InCombatLockdown and InCombatLockdown()
end

-- Use the localized names of base spells to recognize all learned ranks.
-- Group and single-target versions cover the same aura family.
local families = {
    {"buff",1243,21562}, {"buff",14752,27681}, {"buff",976,27683},
    {"buff",1459,23028,61316}, {"buff",1126,21849}, {"buff",467},
    -- Situational effects and consumable utilities can be opted into in Binds.
    {"blessing",20217,25898}, {"blessing",19740,25782}, {"blessing",19742,25894},
    {"blessing",20911,25899}, {"blessing",19977,25890}, {"blessing",1038,25895},
    {"hot",139}, {"hot",774}, {"hot",8936}, {"hot",33763}, {"hot",61295},
    {"hot",48438}, {"hot",115151},
    {"cleanse",527}, {"cleanse",4987}, {"cleanse",1152}, {"cleanse",2782},
    {"cleanse",475}, {"cleanse",526}, {"cleanse",2893}, {"cleanse",8946},
    {"cleanse",528}, {"cleanse",552}, {"cleanse",2870}, {"cleanse",51886},
    {"heal",2061}, {"heal",2050}, {"heal",2054}, {"heal",2060}, {"heal",5185},
    {"heal",19750}, {"heal",635}, {"heal",8004}, {"heal",331}, {"heal",1064},
    {"shield",17}, {"shield",974}, {"shield",1022},
}
local removes = {
    [527]="Magic", [4987]="Poison Disease Magic", [1152]="Poison Disease",
    [2782]="Curse", [475]="Curse", [526]="Poison", [2893]="Poison", [8946]="Poison",
    [528]="Disease", [552]="Disease", [2870]="Disease", [51886]="Curse",
}
L.modifiers = {{"","Plain",""},{"shift-","Shift","S+"},{"ctrl-","Ctrl","C+"},{"alt-","Alt","A+"}}
L.buttons = {{"Left","L"},{"Right","R"},{"Middle","M"},{"Mouse 4","4"},{"Mouse 5","5"}}

local function info(id)
    local data = read(C_Spell and C_Spell.GetSpellInfo, id)
    if data then return public(data.name), public(data.iconID) end
    if GetSpellInfo then
        local ok, name, _, icon = pcall(GetSpellInfo, id)
        if ok then return public(name), public(icon) end
    end
end

local function known(id)
    local api = C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell or IsSpellKnown
    if api then return read(api,id) end
end

local function add(book,id,name,icon,rank)
    if type(id)~="number" or id<=0 or type(name)~="string" or name=="" then return end
    local prior = book[name]
    if prior and prior.rank > rank then return end
    book[name] = {id=id, name=name, icon=icon, rank=rank}
end

local function spellBook()
    local book, api = {}, C_SpellBook or {}
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    local count = read(api.GetNumSpellBookSkillLines)
    if type(count)=="number" then
        for i=1, math.min(count,100) do
            local line = read(api.GetSpellBookSkillLineInfo,i)
            if line and type(public(line.itemIndexOffset))=="number" and type(public(line.numSpellBookItems))=="number" then
                for j=1, math.min(line.numSpellBookItems,1000) do
                    local entry = read(api.GetSpellBookItemInfo,line.itemIndexOffset+j,bank)
                    if entry and not public(entry.isPassive) and not public(entry.isOffSpec) and
                        (not Enum.SpellBookItemType or public(entry.itemType)==Enum.SpellBookItemType.Spell) then
                        local id = public(entry.spellID) or public(entry.actionID)
                        if id and known(id)~=false then
                            local rank = tonumber((public(entry.subName) or ""):match("%d+")) or 0
                            add(book,id,public(entry.name),public(entry.iconID),rank)
                        end
                    end
                end
            end
        end
    end
    return book
end

function L.rebuild()
    local book, byName, seen, ordered = spellBook(), {}, {}, {}
    for _,family in ipairs(families) do
        local names = {}
        for i=2,#family do
            local id = family[i]
            local name,icon = info(id)
            if name then
                names[name]=true
                if not book[name] and known(id)==true then add(book,id,name,icon,0) end
                local spell=book[name]
                if spell and not seen[name] then
                    spell.family,spell.kind,spell.removes=names,family[1],removes[family[2]]
                    spell.groupVersion=i>2
                    seen[name]=true
                    ordered[#ordered+1]=spell
                end
            end
        end
    end
    local extra={}
    for name,spell in pairs(book) do
        if not seen[name] then extra[#extra+1]=spell end
    end
    table.sort(extra,function(a,b) return a.name<b.name end)
    for _,spell in ipairs(extra) do ordered[#ordered+1]=spell end
    L.list,L.buffs,L.hots,L.cures,L.byName=ordered,{},{},{},byName
    local default,blessing={},nil
    -- A paladin can maintain only one blessing per recipient. Selecting a
    -- family also selects its greater version when both are available.
    for _,spell in ipairs(ordered) do
        if spell.kind=="blessing" and spell.family[L.db.blessing] and
            L.db.roles[spell.name]~="off" then blessing=spell.family end
    end
    for _,spell in ipairs(ordered) do
        byName[spell.name]=spell
        local kind=L.db.roles[spell.name] or spell.kind
        if kind=="Poison" or kind=="Disease" or kind=="Magic" or kind=="Curse" then
            spell.removes,kind=kind,"cleanse"
        end
        if spell.kind=="blessing" and kind=="buff" then kind="blessing" end
        spell.role=kind
        if kind=="heal" or kind=="hot" or kind=="cleanse" or kind=="shield" then
            default[kind]=default[kind] or spell.name
        end
        if kind=="hot" then L.hots[#L.hots+1]=spell
        elseif kind=="cleanse" then L.cures[#L.cures+1]=spell
        elseif kind=="buff" or kind=="blessing" then
            if kind=="blessing" and not blessing then blessing=spell.family end
            if kind~="blessing" or spell.family==blessing then
                if spell.groupVersion then table.insert(L.buffs,1,spell) else L.buffs[#L.buffs+1]=spell end
            else
                spell.role="off"
            end
        end
    end
    L.defaults={}
    local assigned={}
    local function assign(key,name)
        if name and not assigned[name] then L.defaults[key]=name; assigned[name]=true end
    end
    assign("1",default.heal or default.hot or default.cleanse or default.shield)
    assign("3",default.hot or default.shield)
    assign("2",default.cleanse or default.shield)
    for _,spell in ipairs(ordered) do
        if spell.role=="heal" or spell.role=="cleanse" or spell.role=="hot" or spell.role=="shield" then
            for _,key in ipairs({"1","3","2","4","5","shift-1","shift-2","shift-3","shift-4","shift-5"}) do
                if not L.defaults[key] and not assigned[spell.name] then assign(key,spell.name); break end
            end
        end
    end
end

function L.binding(key)
    local name=L.db.bindings[key]
    if name~=false and type(name)~="string" then name=L.defaults[key] end
    return L.byName[name],name
end

function L.shortcut(spell)
    for _,mod in ipairs(L.modifiers) do
        for i,button in ipairs(L.buttons) do
            if L.binding(mod[1]..i)==spell then return mod[3]..button[2] end
        end
    end
end

function L.ready(spell,unit)
    local api=C_Spell or {}
    local inRange=read(api.IsSpellInRange,spell.id,unit)
    if inRange==false or inRange==0 then return false end
    if read(api.IsSpellUsable or IsUsableSpell,spell.id)==false then return false end
    local cd=read(api.GetSpellCooldown,spell.id)
    if cd then
        local duration,start=public(cd.duration),public(cd.startTime)
        if duration and start and duration>0 and start+duration>GetTime() then return false end
    end
    return true
end
