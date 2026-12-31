-- Bounded dynamic programming over skill levels and per-path resource ledgers.
local _, A = ...
local C=A.calc
local floor,min=math.floor,math.min
local reasons={
    skill_range={"Skill, Ziel oder Maximum fehlt","Missing skill, target or cap"},
    trainer={"Ausbildung nötig","Training required"}, threshold={"Skillgrenze","Skill threshold"},
    probability={"Skillchance unbekannt","Unknown skill chance"}, zero={"Keine Skillchance","No skill chance"},
    no_route={"Keine Route gefunden","No route found"},
    sale_limit={"Verkaufslimit","Sales limit"}, pending={"Bindung unbekannt","Unknown binding"},
    low_demand={"Geringer Absatz, kein Händlererlös","Low sales volume, no vendor proceeds"},
    no_proceeds={"Kein Erlös nach Gebühren","No proceeds after fees"},
    deposit={"Gold für Kaution fehlt","Insufficient cash for deposit"}
}
for code,pair in pairs(reasons) do C.reasons[code]=pair end

-- The shared engine tracks runs per recipe. A group can also be consumed
-- inside a subcraft. Keep its use on the same cloned ledger as materials.
local produce=C.produce
function C.produce(x,old,r,n,...)
    local group=r and r.cooldownGroup
    if not group then return produce(x,old,r,n,...) end
    if n>1 or old.timers and old.timers[group] then return nil,"cooldown" end
    local nextState=C.clone(old)
    nextState.timers=nextState.timers or {}
    nextState.timers[group]=true
    return produce(x,nextState,r,n,...)
end

-- This addon's calculator uses the merchant for known supplies. Track unused
-- units of a purchased pack on each branch, separate from crafted surplus.
local marketBuy=C.buy
function C.buy(x,old,id,n,onlyAH,replacement)
    local bundle=x.skill and not onlyAH and x.p.vendorBundles and x.p.vendorBundles[id]
    if not bundle then return marketBuy(x,old,id,n,onlyAH,replacement) end
    if not C.tick(x) then return nil,"work_limit" end
    if (x.p.bound or {})[id] then return nil,"bound" end
    if x.o.available and not replacement then return nil,"stock" end
    local s=C.clone(old)
    local spare=s.vendorSpare and s.vendorSpare[id] or 0
    local packs=math.ceil(math.max(0,n-spare)/bundle.size)
    local bought=packs*bundle.size
    C.charge(s,packs*bundle.cost)
    C.add(s.vendor,id,bought)
    if bundle.size>1 then
        s.vendorSpare=s.vendorSpare or {}
        s.vendorSpare[id]=spare+bought-n
    end
    return s
end

-- Fractions are reduced before accumulating expected attempts. Never round
-- down a material requirement on an inexact intermediate.
local function gcd(a,b)
    while b~=0 do a,b=b,a%b end
    return a
end
local function plus(old,n,d)
    local g=gcd(old[2],d)
    local num=old[1]*(d/g)+n*(old[2]/g)
    local den=old[2]*(d/g)
    if not C.int(num) or not C.int(den) then return nil end
    local h=gcd(num,den)
    return {num/h,den/h}
end
local function ceilRatio(pair)
    local n,d=pair[1],pair[2]
    return floor(n/d)+(n%d>0 and 1 or 0)
end

local function rank(a,mode,bagWeight,bagCraft)
    local s=a.state
    if mode=="net" then return s.netCash or s.cost-s.revenue end
    if mode=="fast" then return s.totalRuns end
    if mode=="inventory" then return s.cash-(bagWeight or 0)*(s.stockUsed-(bagCraft or 1)*s.totalRuns) end
    if mode=="time" then return s.time end
    if mode=="count" then return a.total[1]/a.total[2]+s.totalRuns-a.crafts end
    return s.cash
end

-- Leveling is a cash-flow projection, separate from the historical engine
-- contract which charges opportunity cost for consuming owned materials.
-- Revalue only the unused outputs left in this path. Never post or spend
-- projected proceeds while calculating a route. Existing bags are not for sale.
-- The default AH cap models market demand. Only explicit per-item limits
-- also apply to vendor sales. Select one destination for each product.
local function vendorOffer(p,id,n,why)
    local npc=p.npc and p.npc[id]
    if not C.int(npc) or npc==0 then return 0,why end
    local amount=min(n,p.limit and p.limit[id] or n)
    return amount,amount<n and "sale_limit" or nil,npc
end

