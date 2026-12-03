local _, Q = ...
-- Suggested ranges, not entry requirements. Live Group Finder suggestions win.
-- Bundled launch ranges: https://forevermastery.com/en/tools/leveling
-- New Forever dungeons: Blizzard's October 20, 2026 dungeon overview.
local fallback = {
    [2437]={13,18}, [16919]={13,18}, [16611]={15,20}, [718]={15,24},
    [1581]={17,26}, [209]={20,30}, [16732]={24,29}, [719]={24,32},
    [717]={24,32}, [16544]={28,33}, [721]={29,38}, [491]={29,38},
    [796]={30,46}, [722]={37,46}, [1337]={41,51}, [1176]={44,54},
    [2100]={46,55}, [1477]={50,60}, [1584]={52,60}, [2557]={54,60},
    [1583]={55,60}, [2057]={58,60}, [2017]={58,60},
}
local foreverNames={
    ["hall of thanes"]={13,18}, ["ruins of lordaeron"]={15,20},
    ["excavation site: wetlands"]={24,29}, ["city of dalaran"]={28,33},
    ["drowned city"]={35,40}, ["krol'dok stronghold"]={40,45},
    ["alcaz prison"]={48,53}, ["blackmaw hold"]={55,60}, ["shaper's terrace"]={58,60},
}
local function key(name)
    if type(name)~="string" then return "" end
    return name:lower():gsub("^the%s+",""):gsub("%s+"," "):match("^%s*(.-)%s*$")
end
local aliases={
    ["deadmines"]="deadmines", ["stormwind stockades"]="stockade", ["stockades"]="stockade",
    ["sunken temple"]="temple of atal'hakkar", ["lower blackrock spire"]="blackrock spire",
    ["upper blackrock spire"]="blackrock spire",
}
local function normalized(name) local k=key(name); return aliases[k] or k end
local live, lastCheck = {}, -100

function Q.RefreshInstanceLevels(force)
    if not force and GetTime()-lastCheck<10 then return end
    lastCheck=GetTime()
    local api=C_LFGList
    if not api or not api.GetAvailableActivities or not api.GetActivityInfoTable then return end
    local found={}
    local function add(name,low,high)
        local k=normalized(name)
        if k=="" then return end
        local old=found[k]
        found[k]={old and math.min(old[1],low) or low,old and math.max(old[2],high) or high}
    end
    for _,category in ipairs({2,3}) do
        local seen={}
        local function read(group)
            local ok,ids=pcall(api.GetAvailableActivities,category,group,0)
            if not ok or type(ids)~="table" then return end
            for _,id in ipairs(ids) do
                if not seen[id] then
                    seen[id]=true
                    local success,info=pcall(api.GetActivityInfoTable,id)
                    if success and type(info)=="table" and info.categoryID==category
                        and not info.isHeroicActivity and not info.isMythicActivity and not info.isMythicPlusActivity then
                        local low,high=info.minLevelSuggestion,info.maxLevelSuggestion
                        if type(low)=="number" and type(high)=="number" and low>=1 and high>=low and high<=255 then
                            add(info.fullName,low,high); add(info.shortName,low,high)
                            if api.GetActivityGroupInfo and (info.groupFinderActivityGroupID or 0)>0 then
                                local valid,name=pcall(api.GetActivityGroupInfo,info.groupFinderActivityGroupID)
                                if valid then add(name,low,high) end
                            end
                        end
                    end
                end
            end
        end
        read(nil)
        if api.GetAvailableActivityGroups then
            local ok,groups=pcall(api.GetAvailableActivityGroups,category,0)
            if ok and type(groups)=="table" then for _,group in ipairs(groups) do read(group) end end
        end
    end
    -- Keep successful live data through temporary empty API responses.
    for name,range in pairs(found) do live[name]=range end
end

function Q.InstanceLevelRange(dungeon)
    local range=live[normalized(dungeon.name)]
    if range then return range[1],range[2],"Game Group Finder suggested levels" end
    range=fallback[dungeon.id] or foreverNames[normalized(dungeon.name)]
    if range then return range[1],range[2],"Bundled Forever suggested levels" end
end

function Q.InstanceLevelLess(a,b)
    local al,ah=Q.InstanceLevelRange(a)
    local bl,bh=Q.InstanceLevelRange(b)
    al,bl=al or math.huge,bl or math.huge
    if al~=bl then return al<bl end
    if (ah or math.huge)~=(bh or math.huge) then return (ah or math.huge)<(bh or math.huge) end
    if a.name~=b.name then return a.name<b.name end
    return a.id<b.id
end

function Q.InstanceLevelLabel(dungeon)
    local low,high=Q.InstanceLevelRange(dungeon)
    if not low then return "Unknown" end
    return low==high and ("Lv. "..low) or ("Lv. "..low.."-"..high)
end

function Q.InstancePartyLevels(dungeon)
    local low,high,source=Q.InstanceLevelRange(dungeon)
    local below,above,unknown,known,lines=0,0,0,0,{}
    local roster=Q.roster or {}
    if not next(roster) then roster={[Q.me or "You"]="player"} end
    for _,name in ipairs(Q.Keys(roster)) do
        local unit=roster[name]
        local level=UnitIsConnected(unit) and UnitLevel(unit)
        if type(level)~="number" or level<1 then
            unknown=unknown+1; lines[#lines+1]=name..": level unknown"
        else
            known=known+1
            if low and level<low then below=below+1 end
            if high and level>high then above=above+1 end
            lines[#lines+1]=name..": "..level
        end
    end
    local summary=not low and "Recommended levels unknown" or below>0 and (below.." below range") or
        above>0 and (above.." above range") or "Party within range"
    if low and below>0 and above>0 then summary=below.." below / "..above.." above range" end
    if low and unknown>0 and below==0 and above==0 then summary=known>0 and "Known levels within range" or "Party levels unknown" end
    if unknown>0 then summary=summary.." | "..unknown.." unknown" end
    local tip=dungeon.name.."\nRecommended: "..Q.InstanceLevelLabel(dungeon).."\n"..(source or "No verified level range available.")..
        "\n"..table.concat(lines,"\n").."\nSuggested levels only; gear, roles and individual wings also matter."
    local color
    if low and below>0 then color="|cffff5555"
    elseif low and unknown==0 and known>0 then
        if above==known then color="|cff888888"
        elseif above==0 then color="|cff55dd77"
        else color="|cffffd46d" end
    end
    return summary,tip,color
end
