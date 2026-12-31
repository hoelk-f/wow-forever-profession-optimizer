-- Only the prices needed for this calculation enter the temporary projection.
-- Never persist another addon's data, inventory, recipes or profile.
local name,A=...
local tr=A.t
local day=86400
local function number(n,lo,hi)
    return type(n)=="number" and n>=lo and n<=hi and n==math.floor(n)
end
local function price(n) return number(n,1,10000000000) end
local function get(t,k) if type(t)=="table" then return t[k] end return nil end
-- Look up the optional provider at use time so addon load order is irrelevant.
-- Neither a character profile nor a reference to it crosses this boundary.
local function provider(p)
    local api=_G.ForeverSuiteQuotes
    if p~=A.live or p~=A.p or not p or p.demo or p.offline or p.incompatible
        or not A.lastCharacter or UnitGUID("player")~=A.lastCharacter
        or get(api,"version")~=1 or type(api.GetMarket)~="function" then return end
    local ok,m=pcall(api.GetMarket)
    if ok and type(m)=="table" and m.guid==A.lastCharacter and m.build==p.build
        and m.realm==p.realm and m.region==p.region and m.faction==p.faction
        and number(m.fee,0,9999) and A.validMarket(p,m.market) then
        return api,m
    end
end
-- The realm name can arrive after our own login event, possibly in a session
-- that never opens the planner. The pending step stays with the profile until
-- a validated market is known. Never persist a borrowed profile or fee.
local function finishPendingRealm(p,market,fee)
    local waiting=p.pendingRealm
    p.pendingRealm=nil
    if type(waiting)~="table" or waiting.realm~=p.realm or waiting.id~=p.realmID
        or waiting.build~=p.build then return end
    local profile=A.copy(p)
    profile.market,profile.marketRealm,profile.fee=market,p.realm,fee
    A.migrateBlankScanRealm(profile)
    A.migrateBlankPriceRealm(profile)
end
-- A saved local choice always takes precedence. An implicit market and fee
-- stay in memory only, even when the planner uses them for a calculation.
function A.skillMarket(p)
    if not p or p.demo or p.offline or p.incompatible or type(p.realm)~="string" or not p.region
        or type(p.faction)~="string" or not p.build then return end
    if p.marketRealm==p.realm and A.validMarket(p,p.market) and number(p.fee,0,9999) then
        if p.pendingRealm~=nil then finishPendingRealm(p,p.market,p.fee) end
        return p.market,p.fee
    end
    if p.market==nil then
        local _,m=provider(p)
        if m then
            if p.pendingRealm~=nil then finishPendingRealm(p,m.market,m.fee) end
            return m.market,m.fee,true
        end
    end
end
local function matchingProvider(p)
    local key=A.skillMarket(p)
    if not key then return end
    local api,m=provider(p)
    if not m then return end
    if m.market==key then return api,key end
    -- 0.4.9 generated its profile name from the realm. Only that exact
    -- default may resolve to another label on the same faction AH. Keep
    -- the local key for saved scans, manual prices, packs and fees.
    local label=p.realm:lower():gsub("[^a-z0-9%-]",""):sub(1,32)
    local prefix=m.market:match("^(live:%a+:%a+:%a+:)")
    if key==prefix..(label~="" and label or "realm") then return api,m.market end
end
local function externalSnapshot(p,history)
    local api,key=matchingProvider(p)
    if not api then return end
    local read=history and api.GetLastScan or api.GetScan
    if type(read)~="function" then return end
    local ok,s=pcall(read,key)
    local now=time()
    if ok and type(s)=="table" and s.market==key and s.realm==p.realm and s.build==p.build
        and s.version==1 and number(s.at,history and 1 or math.max(1,now-day+1),now)
        and number(s.count,1,2147483647) and number(s.priced,0,s.count)
        and number(s.total,s.count,9007199254740991) and type(s.prices)=="table"
        and type(s.units)=="table" and type(s.auctions)=="table"
        and type(s.changes)=="table" and type(s.names)=="table" then
        return s
    end
