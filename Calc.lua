-- Shared procurement. All prices are copper per unit. A branch owns its ledger.
local _, A = ...
local C = {}
A.calc = C
local floor, ceil, min = math.floor, math.ceil, math.min
local function int(n)
    return type(n)=="number" and n>=0 and n<=9007199254740991 and n==floor(n)
end
C.int = int

local function copy(t)
    local out={}
    for k,v in pairs(t or {}) do out[k]=v end
    return out
end
C.copy=copy

function C.keys(t)
    local a={}
    for k in pairs(t) do a[#a+1]=k end
    table.sort(a)
    return a
end

local function add(t,k,n)
    if n~=0 then t[k]=(t[k] or 0)+n end
end
C.add=add

function C.diff(before,after)
    local d={}
    for k,v in pairs(after) do add(d,k,v-(before[k] or 0)) end
    return d
end

function C.ledger()
    return {cash=0,cost=0,revenue=0,deposit=0,time=0,shopping={},vendor={},inventory={},
        runs={},sold={},extras={},unlocked={},actions={},totalRuns=0,stockUsed=0}
end

function C.clone(s)
    local x={}
    for k,v in pairs(s) do x[k]=type(v)=="table" and copy(v) or v end
    return x
end

function C.charge(s,n)
    s.cash=s.cash+n
    if s.cost then s.cost=s.cost+n end
end

function C.fee(gross,bp)
    if not int(gross) or not int(bp) or bp>=10000 then return nil end
    return floor(gross/10000)*bp+floor((gross%10000)*bp/10000)
end

function A.sale(p,r,n,cost)
    local price=p.prices[r.output]
    if not int(price) or not int(cost) or not int(n) or n==0 or not int(r.yield) or r.yield==0 then return nil end
    local gross=price*r.yield*n
    local fee=C.fee(gross,p.fee)
    if fee then return gross,fee,gross-fee-cost end
end

local explanations={
    recipe={"Rezept fehlt","Missing recipe"}, unlearned={"Rezept fehlt oder Lernkosten unbekannt","Not learned or unknown unlock cost"},
    actor={"Kein verfügbarer Charakter","No eligible character"}, level={"Charakterstufe","Character level"},
    cooldown={"Abklingzeit","Cooldown"}, requirement={"Voraussetzung fehlt","Missing requirement"},
    bound={"Gebunden","Bound"}, stock={"Bestand zu klein","Insufficient stock"},
    price={"Materialpreis fehlt","Missing material price"}, depth={"Angebot zu klein","Insufficient offers"},
    budget={"Budget überschritten","Over budget"}, time={"Zeit fehlt oder überschritten","Unknown or excessive time"},
    cycle={"Rezeptzyklus","Recipe cycle"}, work_limit={"Rechenlimit","Calculation limit"},
    replacement={"Bestandswert unbekannt","Stock value unknown"}, ingredients={"Zutaten unbekannt","Unknown ingredients"},
    range={"Zahl außerhalb des Bereichs","Number out of range"}, fee={"Gebühr fehlt","Missing fee"},
    sale={"Verkaufspreis fehlt","Unknown sale price"}, yield={"Ausbeute unbekannt","Unknown yield"},
    profession={"Beruf nicht passend","Profession mismatch"}
}
C.reasons=explanations
function A.reason(code)
    local words=explanations[code]
    if words then return A.t and A.t(words[1],words[2]) or words[2] end
    return code or ""
end

-- A.project builds immutable calculation inputs. Do not retain live snapshots.
local indices=setmetatable({},{__mode="k"})
function C.new(p,opts,skill)
    local x={p=p,o=opts or {},skill=skill,work=0,tiers={},sources={}}
    if x.o.chain~=false then
        if p.source and indices[p] then
            x.sources=indices[p]
            return x
        end
        for _,id in ipairs(C.keys(p.recipes or {})) do
            local r=p.recipes[id]
            if r.output and int(r.yield) and r.yield>0 and (r.learned or r.learnAt and int(r.unlock)) then
                local list=x.sources[r.output] or {}
                list[#list+1]=r
                x.sources[r.output]=list
            end
        end
        if p.source then indices[p]=x.sources end
    end
    return x
end

function C.tick(x)
    x.work=x.work+1
    if x.o.tick then x.o.tick() end
    if x.work>100000 then x.exhausted=true return false end
    return true
end

function C.check(x,r,learn)
    if not r then return "recipe" end
    if not r.learned and (not learn or x.o.known~=false or not int(r.unlock) or not r.source) then return "unlearned" end
    if r.actor and (x.o.direct or learn or not (x.p.actors or {})[r.actor]) then return "actor" end
    if (r.level or 0)>(x.p.level or 0) then return "level" end
    if (r.cooldown or 0)>0 then return "cooldown" end
    for _,flag in ipairs(r.required or {}) do
        if not (x.p.flags or {})[flag] then return "requirement" end
    end
end

function C.guard(x,s)
    if not int(s.cash+s.deposit) or (s.cost and not int(s.cost)) then return "range" end
    if x.o.budget and s.cash+s.deposit>x.o.budget then return "budget" end
    if x.o.seconds and (not s.time or s.time>x.o.seconds) then return "time" end
    if x.skill and x.o.mode=="time" and not s.time then return "time" end
    if not s.cost and (not x.skill or x.o.mode=="net") then return "replacement" end
end

local procurementKeys={count="totalRuns",fast="totalRuns",time="time",net="cost",cash="cash",inventory="cash"}
-- Inventory First credits each owned unit with a copper weight and charges
-- each craft a multiple of it. The planner bounds the result by gold and crafts.
local function bagScore(x,s)
    return s.cash-(x.o.bagWeight or 0)*(s.stockUsed-(x.o.bagCraft or 1)*s.totalRuns)
end
local function better(x,a,b)
    if not b then return true end
    if x.skill and x.o.mode=="inventory" then
        local left,right=bagScore(x,a),bagScore(x,b)
        if left~=right then return left<right end
        return a.cash<b.cash
    end
    local k=x.skill and procurementKeys[x.o.mode or "cash"] or "cost"
    if a[k]==b[k] then return a.cash<b.cash end
    return a[k]<b[k]
end

-- A live projection (A.project sets p.source) never buys at a quote below
-- one copper. Synthetic backend jobs keep the API's zero-cost tiers.
local function quote(x,n)
    return int(n) and (n>=1 or not x.p.source)
end

function C.levels(x,id)
    if x.tiers[id] then return x.tiers[id] end
    local levels=(x.p.tiers or {})[id]
    if not levels then return nil end
    local sorted={}
    for _,tier in ipairs(levels) do
        if quote(x,tier[1]) and int(tier[2]) and tier[2]>0 then sorted[#sorted+1]=tier end
    end
    table.sort(sorted,function(a,b) return a[1]<b[1] end)
    x.tiers[id]=sorted
    return sorted
end

-- Remaining levels determine the opportunity value of owned materials.
local function replacementValue(x,id,n,skip)
    if n==0 then return 0 end
    local reserved=C.ledger()
    reserved.shopping[id]=skip
    local valuation=C.buy(x,reserved,id,n,false,true)
    return valuation and valuation.cash
end

-- Existing tier reservations are accounted for across the whole plan.
function C.buy(x,old,id,n,onlyAH,replacement)
    if not C.tick(x) then return nil,"work_limit" end
    if (x.p.bound or {})[id] then return nil,"bound" end
    if x.o.available and not replacement then return nil,"stock" end
    local s=C.clone(old)
    local vendor=(x.p.vendor or {})[id]
    if onlyAH or not quote(x,vendor) then vendor=nil end
    local levels=C.levels(x,id)
    if levels then
        local skip=s.shopping[id] or 0
        for _,tier in ipairs(levels) do
            local price,qty=tier[1],tier[2]
            if vendor and vendor<=price then break end
            if skip>=qty then skip=skip-qty
            else
                local take=min(n,qty-skip)
                skip=0
                C.charge(s,price*take)
                add(s.shopping,id,take)
                n=n-take
                if n==0 then break end
            end
        end
        local stock=s.inventory[id]
        if not replacement and stock and s.cost then
            local before=replacementValue(x,id,stock,old.shopping[id])
            local after=replacementValue(x,id,stock,s.shopping[id])
            s.cost=before and after and s.cost+after-before or nil
        end
        if n==0 then return s end
    elseif not onlyAH then
        local price=x.p.prices[id]
        if quote(x,price) and (not vendor or price<vendor) then
            C.charge(s,n*price)
            add(s.shopping,id,n)
            return s
        end
    end
    if not vendor then return nil,levels and "depth" or "price" end
    C.charge(s,n*vendor)
    add(s.vendor,id,n)
    return s
end

-- Also compare mixed purchases and crafts at price and batch boundaries.
local function splitPoints(x,s,id,n,r)
    local size=r.yield
    local seen,result={},{}
    local function include(q)
        if q>=0 and q<n and not seen[q] then
            result[#result+1]=q
            seen[q]=true
        end
    end
    include(0)
    include(n%size)
    if r.runs then include(n-(r.runs-(s.runs[r.id] or 0))*size) end
    local available=-(s.shopping[id] or 0)
    for _,tier in ipairs(C.levels(x,id) or {}) do
        if not C.tick(x) then break end
        available=available+tier[2]
        if available>0 and available<n then
            include(available)
            include(available-(available-n)%size)
        end
        if available>=n or #result>=16 then break end
    end
    -- In a skill reserve the remaining owned reagents may cover just part
    -- of the batch. Compare buying the rest of the component against making
    -- it all. A partially covered run can still beat buying its entire yield.
    if x.o.leveling and n>size and not x.o.available and #result<16
        and (x.p.prices[id] or (x.p.vendor or {})[id] or C.levels(x,id)) then
        local function reagent(item,qty)
            if not int(qty) or qty==0 then return end
            local function boundary(units)
                if units<=0 or #result>=16 then return end
                include(n-floor(units/qty)*size)
                if units%qty~=0 then include(n-ceil(units/qty)*size) end
            end
            local units=(s.extras[item] or 0)+(s.vendorSpare and s.vendorSpare[item] or 0)
            if x.o.stock~=false then
                units=units+((x.p.stock or {})[item] or 0)-(s.inventory[item] or 0)
            end
            boundary(units)
            units=units-(s.shopping[item] or 0)
            for _,tier in ipairs(C.levels(x,item) or {}) do
                if #result>=16 or not C.tick(x) then break end
                units=units+tier[2]
                boundary(units)
                if units>=ceil(n/size)*qty then break end
            end
        end
        for _,item in ipairs(C.keys(r.inputs or {})) do
            reagent(item,r.inputs[item])
            for _,other in ipairs((r.alternatives or {})[item] or {}) do
                reagent(other,r.inputs[item])
            end
            if #result>=16 then break end
        end
    end
    table.sort(result)
    return result
end

local function acquire(x,old,id,n,path,depth,actor)
    if depth>24 then return nil,"work_limit" end
    if actor and (x.p.bound or {})[id] then return nil,"bound" end
    if not int(n) then return nil,"range" end
    -- Both buy and produce charge work and clone their input. A leveling
    -- branch only needs an intermediate copy if it actually consumes stock.
    local s=old
    local extra=min(n,old.extras[id] or 0)
    local used=old.inventory[id] or 0
    local take=x.o.stock~=false and min(n-extra,((x.p.stock or {})[id] or 0)-used) or 0
    if extra>0 or take>0 or not x.o.leveling or n==0 then
        if not C.tick(x) then return nil,"work_limit" end
        s=C.clone(old)
        if extra>0 then
            local left=(s.extras[id] or 0)-extra
            s.extras[id]=left>0 and left or nil
        end
        n=n-extra
        if take>0 then
            add(s.inventory,id,take)
            -- Only materials already in bags count, never crafted surpluses,
            -- purchased packs or the patterns used to unlock a recipe.
            s.stockUsed=s.stockUsed+take
            if s.cost then
                local before=replacementValue(x,id,used,s.shopping[id])
                local after=replacementValue(x,id,used+take,s.shopping[id])
                s.cost=after and before and s.cost+after-before or nil
            end
            n=n-take
        end
    end
    if n==0 then return s end
    local best,reason=C.buy(x,s,id,n)
    if best then
        reason=C.guard(x,best)
        if reason then best=nil end
    end
    if x.o.chain~=false then
        if path[id] then
            if best then return best end
            return nil,"cycle"
        end
        path[id]=true
        for _,r in ipairs(x.sources[id] or {}) do
            for _,purchase in ipairs(splitPoints(x,s,id,n,r)) do
                local initial=s
                if purchase>0 then initial=C.buy(x,s,id,purchase) end
                if initial then
                    local needed=n-purchase
                    local runs=ceil(needed/r.yield)
                    local train=x.o.leveling and x.rank and r.prof==x.o.prof and r.learnAt and x.rank>=r.learnAt
                    local candidate,err=C.produce(x,initial,r,runs,path,depth+1,train)
                    if candidate then
                        add(candidate.extras,id,runs*r.yield-needed)
                        if better(x,candidate,best) then best=candidate end
                    elseif reason=="price" or err=="cycle" then reason=err end
                end
            end
        end
        path[id]=nil
    end
    if best then return best end
    return nil,reason
end

function C.produce(x,old,r,n,path,depth,learn)
    if not C.tick(x) then return nil,"work_limit" end
    local reason=C.check(x,r,learn)
    if reason then return nil,reason end
    if r.actor and (x.p.bound or {})[r.output] then return nil,"bound" end
    if not r.inputs or not next(r.inputs) or r.incomplete then return nil,"ingredients" end
    if not int(n) or n==0 then return nil,"range" end
    if not path then path={} if r.output then path[r.output]=true end end
    local s=C.clone(old)
    if r.runs and (s.runs[r.id] or 0)+n>r.runs then return nil,"cooldown" end
    add(s.runs,r.id,n)
    s.totalRuns=s.totalRuns+n
    if not r.learned and not s.unlocked[r.id] then
        if r.pattern then
            if ((x.p.stock or {})[r.pattern] or 0)>(s.inventory[r.pattern] or 0) and x.o.stock~=false then
                add(s.inventory,r.pattern,1)
            else
                local purchase,err=C.buy(x,s,r.pattern,1)
                if not purchase then return nil,err end
                s=purchase
            end
        else
            C.charge(s,r.unlock)
        end
        s.unlocked[r.id]=true
    end
    C.charge(s,n*(r.overhead or 0))
    local seconds=r.seconds or r.time
    s.time=s.time and int(seconds) and seconds>0 and s.time+seconds*n or nil
    -- Retain the actual reagent choice for both planners. Different steps
    -- can use different alternatives as the stock is consumed.
    local chosen=next(r.alternatives or {}) and {}
    for _,id in ipairs(C.keys(r.inputs)) do
        local qty=r.inputs[id]
        if not int(qty) or qty<1 then return nil,"ingredients" end
        local options={id}
        for _,other in ipairs((r.alternatives or {})[id] or {}) do options[#options+1]=other end
        local best,err,pick
        for _,item in ipairs(options) do
            local candidate,why=acquire(x,s,item,n*qty,path,depth or 0,r.actor)
            if candidate then
                why=C.guard(x,candidate)
                if not why and better(x,candidate,best) then best,pick=candidate,item end
            end
            err=why or err
        end
        if not best then return nil,err end
        if chosen then add(chosen,pick,qty) end
        s=best
    end
    s.actions[#s.actions+1]={id=r.id,crafts=n,actor=r.actor or "self",inputs=chosen or nil}
    return s
end

function A.cost(p,r,n,chain,tick,useBags)
    if not r then return nil end
    -- For a skill recipe compare the cash still needed, even if an owned
    -- material has no replacement quote. Market comparisons keep full prices.
    local x=C.new(p,{stock=useBags==true,chain=not not chain,tick=tick},useBags)
    local copyRecipe=copy(r)
    copyRecipe.learned=true
    copyRecipe.id=copyRecipe.id or 0
    local s=C.produce(x,C.ledger(),copyRecipe,n)
    if s then return s.cash end
end

