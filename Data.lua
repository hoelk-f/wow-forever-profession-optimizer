local name,A=...
local tr=A.t
local regions={[1]="us",[2]="kr",[3]="eu",[4]="tw"}
function A.copy(t)
    local a={}
    for k,v in pairs(t or {}) do a[k]=v end
    return a
end
function A.validMarket(p,key)
    if type(key)~="string" or p.offline or p.incompatible then return false end
    local region,rule,faction,realm=key:match("^live:(%a+):(%a+):(%a+):([a-z0-9%-]+)$")
    if not region or #realm>32 or type(p.faction)~="string" or type(p.realm)~="string" then return false end
    if p.marketRealm and p.marketRealm~=p.realm then return false end
    return regions[p.region]==region and p.faction:lower()==faction and
        (faction=="horde" or faction=="alliance") and
        ({normal=true,pvp=true,rp=true,rppvp=true,hardcore=true})[rule] or false
end
-- A confirmed profile is usable even on clients without a display name.
-- An empty string alone is never evidence that two characters share a realm.
function A.sameRealm(p,other)
    return type(p.realm)=="string" and p.realm==other.realm and
        (p.realm~="" or p.realmID~=nil and p.realmID==other.realmID)
end
function A.clearMarket(p)
    p.market=nil p.marketRealm=nil p.fee=nil p.priceTime=nil
    p.marketInherited=nil
    p.prices={} p.stamps={} p.tiers={} p.metrics={} p.limit={} p.auctionator=nil p.deposit=nil p.lost=nil p.watch={} p.page=nil
    if A.marketChanged then A.marketChanged(p) end
end
-- The account has already confirmed this AH. Reuse its last complete scan
-- only when all explicit choices for this build and realm agree. A copied
-- choice cannot authorize another character or resurrect a cleared market.
function A.restoreScanMarket(p)
    if p.market or p.marketCleared or not p.realm or not p.faction or not p.region
        or not p.build or not A.savedAuctionSnapshot then return end
    local key,fee,source
    for _,other in pairs(A.characters or {}) do
        if type(other)=="table" and other~=p and other.market and not other.marketInherited
            and not other.marketCleared and A.sameRealm(p,other) and other.marketRealm==p.realm
            and other.region==p.region and other.faction==p.faction and other.build==p.build
            and A.validMarket(other,other.market) and A.validMarket(p,other.market)
            and A.calc.int(other.fee) and other.fee<10000 then
            if key and (key~=other.market or fee~=other.fee) then return end
            key,fee,source=other.market,other.fee,other
        end
    end
    if source and A.savedAuctionSnapshot(source) then
        p.market,p.marketRealm,p.fee,p.marketInherited=key,p.realm,fee,true
    end
end
local function positive(n,cap)
    return type(n)=="number" and n>=1 and n<=cap and n==math.floor(n)
end
local function price(n) return positive(n,10000000000) end
-- A first full scan can be useful before we know which items to look up.
-- Count only current, matching sources. Vendor values are not AH quotes.
function A.needsAuctionScan(q,scan,external,pack,tick)
    if next(q.prices) or (scan and scan.priced>0) or (external and external.priced>0)
        or (q.pages or 0)>0 then return false end
    if pack then
        for id,value in pairs(pack.prices) do
            if positive(id,2147483647) and price(value) then return false end
            tick()
        end
    end
    return true
end
function A.startupHint(professions,prices)
    local steps={}
    if professions then
        steps[1]=tr("Klicke zuerst oben auf „Berufe scannen“.",
            "First, click Scan Professions at the top of the window.")
    end
    if prices then
        local tab=A.skillPlanner and "Skill Route Scan" or "MIA Scan"
        steps[#steps+1]=tr("Für aktuelle Preise öffne im Auktionshaus „"..tab.."“ und klicke auf „Vollscan starten“.",
            "For current prices, open "..tab.." at the auction house and click Start full scan.")
    end
    if #steps>0 then return table.concat(steps,"\n\n") end
end
function A.priceDepth(levels)
    if levels==nil then return end
    -- Unusable order books must not turn into free materials or unlimited
    -- purchases at the displayed minimum. An empty table means no depth.
    if type(levels)~="table" then return {} end
    local count,size=0,#levels
    for i,level in pairs(levels) do
        if not positive(i,size) or type(level)~="table" or not price(level[1])
            or not positive(level[2],1000000000) then return {} end
        count=count+1
    end
    if count~=size then return {} end
    return levels
end
local function module(p)
    local m=ForeverMarketDataDB
    if type(m)=="table" and m.schema==1 and A.validMarket(p,p.market) and m.market==p.market
        and positive(m.created,time()) and positive(m.expires,9007199254740991)
        and m.expires>time() and type(m.prices)=="table" then return m end