end
function A.externalAuction(p) return externalSnapshot(p,false) end
-- The table and the planner share the same source priority and units.
-- One batch uses one market, expiry check and provider, even across yields.
local salesMaxAge=14*day
local function bundledSales(market,now)
    local region,rule=market:match("^live:(%a+):(%a+):")
    local pack=A.bundledSales
    if not region or rule=="hardcore" or get(pack,"schema")~=1 or pack.flavor~="forever"
        or type(pack.regions)~="table" then return end
    local entry=pack.regions[region]
    local maxAge=number(pack.maxAge,day,salesMaxAge) and pack.maxAge or salesMaxAge
    if type(entry)~="table" or not number(entry.created,1,now) then return end
    local expires=entry.created+maxAge
    if expires<=now then return end
    if type(entry.daily)=="function" then
        local ok,tbl=pcall(entry.daily)
        if not ok or type(tbl)~="table" then return end
        entry.daily=tbl
    end
    if type(entry.daily)=="table" then return entry.daily,expires end
end
local function salesSources(p,market,now)
    local pack=ForeverMarketSalesDB
    local region,rule=market:match("^live:(%a+):(%a+):")
    local getter=p.tsm~=false and get(TSM_API,"GetCustomPriceValue")
    local daily,expires
    if region and rule~="hardcore" and get(pack,"schema")==1 and pack.flavor=="forever"
        and pack.region==region and number(pack.created,1,now)
        and pack.expires==pack.created+3*day and pack.expires>now and type(pack.daily)=="table" then
        daily,expires=pack.daily,pack.expires
    end
    local bundled,bundledExpires=bundledSales(market,now)
    return daily,getter,expires,bundled,bundledExpires
end
local function regionalSales(id,daily,getter,expires,bundled,bundledExpires)
    local n=get(daily,id)
    if number(n,0,2147483647000) then return n,expires end
    if type(getter)=="function" then
        -- Scale before TSM rounds to an integer, as in the regional pack.
        local ok,value=pcall(getter,"DBRegionSoldPerDay * 1000","i:"..id)
        if ok and number(value,0,2147483647000) then return value end
    end
    local b=get(bundled,id)
    if number(b,0,2147483647000) then return b,bundledExpires end
end
local function liveSalesMarket(p)
    if p and p==A.p and p==A.live and A.lastCharacter and UnitGUID("player")==A.lastCharacter then
        return A.skillMarket(p)
    end
end
-- Snapshot only candidate outputs. Never query TSM in the inner route
-- search, nor use current listing quantities as a proxy for actual sales.
function A.saleRates(p,market,items,tick)
    if not market or market~=liveSalesMarket(p) then return end
    local daily,getter,expires,bundled,bundledExpires=salesSources(p,market,time())
    if not daily and type(getter)~="function" and not bundled then return end
    local rates={}
    for id in pairs(items) do
        if number(id,1,2147483647) then rates[id]=regionalSales(id,daily,getter,expires,bundled,bundledExpires) end
        tick()
    end
    return rates
end
local function savedUnits(scan,id)
    if not scan then return end
    local ok,qty=pcall(get,scan.units,id)
    if ok and number(qty,0,scan.total) then return qty end
end
-- Sold/day in thousandths, units in whole items. Both sources expose full
-- scans, so a known quantity always has partial=false. Never infer a zero.
local defaultPathMarket
function A.pathMarketReader(p)
    if A.pathMarket~=defaultPathMarket then
        return function(id) return A.pathMarket(p,id) end
    end
    local market=liveSalesMarket(p)
    if not market then return nil end
    local daily,getter,expires,bundled,bundledExpires=salesSources(p,market,time())
    local first,second=A.savedAuctionSnapshot(p),externalSnapshot(p,true)
    if second and (not first or second.at>first.at) then first,second=second,first end
    return function(id)
        if not number(id,1,2147483647) then return nil end
        local rate,rateExpires=regionalSales(id,daily,getter,expires,bundled,bundledExpires)
        local qty=savedUnits(first,id)
        if qty~=nil then return rate,qty,first.at,false,rateExpires end
        qty=savedUnits(second,id)
        if qty~=nil then return rate,qty,second.at,false,rateExpires end
        return rate,nil,nil,nil,rateExpires
    end
