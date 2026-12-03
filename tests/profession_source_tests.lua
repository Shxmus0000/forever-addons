local oldTimer,oldCombat=C_Timer.After,InCombatLockdown
local oldProfessions=FP.Copy(Professions)
local oldRegistry,oldUtil,oldScroll=EventRegistry,ProfessionsUtil,ScrollBoxConstants

function ProfessionSourceFixture()
    C_Timer.After=oldTimer;InCombatLockdown=oldCombat
    local recipe=FirstSaleFixture()
    FP.lastError=nil
    local own={recipeID=recipe.id,name=recipe.name,learned=true,professionID=165,categoryID=101,difficulty=1}
    local other={recipeID=9999,name='Linked player only recipe',learned=true,professionID=165,categoryID=101,difficulty=1}
    local state={foreign=false,changing=false,counter=1,queued={},nativeInits=0,resets=0,depth=0,maxDepth=0,own=own,other=other}
    function state.info()
        return {professionID=165,profession=1,professionName='Leatherworking',sourceCounter=state.counter}
    end
    function state.flush()
        local passes=0
        while #state.queued>0 do
            passes=passes+1;assert(passes<30,'recursive deferred refresh')
            local batch=state.queued;state.queued={}
            for _,callback in ipairs(batch) do callback() end
        end
        assert(not FP.lastError,FP.lastError)
    end
    C_Timer.After=function(_,callback) state.queued[#state.queued+1]=callback end
    ProfessionsUtil={IsCraftingMinimized=function() return false end}
    ScrollBoxConstants={DiscardScrollPosition=1,RetainScrollPosition=2}
    Professions.GetRecraftingTransitionData=function() end
    Professions.UpdateRankBarVisibility=function() return false end
    Professions.GetProfessionInfo=state.info
    C_TradeSkillUI.IsRuneforging=function() return false end
    C_TradeSkillUI.IsDataSourceChanging=function() return state.changing end
    C_TradeSkillUI.GetTradeSkillTexture=function() return 0 end
    C_TradeSkillUI.SetProfessionChildSkillLineID=function() end
    C_TradeSkillUI.GetBaseProfessionInfo=state.info
    local frame=NewFilterProfessionUI({own},165,function(f,page)
        C_TradeSkillUI.IsTradeSkillLinked=function() return state.foreign,state.foreign and 'Linked Crafter' or nil end
        f.professionInfo=state.info();page.professionInfo=state.info()
        local list=page.RecipeList
        function list.ScrollBox:ScrollToElementData(data) state.scrolledRecipe=data and data.recipeInfo.recipeID end
        function list.SearchBox:HasText() return NATIVE_SEARCH~='' end
        list.ProfessionChanged=ProfessionsRecipeListMixin.ProfessionChanged
        list.GetPreviousRecipeID=ProfessionsRecipeListMixin.GetPreviousRecipeID
        list.ClearSelectedRecipe=ProfessionsRecipeListMixin.ClearSelectedRecipe
        list.SelectRecipe=ProfessionsRecipeListMixin.SelectRecipe
        list.selectionBehavior={
            ClearSelections=function() end,
            SelectElementDataByPredicate=function(_,predicate)
                local node=list.ScrollBox:GetDataProvider():FindElementDataByPredicate(predicate,false)
                if node then
                    local info=node:GetData().recipeInfo
                    list.previousRecipeID=info.recipeID;page:SelectRecipe(info)
                end
                return node and node:GetData()
            end,
        }
        function page:GetCollapses() return self.collapses end
        page.ConcentrationDisplay={ShowProfessionConcentration=function() end}
        page.GuildFrame={Clear=function() state.guildClears=(state.guildClears or 0)+1 end}
        function page:Reset() state.resets=state.resets+1;ProfessionsCraftingPageMixin.Reset(self) end
        function page:Init(info)
            state.nativeInits=state.nativeInits+1;state.depth=state.depth+1
            state.maxDepth=math.max(state.maxDepth,state.depth)
            assert(state.depth<4,'native Init re-entered')
            ProfessionsCraftingPageMixin.Init(self,info)
            state.depth=state.depth-1
        end
        function page:Refresh(info) self:Init(info) end
        f.Pages={page};f.SetProfessionInfo=ProfessionsMixin.SetProfessionInfo
        f.Refresh=ProfessionsMixin.Refresh;f.GetProfessionInfo=ProfessionsMixin.GetProfessionInfo
        f.SetTitle=ProfessionsMixin.SetTitle
        function f:SetTitleFormatted(pattern,...) self.title=string.format(pattern,...) end
        function f:SetPortraitToAsset() end
        function f:SetProfessionType() end
        function f:UpdateTabs() end
        EventRegistry={TriggerEvent=function(_,event,info)
            if event=='Professions.ProfessionSelected' then page:Init(info) end
        end}
        TRADE_SKILL_TITLE='%s';HIGHLIGHT_FONT_COLOR_CODE=''
    end)
    state.frame,state.page=frame,frame.CraftingPage
    function state.source(foreign)
        state.counter=state.counter+1;state.foreign=foreign
        FILTER_INFOS=foreign and {[other.recipeID]=other} or {[own.recipeID]=own}
    end
    function state.link()
        state.source(true);frame:SetProfessionInfo(state.info(),true);state.flush()
        near(state.page.SchematicForm:GetRecipeInfo().recipeID,other.recipeID)
    end
    state.flush()
    return state
end

local function nativeIDs(page)
    local ids={}
    for _,node in page.RecipeList.ScrollBox:GetDataProvider():EnumerateEntireRange() do
        local info=node:GetData().recipeInfo;if info then ids[#ids+1]=info.recipeID end
    end
    table.sort(ids);return table.concat(ids,',')
end

test('native same-profession reopen drops the linked selection even when source reset was missed while hidden',function()
    local s=ProfessionSourceFixture();s.link();local page=s.page
    s.frame:Hide();s.source(false);s.frame:Show();s.frame:SetProfessionInfo(s.info(),true)
    -- The exported native Init retains the missing linked recipe before our deferred repair.
    near(page.SchematicForm:GetRecipeInfo().recipeID,s.other.recipeID)
    s.flush()
    near(page.SchematicForm:GetRecipeInfo().recipeID,s.own.recipeID)
    assert(nativeIDs(page)==tostring(s.own.recipeID));assert(s.frame.title=='Leatherworking')
    assert(page.ForeverProfitDetails:IsShown());assert(s.guildClears>0);near(s.maxDepth,1)
    assert(not FP.db.recipes[s.other.recipeID] and FP.db.recipes[s.own.recipeID])
end)

test('source switches keep the saved Profitable filter and rebuild the personal list only after native Init',function()
    local s=ProfessionSourceFixture();FP.SetProfessionProfitable(true);s.flush();s.link()
    assert(not s.page.ForeverProfitDetails:IsShown() and not s.page.RecipeList.ForeverProfitFilter:IsShown())
    assert(nativeIDs(s.page)==tostring(s.other.recipeID))
    s.source(false);s.frame:SetProfessionInfo(s.info(),true);s.flush()
    assert(FP.db.settings.professionProfitableOnly and s.page.RecipeList.ForeverProfitFilter:GetChecked())
    assert(nativeIDs(s.page)==tostring(s.own.recipeID));near(s.maxDepth,1)
    local count=#FRAMES;local inits=s.nativeInits;local resets=s.resets
    for _=1,5 do FP.Refresh();s.flush() end
    near(#FRAMES,count);near(s.nativeInits,inits);near(s.resets,resets)
end)

test('loading linked data never rebuilds the native list or writes another players recipe to personal ownership',function()
    local s=ProfessionSourceFixture();local inits=s.nativeInits
    s.changing=true;events.dispatch(nil,'TRADE_SKILL_DATA_SOURCE_CHANGING')
    assert(not s.page.ForeverProfitDetails:IsShown())
    local ownRecipe=FP.db.recipes[s.own.recipeID]
    local oldRead=C_TradeSkillUI.GetRecipeInfo
    C_TradeSkillUI.GetRecipeInfo=function() error('read during data source change') end
    local ready,reason=FP.ReadRecipe(s.other.recipeID,165);assert(not ready and reason=='loading')
    FP.ScanRecipes();FP.RefreshProfessionPrices();FP.QueueProfessionRefresh();s.flush()
    near(s.nativeInits,inits);assert(FP.db.recipes[s.own.recipeID]==ownRecipe and not FP.db.recipes[s.other.recipeID])
    C_TradeSkillUI.GetRecipeInfo=oldRead;s.changing=false;s.source(true)
    events.dispatch(nil,'TRADE_SKILL_DATA_SOURCE_CHANGED');s.flush()
    near(s.page.SchematicForm:GetRecipeInfo().recipeID,s.other.recipeID)
    assert(not FP.db.recipes[s.other.recipeID])
end)

test('queued source refresh uses the latest player and never reopens a closed profession window',function()
    local s=ProfessionSourceFixture();s.link();s.frame:Hide();s.source(false)
    events.dispatch(nil,'TRADE_SKILL_DATA_SOURCE_CHANGED');s.flush()
    assert(not s.frame:IsShown());near(s.page.SchematicForm:GetRecipeInfo().recipeID,s.other.recipeID)
    s.frame:Show();events.dispatch(nil,'TRADE_SKILL_SHOW');s.flush()
    near(s.page.SchematicForm:GetRecipeInfo().recipeID,s.own.recipeID)
    local resets=s.resets
    s.source(true);events.dispatch(nil,'TRADE_SKILL_DATA_SOURCE_CHANGED')
    s.source(false);events.dispatch(nil,'TRADE_SKILL_DATA_SOURCE_CHANGED');s.flush()
    near(s.resets,resets+1);assert(nativeIDs(s.page)==tostring(s.own.recipeID));near(s.maxDepth,1)
end)

test('source reset waits until combat ends and then restores the current players selected profession',function()
    local s=ProfessionSourceFixture();s.link();local inits=s.nativeInits
    InCombatLockdown=function() return true end;s.source(false);FP.RefreshProfessionPrices();s.flush()
    near(s.nativeInits,inits);assert(not s.page.ForeverProfitDetails:IsShown())
    InCombatLockdown=oldCombat;events.dispatch(nil,'PLAYER_REGEN_ENABLED');s.flush()
    near(s.page.SchematicForm:GetRecipeInfo().recipeID,s.own.recipeID);assert(s.page.ForeverProfitDetails:IsShown())
end)

test('a shared recipe ID is reloaded with personal learned state instead of keeping linked recipe metadata',function()
    local s=ProfessionSourceFixture();s.other=FP.Copy(s.own)
    -- Use the same ID in the provider but a different metadata object, as happens with a shared recipe.
    s.source(true);FILTER_INFOS={[s.own.recipeID]=FP.Copy(s.own)};FILTER_INFOS[s.own.recipeID].name='Linked metadata'
    s.frame:SetProfessionInfo(s.info(),true);s.flush()
    assert(s.page.SchematicForm:GetRecipeInfo().name=='Linked metadata')
    s.source(false);s.frame:SetProfessionInfo(s.info(),true);s.flush()
    assert(s.page.SchematicForm:GetRecipeInfo()==s.own and s.page.SchematicForm:GetRecipeInfo().learned)
end)

test('a newly selected personal recipe survives deferred cleanup after returning from a linked profession',function()
    local s=ProfessionSourceFixture();s.link();s.source(false)
    local requested=FP.Copy(s.own);requested.recipeID=1002;requested.name='Requested personal recipe'
    FILTER_INFOS[requested.recipeID]=requested
    local info=s.info();info.openRecipeID=requested.recipeID
    s.frame:SetProfessionInfo(info,false)
    near(s.page.SchematicForm:GetRecipeInfo().recipeID,requested.recipeID)
    s.flush();near(s.page.SchematicForm:GetRecipeInfo().recipeID,requested.recipeID)
    assert(s.page.SchematicForm:GetRecipeInfo()==requested);near(s.maxDepth,1)
end)

C_Timer.After=oldTimer;InCombatLockdown=oldCombat
for k in pairs(Professions) do if oldProfessions[k]==nil then Professions[k]=nil end end
for k,v in pairs(oldProfessions) do Professions[k]=v end
EventRegistry,ProfessionsUtil,ScrollBoxConstants=oldRegistry,oldUtil,oldScroll
FP.db.settings.professionProfitableOnly=false
if ProfessionsFrame then ProfessionsFrame:Hide() end
