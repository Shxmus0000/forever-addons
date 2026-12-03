-- Helpers for exercising Blizzard's exported tree and profession list generator.
function CreateFromMixins(...)
    local result={}
    for i=1,select('#',...) do for k,v in pairs(select(i,...)) do result[k]=v end end
    return result
end
CallbackRegistryMixin={OnLoad=function() end,TriggerEvent=function() end,
    GenerateCallbackEvents=function(self,names) self.Event={};for _,n in ipairs(names) do self.Event[n]=n end end}
DataProviderMixin={Event={OnSizeChanged='OnSizeChanged',OnRemove='OnRemove',OnSort='OnSort'}}
EnumUtil={MakeEnum=function(...) local e={};for i=1,select('#',...) do e[select(i,...)]=i end;return e end}
function CopyTable(t) local copy={};for k,v in pairs(t) do copy[k]=type(v)=='table' and CopyTable(v) or v end;return copy end
function tAppendAll(a,b) for _,v in ipairs(b) do a[#a+1]=v end end
function tContains(t,value) for _,v in ipairs(t) do if v==value then return true end end;return false end
function ipairs_reverse(t) local i=#t+1;return function() i=i-1;if i>0 then return i,t[i] end end end
function strcmputf8i(a,b) a,b=a:lower(),b:lower();return a==b and 0 or (a<b and -1 or 1) end
function CreateTableEnumerator(t,first,last)
    local i=(first or 1)-1
    return function() i=i+1;if i<=math.min(last or #t,#t) then return i,t[i] end end
end
Professions=Professions or {}
Professions.GetFirstRecipe=function(info) return info end
Professions.GetHighestLearnedRecipe=function(info) return info end
Professions.GetProfessionCategories=function() return {{categoryID=99}} end
Professions.GetProfessionInfo=function() return {professionID=165} end
Professions.GetProfessionType=function() return 'crafting' end
Professions.ProfessionType={Gathering='gathering'}
Professions.InitSkillUpFilter=function(root) root:CreateCheckbox('Has skill up',function() return NATIVE_SKILL_UP end,function() NATIVE_SKILL_UP=not NATIVE_SKILL_UP end) end
Professions.InitMakeableFilter=function(root) root:CreateCheckbox('Have materials',function() return NATIVE_MAKEABLE end,function() NATIVE_MAKEABLE=not NATIVE_MAKEABLE end) end
Professions.InitSlotsFilter=function(root) root:CreateButton('Slot') end
Professions.SetDefaultFilters=function() NATIVE_SKILL_UP=false;NATIVE_MAKEABLE=false;NATIVE_SEARCH='' end
Professions.IsUsingDefaultFilters=function() return not NATIVE_SKILL_UP and not NATIVE_MAKEABLE end
PROFESSIONS_CATEGORY_FAVORITE='Favorites'
MENU_FILTER_CALLBACKS={}
Menu={ModifyMenu=function(tag,callback) assert(tag=='MENU_PROFESSIONS_FILTER');MENU_FILTER_CALLBACKS[#MENU_FILTER_CALLBACKS+1]=callback end}

function NewFilterProfessionUI(infos,professionID,configure)
    FILTER_INFOS={};for _,info in ipairs(infos) do FILTER_INFOS[info.recipeID]=info end
    NATIVE_SEARCH,NATIVE_SKILL_UP,NATIVE_MAKEABLE='',false,false
    C_TradeSkillUI.GetFilteredRecipeIDs=function()
        local ids={}
        for id,info in pairs(FILTER_INFOS) do
            if info.name:lower():find(NATIVE_SEARCH:lower(),1,true) and
                (not NATIVE_SKILL_UP or info.skillUp) and (not NATIVE_MAKEABLE or info.makeable) then ids[#ids+1]=id end
        end
        table.sort(ids);return ids
    end
    C_TradeSkillUI.GetRecipeInfo=function(id) return FILTER_INFOS[id] end
    C_TradeSkillUI.IsRecipeInSkillLine=function(id,skill) return FILTER_INFOS[id].professionID==skill end
    C_TradeSkillUI.GetCategoryInfo=function(id) return {categoryID=id,name='Category '..id,uiOrder=id,parentCategoryID=id~=99 and 99 or nil} end
    C_TradeSkillUI.IsNPCCrafting=function() return false end
    C_TradeSkillUI.IsTradeSkillLinked=function() return false end
    C_TradeSkillUI.IsTradeSkillGuild=function() return false end
    C_TradeSkillUI.IsTradeSkillGuildMember=function() return false end
    C_TradeSkillUI.GetShowUnlearned=function() return true end
    C_TradeSkillUI.SetShowUnlearned=function() end
    local frame=NewProfessionUI({});local page=frame.CraftingPage;local list=page.RecipeList;local scroll=list.ScrollBox
    list.SearchBox=CreateFrame('EditBox',nil,list);list.SearchBox:SetPoint('TOPLEFT',13,-8);list.SearchBox:SetSize(205,20)
    list.FilterDropdown=CreateFrame('Button',nil,list);local dropdown=list.FilterDropdown
    dropdown:SetPoint('TOPLEFT',225,-8);dropdown:SetSize(70,22);dropdown:SetText('Filter')
    function dropdown:SetDefaultCallback(fn) self.defaultCallback=fn end
    function dropdown:SetUpdateCallback(fn) self.updateCallback=fn end
    function dropdown:SetIsDefaultCallback(fn) self.isDefaultCallback=fn end
    function dropdown:SetupMenu(fn) self.generator=fn end
    function dropdown:GenerateMenu()
        local root={entries={}}
        function root:SetTag(tag) self.tag=tag end
        function root:CreateCheckbox(label,checked,callback) self.entries[label]={checked=checked,callback=callback} end
        function root:CreateButton(label) self.entries[label]={} end
        self.generator(self,root)
        for _,callback in ipairs(MENU_FILTER_CALLBACKS) do callback(self,root) end
        return root
    end
    Professions.InitFilterMenu(dropdown)
    list.NoResultsText=FP.Label(list,'No recipes match.',40,-60,200)
    function list:ClearSelectedRecipe() self.cleared=true end
    function scroll:GetDataProvider() return self.provider end
    local pool={}
    function scroll:SetDataProvider(provider)
        self.provider=provider;self.rows={}
        for _,node in provider:Enumerate(nil,nil,TreeDataProviderConstants.ExcludeCollapsed) do
            local i=#self.rows+1;local row=pool[i]
            if not row then
                row=CreateFrame('Button',nil,self);row:SetSize(276,20)
                row.Label=FP.Label(row,'',21,-4,220);row.SkillUps=CreateFrame('Button',nil,row);row.LockedIcon=CreateFrame('Button',nil,row)
                function row:GetElementData() return self.node end
                pool[i]=row
            end
            row.node=node;row:Show();self.rows[i]=row
            local d=node:GetData();row.Label:SetText(d.recipeInfo and d.recipeInfo.name or d.categoryInfo and d.categoryInfo.name or '')
        end
        for i=#self.rows+1,#pool do pool[i]:Hide() end
        self:FullUpdate()
    end
    page.professionInfo={professionID=professionID or 165};page.collapses={}
    function page:ValidateControls() self.canCraft=self.SchematicForm:GetRecipeInfo()~=nil end
    function page:Init(info)
        self.initCalls=(self.initCalls or 0)+1;assert(self.initCalls<150,'recursive profession rebuild')
        self.professionInfo=info
        local provider=Professions.GenerateCraftingDataProvider(info.professionID,NATIVE_SEARCH~='',nil,self.collapses)
        scroll:SetDataProvider(provider);list.NoResultsText:SetShown(provider:IsEmpty())
        local selected=self.SchematicForm:GetRecipeInfo()
        if not selected then for _,node in provider:EnumerateEntireRange() do if node:GetData().recipeInfo then selected=node:GetData().recipeInfo;break end end end
        self.SchematicForm:Init(selected);self:ValidateControls()
    end
    if configure then configure(frame,page) end
    page:Init(page.professionInfo);FP.AttachProfessionUI()
    return frame
end