end
defaultPathMarket=function(p,id)
    local read=A.pathMarketReader(p)
    if read then return read(id) end
end
A.pathMarket=defaultPathMarket
-- Lua 5.1 pairs() does not support a read-only table's __index.
function A.auctionUnits(scan)
    if scan and type(scan.nextUnit)=="function" then
        return function(_,id) return scan.nextUnit(id) end
    end
    return pairs(scan and scan.units or {})
end
function A.externalSeries(p,id,days)
    local api,key=matchingProvider(p)
    if api and type(api.GetSeries)=="function" then
        local ok,points=pcall(api.GetSeries,key,id,days)
        if ok and type(points)=="table" then return points end
    end
    return {}
end

local function auctionAPI()
    local api=get(get(Auctionator,"API"),"v1")
    if type(get(api,"GetAuctionPriceByItemID"))=="function" then return api end
end
function A.skillAuctionAvailable() return auctionAPI()~=nil end
local function sources(p,market,now)
    if not market then return end
    local scan=A.nativeSnapshot(p)
    local pack=ForeverMarketDataDB
    if get(pack,"schema")~=1 or pack.market~=market or type(pack.prices)~="table"
        or not number(pack.created,1,now) or not number(pack.expires,now+1,9007199254740991) then pack=nil end
    local api=p.auctionator~=false and auctionAPI() or nil
    local tsm=get(TSM_API,"GetCustomPriceValue")
    if p.tsm==false or type(tsm)~="function" then tsm=nil end
    return scan,pack,api,tsm,A.externalAuction(p)
end

local common,manual=A.common,A.priceInput
local revision,subscription,readingQuote=0,nil,false

-- WoW Forever 1.60.1. Copper for the entire purchase, not the item's sell
-- value. Sources and pack sizes are listed in docs/DATA-SOURCES.md.
local supplies={
    -- Threads, bleach and dyes
    [2320]=10,[2321]=100,[4291]=500,[8343]=2000,[14341]=5000,
    [2324]=25,[2604]=50,[2605]=100,[6260]=50,[6261]=1000,[2325]=1000,
    [4340]=350,[4341]=500,[4342]=2500,[10290]=2500,
    -- Salt, flux, coal, stocks, spices and vials
    [4289]=50,[2880]=100,[3466]=2000,[3857]=500,[4399]=200,[4400]=2000,
    [2678]=10,[2692]=40,[3713]=160,
    [3371]=20,[3372]=200,[8925]=2500,[18256]=30000,
    [16072]=10000,[16083]=10000,[16084]=10000,[8932]=4000,
}
local fivePack={[2678]=true,[3371]=true,[3372]=true,[8925]=true,[18256]=true,[8932]=true}
local function reagentIDs(recipes)
    local ids={}
    for _,r in pairs(recipes) do
        for id in pairs(r.inputs or {}) do ids[id]=true end
        for _,list in pairs(r.alternatives or {}) do
            for _,id in ipairs(list) do ids[id]=true end
        end
    end
    return ids
end
local function merchantItem(i)
    local api=C_MerchantFrame and C_MerchantFrame.GetItemInfo
    if type(api)=="function" then
        local ok,info=pcall(api,i)
        if ok and type(info)=="table" then return info end
    end
    if type(GetMerchantItemInfo)=="function" then
        local ok,_,_,cost,size,stock,canBuy,_,extended,currency=pcall(GetMerchantItemInfo,i)
        if ok then return {price=cost,stackCount=size,numAvailable=stock,
            isPurchasable=canBuy,hasExtendedCost=extended,currencyID=currency} end
    end
