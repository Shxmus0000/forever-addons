-- Generated from ForeverPartyQuest/Talents.lua by build_set_talents.py.
local _, Q = ...
local cache = {}
local function normal(name) return tostring(name or ""):lower():gsub("[^%w]", "") end

function Q.TalentClass()
    if UnitClass then local _, class = UnitClass("player"); return class end
end

function Q.TalentPlan(class, id)
    local c = Q.TalentData.classes[class]
    if not c then return end
    for _, build in ipairs(c.builds) do
        if build.id == id then
            local key = class .. ":" .. id
            if cache[key] then return cache[key] end
            local p = {class=class, data=c, build=build, sequence={}, target={}, byCode={}}
            for i, t in ipairs(c.talents) do
                p.byCode[t[1]] = t
                p.target[t[1]] = tonumber(build.target:sub(i,i)) or 0
            end
            local pending, ranks, totals = {}, {}, {0,0,0}
            for char in build.code:match("^[^~]+"):gmatch(".") do pending[#pending+1]=char end
            while #pending>0 do
                local chosen
                for i, code in ipairs(pending) do
                    local t = p.byCode[code]
                    if t and (ranks[code] or 0)<t[4] and totals[t[3]+1]>=t[5]
                        and (not t[6] or (ranks[t[6]] or 0)>=(t[7] or 0)) then chosen=i; break end
                end
                if not chosen then return nil, "The bundled build has an invalid spending order." end
                local code=table.remove(pending,chosen)
                local t=p.byCode[code]
                ranks[code]=(ranks[code] or 0)+1; totals[t[3]+1]=totals[t[3]+1]+1
                p.sequence[#p.sequence+1]=t
            end
            for code, rank in pairs(p.target) do
                if (ranks[code] or 0)~=rank then return nil, "The bundled build target does not match its route." end
            end
            cache[key]=p; return p
        end
    end
end

function Q.TalentAllocation(plan, level)
    local ranks, totals = {}, {0,0,0}
    level=math.max(1,math.min(60,math.floor(tonumber(level) or 60)))
    for i=1,math.min(#plan.sequence,math.max(0,level-9)) do
        local t=plan.sequence[i]; ranks[t[1]]=(ranks[t[1]] or 0)+1; totals[t[3]+1]=totals[t[3]+1]+1
    end
    return ranks, totals
end