end
-- Cache only a sorted index of the installed module. Never copy it to a profile.
local previous,index
function A.pageItems(p,wanted)
    local m=module(p)
    if not m then return 0 end
    if m~=previous then
        index={}
        for id,v in pairs(m.prices) do
            if positive(id,2147483647) and price(v) then index[#index+1]=id end
        end
        table.sort(index)
        previous=m
    end
    local first=((p.page or 1)-1)*100+1
    for i=first,math.min(first+99,#index) do wanted[index[i]]=true end
    return math.ceil(#index/100)
end
function A.expires(p)
    local m=module(p)
    local scan=A.nativeSnapshot and A.nativeSnapshot(p)
    if scan then
        local deadline=scan.at+(time()-scan.at<3600 and 3600 or 86400)
        if not m or deadline<m.expires then return deadline end
    end
    return m and m.expires
end
function A.dataTime(p)
    local m=module(p)
    local scan=A.nativeSnapshot and A.nativeSnapshot(p)
    if scan and (not m or scan.at>=m.created) then return scan.at end
    return m and m.created or (not A.readOnlyPrices and p.priceTime or nil)
end
function A.priceStatus(p,baseOnly)
    local m=module(p)
    local status=p.offline or not A.readOnlyPrices and p.priceTime and "manual" or "-"
    if A.nativeSnapshot and A.nativeSnapshot(p) then status=A.displayName or A.cmd:upper() end
    if not A.readOnlyPrices and p.priceTime and time()-p.priceTime>=86400 then status=status..tr(" alt"," stale") end
    if m then status=status.."+sync"
    elseif type(ForeverMarketDataDB)=="table" and ForeverMarketDataDB.market and ForeverMarketDataDB.market~="" then
        status=status..tr(" || Paket gesperrt"," || Pack rejected")
    end
    if p.auctionator and not baseOnly then
        status=(status=="-" and "" or status.."+")..(A.auctionAPI() and "Auctionator" or "Auctionator?")
    end
    return status
end
function A.priceInput(p,text)
    if A.readOnlyPrices then return false end
    local prices={}
    if text=="" or text:find("[^0-9=,]") or text:find(",,") or text:find("^,") or text:find(",$") then return false end
    for entry in text:gmatch("[^,]+") do
        local id,v=entry:match("^(%d+)=(%d+)$")
        id,v=tonumber(id),tonumber(v)
        if not id or id<1 or id>2147483647 or v<1 or v>10000000000 or prices[id] then return false end
        prices[id]=v
    end
    p.stamps=p.stamps or {}
    for id,v in pairs(prices) do
        p.prices[id]=v p.stamps[id]=time()
        if A.rememberPrice then A.rememberPrice(p,id,v) end
        if not p.offline and not A.items[id] then
            A.requestItemData(id)
        end
    end
    p.priceTime=time()
    return true
end
function A.common(op,arg)
    local p=A.p
    if not p or p.incompatible then return false end
    if A.readOnlyPrices and (op=="price" or op=="clear" or op=="vendor") then return false end
    if op=="market" and not p.offline then
        if arg=="clear" then A.clearMarket(p) p.marketCleared=true return true end
        local key,fee=arg:match("^(%S+) (%d+)$")
        if not A.validMarket(p,key) or tonumber(fee)>=10000 then
            print(tr("Markt abgelehnt. Region, Fraktion und AH prüfen.","Market rejected. Check region, faction and AH."))
            return false
        end
        if p.market and p.market~=key then A.clearMarket(p) end
        p.market=key p.marketRealm=p.realm p.fee=tonumber(fee)
        p.marketCleared,p.marketInherited=nil,nil
        return true
    elseif op=="price" then return A.priceInput(p,arg)
    elseif op=="clear" and tonumber(arg) then
        p.prices[tonumber(arg)]=nil
        if not next(p.prices) then p.priceTime=nil end
        return true
    elseif op=="vendor" then
        -- A manual vendor price is at least one copper. Zero or "clear"
        -- removes it, so the observed or listed merchant price applies again.
        local id,v=arg:match("^(%d+) (%w+)$")
        id=tonumber(id)
        if not id or id<1 or id>2147483647 or v~="clear" and not v:find("^%d+$") then return false end
        local value=v=="clear" and 0 or tonumber(v)
        if value>1000000000 then return false end
        p.vendor=p.vendor or {}
        if value==0 then
            local had=p.vendor[id]~=nil
            p.vendor[id]=nil
            print(had and tr("Eigener Händlerpreis entfernt: ","Manual vendor price removed: ")..A.item(p,id)
                or tr("Kein eigener Händlerpreis: ","No manual vendor price: ")..A.item(p,id))
            return true
        end
        p.vendor[id]=value return true
    elseif op=="limit" then
        local id,v=arg:match("^(%d+) (%d+)$")
        if not id or tonumber(id)<1 or tonumber(id)>2147483647 or tonumber(v)>1000000000 then return false end
        p.limit=p.limit or {} p.limit[tonumber(id)]=tonumber(v) return true
    elseif op=="auctionator" and (arg=="on" or arg=="off") and p.market and not p.offline then
        if arg=="on" and not A.auctionAPI() then print("Auctionator v1 ?") return false end
        p.auctionator=arg=="on" return true
    end
end
function A.auctionAPI()
    local api=type(Auctionator)=="table" and type(Auctionator.API)=="table" and Auctionator.API.v1
    if type(api)=="table" and type(api.GetAuctionPriceByItemID)=="function" then return api end
end
local function auctionFailure() return tr("Auctionator-Preisabfrage fehlgeschlagen","Auctionator price lookup failed") end
-- Calculations use a transient projection. Imported prices never enter SavedVariables.
function A.project(p,tick)
    -- Each projection asks Auctionator again. Report only a current failure.
    if A.err==auctionFailure() then A.err=nil end
    local q=A.copy(p)
    local m=module(p)
    local scan=A.nativeSnapshot and A.nativeSnapshot(p)
    local recipes=p.recipes
    if A.readOnlyPrices then
        -- Bag counts change in place and recipe records are replaced while
        -- the market calculation yields. Use one snapshot for the whole run.
        q.stock,q.bank,q.options=A.copy(p.stock),A.copy(p.bank),A.copy(p.options)
        recipes=A.copy(p.recipes)
        q.priceAsOf=time()
        q.prices,q.tiers,q.vendor={},{},{}
        q.priceTime,q.priceHistory,q.stamps,q.alt=nil,nil,nil,nil
    else
        q.prices=A.copy(p.prices)
        q.tiers=A.copy(p.tiers)
    end
    q.metrics=A.copy(p.metrics)
    if A.refreshMetrics then A.refreshMetrics(q) end
    q.recipes={} q.bound=A.copy(p.bound) q.npc=A.copy(p.npc)
    q.source={} q.unknownItems={}
    local wanted=A.copy(p.watch)
    for id in pairs(q.tiers) do wanted[id]=true end
    if A.addItems then A.addItems(p,wanted) end
    for id in pairs(p.boundStock or {}) do q.bound[id]=true end
    if not p.offline then
        for id in pairs(p.stock or {}) do if not A.items[id] then q.unknownItems[id]=true end end
    end
    for id in pairs(q.prices) do wanted[id]=true q.source[id]=p.offline or "manual" end
    for k,r in pairs(recipes) do
        local row=A.copy(r)
        if p.unknown and p.verified~=r.prof then row.learned=false end
        for field,v in pairs((p.scenarios or {})[k] or {}) do row[field]=v end
        q.recipes[k]=row
        for id in pairs(r.inputs) do wanted[id]=true end
        for _,alts in pairs(r.alternatives or {}) do for _,id in ipairs(alts) do wanted[id]=true end end
        if r.output then wanted[r.output]=true end
        tick()
    end
    local api=p.auctionator and not p.offline and A.validMarket(p,p.market) and A.auctionAPI()
    -- Count only actual lookups after higher-priority prices have been applied.
    -- These counters belong to this projection, never to the saved character.
    local stats=api and {asked=0,hits=0,errors=0}
    q.auctionStats=stats
    if m then
        -- Keep calculation work proportional to the character's recipes and
        -- watch list. The payload itself is not copied into SavedVariables.
        for id in pairs(q.stock or {}) do wanted[id]=true end
        q.pages=A.pageItems(p,wanted)
    end
    for id in pairs(wanted) do
        local stamp=q.prices[id] and (p.stamps or {})[id]
        if not q.prices[id] and m and price(m.prices[id]) then
            q.prices[id]=m.prices[id] q.source[id]="sync" stamp=m.created
        end
        local own=scan and scan.prices[id]
        if price(own) and (not stamp or scan.at>=stamp) then
            q.prices[id]=own q.source[id]=A.displayName or A.cmd:upper() stamp=scan.at
        end
        -- Buying at old pack levels and selling at a newer scan minimum can
        -- fabricate profit. Only attach depth from the winning price source.
        if q.source[id]=="sync" and m and type(m.tiers)=="table" and not q.tiers[id] then
            q.tiers[id]=A.priceDepth(m.tiers[id])
        end
        if not q.prices[id] and api then
            stats.asked=stats.asked+1
            local ok,v=pcall(api.GetAuctionPriceByItemID,name,id)
            if not ok then
                stats.errors=stats.errors+1
                A.err=auctionFailure()
            elseif price(v) then
                -- Auctionator reports whole days where supported. As in
                -- Skill Route, zero or unknown age has no exact timestamp.
                local days
                if type(api.GetAuctionAgeByItemID)=="function" then
                    ok,days=pcall(api.GetAuctionAgeByItemID,name,id)
                    if not ok then stats.errors=stats.errors+1 days=nil end
                end
                if days==nil or days==0 then
                    q.prices[id]=v q.source[id]="Auctionator"
                    stats.hits=stats.hits+1
                end
            end
        end
        if stamp or (A.readOnlyPrices and q.metrics[id] and q.metrics[id].age) then
            q.metrics[id]=A.copy(q.metrics[id])
            q.metrics[id].age=stamp and (q.priceAsOf or time())-stamp
        end
        if not p.offline then
            local item=A.items[id]
            if not item or item.bind==nil then q.unknownItems[id]=true
            else
                if item.bind and item.bind~=0 and item.bind~=2 and item.bind~=3 then q.bound[id]=true end
                if item.sell and item.sell>0 then q.npc[id]=item.sell end
            end
        end
        tick()
    end
    if A.readOnlyPrices then q.needsAuctionScan=A.needsAuctionScan(q,scan) end
    return q
end
function A.item(p,id)
    if not id then return "?" end
    local v=not p.offline and A.items[id]
    return (v and v.title.." " or "").."#"..id
end
function A.formatList(p,t)
    local s={}
    for id,n in pairs(t or {}) do s[#s+1]=n.."× "..A.item(p,id) end
    table.sort(s)
    return #s>0 and table.concat(s,", ") or "—"
end
function A.materials(p,r,n)
    local a={}
    for id,v in pairs(r.inputs) do
        a[#a+1]=(v*n).."× "..A.item(p,id).." ("..(p.stock[id] or "?")..") @ "..A.money(p.prices[id]).." "..(p.source[id] or "?")
    end
    table.sort(a)
    return table.concat(a," || ")
end
function A.stockRows(p,tick)
    local result={}
    local function collect(source,who)
        local combined=A.copy(source.stock)
        for id,n in pairs(source.bank or {}) do if n>0 and not combined[id] then combined[id]=0 end end
        for id,count in pairs(combined) do
            -- A bank snapshot stores only positive counts. Without one the
            -- bank column stays unknown.
            local banked=source.bankTime and (source.bank and source.bank[id] or 0) or "?"
            result[#result+1]={A.item(p,id),count,banked,
                A.age(source.bankTime),who,item=id,sort={[2]=count},
                detail=who.." || "..A.age(source.updated).." || "..A.formatList(p,{[id]=count}).."\n"..
                tr("Nur Taschen der aktiven Figur werden automatisch verplant. Bank und Twinks sind Momentaufnahmen.",
                   "Only active character bags are allocated. Bank and alts are snapshots.")}
            tick()
        end
    end
    collect(p,p.name or p.offline or "?")
    if not p.offline and not A.ownInventory then
        for _,other in pairs(A.characters or {}) do
            if other~=A.live and A.sameRealm(p,other) and other.faction==p.faction and other.region==p.region then
                collect(other,other.name or "?")
            end
        end
    end
    return result,tr("Letzte Beobachtung || Bank separat","Last seen || bank separate"),tr("Keine erfassten Materialien","No materials observed")
end
A.stockTab={tr("Vorräte","Inventory"),"Item",tr("Tasche","Bags"),"Bank",tr("Bankalter","Bank age"),tr("Figur","Character")}
function A.shopping(p,out,tick)
    local result={}
    local ids=A.copy(out.shopping)
    for k in pairs(out.vendor) do ids[k]=true end
    for k in pairs(out.inventory or {}) do ids[k]=true end
    for _,id in ipairs(A.calc.keys(ids)) do
        local ah,v,used=out.shopping[id] or 0,out.vendor[id] or 0,(out.inventory or {})[id] or 0
        result[#result+1]={A.item(p,id),used,ah+v,v,ah,item=id,detail=A.item(p,id).."   AH @ "..A.money(p.prices[id]).."   NPC @ "..A.money((p.vendor or {})[id])}
        tick()
    end
    return result
end
A.shopTab={tr("Einkauf","Shopping"),"Item",tr("Verbraucht","Used"),tr("Fehlen","Missing"),"NPC","AH"}
function A.dec(v)
    return v and string.format("%.2f",v) or "?"
end