end
-- Observe only the open merchant's unlimited, coin-only offers for the
-- character's reagents. Never treat a limited lot as permanent stock.
local merchantCache
local function merchantReagents(p,refresh)
    local c=merchantCache
    if not refresh and c and c.p==p and c.build==p.build and c.scanned==p.scanned
        and c.recipes==p.recipes and c.professions==p.professions then
        return c.ids
    end
    local ids=reagentIDs(p.recipes)
    -- Roster-only scans leave catalog recipes out of SavedVariables.
    A.catalogItems(p,ids)
    merchantCache={p=p,build=p.build,scanned=p.scanned,recipes=p.recipes,professions=p.professions,ids=ids}
    return ids
end
local merchant=CreateFrame("Frame")
merchant:RegisterEvent("MERCHANT_SHOW")
merchant:RegisterEvent("MERCHANT_UPDATE")
merchant:SetScript("OnEvent",function(_,event)
    local p=A.live
    if not p or p.incompatible or p.offline or not p.build or A.lastCharacter~=UnitGUID("player")
        or type(GetMerchantNumItems)~="function" or type(GetMerchantItemID)~="function" then return end
    local ok,count=pcall(GetMerchantNumItems)
    if not ok or not number(count,1,1000) then return end
    local ids=merchantReagents(p,event=="MERCHANT_SHOW")
    for i=1,count do
        local valid,id=pcall(GetMerchantItemID,i)
        if valid and (ids[id] or supplies[id]) then
            local info=merchantItem(i)
            if info and info.numAvailable==-1 and info.isPurchasable and info.hasExtendedCost==false
                and not info.currencyID and not info.spellID and price(info.price)
                and number(info.stackCount,1,1000) then
                local old=get(p.supplyOffers,id)
                if get(old,"build")~=p.build or old.size~=info.stackCount or old.cost~=info.price then
                    p.supplyOffers=p.supplyOffers or {}
                    p.supplyOffers[id]={build=p.build,size=info.stackCount,cost=info.price}
                    revision=revision+1
                end
            end
        end
    end
end)

local function applySupplies(q,p)
    q.vendor=A.copy(p.vendor)
    q.vendorBundles={}
    local reagents=reagentIDs(q.recipes)
    for prof in pairs(p.professions or {}) do A.rankMaterials(p,prof,reagents) end
    -- Patterns sold only by a merchant use the same observed or manual price.
    for _,r in pairs(q.recipes) do if r.pattern then reagents[r.pattern]=true end end
    for id in pairs(reagents) do
        local size,cost,source=fivePack[id] and 5 or 1,supplies[id],"base"
        local seen=get(p.supplyOffers,id)
        if p.build and get(seen,"build")==p.build and number(seen.size,1,1000) and price(seen.cost) then
            size,cost,source=seen.size,seen.cost,"merchant"
        end
        if number(q.vendor[id],0,1000000000) then
            cost,source=q.vendor[id]*size,"manual"
        end
        if cost then
            q.vendorBundles[id]={size=size,cost=cost,source=source}
            q.vendor[id]=cost/size
        end
    end
end
local clearMarket=A.clearMarket
function A.clearMarket(p)
    -- Opting out of a provider stays off. Clearing or switching a confirmed
    -- market resets Auctionator permission just as the market dialog does.
    local auctionator,hadMarket=p.auctionator,p.market~=nil
    clearMarket(p)
    if auctionator==false or hadMarket then p.auctionator=false else p.auctionator=nil end
    p.manualMarkets=nil
    revision=revision+1
end
local function scope(p,market)
    return (market or "-").."|"..(p.realm or "-").."|"..(p.faction or "-").."|"..(p.region or "-")
end
function A.migrateBlankPriceRealm(p)
    if not p.market then
        p.pendingRealm={realm=p.realm,id=p.realmID,build=p.build}
    end
    if type(p.manualMarkets)~="table" then return end
    local market=p.market
    local blank={realm="",faction=p.faction,region=p.region}
    local from,to=scope(blank,market),scope(p,market)
    for id,where in pairs(p.manualMarkets) do
        if where==from then p.manualMarkets[id]=to end
    end
