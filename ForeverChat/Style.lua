local _, C=...
local UI=C.SuiteUI
-- The same accent choices as Lifeline and Meter, including when installed alone.
C.colours={
    {"Amber",unpack(UI.colors.heading)},{"Teal",.43,.88,.80},{"Blue",.44,.72,1},
    {"Violet",.76,.64,1},{"Rose",1,.59,.73},{"Emerald",.44,.89,.57},{"Slate",.76,.81,.87},
}
local accents={}
local function accent(region,opacity)
    local rgb=C.colours[C.db.accent]
    if opacity then region:SetColorTexture(rgb[2],rgb[3],rgb[4],opacity)
    else region:SetTextColor(rgb[2],rgb[3],rgb[4]) end
end
function C.tint(region,opacity)
    accents[region]=opacity or false
    accent(region,opacity)
end
function C.cycle()
    C.db.accent=C.db.accent%#C.colours+1
    for region,opacity in pairs(accents) do accent(region,opacity) end
end
function C.label(parent,font,width,align)
    local s=parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlightSmall")
    s:SetWidth(width)
    s:SetWordWrap(false)
    s:SetJustifyH(align or "LEFT")
    return s
end
function C.button(parent,title,w,h,fn)
    local b=CreateFrame("Button",nil,parent)
    b:SetSize(w,h)
    b.base=b:CreateTexture(nil,"BACKGROUND")
    b.base:SetAllPoints()
    b.base:SetColorTexture(unpack(UI.colors.stripe))
    b.caption=C.label(b,"GameFontHighlightSmall",w-8,"CENTER")
    b.caption:SetPoint("CENTER")
    b.caption:SetText(title)
    local hover=b:CreateTexture(nil,"HIGHLIGHT")
    hover:SetAllPoints()
    C.tint(hover,.22)
    b.mark=b:CreateTexture(nil,"BORDER")
    b.mark:SetPoint("BOTTOMLEFT")
    b.mark:SetPoint("BOTTOMRIGHT")
    b.mark:SetHeight(2)
    C.tint(b.mark,1)
    b.mark:Hide()
    b:SetScript("OnClick",fn)
    b:SetScript("OnDisable",function(self) self.caption:SetAlpha(.45) end)
    b:SetScript("OnEnable",function(self) self.caption:SetAlpha(1) end)
    return b
end

-- Place textures behind the original font strings. Leave the native dock,
-- its mouse handlers, channel colours, font sizes and Edit Mode anchors alone.
local function panel(parent,anchor,role,x,y)
    local bg=parent:CreateTexture(nil,"BORDER",nil,5)
    bg:SetPoint("TOPLEFT",anchor,"TOPLEFT",x,y)
    bg:SetPoint("BOTTOMRIGHT",anchor,"BOTTOMRIGHT",-x,-y)
    local border={}
    for i,side in ipairs({"TOP","BOTTOM","LEFT","RIGHT"}) do
        local edge=parent:CreateTexture(nil,"BORDER",nil,6)
        if i<3 then
            edge:SetPoint(side.."LEFT",bg,side.."LEFT")
            edge:SetPoint(side.."RIGHT",bg,side.."RIGHT")
            edge:SetHeight(1)
        else
            edge:SetPoint("TOP"..side,bg,"TOP"..side)
            edge:SetPoint("BOTTOM"..side,bg,"BOTTOM"..side)
            edge:SetWidth(1)
        end
        C.tint(edge,.55)
        border[i]=edge
    end
    return function(enabled,opacity)
        local color=UI.colors[role]
        bg:SetColorTexture(color[1],color[2],color[3],opacity)
        bg:SetShown(enabled)
        for _,edge in ipairs(border) do edge:SetShown(enabled) end
    end
end

C.skins={}
function C.skin(chat,name)
    local body=panel(chat,chat.Background or chat,"window",-3,1)
    local tab=_G[name.."Tab"]
    local edit=chat.editBox or _G[name.."EditBox"]
    local tabArt=tab and panel(tab,tab,"header",4,-3)
    local input=edit and panel(edit,edit,"panel",3,-2)
    local function apply()
        local on=C.db.skin~=false
        body(on,C.db.opacity)
        if input then input(on,.97) end
        if tabArt then tabArt(on,chat:IsShown() and 1 or .68) end
    end
    C.skins[chat]=apply
    chat:HookScript("OnShow",apply)
    chat:HookScript("OnHide",apply)
    apply()
end

function C.restyle()
    for _,apply in pairs(C.skins) do apply() end
end

function C.window(name,width,height,title)
    local f=CreateFrame("Frame",name,UIParent,"BackdropTemplate")
    f:SetFrameStrata("DIALOG")
    f:SetSize(width,height)
    f:SetScale(math.min(1,UIParent:GetWidth()/(width+20),UIParent:GetHeight()/(height+20)))
    f:SetPoint("CENTER")
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",f.StartMoving)
    f:SetScript("OnDragStop",f.StopMovingOrSizing)
    UI.surface(f)
    UI.header(f,30)
    UI.icon(f,UI.logo,21,10,-8)
    f.title=C.label(f,"GameFontNormal",width-85)
    f.title:SetPoint("TOPLEFT",38,-12)
    f.title:SetText(title)
    C.tint(f.title)
    local close=CreateFrame("Button",nil,f,"UIPanelCloseButton")
    close:SetPoint("TOPRIGHT",-4,-3)
    close:SetScript("OnClick",function() f:Hide() end)
    UISpecialFrames[#UISpecialFrames+1]=name
    f:Hide()
    return f
end
