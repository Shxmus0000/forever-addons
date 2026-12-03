local _,Q=...
local root="Interface\\Icons\\"
Q.icons={route=root.."INV_Misc_Map_01",pickup=root.."INV_Misc_Note_01",objective=root.."INV_Sword_04",
    turnin=root.."INV_Misc_Coin_01",share=root.."INV_Misc_Note_02",group=root.."INV_Misc_GroupNeedMore",
    warnings=root.."Spell_Shadow_SoulLeech_3",dungeons=root.."INV_Misc_Key_14",raids=root.."INV_Helmet_06",
    talents=root.."INV_Misc_Book_09"}
Q.talentIcons={}

function Q.ClassIcon(class)
    return class and (root.."ClassIcon_"..class) or Q.icons.group
end

function Q.SpellIcon(spell)
    if C_Spell and C_Spell.GetSpellTexture and spell then
        local ok,icon=pcall(C_Spell.GetSpellTexture,spell)
        if ok and icon and icon~=0 then return icon end
    end
end

function Q.TalentIcon(plan,talent)
    return Q.talentIcons[plan.class..":"..talent[1]] or Q.SpellIcon(talent[2]) or Q.ClassIcon(plan.class)
end

function Q.BuildIcon(plan)
    -- Use the deepest selected talent in the build's most-invested tree.
    local totals={0,0,0}
    for _,t in ipairs(plan.data.talents) do totals[t[3]+1]=totals[t[3]+1]+(plan.target[t[1]] or 0) end
    local tree=1
    for i=2,3 do if totals[i]>totals[tree] then tree=i end end
    local chosen
    for _,t in ipairs(plan.data.talents) do
        if t[3]+1==tree and (plan.target[t[1]] or 0)>0 and (not chosen or t[5]>chosen[5]) then chosen=t end
    end
    return chosen and Q.TalentIcon(plan,chosen) or Q.ClassIcon(plan.class)
end

function Q.MemberIcon(name)
    local unit=Q.roster[name]
    local _,class
    if unit and UnitClass then _,class=UnitClass(unit) end
    return Q.ClassIcon(class)
end

function Q.RowIcon(data,tab)
    return data.icon or (data.task and Q.icons[data.task.kind]) or Q.icons[tab] or Q.icons.pickup
end

local instanceArt,lastArtScan={},-100
local function instanceKey(name) return name:lower():gsub("^the%s+","") end
function Q.RefreshInstanceIcons()
    if not EJ_GetInstanceByIndex or GetTime()-lastArtScan<30 then return end
    lastArtScan=GetTime()
    -- Read the available journal catalog without changing its tier or selection.
    for _,raid in ipairs({false,true}) do
        for index=1,100 do
            local ok,id,name,description,background,buttonImage=pcall(EJ_GetInstanceByIndex,index,raid)
            if not ok or not id then break end
            if type(name)=="string" and buttonImage and buttonImage~=0 then instanceArt[instanceKey(name)]=buttonImage end
        end
    end
end
function Q.InstanceIcon(dungeon)
    return instanceArt[instanceKey(dungeon.name)] or Q.icons[dungeon.kind] or Q.icons.dungeons
end