end
function A.priceInput(p,text)
    if not manual(p,text) then return false end
    if not p.offline then
        p.manualMarkets=p.manualMarkets or {}
        local location=scope(p,A.skillMarket(p))
        for id in text:gmatch("(%d+)=%d+") do p.manualMarkets[tonumber(id)]=location end
        revision=revision+1
    end
    return true
end
function A.common(op,arg)
    local p=A.p
    if p and not p.offline and not p.incompatible and (op=="auctionator" or op=="tsm")
        and (arg=="on" or arg=="off") then
        if arg=="on" and (not A.skillMarket(p) or op=="auctionator" and not auctionAPI()
            or op=="tsm" and type(get(TSM_API,"GetCustomPriceValue"))~="function") then return false end
        p[op]=arg=="on"
        revision=revision+1
        return true
    end
    local ok=common(op,arg)
    if ok and op=="vendor" then revision=revision+1 end
    if ok and op=="clear" then
        local id=tonumber(arg)
        if p.manualMarkets then p.manualMarkets[id]=nil end
        if p.stamps then p.stamps[id]=nil end
        revision=revision+1
    end
    return ok
end

local function listen(api)
    if not api or subscription==api or type(api.RegisterForDBUpdate)~="function" then return end
    local ok,result=pcall(api.RegisterForDBUpdate,name,function()
        if subscription==api and not readingQuote then revision=revision+1 end
    end)
    if ok and result~=false then subscription=api end
end

-- Expiry is tied to the selected source per item, not the last edit of any
-- price. A revision check costs O(1) even with tens of thousands of listings.
local views=setmetatable({},{__mode="k"})
function A.priceRevision(p)
    if not p or p.offline then return "-" end
    local key,fee=A.skillMarket(p)
    local now=time()
    local scan,pack,api,tsm,external=sources(p,key,now)
    local expires=views[p] and views[p].expires
    return table.concat({key or "-",fee or "-",scan and scan.at or "-",external and external.at or "-",
        pack and pack.created or "-",
        pack and pack.expires or "-",api and "a" or "-",tsm and "t" or "-",revision,
        expires and now>=expires and "expired" or "-"},"|")
end
function A.expires(p) return views[p] and views[p].expires end
function A.dataTime(p)
    if p and p.offline then return p.priceTime end
    return views[p] and views[p].at
end
function A.priceStatus(p)
    return p and p.offline or views[p] and views[p].summary or "-"
end
function A.priceDiagnostic(p)
    local v=views[p]
    return "undated="..(v and v.undated or 0).." lookupErrors="..(v and v.errors or 0)
        .." plans="..(A.planCount or 0).." last="..(A.planTrigger or "-").." unchanged="..(A.unchanged or 0)
        ..(A.auctionDiagnostic and A.auctionDiagnostic() or "")
end

local function dated(q,id,scan,pack,external)
    local value,stamp,src,expires
    local at=q.stamps[id]
    if at then
        value,stamp,src,expires=q.prices[id],at,"manual",at+day
    end
    if external and price(external.prices[id]) and (not stamp or external.at>stamp) then
        value,stamp,src,expires=external.prices[id],external.at,"MIA",external.at+day
    end
    if pack and price(pack.prices[id]) and (not stamp or pack.created>stamp) then
        value,stamp,src,expires=pack.prices[id],pack.created,"sync",pack.expires
    end
    if scan and price(scan.prices[id]) and (not stamp or scan.at>=stamp) then
        value,stamp,src,expires=scan.prices[id],scan.at,A.displayName,scan.at+day
    end
    return value,stamp,src,expires
end

