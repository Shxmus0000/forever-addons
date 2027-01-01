local _, L = ...
local read,public=L.read,L.public

function L.identity(unit)
    local name=read(GetUnitName,unit,false) or read(UnitName,unit)
    local guid=read(UnitGUID,unit)
    if type(guid)=="string" and guid~="" then return guid,name end
    -- A raid slot may have a public roster name but no accessible GUID.
    -- A display name alone cannot distinguish players on different realms.
    if UnitFullName and unit:match("^raid%d+$") then
        local ok,character,realm=pcall(UnitFullName,unit)
        if ok and type(public(character))=="string" and character~="" and character~=UNKNOWNOBJECT
            and character~=UNKNOWN and type(public(realm))=="string" and realm~="" then
            return "name:"..character.."-"..realm,name or character
        end
    end
    return nil,name
end

function L.unavailable(unit)
    if not read(UnitExists,unit) then return "Away" end
    if read(UnitIsConnected,unit)==false then return "Offline" end
    if read(UnitIsDeadOrGhost,unit) then return "Dead" end
    if read(UnitIsVisible,unit)==false or read(UnitCanAssist,"player",unit)==false then return "Away" end
    if UnitInRange then
        local ok,near,checked=pcall(UnitInRange,unit)
        -- An unchecked raid range is inconclusive. The spell still has its own range check.
        if ok and public(near)==false and public(checked)~=false and not read(UnitIsUnit,unit,"player") then
            return "Out of range"
        end
    end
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
    local partial=false
    local restricted=read(C_Secrets and C_Secrets.ShouldAurasBeSecret)==true
    result.complete=not restricted and scan(unit,"HELPFUL",function(name,id)
        -- Retain positive matches after an unreadable effect in the list.
        if type(name)=="string" and name~="" then result.names[name]=true else partial=true end
        if type(id)=="number" then result.ids[id]=true end
    end) and not partial
    result.dispelsKnown=scan(unit,"HARMFUL|RAID",function(name,_,school)
        result.harmful[#result.harmful+1]={name=name,school=school}
    end)
    return result
end

local function covered(auras,spell)
    if auras.names[spell.name] or auras.ids[spell.id] then return true end
    for alias,baseID in pairs(spell.family or {}) do
        local learned=L.byName[alias]
        if auras.names[alias] or auras.ids[baseID] or (learned and auras.ids[learned.id]) then return true end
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

-- The full aura list can be unavailable even when the client allows a
-- specific helpful spell to be checked. A failed query is never a miss.
local function namedBuff(unit,name,baseID)
    local lookup=C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
    local learned=L.byName[name]
    local id=learned and learned.id or baseID
    if C_Secrets and C_Secrets.ShouldSpellAuraBeSecret then
        if read(C_Secrets.ShouldSpellAuraBeSecret,id)~=false then return "unknown" end
    elseif C_Secrets and C_Secrets.ShouldAurasBeSecret and read(C_Secrets.ShouldAurasBeSecret)~=false then
        return "unknown"
    end
    if lookup then
        local ok,aura=pcall(lookup,unit,name,"HELPFUL")
        if ok and not (issecretvalue and issecretvalue(aura)) then
            if aura==nil then return "missing" end
            if type(public(aura))=="table" then return "covered" end
        end
    end
    -- An exact ID can prove presence, but a miss cannot exclude another rank.
    local aura=read(C_UnitAuras and C_UnitAuras.GetUnitAuraBySpellID,unit,id)
    if type(aura)=="table" and public(aura.isHelpful)~=false then return "covered" end
    return "unknown"
end

local function buffState(unit,spell,auras)
    if covered(auras,spell) then return "covered" end
    if auras.complete then return "missing" end
    -- Cache only for this scan. PreClick always checks a fresh snapshot.
    local family=spell.family or spell.name
    auras.buffs=auras.buffs or {}
    if auras.buffs[family] then return auras.buffs[family] end
    if read(UnitIsVisible,unit)~=true or read(UnitIsConnected,unit)~=true then return "unknown" end
    local state=namedBuff(unit,spell.name,spell.id)
    for alias,baseID in pairs(spell.family or {}) do
        if state=="covered" then break end
        if alias~=spell.name then
            local other=namedBuff(unit,alias,baseID)
            if other~="missing" then state=other end
        end
    end
    auras.buffs[family]=state
    return state
end

local function arm(button,job)
    local old=button.job
    if old==job or (old and job and old.recipient==job.recipient and old.unit==job.unit and old.manual==job.manual
        and old.name==job.name and old.spell==job.spell) then return end
    button.job=job
    button:SetAttribute("type1",nil)
    button:SetAttribute("unit",job and job.unit)
    button:SetAttribute("spell1",job and job.spell.id)
    if job then button:SetAttribute("type1","spell") end
    return true
end

local function markReviewed(panel,job)
    -- An attempt or Skip advances only this manual pass. Neither confirms an aura.
    local seen=panel.reviewed[job.recipient] or {}
    seen[job.spell.family or job.spell.name]=true
    panel.reviewed[job.recipient]=seen
end

local function collectBuffs(panel,row,queue)
    if not row.recipient then queue.unidentified=true; return end
    local checked={}
    local seen=panel.reviewed and panel.reviewed[row.recipient]
    for _,spell in ipairs(L.buffs) do
        local family=spell.family or spell.name
        if not checked[family] then
            local state=buffState(row.token,spell,row.auras)
            local hidden=state=="unknown"
            if hidden and not panel.raid then
                queue.unknown=true
                checked[family]=true
            elseif state=="covered" then
                checked[family]=true
            elseif not L.ready(spell,row.token) then
                -- Leave this family open for its single-target version.
                queue.waiting=true
            else
                checked[family]=true
                if hidden then queue.reviewable=true end
                if not hidden or (panel.reviewed and not (seen and seen[family])) then
                    local list=hidden and queue.manual or queue.missing
                    list[#list+1]={spell=spell,unit=row.token,recipient=row.recipient,name=row.fullName,manual=hidden}
                end
            end
        end
    end
end

function L.buffQueue(panel)
    if L.locked() then return end
    local button=panel.buff
    local queue={missing={},manual={}}
    local unavailable=L.unavailable("player")
    local pending=panel.pending
    if pending then
        local row=panel.byToken[pending.unit]
        if GetTime()>=pending.untilTime or not row.active or row.recipient~=pending.recipient
            or buffState(row.token,pending.spell,row.auras)=="covered" then panel.pending=nil end
    end
    for _,row in ipairs(panel.rows) do
        if row.active then collectBuffs(panel,row,queue) end
    end
    -- Only offer manual review when there are no confirmed gaps to fill.
    if #queue.missing>0 or (#queue.manual==0 and not panel.pending and not queue.waiting) then panel.reviewed=nil end
    local list=panel.reviewed and queue.manual or queue.missing
    local offer=#list==0 and queue.reviewable==true and not unavailable and not panel.pending
    local index=#list>0 and (panel.skip or 0)%#list+1 or 1
    local job=list[index]
    local note
    if #L.buffs==0 then note=panel.compact and "No buffs selected" or "No group buffs selected"
    elseif unavailable then note="Unable to buff"
    elseif panel.pending then note="Waiting for buff…"
    elseif job then note=L.SuiteUI.iconText(job.spell.icon,job.spell.name,14)
    elseif offer then note="Auras hidden · review manually"
    elseif queue.waiting then note=panel.compact and "Buffs not ready" or "Waiting for a usable buff"
    elseif queue.unidentified then note=panel.compact and "Roster loading" or "Waiting for player identity"
    elseif queue.unknown then note=panel.compact and "Auras unknown" or "Some auras unavailable"
    else note=panel.compact and "Buffs covered" or "In range · buffs covered" end
    if panel.pending or unavailable then job=nil end
    if not job then panel.skip=0 end
    local changed=arm(button,job)
    if panel.manualButton then
        panel.manualButton:SetShown(offer)
        button:SetShown(not offer)
    end
    panel.skipButton:SetEnabled(job~=nil and (job.manual or #list>1))
    if panel.compact then
        local label=job and job.manual and "Manual" or "Buff "..#list
        button.caption:SetText(job and L.SuiteUI.iconText(job.spell.icon,label.." · "..job.name,13) or note)
    else
        local label=job and job.manual and "Manual" or "Buff next"
        button.caption:SetText(job and (label.." ("..#list..")") or label)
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
    if panel.raid then
        -- This entry button has no secure action. Opening review cannot cast.
        local open=L.button(panel.actions,"Manual buffs",function()
            if L.locked() or panel.pending then return end
            panel.reviewed,panel.skip={},0
            L.buffQueue(panel)
        end)
        open:SetAllPoints(b)
        open:Hide()
        panel.manualButton=open
        open:SetScript("OnEnter",panel.buffTip)
        open:SetScript("OnLeave",L.SuiteUI.hideTooltip)
        panel.skipButton:RegisterForClicks("LeftButtonUp","RightButtonUp")
    end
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
            or L.identity(job.unit)~=job.recipient or L.byName[job.spell.name]~=job.spell
            or (job.manual and not panel.reviewed) or not L.ready(job.spell,job.unit)
            or buffState(job.unit,job.spell,L.auras(job.unit))~=(job.manual and "unknown" or "missing") then
            arm(self,nil)
        end
    end)
    b:SetScript("PostClick",function(self)
        if L.locked() then return end
        local job=self.job
        if job then
            if job.manual then markReviewed(panel,job) end
            job.untilTime=GetTime()+2
            panel.pending=job
        end
        arm(self,nil)
        L.invalidate()
    end)
    panel.skipButton:SetScript("OnClick",function(_,mouse)
        if L.locked() or not b.job or (b.job.manual and not panel.reviewed) then return end
        if mouse=="RightButton" then panel.reviewed=nil
        elseif b.job.manual then markReviewed(panel,b.job)
        else panel.skip=(panel.skip or 0)+1 end
        L.buffQueue(panel)
    end)
    if RegisterStateDriver then RegisterStateDriver(panel.actions,"visibility","[combat] hide; show") end
end
