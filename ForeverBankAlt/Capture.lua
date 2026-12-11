local _, B = ...
local num, text, value = B.number, B.text, B.value

function B.bagIDs()
    local ids = {0}
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for i=1,last do ids[#ids+1]=i end
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if reagent and reagent>last then ids[#ids+1]=reagent end
    local keyring = Enum and Enum.BagIndex and Enum.BagIndex.Keyring or KEYRING_CONTAINER
    if keyring and C_ActionBar and value(C_ActionBar.ShouldShowKeyring)==true then ids[#ids+1]=keyring end
    return ids
end

function B.containers(ids, bank)
    local s=B.newSnapshot()
    local api=C_Container or {}
    for _,bag in ipairs(ids) do
        local slots=num(value(api.GetContainerNumSlots or GetContainerNumSlots,bag))
        if not slots or slots>200 or slots~=math.floor(slots) or (bank and slots==0) then s.complete=false
        else
            for slot=1,slots do
                local r=B.read(api.GetContainerItemInfo or GetContainerItemInfo,bag,slot)
                if not r then s.complete=false
                elseif B.public(r[2])~=nil then
                    local info=B.table(r[2])
                    local id,link,count
                    if api.GetContainerItemInfo then
                        if info then id,link,count=info.itemID,info.hyperlink,info.stackCount end
                    else
                        count,link,id=r[3],r[8],r[11]
                    end
                    B.item(s,id,link,count,{place="Bag "..bag..", slot "..slot})
                elseif issecretvalue and issecretvalue(r[2]) then s.complete=false end
            end
        end
    end
    return s
end

function B.captureBags()
    if not B.current then return end
    local s=B.containers(B.bagIDs())
    B.save(B.current.locations,"bags",s,"Bags & keyring","bags")
    return s.complete
end

function B.captureEquipment()
    if not B.current then return end
    local s=B.newSnapshot()
    for slot=1,(INVSLOT_LAST_EQUIPPED or 19) do
        local r=B.read(GetInventoryItemID,"player",slot)
        if not r then s.complete=false
        else
            local id=num(r[2])
            if id then
                B.item(s,id,value(GetInventoryItemLink,"player",slot),value(GetInventoryItemCount,"player",slot),{place="Equipment slot "..slot})
            elseif B.public(r[2])~=nil or (issecretvalue and issecretvalue(r[2])) then s.complete=false end
        end
    end
    B.save(B.current.locations,"equipment",s,"Equipped","equipment")
    return s.complete
end

function B.captureBank()
    if not B.bankOpen or not B.current then return true end
    local api=C_Bank or {}
    local types=Enum and Enum.BankType
    local complete=true
    if types and api.FetchPurchasedBankTabIDs then
        for _,kind in ipairs({"Character","Account"}) do
            local bankType=types[kind]
            if bankType~=nil and value(api.CanViewBank,bankType)==true then
                local ids=B.table(value(api.FetchPurchasedBankTabIDs,bankType))
                local s=B.newSnapshot()
                if not ids then s.complete=false else
                    local safe={}
                    for _,id in ipairs(ids) do
                        if num(id) and id==math.floor(id) then safe[#safe+1]=id else s.complete=false end
                    end
                    if s.complete then s=B.containers(safe,true) end
                end
                if value(api.DoesBankTypeSupportMoneyTransfer,bankType)==true then
                    s.money=num(value(api.FetchDepositedMoney,bankType))
                    if s.money==nil then s.complete=false end
                end
                local account=kind=="Account"
                B.save(account and B.db.shared or B.current.locations,account and "account" or "bank",s,
                    account and "Account bank" or "Character bank",account and "account" or "bank")
                complete=complete and s.complete
            end
        end
    else
        local ids={BANK_CONTAINER or -1}
        local purchased=num(value(GetNumBankSlots))
        if purchased==nil then return false end
        for i=1,purchased do ids[#ids+1]=(NUM_BAG_SLOTS or 4)+i end
        local s=B.containers(ids)
        B.save(B.current.locations,"bank",s,"Character bank","bank")
        complete=s.complete
    end
    return complete
end

function B.captureMail()
    if not B.mailOpen or not B.mailReady or not B.current then return true end
    local s=B.newSnapshot()
    local r=B.read(GetInboxNumItems)
    local loaded,total=r and num(r[2]),r and num(r[3])
    s.money=0
    if not loaded or not total or loaded~=total or loaded>1000 then s.complete=false end
    if loaded and loaded<=1000 then
        for index=1,loaded do
            local h=B.read(GetInboxHeaderInfo,index)
            local money,cod,days,count=h and num(h[6]),h and num(h[7]),h and num(h[8]),h and num(h[9])
            if not h or not text(h[5]) or money==nil or cod==nil or days==nil then s.complete=false
            else
                s.money=s.money+money
                local found=0
                for slot=1,(ATTACHMENTS_MAX_RECEIVE or 16) do
                    local item=B.read(GetInboxItem,index,slot)
                    if not item then s.complete=false
                    elseif B.public(item[2])~=nil then
                        found=found+1
                        B.item(s,item[3],value(GetInboxItemLink,index,slot),item[5],
                            {place="Mail "..index.." from "..(text(h[4]) or "Unknown"),cod=cod>0 and cod or nil,
                             expires=time()+days*86400})
                    elseif issecretvalue and issecretvalue(item[2]) then s.complete=false end
                end
                if count and count~=found then s.complete=false end
            end
        end
    end
    B.save(B.current.locations,"mail",s,"Mailbox","mail")
    return s.complete
end

function B.guildMetadata()
    if not B.guildOpen or not B.current or not B.current.guild then return end
    local g=B.db.guilds[B.current.guild]
    local count=num(value(GetNumGuildBankTabs))
    if not g or not count or count>20 then return end
    for tab=1,count do
        local info=B.read(GetGuildBankTabInfo,tab)
        local name=info and text(info[2]) or ("Tab "..tab)
        local s=g.locations[tostring(tab)]
        if not s then s={items={},kind="guild",complete=false}; g.locations[tostring(tab)]=s end
        s.label="Guild bank · "..name
        if not info or B.public(info[4])~=true then s.warning="No current permission to view this tab"
        elseif not s.at then s.warning="Select this tab at the guild bank to record it" end
    end
    return g
end

function B.captureGuildMoney()
    local g=B.guildMetadata()
    if not g then return end
    local amount=num(value(GetGuildBankMoney))
    if amount~=nil then
        local s=B.newSnapshot(); s.money=amount
        B.save(g.locations,"gold",s,"Guild bank gold","guild")
    end
end

function B.captureGuild()
    local g=B.guildMetadata()
    if not g then return true end
    local tab=num(value(GetCurrentGuildBankTab))
    if not tab then return false end
    local info=B.read(GetGuildBankTabInfo,tab)
    if not info or B.public(info[4])~=true then return true end
    local s=B.newSnapshot()
    for slot=1,(MAX_GUILDBANK_SLOTS_PER_TAB or 98) do
        local r=B.read(GetGuildBankItemInfo,tab,slot)
        if not r then s.complete=false
        elseif B.public(r[2])~=nil then
            B.item(s,nil,value(GetGuildBankItemLink,tab,slot),r[3],{place="Guild tab "..tab..", slot "..slot})
        elseif issecretvalue and issecretvalue(r[2]) then s.complete=false end
    end
    B.save(g.locations,tostring(tab),s,"Guild bank · "..(text(info[2]) or ("Tab "..tab)),"guild")
    return s.complete
end

function B.captureAuctions()
    if not B.auctionOpen or not B.auctionReady or not B.current then return true end
    local api=C_AuctionHouse or {}
    local s=B.newSnapshot()
    local owned=B.table(value(api.GetOwnedAuctions))
    if value(api.HasFullOwnedAuctionResults)~=true or not owned then s.complete=false end
    if owned then
        for _,raw in ipairs(owned) do
            local auction=B.table(raw)
            local active=Enum and Enum.AuctionStatus and Enum.AuctionStatus.Active
            if not auction or active==nil or num(auction.status)==nil then s.complete=false
            elseif num(auction.status)==active then
                local key=B.table(auction.itemKey)
                B.item(s,key and key.itemID,auction.itemLink,auction.quantity,
                    {place="Auction "..(num(auction.auctionID) or "?"),expires=num(auction.timeLeftSeconds) and (time()+auction.timeLeftSeconds)})
            end
        end
    end
    B.save(B.current.locations,"auctions",s,"Owned auctions","auctions")
    return s.complete
end