local function fallback(api,tsm,id,v)
    if api then
        local ok,value=pcall(api.GetAuctionPriceByItemID,name,id)
        if not ok then v.errors=v.errors+1
        elseif price(value) then
            -- Age is in whole days where present. Zero does not tell us the
            -- scan time, so don't give this quote a fabricated timestamp.
            local age
            if type(api.GetAuctionAgeByItemID)=="function" then
                ok,age=pcall(api.GetAuctionAgeByItemID,name,id)
                if not ok then v.errors=v.errors+1 age=nil end
            end
            if age==nil or age==0 then return value,"Auctionator" end
        end
    end
    if tsm then
        local ok,value=pcall(tsm,"DBMinBuyout","i:"..id)
        if not ok then v.errors=v.errors+1
        elseif price(value) then return value,"TSM" end
    end
end

local function depth(pack,id)
    local levels=A.priceDepth(get(pack.tiers,id))
    if not levels then return end
    local result={}
    for i,level in ipairs(levels) do
        result[i]={level[1],level[2]}
    end
    return result
end

local project=A.project
function A.project(p,tick)
    tick=tick or function() end
    if p.offline then
        local q=project(p,tick)
        q.priceSummary=p.offline
        return q
    end
    -- Reuse shared recipe, item and binding checks, deferring all pricing.
    local localData=A.copy(p)
    -- Older profiles may carry a custom probability curve. Only the unrelated
    -- recipe costs and times should reach the fixed reserve calculation.
    localData.scenarios={}
    for id,s in pairs(p.scenarios or {}) do
        localData.scenarios[id]={source=s.source,unlock=s.unlock,seconds=s.seconds}
    end
    -- A bag or recipe scan may finish while a coroutine is yielding.
    -- Keep its changes out of the calculation that is already in progress.
    localData.stock,localData.bank=A.copy(p.stock),A.copy(p.bank)
    localData.recipes,localData.professions=A.copy(p.recipes),A.copy(p.professions)
    if A.extendCatalog then A.extendCatalog(localData,tick) end
    localData.market,localData.auctionator,localData.prices,localData.tiers=nil,false,{},{}
    local wanted=A.copy(p.watch)
    for prof in pairs(localData.professions or {}) do A.rankMaterials(localData,prof,wanted) end
    for _,r in pairs(localData.recipes) do if r.pattern then wanted[r.pattern]=true end end
    for id in pairs(p.prices) do wanted[id]=true end
    localData.watch=wanted
    local q=project(localData,tick)
    for _,r in pairs(q.recipes) do
        if r.output then wanted[r.output]=true end
        for id in pairs(r.inputs) do wanted[id]=true end
        for _,list in pairs(r.alternatives or {}) do
            for _,id in ipairs(list) do wanted[id]=true end
        end
        tick()
    end
    -- Resolve the profile, its fee and all quote sources together. Recipe
    -- enumeration above can yield while the player switches AH profiles.
    applySupplies(q,p)
    q.market,q.fee=A.skillMarket(p)
    q.marketRealm=q.market and p.realm or nil
    local now=time()
    local scan,pack,api,tsm,external=sources(p,q.market,now)
    listen(api)
    local marketScope=scope(p,q.market)
    -- Manual entries change in place. Freeze them before the first yield
    -- just as the completed scan tables stay fixed for this projection.
    q.stamps={}
    for id,value in pairs(p.prices) do
        local at=get(p.stamps,id)
        local where=get(p.manualMarkets,id)
        if wanted[id] and price(value) and number(at,now-day+1,now) and (not where or where==marketScope) then
            q.prices[id],q.stamps[id]=value,at
        end
    end
    local v={undated=0,errors=0}
    local counts={}
    for id in pairs(wanted) do
        local value,at,source,expires=dated(q,id,scan,pack,external)
        if not value then
            readingQuote=true
            value,source=fallback(api,tsm,id,v)
            readingQuote=false
        end
        q.metrics[id]=A.copy(q.metrics[id])
        q.metrics[id].age=at and now-at
        if value then
            q.prices[id],q.source[id],q.stamps[id]=value,source,at
            if source=="sync" then q.tiers[id]=depth(pack,id) end
            counts[source]=(counts[source] or 0)+1
            if at then
                v.at=math.max(v.at or at,at)
                v.expires=math.min(v.expires or expires,expires)
            else v.undated=v.undated+1 end
        end
        tick()
    end
    -- One physical pattern per unlock. Never infer a zero price from a
    -- missing listing. The ledger reserves one copy from the bags, or buys
    -- it like any supply: from a known merchant price first, else at the AH.
    for _,r in pairs(q.recipes) do
        if r.pattern then
            local bundle=q.vendorBundles[r.pattern]
            if (q.stock[r.pattern] or 0)>0 then r.unlock=0
            elseif not q.bound[r.pattern] then r.unlock=bundle and bundle.cost or q.prices[r.pattern] end
        end
    end
    local parts={}
    local labels={manual=tr("Manuell","Manual"),sync=tr("Paket","Pack")}
    for _,s in ipairs({A.displayName,"MIA","manual","sync","Auctionator","TSM"}) do
        if counts[s] then parts[#parts+1]=(labels[s] or s).." "..counts[s] end
    end
    v.summary=#parts>0 and table.concat(parts," || ") or tr("Keine Preise","No prices")
    q.priceSummary,q.undated,q.priceTime=v.summary,v.undated,v.at
    q.needsAuctionScan=A.needsAuctionScan(q,scan,external,pack,tick)
    views[p]=v
    return q
end

-- Optional, read-only projection of SkillUp Forever's public API v1 (minor 16+).
-- RecipeSkill accepts the recipe spell ID only. Its thresholds are base ranks.
-- Never promote a grey recipe or override a conflicting observation in WoW.
local function bounded(n,lo,hi)
    return type(n)=="number" and n>=lo and n<=hi
end
function A.skillBands(r)
    local api=get(SkillUpForever,"API")
    if get(api,"version")~=1 or type(api.RecipeSkill)~="function"
        or (api.minor~=nil and not number(api.minor,16,2147483647)) then return end
    if not number(get(r,"id"),1,2147483647) or r.learned==false or r.canSkillUp~=true
        or not number(r.observedSkill,0,10000) or not number(r.difficulty,0,2) then return end
    local ok,data=pcall(api.RecipeSkill,r.id)
    if not ok or type(data)~="table" then return end
    local orange,yellow,green,grey=data.orange,data.yellow,data.green,data.grey
    if not number(orange,0,10000) or not number(yellow,orange,10000)
        or not number(green,yellow,10000) or not number(grey,green,10000) or yellow==grey then return end
    local rank=r.observedSkill
    if rank<orange or rank>=grey or (r.trivial~=nil and r.trivial~=0 and r.trivial~=grey)
        or r.difficulty~=(rank<yellow and 0 or rank<green and 1 or 2) then return end

    -- Working Overtime is an opt-in estimate. Minor 18 introduced a multiplier.
    -- Older versions report an additive bonus in percentage points instead.
    local multiplier,bonus=1,0
    if data.chanceMultiplier~=nil then
        if not bounded(data.chanceMultiplier,1,1.2) then return end
        multiplier=data.chanceMultiplier
    elseif data.chanceBonus~=nil then
        if not bounded(data.chanceBonus,0,20) then return end
        bonus=data.chanceBonus/100
    end
    return {yellow=yellow,green=green,grey=grey,multiplier=multiplier,bonus=bonus,source="SkillUp Forever"}
end

-- Return basis points, rounded once at the final rank. The planner enforces
-- the profession cap separately. Green changes the colour, not the slope.
function A.estimatedChance(bands,rank)
    if not number(get(bands,"yellow"),0,10000) or not number(bands.grey,bands.yellow+1,10000)
        or not number(rank,0,10000) then return end
    if rank>=bands.grey then return 0 end
    if rank<bands.yellow then return 10000 end
    local multiplier=bands.multiplier==nil and 1 or bands.multiplier
    local bonus=bands.bonus==nil and 0 or bands.bonus
    if not bounded(multiplier,1,1.2) or not bounded(bonus,0,.2) then return end
    local chance=(bands.grey-rank)/(bands.grey-bands.yellow)
    return math.min(10000,math.floor(10000*(chance*multiplier+bonus)+.5))
end