-- Rates are thousandths of a unit per day per AH. Missing data leaves the
-- normal comparison intact. Only the resale side is affected.
local minimumDaily=50*1000
local function offer(p,id,n,cap,slots)
    if p.unknownItems and p.unknownItems[id] then return 0,"pending" end
    local limit=p.limit and p.limit[id] or cap
    if not C.int(limit) then return 0,"range" end
    if p.limit and p.limit[id]==0 then return 0,"sale_limit" end
    if p.bound and p.bound[id] then return vendorOffer(p,id,n,"bound") end
    local rate=p.saleRates and p.saleRates[id]
    if C.int(rate) and rate<minimumDaily then return vendorOffer(p,id,n,"low_demand") end
    local price=p.prices[id]
    if not C.int(price) or price==0 then return 0,"sale" end
    if not C.int(p.fee) or p.fee>=10000 then return 0,"fee" end
    local amount=min(n,limit,slots)
    local why=amount<n and (slots<limit and "deposit" or "sale_limit") or nil
    -- If no deposit is affordable, compare against the expected AH value
    -- anyway. Lack of cash never justifies dumping valuable goods.
    local quoted=amount>0 and amount or min(n,limit>0 and limit or n)
    local gross=price*quoted
    local fee=C.fee(gross,p.fee)
    local lost=quoted*(p.lost or 0)
    if not fee or not C.int(lost) then return 0,"range" end
    local npc=p.npc and p.npc[id]
    if gross-fee-lost<=quoted*(C.int(npc) and npc or 0) then
        return vendorOffer(p,id,n,"no_proceeds")
    end
    return amount,why,nil,gross,fee,lost
end

local function projectSales(x,s,out)
    local p=x.p
    local deposit=p.deposit or 0
    local cap=x.o.saleCap or 5
    local slots=math.huge
    local ids=C.keys(s.extras)
    if x.o.budget and deposit>0 then
        slots=math.max(0,floor((x.o.budget-s.cash)/deposit))
        -- With limited deposits, prioritize the highest AH proceeds.
        local function proceeds(id)
            local price=p.prices[id] or 0
            return price-(C.fee(price,p.fee) or 0)
        end
        table.sort(ids,function(a,b)
            local left,right=proceeds(a),proceeds(b)
            return left>right or left==right and a<b
        end)
    end
    local income,reserved=0,0
    for _,id in ipairs(ids) do
        local n=s.extras[id]
        if n>0 then
            local amount,why,npc,gross,fee,lost=offer(p,id,n,cap,slots)
            if npc then
                local take=amount*npc
                if not C.int(income+take) then
                    amount,why=0,"range"
                else
                    income=income+take
                    if out then
                        out.vendorSell[id]=amount
                        out.vendorRevenue=out.vendorRevenue+take
                    end
                end
            elseif amount>0 then
                local take=gross-fee-lost
                if not C.int(income+take) or not C.int(reserved+amount*deposit) then
                    amount,why=0,"range"
                else
                    income=income+take
                    reserved=reserved+amount*deposit
                    slots=slots-amount
                    if out then
                        out.sell[id]=amount
                        out.sales[id]={units=amount,price=p.prices[id],gross=gross,fee=fee,lost=lost,revenue=take}
                    end
                end
            end
            if out and amount<n then
                out.keep[id]=n-amount
                out.holdReason[id]=why
            end
        end
    end
    return income,reserved
end

-- Reconcile confirmed products at the target with the same per-item caps,
-- binding checks, deposits and fee rounding as the original forecast.
function A.planSurplus(p,o,extras)
    local out={keep={},sell={},sales={},holdReason={},vendorSell={},vendorRevenue=0}
    out.revenue,out.deposit=projectSales({p=p,o=o},{cash=0,extras=extras},out)
    return out
end

local function purchaseCost(x,id,skip,n)
    local levels=C.levels(x,id)
    if not levels then return x.p.prices[id]*n end
    local total=0
    for _,tier in ipairs(levels) do
        local available=tier[2]-skip
        skip=math.max(-available,0)
        if available>0 then
            local take=min(n,available)
            total=total+take*tier[1]
            n=n-take
            if n==0 then break end
        end
    end
    return total
end

