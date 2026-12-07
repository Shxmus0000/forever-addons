-- Model-specific client contract, separate from the shared auction/UI mock.
Enum.TooltipDataType={Item=0,Unit=2,Toy=19}
TooltipDataProcessor={AddTooltipPostCall=function(kind,fn)
    if kind==Enum.TooltipDataType.Toy then MockSetBuilderToyPostCall=fn
    elseif kind==Enum.TooltipDataType.Unit then MockUnitPostCall=fn
    else
        assert(kind==Enum.TooltipDataType.Item and not MockSetBuilderItemPostCall)
        MockSetBuilderItemPostCall=fn
    end
end}
local create=CreateFrame
MODEL_TRY_RESULTS={}
MODEL_READY=true
CreateFrame=function(kind,...)
    local f=create(kind,...)
    if kind~="DressUpModel" then return f end
    f.tried,f.worn,f.unitCalls={},{},0
    function f:SetAutoDress(value) self.autoDress=value end
    function f:SetUnit(unit,blend,native)
        assert(unit=="player","preview must use the user's character")
        self.unit,self.native,self.unitCalls=unit,native,self.unitCalls+1
        self.worn={oldEquipment=true}
        local fn=self:GetScript("OnModelLoaded")
        if fn and not MODEL_DEFER_LOAD then fn(self) end
        return true
    end
    function f:Undress() self.worn={};self.tried={} end
    function f:IsGeoReady() return MODEL_READY end
    function f:TryOn(link,hand)
        assert(type(link)=="string" and link:find("item:"),"item IDs must be item links, not appearance IDs")
        assert(hand==nil or hand=="MAINHANDSLOT" or hand=="SECONDARYHANDSLOT","documented hand slot")
        local id=tonumber(link:match("item:(%d+)"))
        local result=MODEL_TRY_RESULTS[id]
        self.tried[#self.tried+1]={id=id,link=link,hand=hand}
        if result==nil or result==0 then self.worn[hand or id]=id end
        return result
    end
    function f:SetRotation(value) self.rotation=value end
    function f:SetPortraitZoom(value) self.zoom=value end
    function f:SetSheathed(value) self.sheathed=value end
    return f
end
