-- Only a manual request can create a job. Keep its temporary data outside
-- SavedVariables so cancellation and partial reads leave the old set intact.
local _,A=...
local int=A.calc.int
local responseTimeout,readTimeout=120,60
local cooldown,lifetime=900,86400
local opened,request,issue,report
local retryDelays={.15,.35,.75}
local emptyPoll=2

local function database()
    local db=_G[A.saved]
    if type(db)=="table" and db.version==2 then return db end
end
local function key(p)
    local market=A.skillMarket(p)
    if market then return A.scanRealmKey(p,market) end
end
local function snapshot(p)
    local db=database()
    local k=key(p)
    local scans=db and db.auctionScans
    local r=k and type(scans)=="table" and scans[k]
    if type(r)=="table" and r.version==1 and not r.partial and p.build and r.build==p.build and type(r.prices)=="table"
        and type(r.units)=="table" and type(r.auctions)=="table" and type(r.names)=="table"
        and type(r.previous)=="table" and int(r.at) and r.at>0 and r.at<=time()
        and int(r.count) and r.count>0 and r.count<=2147483647
        and int(r.total) and r.total>=r.count and int(r.priced) and r.priced<=r.count then
        return r
    end
end
-- The last complete count is useful even after its price quote has expired.
A.savedAuctionSnapshot=snapshot
function A.nativeSnapshot(p)
    local scan=snapshot(p)
    if scan and time()-scan.at<lifetime then return scan end
end
-- The browser may show another provider's newer list. Only a local scan
-- may become the previous price map or be archived in SavedVariables.
function A.displaySnapshot(p)
    local own=snapshot(p)
    local other=A.externalAuction and A.externalAuction(p)
    if other and (not own or other.at>own.at) then return other end
    return own
end

local maxDays,maxPrior,maxValues,maxTracked=30,95,200000,100
local function history(p,create)
    local k,db=key(p),database()
    if not k or not db then return end
    local all=db.auctionHistory
    local h=type(all)=="table" and all[k]
    if type(h)=="table" and h.version==1 and h.build==p.build
        and type(h.scans)=="table" and type(h.tracked)=="table" then return h end
    if create then
        if type(all)~="table" then all={} db.auctionHistory=all end
        h={version=1,build=p.build,scans={},tracked={}}
        all[k]=h
        return h
    end
