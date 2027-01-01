local name,A=...
A.name=name
local function tr(de,en) if GetLocale()=="deDE" then return de else return en end end
A.t=tr
-- FontString escapes a literal vertical bar with two pipes.
A.fieldSeparator="   ||   "
function A.entryRange(offset,perPage,matches,total,format)
    if not total or total==0 then return "" end
    local range=matches>0 and (format(offset+1).."-"..format(math.min(offset+perPage,matches))) or "0"
    local noun=total==1 and tr("Eintrag","entry") or tr("Einträge","entries")
    return range..tr(" von "," of ")..format(matches).." || "..format(total).." "..noun
end
function A.money(value)
    if value==nil then return "?" end
    local v=math.floor(math.abs(value)+.5)
    return (value<0 and "-" or "")..string.format("%dg %02ds %02dc",math.floor(v/10000),math.floor(v/100)%100,v%100)
end
function A.compactMoney(n,plus)
    if not n then return "—" end
    local v=math.floor(math.abs(n)+.5)
    local sign=n<0 and "-" or (plus and n>0 and "+" or "")
    local coins=C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString or GetCoinTextureString
    if coins then return sign..coins(v,11) end
    if v>=10000 then return sign..A.money(v) end
    if v>=100 then return sign..string.format("%ds %02dc",math.floor(v/100),v%100) end
    return sign..v.."c"
