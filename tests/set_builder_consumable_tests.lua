local function plan(class,index,level,mode)
    local ctx={class=class,bit=B.classBits[class],level=level}
    local profile=B.profiles[class][index]
    return {ctx=ctx,profile=profile,weights=B.scoreWeights(profile,mode,level,ctx),set={}}
end
local function find(section,build,id)
    for _,option in ipairs(B.consumableOptions(section,build)) do
        if option.item.id==id then return option end
    end
end

local ids={}
for _,items in pairs(B.consumables) do
    for _,item in ipairs(items) do
        assert(not ids[item.id] and item.icon>0 and item.detail~="" and item.level>=1 and item.level<=60)
        ids[item.id]=true
    end
end

local hunter=plan("HUNTER",1,19,"PvP")
assert(find("Combat",hunter,250939) and not find("Combat",hunter,250940),"Forever Frenzy potion tiers")
assert(not find("Combat",hunter,250933),"spell damage has no BM benefit")
assert(find("Elixirs",hunter,3390).item.detail=="+8 Agility • 1 hr")
assert(find("Scrolls",hunter,3012) and find("Food",hunter,1017))
assert(not find("Other",hunter,8412),"pickup quest consumables respect the quest level")
assert(B.consumableOptions("Health",plan("MAGE",1,1,"PvE"))[1].item.id==118)
assert(#B.consumableOptions("Mana",plan("MAGE",1,4,"PvE"))==0)
local warrior=plan("WARRIOR",1,60,"PvE")
assert(#B.consumableOptions("Mana",warrior)==0 and find("Combat",warrior,13442))
assert(not find("Combat",plan("ROGUE",2,60,"PvE"),13442),"class-limited potions")
local priest=plan("PRIEST",2,60,"PvE")
assert(find("Combat",priest,250949) and find("Flasks",priest,13511))
assert(not find("Weapon",warrior,12404),"no weapon planned")
warrior.set[16]={item={id=1,cls=2,sub=7,slot=13}}
assert(find("Weapon",warrior,12404) and not find("Weapon",warrior,12643),"sword takes sharpening stones")
warrior.set[17]={item={id=2,cls=2,sub=4,slot=13}}
assert(find("Weapon",warrior,12643),"off hand mace takes a weightstone")
priest.set[16]={item={id=3,cls=2,sub=10,slot=17}}
assert(find("Weapon",priest,20748) and not find("Weapon",priest,12404),"staff accepts mana oil")
for class,profiles in pairs(B.profiles) do
    for index in ipairs(profiles) do
        for _,mode in ipairs({"PvE","PvP"}) do
            local build=plan(class,index,19,mode)
            for section in pairs(B.consumables) do
                if section~="Recovery" then
                    local last=math.huge
                    for _,option in ipairs(B.consumableOptions(section,build)) do
                        assert(option.score<=last and option.score>0 and option.item.level<=19)
                        last=option.score
                    end
                end
            end
        end
    end
end
print("Passed consumable eligibility, recovery, stat ranking and weapon compatibility checks.")
