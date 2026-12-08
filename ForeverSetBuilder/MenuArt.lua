local _, B = ...

local icons = {
    activity="INV_Misc_Map_01", level="Spell_Holy_InnerFire", talents="INV_Misc_Book_09",
    gear="INV_Chest_Plate04", equipped="INV_Helmet_03", saved="INV_Box_01",
    pve="INV_Misc_Head_Dragon_01", pvp="Ability_DualWield", setup="INV_Gizmo_02",
    shopping="INV_Misc_Bag_08", profit="INV_Misc_Coin_01", enchant="Trade_Engraving",
    consumables="INV_Potion_51", materials="INV_Ingot_Iron", profession="Trade_BlackSmithing", bags="INV_Misc_Bag_10",
    primary="INV_Misc_Book_09", secondary="INV_Misc_Book_11", browse="INV_Misc_Spyglass_03",
    reference="INV_Scroll_03", preview="INV_Helmet_51", stats="INV_Misc_Note_02",
    quest="INV_Misc_Note_01", entrance="INV_Misc_Key_03", route="INV_Misc_Map_01", fishing="Trade_Fishing",
    melee="INV_Sword_04", ranged="INV_Weapon_Bow_07", legacy="INV_Misc_Gem_Amethyst_02",
}
for key,name in pairs(icons) do icons[key]="Interface\\Icons\\"..name end
local buttons="Interface\\Buttons\\"
icons.previous=buttons.."UI-SpellbookIcon-PrevPage-Up"
icons.next=buttons.."UI-SpellbookIcon-NextPage-Up"
icons.apply=buttons.."UI-CheckBox-Check"
icons.remove=buttons.."UI-GroupLoot-Pass-Up"
icons.reset="Interface\\PaperDollInfoFrame\\UI-GearManager-Undo"
icons.zoomIn="Interface\\Minimap\\UI-Minimap-ZoomInButton-Up"
icons.zoomOut="Interface\\Minimap\\UI-Minimap-ZoomOutButton-Up"
B.menuIcons=icons

local professions={
    [202]="Trade_Engineering",[333]="Trade_Engraving",[165]="Trade_LeatherWorking",
    [164]="Trade_BlackSmithing",[197]="Trade_Tailoring",[171]="Trade_Alchemy",[755]="INV_Misc_Gem_01",
}
function B.professionIcon(skill)
    return professions[skill] and "Interface\\Icons\\"..professions[skill] or icons.profession
end

local inventorySlots={"Head","Neck","Shoulder","Shirt","Chest","Waist","Legs","Feet","Wrist","Hands",
    "Finger0","Finger1","Trinket0","Trinket1","Back","MainHand","SecondaryHand","Ranged"}
function B.slotIcon(index)
    if index==B.ammoBagSlot then return 134409 end
    if GetInventorySlotInfo then
        local _,texture=GetInventorySlotInfo(inventorySlots[index].."Slot")
        return texture
    end
end

function B.menuButton(parent,title,x,y,width,icon,click)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetSize(width,24)
    b:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    b:SetText(title)
    b:SetScript("OnClick",click)
    if icon then
        local size=width<80 and 12 or 16
        local inset=width<125 and 4 or 7
        b.menuIcon=B.SuiteUI.icon(b,icons[icon],size,inset,-(24-size)/2)
        local caption=b:GetFontString()
        caption:ClearAllPoints()
        caption:SetPoint("RIGHT",b,"RIGHT",-inset,0)
        caption:SetWidth(width-2*inset-size-3)
        caption:SetJustifyH("CENTER")
        caption:SetWordWrap(false)
    end
    return b
end