-- Reconstruct full details only for the selected path. An action sequence is
-- topologically ordered by Calc.produce: required subcrafts precede their user.
local function explain(x,out,state)
    local p=x.p
    out.buyCost,out.vendorCost,out.actions={}, {}, {}
    out.made,out.used,out.keep,out.sell,out.sales,out.holdReason={},{},{},{},{},{}
    out.vendorSell,out.vendorRevenue={},0
    out.inventory=out.inventory or {}
    if not state then return out end
    out.count=out.count+state.totalRuns-out.crafts
    out.crafts=state.totalRuns
    out.stockUsed=state.stockUsed
    out.revenue,out.deposit=projectSales(x,state,out)
    out.replacement,out.cost,out.net=state.cost,state.cash,state.cash-out.revenue
    local bought={}
    for i,step in ipairs(out.steps) do
        step.buyCost,step.vendorCost,step.made,step.sell={},{},{},{}
        for id,n in pairs(step.shopping) do
            step.buyCost[id]=purchaseCost(x,id,bought[id] or 0,n)
            C.add(bought,id,n)
            out.buyCost[id]=(out.buyCost[id] or 0)+step.buyCost[id]
        end
        for id,n in pairs(step.vendor) do
            local bundle=p.vendorBundles and p.vendorBundles[id]
            step.vendorCost[id]=bundle and (n/bundle.size)*bundle.cost or n*p.vendor[id]
            out.vendorCost[id]=(out.vendorCost[id] or 0)+step.vendorCost[id]
        end
        for j,action in ipairs(step.actions) do
            action.step,action.sub=i,j<#step.actions
            out.actions[#out.actions+1]=action
            local r=p.recipes[action.id]
            if r.output and C.int(r.yield) and r.yield>0 then
                local qty=action.crafts*r.yield
                action.made=qty
                C.add(out.made,r.output,qty)
                C.add(step.made,r.output,qty)
                C.add(step.fromCrafts,r.output,qty)
                if step.fromCrafts[r.output]==0 then step.fromCrafts[r.output]=nil end
            end
        end
        step.cost=step.cash
        if x.o.tick then x.o.tick() end
    end
    for id,n in pairs(out.made) do
        C.add(out.used,id,n-(state.extras[id] or 0))
    end
    -- Older products feed later recipes first. Allocate the surplus in
    -- route order so repeated items and subcrafts share the same AH cap.
    local toUse,toSell,toVendor=C.copy(out.used),C.copy(out.sell),C.copy(out.vendorSell)
    local function take(pool,id,n)
        local left=pool[id] or 0
        local qty=min(left,n)
        pool[id]=left-qty
        return qty
    end
    for _,step in ipairs(out.steps) do
        step.revenue,step.used,step.keep=0,{},{}
        step.vendorSell,step.vendorRevenue={},0
        for _,act in ipairs(step.actions) do
            if act.made then
                local id=p.recipes[act.id].output
                act.used=take(toUse,id,act.made)
                act.sell=take(toSell,id,act.made-act.used)
                act.vendorSell=take(toVendor,id,act.made-act.used-act.sell)
                act.keep=act.made-act.used-act.sell-act.vendorSell
                C.add(step.used,id,act.used)
                C.add(step.sell,id,act.sell)
                C.add(step.vendorSell,id,act.vendorSell)
                C.add(step.keep,id,act.keep)
                if act.sell>0 then
                    -- Charge the difference of cumulative fees to avoid
                    -- rounding the same stack once per recipe or step.
                    local price=p.prices[id]
                    local sold=out.sell[id]-toSell[id]
                    local fee=C.fee(sold*price,p.fee)-C.fee((sold-act.sell)*price,p.fee)
                    step.revenue=step.revenue+act.sell*(price-(p.lost or 0))-fee
                end
                if act.vendorSell>0 then step.vendorRevenue=step.vendorRevenue+act.vendorSell*p.npc[id] end
            end
        end
        step.revenue=step.revenue+step.vendorRevenue
        step.net=step.cash-step.revenue
    end
    return out
end

local function train(x,a,skill)
    local base=C.clone(a.state)
    if skill<a.cap then return base,a.cap,0 end
    local t=(x.p.training or {})[a.cap]
    if not t or not C.int(t.cap) or t.cap<=a.cap or not C.int(t.cost) or (t.level or 0)>(x.p.level or 0) then return end
    for _,k in ipairs(t.required or {}) do if not (x.p.flags or {})[k] then return end end
    C.charge(base,t.cost)
    local fee=t.cost
    if t.book then
        -- The book is the course and its vendor price the course cost. It is
        -- paid once, as the purchase under Shopping, never also as a fee.
        fee=0
        if (x.p.stock[t.book] or 0)>0 then C.add(base.inventory,t.book,1)
        else C.add(base.vendor,t.book,1) end
    end
    if t.materials then
        for _,id in ipairs(C.keys(t.materials)) do
            local have=math.max(0,(x.p.stock[id] or 0)-(base.inventory[id] or 0))
            local used=min(have,t.materials[id])
            C.add(base.inventory,id,used)
            base.stockUsed=base.stockUsed+used
            if used<t.materials[id] then
                local purchase,err=C.buy(x,base,id,t.materials[id]-used)
                if not purchase then return nil,nil,nil,err,id end
                base=purchase
            end
        end
    end
    return base,t.cap,fee
end

-- Smallest n with P(no gain in n independent crafts) <= 10%. Basis
-- points are discrete, so all branches can share the same small cache.
local attemptsByChance={[10000]=1}
function A.reserveAttempts(bp)
    if not C.int(bp) or bp==0 or bp>10000 then return end
    local n=attemptsByChance[bp]
    if not n then
        local miss=(10000-bp)/10000
        n=math.max(1,math.ceil(math.log(.1)/math.log(miss)))
        -- Check the adjacent integer at a floating-point boundary.
        if n>1 and miss^(n-1)<=.1 then n=n-1 end
        if miss^n>.1 then n=n+1 end
        attemptsByChance[bp]=n
    end
    return n
end
-- One gain treated as a separate block. Used by price diagnostics too.
function A.reserveFirst(bp,points,totalDelta)
    if not C.int(points) or points<1 or not C.int(totalDelta) or totalDelta<1 then return end
    local single=A.reserveAttempts(bp)
    if not single or bp==10000 or points>=totalDelta then return single end
    local risk=1-.9^(points/totalDelta)
    local miss=(10000-bp)/10000
    local n=math.max(1,math.ceil(math.log(risk)/math.log(miss)))
    if miss^n>risk then n=n+1 end
    return n
end
local function chance(r,skill)
    if skill<(r.start or 0) or (r.stop and skill>=r.stop)
        or (not r.learned and r.learnAt and skill<r.learnAt) then return nil,"threshold" end
    local bp=r.estimated and r.skillBands and A.estimatedChance(r.skillBands,skill)
        or (r.prob or {})[skill]
    if not bp and type(r.p)=="number" and r.p>=0 and r.p<=1 then bp=floor(r.p*10000+.5) end
    if not C.int(bp) or bp>10000 then return nil,"probability" end
    if bp==0 then return nil,"zero" end
    return bp
end

-- A block of d skill points out of D needs success probability .9^(d/D).
-- Conditional on finishing each previous block, the product for the route
-- is therefore >= .9. A new recipe or skill cap starts a separate block:
-- attempts left over before a switch cannot pay for the next recipe.
--
-- Within a block we can carry attempts across ranks. For independent gains
-- with probability p at the current rank, the cumulative probability of
-- needing at most j misses is F(j) = p * previous(j) + (1-p) * F(j-1).
-- Each success also costs one craft, even when it awards several points.
local function routeReserve(x,a,r,bp,skill,to,cap)
    local span=x.o.target-x.o.skill
    local prior=a.step and a.step.id==r.id and a.cap==cap and a.reserve
    local start=prior and prior.start or skill
    local misses=prior and prior.misses or 0
    local previous=prior and prior.cdf
    if bp==10000 then return 1,prior or {start=start,misses=0} end
    if span==to-skill then return A.reserveAttempts(bp) end

    -- Different material choices can share the same probability curve.
    -- This cache only lives for the current skill level.
    local key=prior or 0
    local cache=x.curves[key]
    if not cache then cache={} x.curves[key]=cache end
    local index=bp*(span+1)+(to-skill)
    local known=cache[index]
    if known then
        if type(known)=="number" then return known end
        return known.quantity,known
    end
    local required=.9^((to-start)/span)
    local p=bp/10000
    -- If even this single gain cannot fit the table, avoid building it.
    -- This also avoids repeatedly iterating the entire tail at tiny odds.
    local limit=4096
    if (1-p)^limit>1-required then limit=0 end
    local ceiling=previous and previous[#previous] or 1
    local cdf,value,needed={},0
    for i=1,limit do
        -- Holding the previous CDF flat past the stored tail is a lower
        -- bound. It cannot turn a short reserve into a successful plan.
        local before=previous and previous[i] or ceiling
        value=value+p*(before-value)
        cdf[i]=value
        if not needed and value>=required then needed=math.max(misses,i-1) end
        if needed and (to==x.o.target or ceiling-value<1e-12 or i==limit) then
            local nextCurve={start=start,misses=needed,quantity=1+needed-misses,cdf=cdf}
            cache[index]=nextCurve
            return nextCurve.quantity,nextCurve
        end
        if i%128==0 and x.o.tick then x.o.tick() end
    end
    -- Very long tails: close the previous block and reserve this gain
    -- independently, still using its proportional share of the route risk.
    cache[index]=A.reserveFirst(bp,to-skill,span)
    return cache[index]
end

-- A prerequisite which itself grants a skill gain in this scenario must
-- compete as an explicit skill step. Hiding it under a later recipe could
-- buy extra materials and recommend another craft after reaching the goal.
-- Leave the recipe index cached by Calc.new untouched for other projections.
local function preparation(x)
    if not x.o.leveling or not next(x.sources) then return end
    local changing={}
    for id,list in pairs(x.sources) do
        for _,r in ipairs(list) do
            if r.prof==x.o.prof then changing[id]=list break end
        end
    end
    if not next(changing) then return end
    x.sources=C.copy(x.sources)
    return function(skill)
        for id,list in pairs(changing) do
            local usable={}
            for _,r in ipairs(list) do
                if r.prof~=x.o.prof or chance(r,skill)~=10000 or (r.points or 1)<1 then
                    usable[#usable+1]=r
                end
            end
            x.sources[id]=usable
        end
    end
end

local function advance(x,a,r,skill,base,cap,training)
    local p=x.p
    local bp,why=chance(r,skill)
    if not bp then return nil,why end
    local points=r.points or 1
    if not C.int(points) or points<1 then return nil,"range" end
    local to=min(cap,x.o.target,skill+points)
    local n,d,reserve=10000,bp
    if x.o.leveling and x.o.scenario=="reserve" and not p.offline then
        -- A color alone is not a measured probability. Keep its explicit
        -- allowance instead of inventing a confidence level for that step.
        if r.estimated and not r.skillBands and r.tries then n=r.tries
        else n,reserve=routeReserve(x,a,r,bp,skill,to,cap) end
        d=1
    end
    local old=a.expected[r.id] or {0,1}
    local expected=plus(old,n,d)
    local total=plus(a.total,n,d)
    if not expected or not total then return nil,"range" end
    local qty=ceilRatio(expected)-ceilRatio(old)
    local s,err=C.produce(x,base,r,qty,nil,0,true)
    if not s then return nil,err end
    local rev=0
    local limit=(p.limit or {})[r.output] or 0
    if x.o.leveling then
        -- Earlier skill crafts and excess from subcrafts are available as
        -- reagents on subsequent steps. Only fixed outputs can be allocated.
        if r.output and C.int(r.yield) and r.yield>0 then
            local made=qty*r.yield
            if not C.int((s.extras[r.output] or 0)+made) then return nil,"range" end
            C.add(s.extras,r.output,made)
        end
        s.netCash=s.cash-projectSales(x,s)
    elseif p.prices[r.output] and r.yield and r.yield>0 and not (p.bound or {})[r.output] and limit>0 then
        local units=min(qty*r.yield,limit-(base.sold[r.output] or 0))
        local gross=units*p.prices[r.output]
        local fee=C.fee(gross,p.fee)
        if fee and gross>fee+units*(p.lost or 0) then
            rev=gross-fee-units*(p.lost or 0)
            C.add(s.sold,r.output,units)
            s.revenue=s.revenue+rev
            s.deposit=s.deposit+units*(p.deposit or 0)
        end
    end
    err=C.guard(x,s)
    if err then return nil,err end
    local cost=s.cost and s.cost-a.state.cost
    local step={id=r.id,from=skill,to=to,count=n/d,
        crafts=qty,cash=s.cash-a.state.cash,cost=cost,net=cost and cost-rev,revenue=rev,training=training,
        stock=C.diff(a.state.inventory,s.inventory),shopping=C.diff(a.state.shopping,s.shopping),
        vendor=C.diff(a.state.vendor,s.vendor),alternatives={}}
    if x.o.leveling then
        -- Keep only this edge's actions to avoid copying the entire history
        -- at every branch. Explanations are built after the search.
        if cap~=a.cap then step.trainTo=cap end
        step.actions,s.actions=s.actions,{}
        step.bp=bp
        if not next(r.alternatives or {}) then
            step.inputs=C.copy(r.inputs)
            step.actions[#step.actions].inputs=step.inputs
        end
    end
    local attempts=C.copy(a.expected)
    attempts[r.id]=expected
    return {cap=cap,state=s,previous=a,step=step,total=total,expected=attempts,crafts=a.crafts+qty,reserve=reserve}
end

-- Gathering is a manual interval, never a recipe or a stochastic craft.
-- Resume at the next possible smelting recipe, rank boundary or target.
local function gather(x,a,skill,base,cap,training,candidates)
    local err=C.guard(x,base)
    if err then return nil,err end
    local to=min(cap,x.o.target)
    for _,r in ipairs(candidates) do
        if r.start and r.start>skill and r.start<to and chance(r,r.start) then to=r.start end
    end
    base.netCash=base.cash-projectSales(x,base)
    local step={id=0,gather=x.o.gather,from=skill,to=to,training=training,trainTo=cap~=a.cap and cap or nil,
        cash=base.cash-a.state.cash,actions={},alternatives={},stock=C.diff(a.state.inventory,base.inventory),
        shopping=C.diff(a.state.shopping,base.shopping),vendor=C.diff(a.state.vendor,base.vendor)}
    return {cap=cap,state=base,previous=a,step=step,total=a.total,expected=a.expected,crafts=a.crafts}
end

local function finish(a,skill,limited,blocked,reason)
    if not a then return {steps={},reason=reason,blocked=blocked,limited=limited,shopping={},vendor={}} end
    local s=a.state
    local out={skill=skill,cash=s.cash,cost=s.cost,net=s.cost and s.cost-s.revenue,revenue=s.revenue,
        shopping=s.shopping,vendor=s.vendor,vendorSpare=s.vendorSpare or {},inventory=s.inventory,steps={},actions=s.actions,time=s.time,
        count=a.total[1]/a.total[2],crafts=a.crafts,limited=limited,blocked=blocked,reason=reason,
        deposit=s.deposit}
    while a.step do
        if a.step.gather then
            out.gather=a.step.gather
            -- Keep the end of the crafting portion distinct from a manual tail.
            if not reason and out.skill==a.step.to then out.skill=a.step.from out.manualTo=skill end
        end
        if a.step.actions then
            -- Consumption = carried in + made here - carried out. Add this
            -- step's production in explain(), once the winning path is known.
            a.step.fromCrafts={}
            local before=a.previous.state.extras
            for id,n in pairs(before) do
                C.add(a.step.fromCrafts,id,n-(a.state.extras[id] or 0))
            end
            for id,n in pairs(a.state.extras) do
                if not before[id] then C.add(a.step.fromCrafts,id,-n) end
            end
        end
        table.insert(out.steps,1,a.step)
        a=a.previous
    end
    return out
end

-- Expand a small set of alternative input selections before searching. A
-- zero-cost owned reagent could be more valuable on a later step that offers
-- no substitute. Large option products retain a greedy fallback with access
-- to all original alternatives, including any omitted by the branch cap.
local function includeVariants(candidates,r)
    if not next(r.alternatives or {}) then
        candidates[#candidates+1]=r
        return false
    end
    local variants={{}}
    local trimmed=false
    for _,id in ipairs(C.keys(r.inputs or {})) do
        local choices,seen={id},{[id]=true}
        for _,other in ipairs(r.alternatives[id] or {}) do
            if not seen[other] then choices[#choices+1]=other seen[other]=true end
        end
        local expanded={}
        for _,variant in ipairs(variants) do
            for _,item in ipairs(choices) do
                if #expanded==8 then trimmed=true break end
                local inputs=C.copy(variant)
                C.add(inputs,item,r.inputs[id])
                expanded[#expanded+1]=inputs
            end
        end
        variants=expanded
    end
    for _,inputs in ipairs(variants) do
        local v=C.copy(r)
        v.inputs,v.alternatives=inputs,nil
        candidates[#candidates+1]=v
    end
    if trimmed then candidates[#candidates+1]=r end
    return trimmed
end

local function search(p,o)
    local start,target=o.skill,o.target
    local x
    local function result(a,skill,limited,blocked,reason)
        local out=finish(a,skill,limited,blocked,reason)
        out.trainingItem=blocked.trainingItem
        if o.leveling then return explain(x or {p=p},out,a and a.state) end
        return out
    end
    if not o.prof or not C.int(start) or not C.int(target) or not C.int(o.cap)
        or start>o.cap or target<start then return result(nil,start,false,{},"skill_range") end
    if target-start>600 then return result(nil,start,true,{},"work_limit") end
    local procurement=o
    if o.leveling and o.mode=="net" then
        -- Compare procurement branches by new spending. Unknown replacement
        -- prices of stock must not block an otherwise affordable path.
        procurement=C.copy(o)
        procurement.mode="cash"
    end
    x=C.new(p,procurement,true)
    local prepare=preparation(x)
    local width=target-start<=10 and 64 or 8
    local candidates={}
    local limited,serial=false,0
    for _,id in ipairs(C.keys(p.recipes)) do
        local recipe=p.recipes[id]
        if recipe.prof==o.prof then
            if o.leveling then limited=includeVariants(candidates,recipe) or limited
            else candidates[#candidates+1]=recipe end
        end
    end
    local bySkill,activeEdges,empty={},0,{}
    for _,r in ipairs(candidates) do
        local lo=start
        if type(r.start)=="number" and r.start>lo then lo=math.ceil(r.start) end
        if not r.learned and type(r.learnAt)=="number" and r.learnAt>lo then lo=math.ceil(r.learnAt) end
        local hi=target-1
        if type(r.stop)=="number" then hi=min(hi,math.ceil(r.stop)-1) end
        for s=lo,hi do
            local list=bySkill[s]
            if not list then list={} bySkill[s]=list end
            list[#list+1]=r
            activeEdges=activeEdges+1
        end
    end
    if o.leveling then
        -- Bound the typical number of expansions using active skill-recipe
        -- pairs instead of the entire profession catalog at every rank.
        local candidatesPerPath=math.max(1,activeEdges)
        width=min(width,math.max(1,floor(8000/candidatesPerPath)))
    end
    local frontier={[start]={{state=C.ledger(),cap=o.cap,total={0,1},expected={},crafts=0,order=0}}}
    local function sort(a,b)
        local av,bv=rank(a,o.mode,o.bagWeight,o.bagCraft),rank(b,o.mode,o.bagWeight,o.bagCraft)
        if av~=bv then return av<bv end
        if a.state.cash~=b.state.cash then return a.state.cash<b.state.cash end
        if o.leveling then
            -- Inventory First never adds crafts just to sell more products.
            if o.mode=="inventory" and a.state.totalRuns~=b.state.totalRuns then
                return a.state.totalRuns<b.state.totalRuns
            end
            if a.state.netCash~=b.state.netCash then return a.state.netCash<b.state.netCash end
            if a.state.totalRuns~=b.state.totalRuns then return a.state.totalRuns<b.state.totalRuns end
        end
        return a.order<b.order
    end
    local best,farthest,blocked,reason
    for skill=start,target do
        x.rank=skill
        local group=frontier[skill]
        if group then
            frontier[skill]=nil
            table.sort(group,sort)
            best,farthest,blocked,reason=group[1],skill,{},nil
            if skill==target then return result(best,skill,limited,blocked) end
            if prepare then prepare(skill) end
            x.curves={}
            if #group>width then limited=true end
            for index=1,min(#group,width) do
                local a=group[index]
                local base,cap,training,err,item=train(x,a,skill)
                if not base then
                    reason=err or "trainer"
                    blocked[0],blocked.trainingItem=reason,item
                else
                    local valid={}
                    local active=bySkill[skill] or empty
                    for position,r in ipairs(active) do
                        -- Batch cheap checks across active recipes. Each viable
                        -- edge still pays for produce() and procurement.
                        if x.exhausted or (not o.leveling or position%16==1) and not C.tick(x) then break end
                        local nextNode,why=advance(x,a,r,skill,base,cap,training)
                        if nextNode then
                            serial=serial+1
                            nextNode.order=serial
                            valid[#valid+1]=nextNode
                        else
                            blocked[r.id]=why
                            if not reason or o.leveling and
                                (reason=="threshold" or reason=="zero" or reason=="probability") then reason=why end
                        end
                    end
                    if #valid==0 and not reason and #active<#candidates then reason="threshold" end
                    if o.gather and #valid==0 and not x.exhausted then
                        local node,why=gather(x,a,skill,base,cap,training,candidates)
                        if node then
                            serial=serial+1
                            node.order=serial
                            valid[1]=node
                        else reason=why blocked[0]=why end
                    end
                    if o.leveling then table.sort(valid,sort) end
                    for _,node in ipairs(valid) do
                        local step=node.step
                        local seen={[step.id]=true}
                        for _,other in ipairs(valid) do
                            if not seen[other.step.id] then
                                step.alternatives[#step.alternatives+1]=other.step.id
                                seen[other.step.id]=true
                            end
                            if o.leveling and #step.alternatives>=3 then break end
                        end
                        local g=frontier[step.to] or {}
                        g[#g+1]=node
                        if #g>width*3 then
                            limited=true
                            table.sort(g,sort)
                            for k=#g,width+1,-1 do g[k]=nil end
                        end
                        frontier[step.to]=g
                    end
                end
                if x.exhausted then
                    -- A multi-point edge may already have reached the
                    -- target. Preserve all fully evaluated paths, including
                    -- those just queued before the work limit was reached.
                    for reached=target,skill+1,-1 do
                        local paths=frontier[reached]
                        if paths then
                            table.sort(paths,sort)
                            return result(paths[1],reached,true,{},reached<target and "work_limit" or nil)
                        end
                    end
                    return result(best,skill,true,blocked,"work_limit")
                end
                -- Backtracking needs the ledger and step, not the CDF.
                a.reserve=nil
            end
        end
    end
    return result(best,farthest,limited,blocked,reason or (#candidates==0 and "profession" or "no_route"))
end

local function betterPath(mode,a,b)
    local reached,other=a.manualTo or a.skill,b.manualTo or b.skill
    if reached~=other then return reached>other end
    if mode=="net" and a.net~=b.net then return a.net<b.net end
    if mode=="fast" and a.crafts~=b.crafts then return a.crafts<b.crafts end
    if a.cash~=b.cash then return a.cash<b.cash end
    if a.net~=b.net then return a.net<b.net end
    return a.crafts<b.crafts
end

-- Inventory First starts from the Upfront spend route. It may use more owned
-- materials for at most 10 percent more upfront gold and never more crafts.
-- Each owned unit is credited with a copper weight and each craft charged a
-- multiple of it. A weighted objective suits the bounded search. Hard limits
-- there run out early on long routes. The craft charge avoids detours over
-- low-chance recipes that use two or more owned units per craft.
A.bagExtraPercent=10
local function bagRoute(p,o)
    local upfront=C.copy(o)
    upfront.mode="cash"
    local base=A.plan(p,upfront)
    if not base.skill or not C.int(base.cash) then return base end
    local spare=-(base.stockUsed or 0)
    for _,n in pairs(p.stock or {}) do spare=spare+n end
    if spare<=0 then return base end
    local reached=base.manualTo or base.skill
    local limit=base.cash+floor(base.cash*A.bagExtraPercent/100)
    local best=base
    local function try(weight,craft)
        local opts=C.copy(o)
        opts.bagWeight,opts.bagCraft=weight,craft
        local r=search(p,opts)
        if not r.skill or (r.manualTo or r.skill)<reached or r.cash>limit or r.crafts>base.crafts then return end
        if r.stockUsed>best.stockUsed or r.stockUsed==best.stockUsed
            and (r.cash<best.cash or r.cash==best.cash and r.crafts<best.crafts) then
            r.limited=r.limited or base.limited
            best=r
        end
    end
    -- Scale by the spare gold per unit left in the bags. The bounded search
    -- is not monotonic in the weight, so each setting gets its own route.
    -- These four settings found the best tested route on five sample routes
    -- and stayed within both limits on four further professions.
    local weight=math.max(1,limit-base.cash)/spare
    for _,setting in ipairs({{4,1},{16,1},{4,3},{16,3}}) do try(weight*setting[1],setting[2]) end
    return best
end

function A.plan(p,o)
    if o.leveling and o.mode=="inventory" then return bagRoute(p,o) end
    local path=search(p,o)
    local specialized=o.mode=="fast"
    if not o.leveling or not path.skill or not (specialized or o.mode=="cash" or o.mode=="net") then return path end

    -- A trimmed frontier can discard a prefix that pays off later. Buying
    -- a component to save a craft can also exhaust the budget too early.
    -- Check the cost routes against the same snapshot and original goal.
    if not path.limited and not (specialized and path.reason and o.budget) then return path end
    local other=C.copy(o)
    local function compare(mode)
        other.mode=mode
        local alt=search(p,other)
        if betterPath(o.mode,alt,path) then
            alt.limited=alt.limited or path.limited
            path=alt
        end
    end
    if o.mode~="cash" then compare("cash") end
    if o.mode~="net" then compare("net") end
    return path
end