end
-- Only scalar wallet observations cross between loaded addons. Never store
-- another character's money in the active profile or the planner's budget.
local wallets=_G.ForeverSuiteWallets or {}
_G.ForeverSuiteWallets=wallets
wallets[name]=function(visit)
    local chars=A.characters or (A.saved and type(_G[A.saved])=="table" and _G[A.saved].characters)
    for guid,p in pairs(chars or {}) do
        if type(guid)=="string" and type(p)=="table" and not p.offline then
            local at=p.goldAt or p.updated
            local h=p.goldHistory
            local last=type(h)=="table" and h[#h]
            if type(last)=="table" and last.gold==p.gold and A.calc.int(last.at)
                and (not A.calc.int(at) or last.at>at) then at=last.at end
            visit(guid,p.name,p.realm,p.realmID,p.gold,at)
        end
    end
end
local function balances(p,details)
    if p~=A.live or p.offline then return p.gold,{} end
    local current=A.lastCharacter
    local seen={}
    for source,each in pairs(wallets) do
        each(function(guid,title,realm,realmID,gold,at)
            if guid==current or not A.calc.int(gold) then return end
            at=A.calc.int(at) and at or 0
            local old=seen[guid]
            if not old or at>old.at or at==old.at and source<old.source then
                seen[guid]={guid=guid,source=source,at=at,title=title,realm=realm,realmID=realmID,gold=gold}
            end
        end)
    end
    local total=A.calc.int(p.gold) and p.gold or nil
    local rows=details and {{guid=current,title=p.name,realm=p.realm,realmID=p.realmID,gold=total,at=p.goldAt,active=true}}
    for _,entry in pairs(seen) do
        total=(total or 0)+entry.gold
        if rows then rows[#rows+1]=entry end
    end
    return total,rows
end
function A.walletSummary(p)
    return balances(p,true)
end
function A.characterHeader(p)
    local total=balances(p)
    return (p.name or tr("Charakter","Character"))..A.fieldSeparator..tr("Stufe ","Level ")..(p.level or "?")
        ..A.fieldSeparator..tr("Guthaben","Balance").."   |cfffaf6ed"..A.compactMoney(total).."|r"
end
local function showBalances(owner,p)
    local total,rows=balances(p,true)
    if #rows==0 then return end
    local names={}
    for _,r in ipairs(rows) do
        if type(r.title)~="string" or r.title=="" then r.title=tr("Charakter","Character") end
        names[r.title]=(names[r.title] or 0)+1
    end
    for _,r in ipairs(rows) do
        if names[r.title]>1 then
            local realm=type(r.realm)=="string" and r.realm~="" and r.realm
                or A.calc.int(r.realmID) and "Realm "..r.realmID
            if realm then r.title=r.title.." - "..realm end
        end
    end
    table.sort(rows,function(a,b)
        if a.active~=b.active then return a.active==true end
        if a.gold~=b.gold then return a.gold>b.gold end
        return a.title<b.title
    end)
    local tip=GameTooltip
    tip:SetOwner(owner,"ANCHOR_NONE")
    tip:ClearAllPoints()
    tip:SetPoint("TOPLEFT",owner,"BOTTOMLEFT",0,-2)
    tip:SetText(tr("Gesamtguthaben","Total balance").."   "..A.compactMoney(total),1,.82,.35)
    for _,r in ipairs(rows) do
        tip:AddDoubleLine(r.title,A.compactMoney(r.gold),r.active and .35 or 1,1,r.active and .78 or 1,1,1,1)
    end
    if #rows>1 then
        tip:AddLine(tr("Zuletzt bekannte Stände der anderen Charaktere","Last known balances for other characters"),.7,.74,.8)
    end
    if owner.walletHint then tip:AddLine(owner.walletHint(),1,.82,.35) end
    tip:Show()
end
function A.bindBalance(ui,owner,hint)
    ui.identityButton=owner
    owner.walletHint=hint
    owner:SetScript("OnEnter",function(self)
        if A.p then showBalances(self,A.p) end
    end)
    local function leave(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    owner:SetScript("OnLeave",leave)
    owner:SetScript("OnHide",leave)
end
function A.updateBalance(ui,p)
    local owner=ui.identityButton
    ui.identity:SetText(A.characterHeader(p))
    local width=ui.identity:GetStringWidth()
    owner:SetWidth(width and width>0 and math.min(420,width+6) or 420)
    if GameTooltip:IsShown() and GameTooltip:IsOwned(owner) then showBalances(owner,p) end
end
function A.saveBalance(p,gold,at,exact)
    if not A.calc.int(gold) then return end
    if gold==0 and not exact and A.calc.int(p.gold) and p.gold>0 then return end
    local changed=p.gold~=gold
    p.gold,p.goldAt=gold,at
    if changed and p==A.p and A.window and A.window:IsShown() and A.controls.identityButton then
        A.updateBalance(A.controls,p)
    end
end
-- Shared errors describe the latest scan. Each scan recomputes them, so a
-- transient failure leaves the diagnostics. The build lock always wins.
local function apiFailure() return tr("API-Aufruf fehlgeschlagen","API call failed") end
local function buildLock() return tr("Clientbuild prüfen || Live gesperrt","Check build || live disabled") end
function A.call(f,...)
    if type(f)~="function" then return nil end
    local previous=A.readingAPI
    local function unwrap(ok,...)
        A.readingAPI=previous
        if ok then return ... end
        if A.err~=buildLock() then A.err=apiFailure() end
    end
    A.readingAPI=true
    return unwrap(pcall(f,...))
end
local call=A.call
local function read(fn,...)
    -- Optional probes can be absent or fail. Ignore synchronous list events.
    if type(fn)~="function" then return end
    local prev=A.readingAPI
    A.readingAPI=true
    local ok,v=pcall(fn,...)
    A.readingAPI=prev
    if ok then return v end
end
-- A blank display name is common on Forever. Keep the legacy trailing-pipe
-- key for its owner and separate other IDs that use the same AH profile.
-- Each addon registers only the fields in its own SavedVariables.
function A.setupScanRealms(scanField,historyField,ownerField,history,archive)
    function A.scanRealmKey(p,market)
        local k=market.."|"..p.realm
        if p.realm~="" then return k end
        local db=_G[A.saved]
        local owners=type(db)=="table" and db[ownerField]
        local owner=type(owners)=="table" and owners[k]
        if owner and owner~=p.realmID then return k.."#"..(p.realmID or "unknown") end
        return k
    end
    function A.bindScanRealm(p,creating)
        if not p or p~=A.live or p.realm~="" or not p.realmID or (not creating and p.marketInherited) then return end
        local market=p.market or (A.skillMarket and A.skillMarket(p))
        if not A.validMarket(p,market) then return end
        local db=_G[A.saved]
        local k=A.scanRealmKey(p,market)
        if k~=market.."|"..p.realm then return end
        if not creating and not (type(db[scanField])=="table" and db[scanField][k]
            or type(db[historyField])=="table" and db[historyField][k]) then return end
        if type(db[ownerField])~="table" then db[ownerField]={} end
        db[ownerField][k]=db[ownerField][k] or p.realmID
    end
    function A.migrateBlankScanRealm(p)
        local blank=A.copy(p)
        blank.realm,blank.marketRealm="",""
        local old,latest=A.savedAuctionSnapshot(blank),A.savedAuctionSnapshot(p)
        local source=history(blank)
        if not old and not source then return end
        -- An unconfirmed market has no named archive yet. Keep the blank
        -- archive intact instead of moving only the latest snapshot.
        local target=history(p,true)
        if not target then return end
        if old and (not latest or old.at>latest.at) then
            _G[A.saved][scanField][A.scanRealmKey(p,p.market)]=old
            old,latest=latest,old
        end
        -- Merge by observation time, never by item. Keep the named watchlist
        -- first and apply the usual history limits after combining the rows.
        local count=0
        for _ in pairs(target.tracked) do count=count+1 end
        if source then
            for id,entry in pairs(source.tracked) do
                if count>=100 then break end
                if not target.tracked[id] and type(entry)=="table" then
                    target.tracked[id]=A.copy(entry)
                    count=count+1
                end
            end
        end
        local at=latest and latest.at or time()+1
        local seen,rows={},{}
        local function add(r)
            if type(r)~="table" or not A.calc.int(r.at) or r.at>=at or seen[r.at]
                or type(r.prices)~="table" then return end
            seen[r.at]=true
            rows[#rows+1]={at=r.at,prices=r.onlyTracked and A.copy(r.prices) or r.prices,
                priced=r.priced,onlyTracked=r.onlyTracked}
        end
        add(old)
        for _,r in ipairs(target.scans) do add(r) end
        if source then for _,r in ipairs(source.scans) do add(r) end end
        table.sort(rows,function(a,b) return a.at<b.at end)
        target.scans=rows
        archive(p,nil,at)
    end
end
-- One list can omit a profession for a moment. Restore the newest archive
-- of that profession only on the same build and without a lower rank, since
-- learning a profession again starts over.
local function restoreProfession(p,id,now)
    for i=#p.history,1,-1 do
        local entry=p.history[i]
        if type(entry)=="table" and entry.id==id then
            local old=entry.prof
            if entry.build==nil or entry.build~=p.build or type(old)~="table" or type(entry.recipes)~="table"
                or not A.calc.int(old.skill) or not A.calc.int(now.skill) or now.skill<old.skill then return end
            for key,r in pairs(entry.recipes) do
                if p.recipes[key]==nil then p.recipes[key]=r end
            end
            if type(entry.scenarios)=="table" then
                p.scenarios=p.scenarios or {}
                for key,s in pairs(entry.scenarios) do
                    if p.scenarios[key]==nil then p.scenarios[key]=s end
                end
            end
            if entry.course~=nil and p.courses and p.courses[id]==nil then p.courses[id]=entry.course end
            if A.skillPlanner and entry.target~=nil then
                p.targets=p.targets or {}
                if p.targets[id]==nil then p.targets[id]=entry.target end
            end
            table.remove(p.history,i)
            return
        end
    end
end
local function current()
    local owned=A.err
    if owned==apiFailure() or owned==buildLock() or owned=="SavedVariables > 2" or owned=="GUID ?" then
        A.err=nil
    end
    local guid=call(UnitGUID,"player")
    if not guid then return end
    local db=_G[A.saved]
    if type(db)~="table" then db={} end
    if (db.version or 0)>2 then A.err="SavedVariables > 2" return end
    db.version=2
    db.characters=db.characters or {}
    _G[A.saved]=db
    local p=db.characters[guid] or {prices={},stock={},recipes={},professions={},history={}}
    db.characters[guid]=p
    A.characters=db.characters
    if not p.options then
        p.options={}
        p.market,p.fee=nil,nil
    end
    A.live=p
    if not A.p or not A.p.offline then A.p=p end
    p.name=call(UnitName,"player")
    -- Some Forever clients supply an empty name even after PLAYER_LOGIN.
    -- Keep a previously known name for this GUID through transient blanks.
    local realm=call(GetRealmName)
    local realmID=read(GetRealmID)
    if not A.calc.int(realmID) or realmID==0 then
        realmID=tonumber(guid:match("^Player%-(%d+)%-"))
    end
    local sameID=not realmID or not p.realmID or realmID==p.realmID
    if (realm==nil or realm=="") and p.realm and (p.realm~="" or realm==nil) and sameID then
        realm=p.realm
    end
    local resolving=p.realm=="" and type(realm)=="string" and realm~="" and sameID
    local matched=resolving and realmID and realmID>0 and p.realmID==realmID
    if p.market and p.marketRealm=="" and resolving then
        p.marketRealm=realm
    end
    p.realm=realm
    p.realmID=realmID and realmID>0 and realmID or nil
    local region=call(GetCurrentRegion)
    if region~=nil then p.region=region end
    local faction=call(UnitFactionGroup,"player")
    if faction~=nil then p.faction=faction end
    p.class=select(2,call(UnitClass,"player"))
    p.level=call(UnitLevel,"player")
    local gold=call(GetMoney)
    p.updated=time()
    if A.calc.int(gold) and (gold>0 or not A.calc.int(p.gold) or p.gold==0) then
        p.gold=gold
        p.goldAt=p.updated
    end
    local switched=A.lastCharacter~=guid
    if switched then p.verified=nil A.lastCharacter=guid A.state=nil end
    -- Check the client before the market. A locked client keeps every saved
    -- choice, and a flag left by an earlier session must not clear one.
    local ver,build,_,iface=call(GetBuildInfo)
    p.incompatible=(ver~="1.60.1" or iface~=16001)
    if p.incompatible then A.err=buildLock() end
    if not p.incompatible and p.market and not A.validMarket(p,p.market) then A.clearMarket(p) end
    if matched and not p.incompatible and build and build==p.build then
        if p.market and A.migrateBlankScanRealm then A.migrateBlankScanRealm(p) end
        if A.migrateBlankPriceRealm then A.migrateBlankPriceRealm(p) end
    end
    if not p.incompatible and build and build~=p.build then
        if next(p.recipes) then
            table.insert(p.history,{build=p.build,at=time(),recipes=p.recipes})
            while #p.history>5 do table.remove(p.history,1) end
            p.recipes={} p.scanned=nil
        end
        p.build=build p.scenarios={} p.courses={} p.training=nil p.resources={}
        if A.skillPlanner then p.targets=nil p.workshopRun=nil end
    end
    if p.incompatible then return p end
    if switched and build then A.restoreScanMarket(p) end
    if switched and p.market and A.bindScanRealm then A.bindScanRealm(p) end
    local found={}
    local full=true
    for _,index in pairs({call(GetProfessions)}) do
        local title,_,rank,cap,_,_,id,bonus=call(GetProfessionInfo,index)
        if A.calc.int(id) and id>0 and title and A.calc.int(rank) and A.calc.int(cap) and cap>0 then
            found[id]={name=title,skill=rank,cap=cap,bonus=bonus}
        else full=false end
    end
    if next(found) and full then
        for id,old in pairs(p.professions) do
            if not found[id] then
                local entry={at=time(),prof=old,recipes={},id=id,build=p.build}
                for key,r in pairs(p.recipes) do
                    if r.prof==id then entry.recipes[key]=r p.recipes[key]=nil end
                end
                if p.courses then entry.course=p.courses[id] p.courses[id]=nil end
                if A.skillPlanner and p.targets then entry.target=p.targets[id] p.targets[id]=nil end
                if A.skillPlanner and p.workshopRun and p.workshopRun.prof==id then p.workshopRun=nil end
                if p.scenarios then
                    entry.scenarios={}
                    for key in pairs(entry.recipes) do entry.scenarios[key]=p.scenarios[key] p.scenarios[key]=nil end
                end
                table.insert(p.history,entry)
                while #p.history>5 do table.remove(p.history,1) end
            end
        end
        for id,now in pairs(found) do
            if not p.professions[id] then restoreProfession(p,id,now) end
        end
        p.professions=found
    end
    p.unknown=not next(found) or not full
    if p.unknown and type(GetProfessions)=="function" then p.verified=nil end
    return p
end
local function readRecipe(t,id,pr)
    local info=call(t.GetRecipeInfo,id)
    if info and info.recipeID~=nil and info.recipeID~=id then return nil,true end
    if not info or info.learned==nil then return end
    local r={id=id,prof=pr,name=info.name or tostring(id),learned=info.learned,icon=info.icon,inputs={}}
    r.spell=id
    r.source=info.sourceType
    r.points=info.numSkillUps
    r.trivial=info.maxTrivialLevel
    r.canSkillUp=info.canSkillUp
    if A.skillPlanner then
        r.difficulty=info.relativeDifficulty
        -- Only this rank belongs to the plan. The next rank may be taught
        -- elsewhere, even if the profession UI offers it on the same page.
        local text=read(t.GetRecipeSourceText,id)
        if type(text)=="string" and text:find("%S") then
            r.sourceText,r.sourceLocale=text,GetLocale()
        end
    end
    r.required={}
    if info.disabled or info.craftable==false and (info.learned or not A.skillPlanner) then
        table.insert(r.required,info.disabledReason or tr("Gesperrt","Disabled"))
    end
    for _,req in ipairs(call(t.GetRecipeRequirements,id) or {}) do
        if not req.met then table.insert(r.required,req.name or "?") end
    end
    local cd,_,charges=call(t.GetRecipeCooldown,id)
    if cd and (charges or 0)<=0 then r.cooldown=cd end
    r.alternatives={}
    local s=call(t.GetRecipeSchematic,id,false)
    if s and s.recipeID~=nil and s.recipeID~=id then return nil,true end
    if not s then r.pending=true end
    if s then
        r.output=s.outputItemID
        r.min,r.max=s.quantityMin,s.quantityMax
        if r.min==r.max then r.yield=r.min end
        for _,slot in ipairs(s.reagentSlotSchematics or {}) do
            if slot.required~=false then
                local a=slot.reagents or {}
                local item=a[1] and a[1].itemID
                if not item or item<=0 or not slot.quantityRequired or slot.quantityRequired<=0 then
                    r.inputs={} r.incomplete=true break
                end
                if #a>1 then
                    r.alternatives[item]={}
                    for i=2,#a do
                        if a[i].itemID and a[i].itemID>0 then table.insert(r.alternatives[item],a[i].itemID) end
                    end
                end
                r.inputs[item]=(r.inputs[item] or 0)+slot.quantityRequired
            end
        end
    end
    return r
end
A.openHint=tr("Eigenes Berufsfenster öffnen, Filter prüfen","Open your profession window, check filters")
local function own(t)
    if call(t.IsTradeSkillReady)~=true or call(t.IsDataSourceChanging)~=false then return false end
    for _,check in ipairs({"IsTradeSkillLinked","IsTradeSkillGuild","IsTradeSkillGuildMember","IsNPCCrafting"}) do
        if call(t[check])~=false then return false end
    end
    return true
end
-- A dropped item callback must not block later scans indefinitely. Price
-- imports and bag observations share the same retry interval per item.
function A.requestItemData(id)
    local untilAt=A.requested[id]
    if type(untilAt)=="number" and time()<untilAt then return end
    A.requested[id]=time()+15
    call(C_Item and C_Item.RequestLoadItemDataByID,id)
end
local function observe(p,id)
    if not id or not C_Item then return end
    local qty=call(C_Item.GetItemCount,id,false)
    p.stock[id]=qty and qty>0 and qty or nil
    if A.bankOpen then
        local total=call(C_Item.GetItemCount,id,true,false,true)
        if total and qty then
            local banked=total-qty
            p.bank[id]=banked>0 and banked or nil
            p.bankTime=time()
        end
    end
    local title,_,_,_,_,_,_,_,_,icon,sell,_,_,bind=call(C_Item.GetItemInfo,id)
    if title then
        local old=A.items[id]
        if not old or old.title~=title or old.icon~=icon or old.bind~=bind or old.sell~=sell then
            A.items[id]={title=title,icon=icon,bind=bind,sell=sell}
            A.itemRevision=(A.itemRevision or 0)+1
        end
        A.requested[id]=nil
    else A.requestItemData(id) end
end
A.items={} A.requested={}
-- Bag slots distinguish bound copies. Character inventory is never pooled.
local function bags(p,items)
    local c=C_Container
    local maxBag=NUM_BAG_SLOTS
    if not c or not maxBag or not c.GetContainerNumSlots or not c.GetContainerItemInfo then return end
    local locked={}
    for bag=0,maxBag do
        for slot=1,(call(c.GetContainerNumSlots,bag) or 0) do
            local v=call(c.GetContainerItemInfo,bag,slot)
            if v and v.itemID then
                items[v.itemID]=true
                if v.isBound then locked[v.itemID]=true end
            end
        end
    end
    p.boundStock=locked
end
-- A book belongs to exactly one character and one data source. The manual
-- multi-profession scan uses the same checks and chunks as an ordinary scan.
local function readBook(p,expected,valid,done)
    local t=C_TradeSkillUI or {}
    A.state=A.openHint
    if not own(t) then done() return end
    local base=A.calc.copy(call(t.GetBaseProfessionInfo))
    local pr=base.parentProfessionID or base.professionID
    if expected and expected~=pr then done() return end
    if not A.calc.int(pr) or pr==0 or not A.calc.int(base.skillLevel)
        or not A.calc.int(base.maxSkillLevel) or base.maxSkillLevel==0 then done() return end
    local ids=pr and call(t.GetFilteredRecipeIDs)
    if type(ids)~="table" then done() return end
    if expected and #ids==0 then done(pr,0,0,0) return end
    local pos,batch=1,{}
    -- A skill gain or tier change may not change sourceCounter. A mixed
    -- batch cannot reliably describe recipe colours at either rank.
    local function sameBook()
        local now=own(t) and call(t.GetBaseProfessionInfo)
        return now and (now.parentProfessionID or now.professionID)==pr
            and now.sourceCounter==base.sourceCounter and now.skillLevel==base.skillLevel
            and now.maxSkillLevel==base.maxSkillLevel and now.skillModifier==base.skillModifier
    end
    local function chunk()
        if not valid() then return end
        if not sameBook() then done() return end
        for i=pos,math.min(pos+14,#ids) do
            local id=ids[i]
            if type(t.IsRecipeInSkillLine)~="function" or call(t.IsRecipeInSkillLine,id,pr) then
                local recipe,mismatch=readRecipe(t,id,pr)
                if mismatch then done() return end
                batch[id]=recipe
            end
        end
        pos=pos+15
        if pos<=#ids then C_Timer.After(0,chunk) return end
        if not valid() then return end
        if not sameBook() then done() return end
        local pending,seen=0,0
        local scanned=time()
        for id,r in pairs(batch) do
            seen=seen+1
            if A.ownInventory then r.seenAt=scanned end
            if A.skillPlanner then
                -- The cap tells apart a recipe blocked by the profession cap
                -- from a gray one, also after training without a new scan.
                r.observedSkill,r.observedCap=base.skillLevel,base.maxSkillLevel
                r.seenAt=scanned
                -- A yellow boundary is observed only at a one-rank transition.
                -- A filtered list or a jump of several ranks cannot establish it.
                local previous=p.recipes[id]
                if previous and previous.prof==pr then
                    if not r.sourceText and previous.sourceLocale==GetLocale() then
                        r.sourceText,r.sourceLocale=previous.sourceText,previous.sourceLocale
                    end
                    if r.source==nil then r.source=previous.source end
                end
                if previous and previous.prof==pr and previous.trivial==r.trivial and r.observedSkill
                    and (r.difficulty==1 or r.difficulty==2) then
                    r.observedYellow=previous.observedYellow
                    if previous.difficulty==0 and previous.observedSkill==r.observedSkill-1 then
                        r.observedYellow=r.observedSkill
                    end
                end
            end
            if r.pending then
                pending=pending+1
                local old=p.recipes[id]
                if old and r.prof==old.prof then
                    for _,key in ipairs({"inputs","alternatives","min","max","output","yield"}) do r[key]=old[key] end
                end
                r.incomplete=true
            end
            p.recipes[id]=r
        end
        p.professions[pr]={name=base.professionName or tostring(pr),skill=base.skillLevel,cap=base.maxSkillLevel,bonus=base.skillModifier}
        p.scanned=scanned
        p.verified=pr
        A.state=tr("Sichtbare Liste, Vollständigkeit unbekannt","Visible list, completeness unknown").." ("..#ids..")"
        if pending>0 then A.state=A.state..tr(" || Schema ausstehend "," || pending schematic ")..pending end
        done(pr,seen,pending,#ids)
    end
    chunk()
end
local scanID=0
local creditVisibleBook
function A.scan(read,background,collect)
    if A.professionScan then return end
    local p=current()
    if not p then
        A.err=A.err or "GUID ?"
        if A.onScanReady then A.onScanReady(nil,background) end
        return
    end
    local function complete()
        if A.afterScan then A.afterScan(p) end
        if A.onScanReady then A.onScanReady(p,background)
        elseif A.refresh then A.refresh() end
    end
    if p.incompatible then complete() return end
    p.bank=p.bank or {}
    scanID=scanID+1
    local generation=scanID
    local function finish()
        local items={}
        bags(p,items)
        for id in pairs(p.stock) do items[id]=true end
        if not A.readOnlyPrices then
            for id in pairs(p.tiers or {}) do items[id]=true end
            for id in pairs(p.prices) do items[id]=true end
        end
        for id in pairs(p.watch or {}) do items[id]=true end
        if A.wantsPage and A.wantsPage() then A.pageItems(p,items) end
        if A.addItems then A.addItems(p,items) end
        for _,r in pairs(p.recipes) do
            for id in pairs(r.inputs) do items[id]=true end
            for _,alts in pairs(r.alternatives or {}) do
                for _,id in ipairs(alts) do items[id]=true end
            end
            if r.output then items[r.output]=true end
        end
        local id
        local function chunk()
            if generation~=scanID then return end
            for i=1,25 do
                id=next(items,id)
                if not id then
                    complete()
                    return
                end
                observe(p,id)
            end
            C_Timer.After(0,chunk)
        end
        chunk()
    end
    if collect then collect(p,readBook,finish)
    elseif read then
        local queue=A.professionQueue
        readBook(p,nil,function() return scanID==generation end,function(pr,n,pending,total)
            if queue and queue==A.professionQueue and scanID==generation
                and pr and n>0 and pending==0 and n==total then
                creditVisibleBook(queue,p,pr,n)
            end
            finish()
        end)
    else finish() end
end
function A.age(stamp) return stamp and (time()-stamp).."s" or "?" end
function A.diagnostic()
    local ver,build,_,iface=call(GetBuildInfo)
    local p=A.p or {recipes={}}
    local n=0
    for _,r in pairs(p.recipes) do if r.learned then n=n+1 end end
    local parts={A.skillPlanner and A.displayName or name,ver or "?",build or "?",iface or "?",A.state or A.openHint,
        "prof="..(p.unknown and "?" or "ok"),"at="..(A.dataTime(p) or "?"),
        "scan="..A.age(p.scanned),"learned="..n,"price="..(A.priceStatus(p)),
        "age="..A.age(A.dataTime(p)),"error="..(A.err or "-")}
    local addonVersion=read(C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata,name,"Version")
    if type(addonVersion)=="string" then parts[#parts+1]="addon="..addonVersion end
    if A.priceDiagnostic then parts[#parts+1]=A.priceDiagnostic(p) end
    parts[#parts+1]="OpenTradeSkill"..(type((C_TradeSkillUI or {}).OpenTradeSkill)=="function" and "+" or "-")
    if A.skillPlanner then
        local report=A.report
        if report and report.out and report.catalog then
            parts[#parts+1]="catalog="..report.catalog.." path="..(report.out.skill or "?").."/"..(report.target or "?")
                .." stop="..(report.stop or "-")
        end
        parts[#parts+1]="GetRecipeSourceText"..(type((C_TradeSkillUI or {}).GetRecipeSourceText)=="function" and "+" or "-")
    end
    for _,key in ipairs({"GetBaseProfessionInfo","GetFilteredRecipeIDs","GetRecipeInfo","GetRecipeSchematic","IsTradeSkillReady","IsTradeSkillLinked","IsDataSourceChanging","GetRecipeRequirements","GetRecipeCooldown"}) do
        parts[#parts+1]=key..(type((C_TradeSkillUI or {})[key])=="function" and "+" or "-")
    end
    for _,key in ipairs({"C_Item","C_Container","C_AuctionHouse","GetProfessions","GetProfessionInfo"}) do
        parts[#parts+1]=key..(_G[key] and "+" or "-")
    end
    local methods={C_Item={"GetItemCount","GetItemInfo","RequestLoadItemDataByID"},
        C_Container={"GetContainerNumSlots","GetContainerItemInfo"},C_AuctionHouse={"GetOwnedAuctions"}}
    for _,api in ipairs({"C_Item","C_Container","C_AuctionHouse"}) do
        for _,k in ipairs(methods[api]) do
            parts[#parts+1]=k..(type((_G[api] or {})[k])=="function" and "+" or "-")
        end
    end
    return table.concat(parts," ")
end

local function shown(page)
    return page and type(page)~="function" and page.IsShown and page:IsShown()
end
local function inCombat()
    return InCombatLockdown and InCombatLockdown()
end
function A.openProfessionID()
    local frame,t=ProfessionsFrame,C_TradeSkillUI
    if not shown(frame) or shown(frame.BookPage) or not shown(frame.CraftingPage) or not t or not own(t) then return end
    local base=read(t.GetBaseProfessionInfo)
    if not base or (base.maxSkillLevel or 0)<=0 then return end
    local prof=base.parentProfessionID or base.professionID
    if prof and prof>0 then return prof end
end

-- Only a physical click opens another book. Timers read the matching list
-- after the client has finished changing its data source.
local gatheringOnly={[182]=true,[356]=true,[393]=true}
local function paintScan()
    if A.paintProfessionScan then A.paintProfessionScan() end
end
local function roster(p,preferred)
    local ids={}
    local current=A.openProfessionID()
    if preferred==current or not p.professions[preferred] or gatheringOnly[preferred] then preferred=nil end
    if preferred then ids[1]=preferred end
    for _,id in ipairs(A.calc.keys(p.professions)) do
        if id~=preferred and id~=current and not gatheringOnly[id] then ids[#ids+1]=id end
    end
    if p.professions[current] and not gatheringOnly[current] then ids[#ids+1]=current end
    return ids
end
function A.professionScanDisplay()
    local job=A.professionQueue
    if not job then return tr("Berufe scannen","Scan Professions"),"",false end
    local progress=job.index.."/"..#job.ids
    if A.professionScan then return tr("Abbrechen ","Cancel ")..progress,job.title,false end
    local pr=job.p.professions[job.ids[job.index]]
    return tr("Weiter ","Next ")..progress,pr and pr.name or "",false
end
local function professionCount(selected)
    local p=A.p
    if not p or gatheringOnly[selected] then return "" end
    local count=0
    for _,r in pairs(p.recipes or {}) do
        if not selected or r.prof==selected then count=count+1 end
    end
    return count>0 and tr("Rezepte ","Recipes ")..count or tr("Nicht gescannt","Not scanned")
end
function A.professionScanTip(selected)
    local job=A.professionQueue
    local hint=tr("Ein Klick pro Beruf. Liest die sichtbaren Rezepte und lässt die Route unverändert.",
        "One click per profession. Reads visible recipes and keeps your route.")
    if not A.skillPlanner then
        hint=tr("Ein Klick pro Beruf. Liest die sichtbaren Rezepte.","One click per profession. Reads visible recipes.")
    end
    if type((C_TradeSkillUI or {}).OpenTradeSkill)~="function" then
        hint=tr("Liest die sichtbaren Rezepte des offenen Berufs. Öffne jeden Beruf einzeln.",
            "Reads visible recipes for the open profession. Open each profession manually.")
    elseif A.professionScan then
        hint=tr("Scan abbrechen","Cancel scan")
    elseif job then
        local pr=job.p.professions[job.ids[job.index]]
        hint=tr("Weiter mit ","Next up   ")..(pr and pr.name or "?")
            ..tr("\nRechtsklick zum Abbrechen.","\nRight-click to cancel.")
    end
    local count=professionCount(selected)
    return hint..(count~="" and "\n"..count or "")..(A.scanDetails and "\n\n"..A.scanDetails or "")
end
local function summarize(job,cancelled)
    local text=job.books.."/"..#job.ids..A.fieldSeparator..tr("Rezepte ","Recipes ")..job.count
    if cancelled then text=tr("Scan abgebrochen","Scan cancelled")
    elseif job.p.unknown then text=tr("Beruf manuell öffnen","Open profession manually")
    elseif #job.ids==0 then text=tr("Keine Rezeptberufe","No crafting professions") end
    A.state=text
    A.scanDetails=text..(#job.lines>0 and "\n"..table.concat(job.lines,"\n") or "")
end
local function recordBook(job,label,n,complete)
    if complete then job.books=job.books+1 end
    job.count=job.count+(n or 0)
    if label then job.lines[#job.lines+1]=job.title..A.fieldSeparator..label end
    job.index=job.index+1
    A.professionScan,job.finish=nil,nil
    if job.index>#job.ids or job.p.unknown then A.professionQueue=nil end
    summarize(job,false)
    paintScan()
end
-- The native UI or the other addon can already have opened a queued book.
-- Credit a completed read once, keeping the order of the remaining books.
creditVisibleBook=function(job,p,id,n)
    if A.professionScan or p~=job.p or A.p~=p or job.build~=p.build or p.unknown
        or A.lastCharacter~=read(UnitGUID,"player") or not A.window or not A.window:IsShown()
        or inCombat() or A.openProfessionID()~=id then return end
    for pos=job.index,#job.ids do
        if job.ids[pos]==id then
            table.remove(job.ids,pos)
            table.insert(job.ids,job.index,id)
            job.title=p.professions[id].name
            recordBook(job,tostring(n),n,true)
            return
        end
    end
end
function A.stopProfessionScan()
    local job=A.professionQueue
    if not job then return end
    A.professionScan,A.professionQueue=nil,nil
    summarize(job,true)
    paintScan()
    if job.finish then job.finish() end
end
function A.scanProfessions(preferred)
    if A.professionScan then A.stopProfessionScan() return end
    local t=C_TradeSkillUI or {}
    if type(t.OpenTradeSkill)~="function" then
        A.stopProfessionScan()
        A.scanDetails=nil
        A.scan(true,"professions")
        return
    end
    A.scan(false,"professions",function(p,readList,finish)
        local job=A.professionQueue
        if not job or job.p~=p or job.build~=p.build then
            job={p=p,build=p.build,ids=roster(p,preferred),index=1,lines={},books=0,count=0}
            A.professionQueue=job
            A.scanDetails=nil
        end
        -- A fresh token invalidates every pending callback from another click.
        local token={}
        A.professionScan=token
        job.finish=finish
        local id=job.ids[job.index]
        local pr=id and p.professions[id]
        job.title=pr and pr.name or "?"
        local function valid()
            if A.professionScan~=token then return false end
            if A.p~=p or A.lastCharacter~=read(UnitGUID,"player") or not A.window or not A.window:IsShown()
                or inCombat() or read(UnitCastingInfo,"player") or read(UnitChannelInfo,"player")
                or (read(t.GetRemainingRecasts) or 0)>0 then
                A.stopProfessionScan()
                return false
            end
            return true
        end
        local function record(label,n,complete)
            if A.professionScan~=token then return end
            recordBook(job,label,n,complete)
            finish()
        end
        if not valid() then return end
        if p.unknown then
            readList(p,nil,valid,function() record() end)
            return
        end
        if not id then record() return end
        if not pr then A.stopProfessionScan() return end
        paintScan()
        if A.openProfessionID()~=id then
            local ok,opened=pcall(t.OpenTradeSkill,id)
            if not ok or opened==false then
                record(tr("Manuell öffnen","Open manually"))
                return
            end
        end
        local tries,partial=0,0
        local function check()
            if not valid() then return end
            tries=tries+1
            readList(p,id,valid,function(actual,n,pending,total)
                if not valid() then return end
                if actual and n>0 then
                    local complete=pending==0 and n==total
                    partial=partial+1
                    if not complete and partial<3 then C_Timer.After(.25,check) return end
                    record(n..(complete and "" or tr(" (teilweise)"," (partial)")),n,complete)
                elseif tries<30 then C_Timer.After(.1,check)
                else record(tr("Liste und Filter prüfen","Check list and filters")) end
            end)
        end
        C_Timer.After(.1,check)
    end)
end

-- Only the angle is saved, so changes in minimap size or scale are harmless.
local function positionMarker(button,angle)
    if type(angle)~="number" or not (angle>=0 and angle<360) then angle=A.minimapConfig.angle end
    local x,y=math.cos(math.rad(angle)),math.sin(math.rad(angle))
    if type(GetMinimapShape)=="function" and GetMinimapShape()=="SQUARE" then
        local side=math.max(math.abs(x),math.abs(y))
        x,y=x/side,y/side
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER",Minimap,"CENTER",x*(Minimap:GetWidth()/2+5),y*(Minimap:GetHeight()/2+5))
end
local function minimapButton()
    local b=CreateFrame("Button",nil,Minimap)
    local style=A.minimapConfig
    b:SetSize(31,31)
    b:SetFrameLevel((Minimap:GetFrameLevel() or 0)+8)
    b:EnableMouse(true)
    b:RegisterForClicks("LeftButtonUp","RightButtonUp")
    b:RegisterForDrag("LeftButton")
    -- The tracking ring occupies the top-left portion of a padded texture.
    -- Only its circular centre and the item icon are visible.
    local icon=b:CreateTexture(nil,"ARTWORK")
    icon:SetSize(22,22)
    icon:SetPoint("CENTER")
    icon:SetTexture(style.icon)
    icon:SetTexCoord(.0625,.9375,.0625,.9375)
    local mask=b.CreateMaskTexture and b:CreateMaskTexture()
    if mask and icon.AddMaskTexture then
        mask:SetAllPoints(icon)
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
        icon:AddMaskTexture(mask)
    else
        icon:SetSize(17,17)
    end
    local ring=b:CreateTexture(nil,"OVERLAY")
    ring:SetPoint("TOPLEFT")
    ring:SetSize(50,50)
    ring:SetTexture(136430) -- MiniMap-TrackingBorder
    b:SetHighlightTexture(136477,"ADD") -- UI-Minimap-ZoomButton-Highlight
    local owner,dragged
    b:SetScript("OnEnter",function(self)
        if owner then return end
        GameTooltip:SetOwner(self,"ANCHOR_LEFT")
        GameTooltip:SetText(style.title,1,.84,.48)
        GameTooltip:AddLine(A.t("Linksklick zum Öffnen oder Schließen","Left-click to open or close"),1,1,1)
        GameTooltip:AddLine(style.hint,1,1,1)
        GameTooltip:AddLine(A.t("Ziehen zum Verschieben","Drag to reposition"),.7,.76,.84)
        GameTooltip:Show()
    end)
    local function leave(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    b:SetScript("OnLeave",leave)
    b:SetScript("OnMouseDown",function() dragged=false end)
    b:SetScript("OnClick",function(self,key)
        if dragged then return end
        leave(self)
        if key=="LeftButton" then A.command("")
        elseif key=="RightButton" then A.command(style.right) end
    end)
    local function follow(self)
        if not owner or A.live~=owner or not Minimap then return end
        local cx,cy=Minimap:GetCenter()
        local scale=Minimap:GetEffectiveScale()
        if not cx or not cy or not scale or scale<=0 then return end
        local x,y=GetCursorPosition()
        x,y=x/scale-cx,y/scale-cy
        if x==0 and y==0 then return end
        owner.minimapAngle=math.deg(math.atan2(y,x))%360
        positionMarker(self,owner.minimapAngle)
    end
    b:SetScript("OnDragStart",function(self)
        if not A.live or not GetCursorPosition then return end
        owner,dragged=A.live,true
        leave(self)
        self:SetScript("OnUpdate",follow)
        follow(self)
    end)
    local function stop(self)
        owner=nil
        self:SetScript("OnUpdate",nil)
    end
    b:SetScript("OnDragStop",function(self) follow(self) stop(self) end)
    b:SetScript("OnHide",function(self) stop(self) leave(self) end)
    return b
end
-- The client's addon menu stays usable even with the draggable button hidden.
local registered,waiting
local function registerMenuEntry()
    if registered then return end
    local menu,style=AddonCompartmentFrame,A.minimapConfig
    if menu and type(menu.RegisterAddon)=="function" and style then
        menu:RegisterAddon({
            text=style.title,icon=style.icon,notCheckable=true,
            func=function(_,input)
                local key=type(input)=="table" and input.buttonName or input
                A.command(key=="RightButton" and "settings" or "")
            end,
        })
        registered=true
        if waiting then waiting:UnregisterAllEvents() end
    elseif not waiting then
        waiting=CreateFrame("Frame")
        waiting:RegisterEvent("ADDON_LOADED")
        waiting:RegisterEvent("PLAYER_ENTERING_WORLD")
        waiting:SetScript("OnEvent",registerMenuEntry)
    end
end
function A.updateMinimap()
    registerMenuEntry()
    if not Minimap or not A.live or A.live.minimapHidden then
        if A.minimap then A.minimap:Hide() end
        return
    end
    A.minimap=A.minimap or minimapButton()
    positionMarker(A.minimap,A.live.minimapAngle)
    A.minimap:Show()
end

-- Only presentation is shared across loaded copies. No character data,
-- auction requests or prices cross the two addon namespaces.
local function front(stack,window)
    if stack.active==window then return end
    if stack.active then stack.active:SetFrameStrata("HIGH") end
    stack.active=window
    if window then window:SetFrameStrata("DIALOG") end
end
local function stackForWindows()
    local stack=_G.ForeverSuiteWindowStack
    if stack then return stack end
    stack={roots={},events=CreateFrame("Frame")}
    _G.ForeverSuiteWindowStack=stack
    -- Buttons, edit boxes and rows can consume the click before the window
    -- receives its own OnMouseDown. Walk only the actual focus ancestry.
    stack.events:RegisterEvent("GLOBAL_MOUSE_DOWN")
    stack.events:SetScript("OnEvent",function()
        local node
        if GetMouseFoci then
            local focus=GetMouseFoci()
            node=focus and focus[1]
        elseif GetMouseFocus then node=GetMouseFocus() end
        while node and node~=UIParent do
            if stack.roots[node] then front(stack,node) return end
            if not node.GetParent or node.IsForbidden and node:IsForbidden() then return end
            node=node:GetParent()
        end
    end)
    return stack
end
function A.setupSuiteWindow(f)
    local stack=stackForWindows()
    stack.roots[f]=true
    f:SetToplevel(true)
    f:SetFrameStrata("HIGH")
    local function focus() front(stack,f) end
    if f:GetScript("OnMouseDown") then f:HookScript("OnMouseDown",focus)
    else f:SetScript("OnMouseDown",focus) end
end
function A.showSuiteWindow(f)
    front(stackForWindows(),f)
    f:Show()
end
function A.releaseSuiteWindow(f)
    local stack=stackForWindows()
    if stack.active~=f then return end
    for other in pairs(stack.roots) do
        if other~=f and other:IsShown() then front(stack,other) return end
    end
    front(stack,nil)
end

-- The native template adds its button to parent.Tabs on load. A private
-- parent keeps the actual Buy, Sell and Auctions buttons untouched.
local function nativeAuctionTab(frame,title)
    if not (PanelTemplates_TabResize and PanelTemplates_SelectTab and PanelTemplates_DeselectTab) then return end
    local host=CreateFrame("Frame",nil,frame)
    host:SetSize(1,1)
    host.tabPadding,host.minTabWidth=20,70
    local ok,b=pcall(CreateFrame,"Button",nil,host,"AuctionHouseFrameTabTemplate")
    if not ok or not b or not b.Text or type(b.Text)=="function" then host:Hide() return end
    b:SetPoint("BOTTOMRIGHT",host,"BOTTOMRIGHT")
    b.label=b.Text
    b:SetText(title)
    if not pcall(PanelTemplates_TabResize,b,20,nil,70) or not pcall(PanelTemplates_DeselectTab,b) then
        host:Hide()
        return
    end
    local selected=false
    local function paint(active)
        if selected==active then return end
        selected=active
        if active then
            PanelTemplates_SelectTab(b)
            b:Enable() -- A second click returns to the current auction.
        else PanelTemplates_DeselectTab(b) end
    end
    return b,host,paint
end
local function plainAuctionTab(frame,title)
    local b=CreateFrame("Button",nil,frame)
    local w=math.max(86,#title*8+23)
    b:SetSize(w,31)
    local function layer(inset,y,width,height,edge)
        local tex=b:CreateTexture(nil,edge and "BACKGROUND" or "BORDER")
        tex:SetPoint("TOPLEFT",b,"TOPLEFT",inset,-y)
        tex:SetSize(width,height)
        tex:SetColorTexture(.71,.55,.32,1)
        return tex
    end
    layer(0,0,w,26,true) layer(2,26,w-4,3,true) layer(5,29,w-10,2,true)
    local faces={layer(1,1,w-2,24),layer(3,25,w-6,3),layer(6,28,w-12,2)}
    b.label=b:CreateFontString(nil,"OVERLAY","GameFontNormal")
    b.label:SetAllPoints(b)
    b.label:SetJustifyH("CENTER")
    b.label:SetText(title)
    local function paint(active,hover)
        for _,t in ipairs(faces) do
            if hover then t:SetColorTexture(.22,.24,.27,1)
            elseif active then t:SetColorTexture(.26,.21,.15,1)
            else t:SetColorTexture(.095,.11,.13,1) end
        end
        if active then b.label:SetTextColor(1,1,1) else b.label:SetTextColor(1,.82,0) end
    end
    paint(false)
    return b,b,paint
end
function A.createAuctionTab(frame,title,slot,close)
    local strip=_G.ForeverSuiteAuctionTabs
    if not strip or strip.frame~=frame then
        strip={frame=frame}
        _G.ForeverSuiteAuctionTabs=strip
    end
    local b,host,paint=nativeAuctionTab(frame,title)
    if not b then b,host,paint=plainAuctionTab(frame,title) end
    local entry={button=b,host=host,close=close}
    strip[slot]=entry
    -- Use the actual edge of the neighbouring tab, including its text width.
    local previous
    for i=1,2 do
        local tab=strip[i]
        if tab then
            tab.host:ClearAllPoints()
            if previous then tab.host:SetPoint("BOTTOMRIGHT",previous,"BOTTOMLEFT",-1,0)
            else tab.host:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",-16,-28) end
            previous=tab.button
        end
    end
    function b:Paint(active,hover)
        if active and strip.active~=entry then
            local old=strip.active
            strip.active=entry
            if old then old.close() end
        elseif not active and strip.active==entry then strip.active=nil end
        paint(active,hover)
    end
    b:RegisterForClicks("LeftButtonUp")
    return b
end

function A.marketLabel(key)
    local region,rule,house=(key or ""):match("^%a+:(%a+):(%a+):(%a+):")
    if not region then return tr("Markt einrichten","Set up market") end
    local labels={normal="Normal",pvp="PvP",rp="RP",rppvp="RP-PvP",hardcore="Hardcore",
        horde="Horde",alliance=tr("Allianz","Alliance")}
    return region:upper().."  /  "..(labels[rule] or rule).."  /  "..(labels[house] or house)
end

-- Both standalone addons render price observations using the same plot.
-- The caller supplies its skin and money formatting. The graph holds no
-- reference to another addon, only its own current table row and series.
function A.chartKit(S,c,fmtMoney,pct,signed,stamp)
    local min,max,floor=math.min,math.max,math.floor
    local function move(widget,parent,x,y,w,h)
        widget:ClearAllPoints()
        S.place(widget,parent,x,y,w,h)
    end
    local function show(widget,on)
        if on then widget:Show() else widget:Hide() end
    end
    local function ft(label,str,tint)
        label:SetText(str or "")
        if tint then label:SetTextColor(unpack(tint)) end
    end
    local function painter(g)
        for _,tex in ipairs(g.pool) do tex:Hide() end
        g.marker:Hide()
        g.hoverIndex=nil
        local used=0
        return function(x,top,w,h,color)
            used=used+1
            if not g.pool[used] then g.pool[used]=g.canvas:CreateTexture(nil,"ARTWORK") end
            local t=g.pool[used]
            move(t,g.canvas,x,top,w,h)
            S.paint(t,color) t:Show()
        end
    end
    -- Keep the journal's continuous timeline. Price points and their hover
    -- markers snap to the very same 100 intervals, even when the axis moves.
    local function timeX(g,at)
        local ratio=max(0,at-g.start)/max(1,g.finish-g.start)
        if g.isPrice then ratio=floor(ratio*100+.5)/100 end
        return g.plotWidth*ratio
    end
    local function plotArea(g,panel)
        S.fill(panel,14,39,733,1,c.line)
        g.empty=S.text(panel,63,50,635,106,"",c.muted,14,"CENTER")
        g.plot=S.frame(panel,12,43,737,123)
        g.plotWidth=600
        g.canvas=S.frame(g.plot,128,0,g.plotWidth,101)
        g.fill=S.rgb("EBC078",.15)
        g.grid={}
        for i,top in ipairs({8,50,92}) do
            g.grid[i]=S.fill(g.canvas,0,top,g.plotWidth,1,c.rule,"BACKGROUND")
        end
        g.high=S.text(g.plot,0,0,114,18,"",c.muted,12,"RIGHT")
        g.low=S.text(g.plot,0,83,114,18,"",c.muted,12,"RIGHT")
        g.from=S.text(g.plot,128,103,170,18,"",c.dim,12)
        g.middle=S.text(g.plot,343,103,170,18,"",c.dim,12,"CENTER")
        g.to=S.text(g.plot,558,103,170,18,"",c.dim,12,"RIGHT")
        g.marker=S.fill(g.canvas,0,3,1,95,c.text,"OVERLAY")
        g.canvas:EnableMouse(true)
        local function hoverUpdate(canvas)
            if not g.history[g.first] or not GetCursorPosition then return end
            local scale,left=canvas:GetEffectiveScale(),canvas:GetLeft()
            if not scale or scale<=0 or not left or g.plotWidth<=0 then return end
            local x=min(g.plotWidth,max(0,GetCursorPosition()/scale-left))
            local at=g.start+(g.finish-g.start)*x/g.plotWidth
            local lo,hi=g.first,#g.history
            while lo<hi do
                local mid=floor((lo+hi+1)/2)
                if g.history[mid].at<=at then lo=mid else hi=mid-1 end
            end
            if g.isPrice and g.history[lo+1] and g.history[lo+1].at-at<at-g.history[lo].at then lo=lo+1 end
            if lo~=g.hoverIndex then
                local point=g.history[lo]
                g.hoverIndex=lo
                move(g.marker,canvas,timeX(g,point.at),3,1,95)
                g.marker:Show()
                local amount=g.isPrice and (point.price and fmtMoney(point.price) or tr("Kein Sofortpreis","No buyout"))
                    or fmtMoney(point.gold)
                S.hover(canvas,stamp(point.at)..A.fieldSeparator..amount)
            end
        end
        g.canvas:SetScript("OnEnter",function(self)
            self:SetScript("OnUpdate",hoverUpdate)
        end)
        local function leave(canvas)
            canvas:SetScript("OnUpdate",nil)
            g.marker:Hide() g.hoverIndex=nil
            if GameTooltip:IsOwned(canvas) or not g.isPrice then GameTooltip:Hide() end
        end
        g.canvas:SetScript("OnLeave",leave)
        g.canvas:SetScript("OnHide",leave)
    end
    -- Measure the labels with space for all three coin textures before
    -- shrinking the axis. The right edge stays fixed at 728.
    local function priceLayout(g)
        local function measure(label)
            label:SetWidth(180)
            local w=label:GetStringWidth()
            return w and w>0 and math.ceil(w)+4 or 114
        end
        local labelWidth=min(180,max(30,measure(g.high),measure(g.low)))
        g.high:SetWidth(labelWidth)
        g.low:SetWidth(labelWidth)
        g.flat:SetWidth(labelWidth)
        local left=labelWidth+14
        local width=728-left
        if width==g.plotWidth then return end
        g.plotWidth=width
        move(g.canvas,g.plot,left,0,width,101)
        for _,line in ipairs(g.grid) do line:SetWidth(width) end
        move(g.from,g.plot,left,103,170,18)
        move(g.middle,g.plot,left+(width-170)/2,103,170,18)
    end
    -- Limit the graph to one line per adjacent pair of time buckets.
    -- Use the client Line API for diagonals and fall back to steps on older UIs.
    local function connectors(g,draw)
        if not g.links then g.links={} end
        for _,link in ipairs(g.links) do link:Hide() end
        local used=0
        return function(x1,y1,x2,y2)
            used=used+1
            local line=g.links[used]
            if not line and g.canvas.CreateLine and not g.steps then
                line=g.canvas:CreateLine(nil,"ARTWORK")
                if line and line.SetStartPoint and line.SetEndPoint and line.SetColorTexture and line.SetThickness then
                    g.links[used]=line
                    line:SetThickness(2)
                    S.paint(line,c.gold)
                else
                    line=nil
                    g.steps=true
                end
            end
            if line then
                line:SetStartPoint("TOPLEFT",g.canvas,x1,-y1)
                line:SetEndPoint("TOPLEFT",g.canvas,x2,-y2)
                line:Show()
            else
                draw(x1,y1,x2-x1,2,c.gold)
                if y1~=y2 then draw(x2,min(y1,y2),2,math.abs(y1-y2)+2,c.gold) end
            end
        end
    end
    -- Each point corresponds to a completed full scan. Break the line on scans
    -- without a buyout. Time buckets limit textures while retaining extremes.
    local function drawPrices(g,row,visible)
        g.row=row
        show(g.group,visible)
        if not visible then return end
        local draw=painter(g)
        local connect=connectors(g,draw)
        for days,b in pairs(g.buttons) do b:Style(days==g.days and "active" or "plain") end
        local points=A.scanSeries(A.p,row.item,g.days)
        g.history,g.first=points,1
        local first,low,high,n=nil,nil,nil,0
        for _,point in ipairs(points) do
            local price=point.price
            if price then
                n=n+1
                first=first or price
                low,high=min(low or price,price),max(high or price,price)
            end
        end
        local current=points[#points] and points[#points].price
        local change=n>=2 and current and (current-first)*100/first or nil
        ft(g.title,row[1])
        ft(g.current,fmtMoney(current),current and c.gold or c.dim)
        ft(g.delta,change and ((change>0 and "+" or "")..pct(change)) or "—",signed(change))
        show(g.empty,#points<2 or n==0)
        show(g.plot,#points>=2 and n>0)
        if #points<2 or n==0 then
            ft(g.empty,n==1 and tr("Erster Preis gespeichert. Der nächste Vollscan ergänzt den Verlauf.",
                    "First price saved. The next full scan will add a point.")
                or #points==0 and tr("Keine Scans im gewählten Zeitraum.","No scans in this period.")
                or tr("Kein Sofortkauf im gewählten Zeitraum.","No buyout in this period."))
            return
        end
        g.start,g.finish=points[1].at,points[#points].at
        ft(g.from,stamp(g.start)) ft(g.to,stamp(g.finish))
        ft(g.middle,n.." / "..#points..tr(" Preise"," prices"))
        ft(g.high,fmtMoney(high)) ft(g.low,fmtMoney(low))
        priceLayout(g)
        show(g.high,high~=low) show(g.low,high~=low)
        ft(g.flat,fmtMoney(high)) show(g.flat,high==low)
        local bins={}
        for _,point in ipairs(points) do
            local x=timeX(g,point.at)
            local bin=bins[#bins]
            if not bin or bin.x~=x then
                bin={x=x}
                bins[#bins+1]=bin
            end
            local value=point.price
            if value then
                if not bin.firstPrice then
                    bin.firstPrice=value
                    bin.gapBefore=bin.gap
                end
                bin.lastPrice=value
                bin.low=min(bin.low or value,value)
                bin.high=max(bin.high or value,value)
            else bin.gap=true end
            bin.price=value
        end
        local function y(price)
            return high==low and 50 or 8+floor(84*(high-price)/(high-low)+.5)
        end
        local prev
        for index,bin in ipairs(bins) do
            local x=bin.x
            if bin.gap then draw(x-2,97,5,2,c.dim) end
            if bin.high and bin.high~=bin.low then draw(x,y(bin.high),2,y(bin.low)-y(bin.high)+2,c.brass) end
            local shown=bin.price or bin.lastPrice
            if shown then
                local top=y(shown)
                if prev and not bin.gapBefore then
                    connect(prev.x,y(prev.price),x,y(bin.firstPrice))
                end
                if index==#bins and bin.price then
                    draw(x-6,top-6,12,12,g.fill)
                    draw(x-3,top-3,6,6,c.accent)
                else
                    draw(x-2,top-2,4,4,c.accent)
                end
            end
            prev=bin.price and bin or nil
        end
    end
    local function buildPrices(f,g,x,y)
        local panel=S.inset(f,x,y,761,171)
        g.group=panel
        g.title=S.text(panel,15,5,226,31,"",c.text,16)
        g.title:SetWordWrap(false)
        g.current=S.text(panel,245,5,144,31,"",c.gold,16,"RIGHT")
        g.delta=S.text(panel,391,5,103,31,"",c.text,14,"RIGHT")
        local info=S.frame(panel,12,4,485,32)
        info:EnableMouse(true)
        S.tip(info,tr("Sofortpreis pro Stück im letzten Scan und Änderung seit dem ersten beobachteten Preis im Zeitraum. Fehlende Preise unterbrechen die Kurve.",
            "Buyout per unit in the last scan and change since the first price in this period. Missing prices break the line."))
        for i,days in ipairs({1,7,30}) do
            local label=days==1 and "24 h" or days..tr(" Tage"," days")
            g.buttons[days]=S.button(panel,514+(i-1)*78,6,77,28,label,function()
                g.days=days drawPrices(g,g.row,g.row~=nil)
            end,"segment")
        end
        plotArea(g,panel)
        g.flat=S.text(g.plot,0,41,114,18,"",c.muted,12,"RIGHT")
        panel:Hide()
    end
    return painter,plotArea,buildPrices,drawPrices
end

-- The star is a separate mouse target so watching a row does not also
-- change the item selected for the chart.
function A.watchStar(row,toggle)
    local b=CreateFrame("Button",nil,row)
    b:SetSize(31,40)
    b:SetPoint("TOPLEFT",row,"TOPLEFT",3,-2)
    b:RegisterForClicks("LeftButtonUp")
    local lookup=C_Texture and C_Texture.GetAtlasInfo or GetAtlasInfo
    local key="auctionhouse-icon-favorite"
    local star,parts=nil,{}
    if lookup and lookup(key) then
        star=b:CreateTexture(nil,"ARTWORK")
        star:SetSize(18,18) star:SetPoint("CENTER",b,"CENTER",0,0)
        star:SetAtlas(key,false)
    else
        local shape={"00000100000","00001110000","00001110000","11111111111","01111111110",
            "00111111100","00011111000","00111111100","00111011100","01100000110"}
        for i,line in ipairs(shape) do
            local x=1
            while x<=#line do
                local a,z=line:find("1+",x)
                if not a then break end
                local t=b:CreateTexture(nil,"ARTWORK")
                t:SetPoint("TOPLEFT",b,"TOPLEFT",6+(a-1)*1.75,-11-(i-1)*1.75)
                t:SetSize((z-a+1)*1.75,1.75)
                parts[#parts+1]=t
                x=z+1
            end
        end
    end
    local hovered=false
    function b:SetTracked(on)
        self.tracked=not not on
        if star then star:SetDesaturated(not on and not hovered)
        else
            for _,t in ipairs(parts) do
                if on or hovered then t:SetColorTexture(1,.80,.16,1) else t:SetColorTexture(.8,.8,.8,1) end
            end
        end
        self:SetAlpha((on or hovered) and 1 or .42)
    end
    local function leave(self)
        hovered=false
        self:SetTracked(self.tracked)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    b:SetScript("OnEnter",function(self)
        hovered=true
        self:SetTracked(self.tracked)
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:SetText(self.tracked and tr("Von der Merkliste entfernen","Remove from watchlist")
            or tr("Zur Merkliste hinzufügen","Add to watchlist"))
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave",leave)
    b:SetScript("OnHide",leave)
    b:SetScript("OnClick",function(self)
        leave(self)
        toggle()
    end)
    b:SetTracked(false)
    return b
end

-- WoW throttles replication across the client. Allow a sibling scanner to
-- read just the last request time, including a request made before a reload.
function A.registerScanClock(getLast)
    local clocks=_G.ForeverSuiteScanClocks or {}
    _G.ForeverSuiteScanClocks=clocks
    clocks[A.name]=getLast
    -- A request time ahead of the clock means the clock moved backwards. Its
    -- real age is unknown, so wait a full interval from the first sighting.
    -- Counting from there also ends the wait for a far-future timestamp.
    local ahead={}
    function A.scanWait(now,interval)
        local wait=0
        for owner,read in pairs(clocks) do
            local last=read()
            if A.calc.int(last) then
                local seen=ahead[owner]
                if seen and (seen.last~=last or now<seen.since) then seen=nil ahead[owner]=nil end
                if last>now and not seen then
                    seen={last=last,since=now}
                    ahead[owner]=seen
                end
                local left=last+interval-now
                if seen then left=math.min(left,seen.since+interval-now) end
                wait=math.max(wait,left)
            end
        end
        return wait
    end
end
