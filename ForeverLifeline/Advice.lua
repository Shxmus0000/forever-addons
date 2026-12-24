local _, L = ...
local read,public=L.read,L.public

function L.identity(unit)
    local name=read(GetUnitName,unit,false) or read(UnitName,unit)
    return read(UnitGUID,unit),name
end

function L.unavailable(unit)
    if not read(UnitExists,unit) then return "Away" end
    if read(UnitIsConnected,unit)==false then return "Offline" end
    if read(UnitIsDeadOrGhost,unit) then return "Dead" end
    if read(UnitIsVisible,unit)==false or read(UnitCanAssist,"player",unit)==false then return "Away" end
    if read(UnitInRange,unit)==false and not read(UnitIsUnit,unit,"player") then return "Out of range" end
end

-- RAID is the client's own can-dispel filter. RAID_PLAYER_DISPELLABLE
-- includes cures other players know, which would give misleading prompts.
local function scan(unit,filter,consume)
    local modern=C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    local api=modern or UnitAura
    if not api then return false end
    for index=1,100 do
        local ok,a,_,_,dispel,_,_,_,_,_,id=pcall(api,unit,index,filter)
        if not ok or (issecretvalue and issecretvalue(a)) then return false end
        if a==nil then return true end
        if modern then
            if type(public(a))~="table" then return false end
            if consume(public(a.name),public(a.spellId),public(a.dispelName))==false then return false end
        elseif consume(public(a),public(id),public(dispel))==false then return false end
    end
    return false
end

function L.auras(unit)
    local result={names={},ids={},harmful={}}
    result.complete=scan(unit,"HELPFUL",function(name,id)
        if type(name)~="string" then return false end
        result.names[name]=true
        if type(id)=="number" then result.ids[id]=true end
    end)
    result.dispelsKnown=scan(unit,"HARMFUL|RAID",function(name,_,school)
        result.harmful[#result.harmful+1]={name=name,school=school}
    end)
    return result
end

local function covered(auras,spell)
    if auras.names[spell.name] or auras.ids[spell.id] then return true end
    for alias in pairs(spell.family or {}) do
        if auras.names[alias] then return true end
    end
end

function L.advice(unit,auras)
    local hot,dispel
    if auras.complete and L.db.hot~=false then
        for _,spell in ipairs(L.hots) do
            if covered(auras,spell) then hot=nil; break end
            if not hot and L.ready(spell,unit) then hot=spell end
        end
    end
    if L.db.dispel~=false then
        for _,debuff in ipairs(auras.harmful) do
            for _,spell in ipairs(L.cures) do
                if debuff.school and spell.removes and spell.removes:find(debuff.school,1,true) and L.ready(spell,unit) then
                    return hot,{spell=spell,debuff=debuff}
                end
            end
            -- The native filter can identify a removable effect even if its
            -- type or the learned removal spell isn't readable by Lua.
            dispel=dispel or {debuff=debuff}
        end
    end
    return hot,dispel
end

function L.canBuff(unit,spell,auras)
    return auras.complete and not covered(auras,spell) and L.ready(spell,unit)
end

local function arm(button,job)
    local old=button.job
    if old==job or (old and job and old.guid==job.guid and old.unit==job.unit
        and old.name==job.name and old.spell==job.spell) then return end
    button.job=job
    button:SetAttribute("type1",nil)
    button:SetAttribute("unit",job and job.unit)
    button:SetAttribute("spell1",job and job.spell.id)
    if job then button:SetAttribute("type1","spell") end
    return true
end

function L.buffQueue(panel)
    if L.locked() then return end
    local button=panel.buff
    local list,unknown,waiting={},false,false
    local unavailable=L.unavailable("player")
    local pending=panel.pending
    if pending and (GetTime()>=pending.untilTime or read(UnitGUID,pending.unit)~=pending.guid) then
        panel.pending=nil
    end
    for _,row in ipairs(panel.rows) do
        if row.active then
            if not row.guid or not row.auras.complete then unknown=true
            else
                local checked={}
                for _,spell in ipairs(L.buffs) do
                    local family=spell.family or spell.name
                    if not checked[family] and not covered(row.auras,spell) then
                        if L.ready(spell,row.token) then
                            checked[family]=true
                            list[#list+1]={spell=spell,unit=row.token,guid=row.guid,name=row.fullName}
                        else waiting=true end
                    end
                end
            end
        end
    end
    if panel.pending then
        local row=panel.byToken[panel.pending.unit]
        if not row.active or covered(row.auras,panel.pending.spell) then panel.pending=nil end
    end
    local index=#list>0 and (panel.skip or 0)%#list+1 or 1
    local job=list[index]
    local note
    if #L.buffs==0 then note=panel.compact and "No buffs selected" or "No group buffs selected"
    elseif unavailable then note="Unable to buff"
    elseif panel.pending then note="Waiting for buff…"
    elseif job then note=L.SuiteUI.iconText(job.spell.icon,job.spell.name,14)
    elseif unknown then note=panel.compact and "Auras unknown" or "Some auras unavailable"
    elseif waiting then note=panel.compact and "Buffs not ready" or "Waiting for a usable buff"
    else note=panel.compact and "Buffs covered" or "In range · buffs covered" end
    if panel.pending or unavailable then job=nil end
    if not job then panel.skip=0 end
    local changed=arm(button,job)
    panel.skipButton:SetEnabled(job~=nil and #list>1)
    if panel.compact then
        button.caption:SetText(job and L.SuiteUI.iconText(job.spell.icon,"Buff "..#list.." · "..job.name,13) or note)
    else
        button.caption:SetText(job and ("Buff next ("..#list..")") or "Buff next")
    end
    panel.nextName:SetText(job and ("For "..job.name) or "")
    panel.nextText:SetText(job and note or "")
    panel.idleText:SetText(not job and note or "")
    button:SetEnabled(job~=nil)
    if changed and GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner()==button then
        panel.buffTip(button)
    end
end

function L.setupBuff(panel)
    local b=panel.buff
    b:RegisterForClicks("LeftButtonUp")
    b:SetAttribute("useOnKeyDown",false)
    b:HookScript("OnMouseDown",function(self,mouse)
        if mouse=="LeftButton" then self.pressed=self.job end
    end)
    b:SetScript("PreClick",function(self)
        if L.locked() then return end
        local job=self.job
        local pressed=self.pressed
        self.pressed=nil
        -- A roster token can be reassigned between rendering and mouse-up.
        -- Cancel a stale click. Never silently substitute another recipient.
        if not job or (pressed and pressed~=job) or panel.pending or L.unavailable("player") or L.unavailable(job.unit)
            or read(UnitGUID,job.unit)~=job.guid or L.byName[job.spell.name]~=job.spell
            or not L.canBuff(job.unit,job.spell,L.auras(job.unit)) then
            arm(self,nil)
        end
    end)
    b:SetScript("PostClick",function(self)
        if L.locked() then return end
        local job=self.job
        if job then
            job.untilTime=GetTime()+2
            panel.pending=job
        end
        arm(self,nil)
        L.invalidate()
    end)
    panel.skipButton:SetScript("OnClick",function()
        if L.locked() then return end
        panel.skip=(panel.skip or 0)+1
        L.buffQueue(panel)
    end)
    if RegisterStateDriver then RegisterStateDriver(panel.actions,"visibility","[combat] hide; show") end
end