end
-- The current snapshot is already the last chart point. On replacement
-- keep just its unit prices, then compact older maps to the watchlist.
local function archive(p,old,at)
    local h=history(p,true)
    local rows=h.scans
    if old and old.at<at then
        rows[#rows+1]={at=old.at,prices=old.prices,priced=old.priced}
    end
    local cutoff=at-maxDays*lifetime
    local keep,values,full=#rows+1,0,0
    for i=#rows,1,-1 do
        local r=rows[i]
        if type(r)~="table" or not int(r.at) or r.at<cutoff or r.at>=at
            or type(r.prices)~="table" then break end
        if not r.onlyTracked then
            values=values+(int(r.priced) and r.priced or maxValues+1)
            full=full+1
            if full>maxPrior or values>maxValues then
                local prices={}
                for id in pairs(h.tracked) do prices[id]=r.prices[id] end
                r.prices,r.onlyTracked=prices,true
            end
        end
        if r.onlyTracked and not next(h.tracked) then break end
        keep=i
    end
    if keep>1 then
        local retained={}
        for i=keep,#rows do retained[#retained+1]=rows[i] end
        h.scans=retained
    end
end
A.setupScanRealms("auctionScans","auctionHistory","auctionRealmIDs",history,archive)
function A.trackedItems(p)
    local h=history(p)
    return h and h.tracked or {}
end
function A.isTracked(p,id)
    local h=history(p)
    return h~=nil and type(h.tracked[id])=="table"
end
local function readKey(t,k) return t[k] end
local function safeGet(t,k)
    if type(t)~="table" then return nil end
    local ok,v=pcall(readKey,t,k)
    if ok then return v end
end
function A.setTracked(p,id,enabled)
    if not int(id) or id==0 or id>2147483647 or type(enabled)~="boolean" then return false end
    if enabled and A.isTracked(p,id) then return true end
    local scan=enabled and A.displaySnapshot(p)
    local qty=scan and safeGet(scan.units,id)
    if enabled and (not scan or scan.at<time()-maxDays*lifetime or not int(qty) or qty==0) then return false end
    if enabled then A.bindScanRealm(p,true) end
    local h=history(p,enabled)
    if not h then return false end
    if not enabled then
        h.tracked[id]=nil
        for _,r in ipairs(h.scans) do
            if type(r)=="table" and r.onlyTracked and type(r.prices)=="table" then r.prices[id]=nil end
        end
        return true
    end
    local count=0
    for _ in pairs(h.tracked) do count=count+1 end
    if count>=maxTracked then return false,"limit" end
    local own=snapshot(p)
    local since=own and own.at or scan.at
    for _,r in ipairs(h.scans) do
        if type(r)=="table" and not r.onlyTracked and int(r.at) then since=r.at break end
    end
    local name=safeGet(scan.names,id)
    h.tracked[id]={name=type(name)=="string" and name~="" and name or A.itemTitle(p,id),since=since}
    return true
end
function A.scanSeries(p,id,days)
    local points={}
    if not key(p) or not int(id) or id==0 or id>2147483647 then return points end
    days=math.max(1,math.min(maxDays,tonumber(days) or maxDays))
    local now=time()
    local cutoff=now-days*lifetime
    local latest=snapshot(p)
    local h=history(p)
    local tracked=h and h.tracked[id]
    local other=A.externalSeries and A.externalSeries(p,id,days) or {}
    local cursor,prior=1,0
    local function point(at,price)
        if not int(at) or at<cutoff or at<=prior or at>now then return end
        if not int(price) or price==0 or price>10000000000 then price=nil end
        points[#points+1]={at=at,price=price}
        prior=at
    end
    -- Both series are chronological. For simultaneous scans prefer the
    -- local observation, including a gap if there was no buyout.
    local function mergeBefore(at)
        while cursor<=#other do
            local r=other[cursor]
            if type(r)=="table" and int(r.at) then
                if r.at>=at then break end
                point(r.at,r.price)
            end
            cursor=cursor+1
        end
    end
    local function append(r)
        if type(r)~="table" or not int(r.at) or r.at<cutoff or r.at>latest.at
            or type(r.prices)~="table" then return end
        if r.onlyTracked and not (type(tracked)=="table" and int(tracked.since) and tracked.since<=r.at) then return end
        mergeBefore(r.at)
        point(r.at,r.prices[id])
    end
    if latest then
        if h then for _,r in ipairs(h.scans) do append(r) end end
        append(latest)
    end
    mergeBefore(now+1)
    return points
end
local function refresh()
    if A.updateScanner and not pcall(A.updateScanner) then A.err="scanner-ui" end
end
local function stop(reason,code,row)
    if not request then return false end
    -- Keep only public counters and a fixed reason code. Never retain the
    -- auction response, seller data or exception contents for diagnostics.
    local job=request.job
    local now=time()
    report={code=code or reason or "ok",row=row,retries=request.retries,at=now,elapsed=now-request.start,
        read=job and job.index or 0,size=job and job.size or 0,ignored=job and job.ignored or 0}
    request,issue=nil,reason
    refresh()
    return true
end
function A.auctionDiagnostic()
    if not report then return " ahRead="..(request and "pending" or "-") end
    return " ahRead="..report.code.." rows="..report.read.."/"..report.size
        ..(report.row and " row="..report.row or "").." retries="..report.retries
        .." skippedPrices="..report.ignored.." elapsed="..report.elapsed.."s"
end
function A.cancelNativeScan() return stop("cancelled") end
function A.marketChanged(p)
    if request and request.owner==p then stop("cancelled") end
end
local function current(p)
    return p and p==A.p and p==A.live and A.lastCharacter and UnitGUID("player")==A.lastCharacter
end
local function valid(r)
    if not r or request~=r then return false end
    if not opened or not current(r.owner) or r.key~=key(r.owner) or r.owner.build~=r.build
        or database()~=r.db or r.guid~=A.lastCharacter then
        stop("cancelled")
        return false
    end
    -- Waiting for the server and processing the local list have separate
    -- budgets. A slow response must not consume the time needed to read it.
    if r.lastProgress then
        if time()-r.lastProgress>=readTimeout then
            stop("timeout","stalled")
            return false
        end
    elseif time()-r.start>=responseTimeout then
        -- An empty replica is no answer yet. Name it if nothing else came.
        stop("timeout",r.empty and "empty" or "noResponse")
        return false
    end
    return true
end
A.registerScanClock(function()
    local db=_G[A.saved]
    return type(db)=="table" and db.version==2 and db.auctionRequested
end)
function A.nativeStatus(p)
    if request then valid(request) end
    local db=database()
    local wait=A.scanWait(time(),cooldown)
    local ah=C_AuctionHouse
    local state="ready"
    if not db or not current(p) or not key(p) then state="market"
    elseif request then state=request.job and "reading" or "waiting"
    elseif not opened then state="closed"
    elseif type(ah)~="table" or type(ah.ReplicateItems)~="function"
        or type(ah.GetNumReplicateItems)~="function" or type(ah.GetReplicateItemInfo)~="function"
        or not C_Timer or type(C_Timer.After)~="function" then state="unsupported"
    elseif wait>0 then state="cooldown"
    elseif type(ah.IsThrottledMessageSystemReady)=="function" then
        local ok,ready=pcall(ah.IsThrottledMessageSystemReady)
        if not ok or not ready then state="busy" end
    end
    local last=A.displaySnapshot(p)
    -- A newer compatible scan supersedes the error in the browser only.
    -- Keep the local attempt available under Diagnostics.
    if issue and last and last.at>report.at then return state,wait,nil,nil,last end
    return state,wait,issue,request and request.job,last,report and report.code
end

-- Replication fields 1/3/10/16/17 are name, stack size, stack buyout, sale
-- status and item ID. Count bid-only lots in supply but never as price quotes.
local function readLot(ah,i,job,s,old)
    local ok,name,_,qty,_,_,_,_,_,_,buyout,_,_,_,_,_,status,id=pcall(ah.GetReplicateItemInfo,i)
    if not ok then return "read" end
    if status==1 then return end
    -- Validate before touching totals. Only an uncounted lot can be retried.
    if status~=0 then return "status" end
    if not int(id) or id<1 or id>2147483647 then return "item" end
    if not int(qty) or qty<1 or not int(s.total+qty) then return "quantity" end
    if not int(buyout) then return "buyout" end
    if not s.units[id] then s.count=s.count+1 end
    s.units[id]=(s.units[id] or 0)+qty
    s.auctions[id]=(s.auctions[id] or 0)+1
    s.total=s.total+qty
    if not s.names[id] and type(name)=="string" and name~="" then s.names[id]=name end
    if buyout>0 then
        local price=math.max(1,math.floor(buyout/qty+.5))
        if price>10000000000 then job.ignored=job.ignored+1 return end
        if not s.prices[id] then
            s.priced=s.priced+1
            local before=old and old.prices[id]
            if int(before) and before>0 and before<=10000000000 then s.previous[id]=before end
        end
        if not s.prices[id] or price<s.prices[id] then s.prices[id]=price end
    end
end

-- Revisit only the client's existing replica. All retries share a single
-- budget and never call ReplicateItems or reset the inactivity timer.
local function retry(r,fn,code,row)
    local delay=retryDelays[r.retries+1]
    if not delay then stop("incomplete",code,row) return end
    r.retries=r.retries+1
    r.waiting=true
    C_Timer.After(delay,function()
        if not valid(r) then return end
        r.waiting=nil
        fn(r)
    end)
    refresh()
end
-- Look at an empty replica again now and then in case the client fills it
-- without another notification. This never uses the retry budget.
local function poll(r,fn)
    if r.polling then return end
    r.polling=true
    C_Timer.After(emptyPoll,function()
        r.polling=nil
        if valid(r) and not r.job and not r.waiting then fn(r) end
    end)
end
local function listSize(ah)
    local ok,size=pcall(ah.GetNumReplicateItems)
    if not ok or not int(size) then return nil,"count" end
    if size==0 then return nil,"empty" end
    return size
end
local function read(r)
    -- Even while waiting to retry missing lots, a changed row count
    -- invalidates the indexes already read from this replica.
    if not valid(r) or (r.waiting and not r.job) then return end
    local ah=C_AuctionHouse
    if type(ah)~="table" then stop("incomplete","api") return end
    local size,why=listSize(ah)
    if r.job then
        -- The client may repeat the event as uncached item names arrive.
        if why=="empty" or (size and r.job.size~=size) then stop("incomplete","changed") end
        return
    end
    -- Before the first rows arrive, an empty list is not a reply. Keep
    -- waiting for the next notification within the response budget.
    if why=="empty" then r.empty=true poll(r,read) return end
    r.lastProgress=r.lastProgress or time()
    if not size then retry(r,read,why) return end
    local job={index=0,size=size,ignored=0}
    r.job=job
    local old=snapshot(r.owner)
    local s={version=1,build=r.build,at=time(),prices={},units={},auctions={},names={},
        previous={},total=0,count=0,priced=0}
    local cursor,rows,missing,problem=0,nil,{},nil
    local batch
    local function unchanged()
        if not valid(r) then return false end
        if C_AuctionHouse~=ah then stop("incomplete","api") return false end
        local count,reason=listSize(ah)
        if not count and reason~="empty" then retry(r,batch,reason) return false end
        if count~=size then stop("incomplete","changed") return false end
        return true
    end
    local function step()
        if not unchanged() then return end
        local started=debugprofilestop and debugprofilestop()
        local limit=rows and #rows or size
        local before=cursor
        for pos=cursor+1,math.min(cursor+400,limit) do
            local i=rows and rows[pos] or pos-1
            local reason=readLot(ah,i,job,s,old)
            if reason then
                missing[#missing+1]=i
                problem=problem or reason
            else
                job.index=job.index+1
            end
            cursor=pos
            if started and debugprofilestop()-started>=3 then break end
        end
        if not valid(r) then return end
        if cursor>before then r.lastProgress=time() end
        if cursor<limit then return true end
        if #missing>0 then
            local reason=problem
            cursor,rows,missing,problem=0,missing,{},nil
            job.retrying=true
            retry(r,batch,reason,rows[1]+1)
            return
        end
        if not unchanged() then return end
        if s.count==0 then stop("incomplete","inactive") return end
        if job.index~=size then stop("incomplete","changed") return end
        local db=r.db
        if type(db.auctionScans)~="table" then db.auctionScans={} end
        A.bindScanRealm(r.owner,true)
        archive(r.owner,old,s.at)
        db.auctionScans[r.key]=s
        stop(nil)
    end
    batch=function()
        local success,more=pcall(step)
        if request~=r then return end
        if not success then stop("incomplete","internal")
        elseif more then
            C_Timer.After(0,batch)
            local percent=math.floor(job.index*100/size)
            if job.percent~=percent then job.percent=percent refresh() end
        end
    end
    batch()
end

function A.startNativeScan()
    local p=A.live
    if A.nativeStatus(p)~="ready" then return false end
    local r={owner=p,key=key(p),build=p.build,guid=A.lastCharacter,start=time(),db=database(),retries=0}
    request,issue,report=r,nil,nil
    local ok,result=pcall(C_AuctionHouse.ReplicateItems)
    if not ok or result==false then
        if request==r then stop("denied") end
        return false
    end
    if request~=r then return false end
    r.db.auctionRequested=r.start
    r.sent=true
    C_Timer.After(responseTimeout,function() valid(r) end)
    refresh()
    if r.received then read(r) end
    return true
end
-- Bid, posting or favourite errors share this event. Only a busy,
-- unavailable or failing auction house ends a pending full scan.
local function fatalError(code)
    local e=type(Enum)=="table" and Enum.AuctionHouseError
    e=type(e)=="table" and e or {}
    return code~=nil and (code==(e.IsBusy or 7) or code==(e.Unavailable or 8) or code==(e.DatabaseError or 10))
end
local events=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_LOGIN","PLAYER_LOGOUT","AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED",
    "AUCTION_HOUSE_DISABLED","AUCTION_HOUSE_SHOW_ERROR","AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
    "REPLICATE_ITEM_LIST_UPDATE"}) do
    pcall(events.RegisterEvent,events,event)
end
events:SetScript("OnEvent",function(_,event,code)
    if event=="REPLICATE_ITEM_LIST_UPDATE" then
        if request then
            if request.sent then read(request) else request.received=true end
        end
        return
    end
    if event=="PLAYER_LOGIN" or event=="PLAYER_LOGOUT" then
        opened,request,issue,report=false,nil,nil,nil
    elseif event=="AUCTION_HOUSE_SHOW" then
        opened=true
    elseif event=="AUCTION_HOUSE_CLOSED" or event=="AUCTION_HOUSE_DISABLED" then
        opened=false
        if stop("cancelled") then return end
    elseif event=="AUCTION_HOUSE_SHOW_ERROR" and request and not request.job and fatalError(code) then
        stop("denied")
        return
    end
    refresh()
end)
