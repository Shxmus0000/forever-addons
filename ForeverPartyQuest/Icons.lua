local _,Q=...
local root="Interface\\Icons\\"
Q.icons={route=root.."INV_Misc_Map_01",pickup=root.."INV_Misc_Note_01",objective=root.."INV_Sword_04",
    turnin=root.."INV_Misc_Coin_01",share=root.."INV_Misc_Note_02",group=root.."INV_Misc_GroupNeedMore",
    warnings=root.."Spell_Shadow_SoulLeech_3",dungeons=root.."INV_Misc_Key_14",raids=root.."INV_Helmet_06"}

function Q.ClassIcon(class)
    return class and (root.."ClassIcon_"..class) or Q.icons.group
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
