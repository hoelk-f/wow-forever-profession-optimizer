-- The planner works on disposable snapshots. No derived prices, plans, or
-- estimates are written to either addon's SavedVariables.
local _,A=...
A.skillPlanner=true
local C,tr=A.calc,A.t
A.openHint=tr("Berufe scannen","Scan Professions")
-- Old profiles can still have options.mode from the retired settings.
-- Only an explicit selection in the current settings changes the default.
A.routeModes={"net","cash","fast","inventory"}
function A.routeMode(p)
    local mode=p and p.options and p.options.routeMode
    for _,key in ipairs(A.routeModes) do
        if key==mode then return key end
    end
    return "net"
end
local min,max,floor=math.min,math.max,math.floor
local function idle() end
local function units(t,id) return t and t[id] or 0 end
-- The Forever game font has no arrow glyph. Use the same words in both views.
function A.skillRange(first,last)
    return (first or "—")..tr(" bis "," to ")..(last or "—")
end
function A.plannerMoney(n)
    if n==nil then return "—" end
    local v=floor(math.abs(n)+.5)
    local coins=C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString or GetCoinTextureString
    if coins then return (n<0 and "-" or "")..coins(v,11) end
    return A.money(n)
end
local money=A.plannerMoney
function A.amount(n)
    if not n then return "—" end
    return (string.format("%.2f",n):gsub("%.",","):gsub(",00$",""))
end
function A.itemTitle(q,id)
    local item=not q.offline and A.items[id]
    return (item and item.title) or (q.names and q.names[id]) or ("#"..id)
end
-- Build 71619, SpellEffect 118, tier 2. Trainer offers from Efficient
-- Games (CC BY 4.0), see docs/CATALOG.md. Values are spell and player level.
local journeyman={
    [129]={3274,0}, [164]={3100,10}, [165]={3104,10}, [171]={3101,10},
    [182]={2368,0}, [185]={3102,0}, [186]={2576,0}, [197]={3909,10},
    [202]={4037,10}, [333]={7412,10}, [356]={7731,10}, [393]={8617,0},
}
-- Goal validation, item discovery and the solver must use the same path
-- through training. Never advance the player's observed rank or saved cap.
local higherRanks={
    [129]={7924,10846}, [164]={3538,9785}, [165]={3811,10662}, [171]={3464,11611},
    [182]={3570,11993}, [185]={3413,18260}, [186]={3564,10248}, [197]={3910,12180},
    [202]={4038,12656}, [333]={7413,13920}, [356]={7732,18248}, [393]={8618,10768},
}
local books={[129]=16084,[185]=16072,[356]=16083}
local clamlette={[12207]=12,[7974]=10,[8932]=20}
local triageLessons={[10841]=240,[18629]=260,[18630]=290}
local gathering={
    [182]=tr("Kräuter sammeln","Gather herbs"), [186]=tr("Erz abbauen","Mine ore"),
    [356]=tr("Angeln","Fish"), [393]=tr("Kürschnern","Skin beasts"),
}
function A.rankMaterials(p,prof,ids)
    local pr=p.professions and p.professions[prof]
    if not books[prof] or not pr or not pr.cap or not A.hasCatalog(p,prof) then return end
    if pr.cap<=150 then ids[books[prof]]=true end
    if prof==185 and pr.cap<=225 then for item in pairs(clamlette) do ids[item]=true end end
end
local function coursesFor(p,prof)
    local courses=(p.courses or {})[prof] or {}
    local tier=journeyman[prof]
    local pr=(p.professions or {})[prof]
    if not tier or not pr or (pr.cap~=75 and pr.cap~=150 and pr.cap~=225)
        or not A.hasCatalog(p,prof) then return courses end
    local result=A.copy(courses)
    local function course(cap,spell,rank,cost,level,source)
        if cap<pr.cap or result[cap] then return end
        local seen=p.trainerOffers and p.trainerOffers[spell]
        if not source and type(seen)=="table" and seen.prof==prof and seen.build==p.build and seen.rank==rank
            and C.int(seen.cost) and seen.cost>0 and seen.cost<=10000000000 then cost=seen.cost end
        result[cap]={cap=cap+75,cost=cost,level=level,forecast=true,source=source or "trainer",spell=spell}
    end
    course(75,tier[1],50,500,tier[2])
    local ranks,book=higherRanks[prof],books[prof]
    if book then
        local price=(p.vendor or {})[book] or 10000
        course(150,ranks[1],125,units(p.stock,book)>0 and 0 or price,prof==356 and 20 or 0,"book")
        course(225,ranks[2],225,0,35,"quest")
        if result[150] and result[150].forecast then result[150].book=book end
        if prof==185 and result[225] and result[225].forecast then result[225].materials=clamlette end
    else
        course(150,ranks[1],125,5000,tier[2]>0 and 20 or 0)
        course(225,ranks[2],200,50000,tier[2]>0 and 35 or 0)
    end
    return result
end
function A.ceiling(p,prof)
    local pr=p and (p.professions or {})[prof]
    if not pr or not C.int(pr.cap) then return end
    local cap=pr.cap
    local courses=coursesFor(p,prof)
    while courses[cap] and C.int(courses[cap].cap) and courses[cap].cap>cap
        and (courses[cap].forecast or (courses[cap].level or 0)<=(p.level or 0)) do cap=courses[cap].cap end
    if higherRanks[prof] and A.hasCatalog(p,prof) then return min(cap,300) end
    return min(cap,10000)
end
function A.startSkill(p,prof)
    local pr=p and (p.professions or {})[prof]
    if pr and C.int(pr.skill) then return pr.skill end
end
function A.goal(p,prof)
    local cap=A.ceiling(p,prof)
    local rank=cap and A.startSkill(p,prof)
    if not C.int(rank) or rank>cap then return end
    local target=(p.targets or {})[prof]
    -- Preserve an explicitly chosen target when a multi-point craft overshoots it.
    if C.int(target) then return target end
    return min(rank+5,cap)
end
function A.setGoal(p,prof,n)
    local cap=A.ceiling(p,prof)
    local rank=cap and A.startSkill(p,prof)
    if not C.int(rank) or rank>cap then
        return false,tr("Berufe scannen und Beruf wählen.","Scan Professions and choose a profession.")
    end
    if C.int(n) and n>cap then
        local course=coursesFor(p,prof)[cap]
        if course and n<=course.cap and (course.level or 0)>(p.level or 0) then
            return false,tr("Ausbildung erfordert Charakterstufe ","Training requires character level ")..course.level
        end
    end
    if not C.int(n) or n<rank or n>cap or n-rank>600 then
        return false,tr("Ziel zwischen ","Choose a target between ")..rank..tr(" und "," and ")..min(cap,rank+600)
    end
    p.targets=p.targets or {}
    p.targets[prof]=n
    return true
end

-- Keep only result events for this player's selected path. Clamp new products
-- to their net increase in bags; prior inventory never becomes a sale suggestion.
function A.beginRun(p,prof,target,report,resetPlan)
    if not p or p.offline or p.incompatible or not (p.professions or {})[prof] or not C.int(target) then return end
    if report and (report.prof~=prof or report.target~=target) then return end
    if not A.startSkill(p,prof) then return end
    local run=p.workshopRun
    if not run or run.prof~=prof or run.target~=target or run.build~=p.build then
        run={prof=prof,target=target,build=p.build,base={},made={},planCrafts={},planMade={},started=time()}
        p.workshopRun=run
    elseif resetPlan then
        run.planCrafts={}
        run.planMade={}
    else
        run.planCrafts=run.planCrafts or {}
        run.planMade=run.planMade or {}
    end
    if report then
        for _,act in ipairs(report.out.actions or {}) do
            local r=report.q.recipes[act.id]
            if r and r.output then
                if run.base[r.output]==nil then run.base[r.output]=units(p.stock,r.output) end
                run.sources=run.sources or {}
                run.sources[r.output]=run.sources[r.output] or {}
                run.sources[r.output][r.prof]=true
            end
        end
    end
    return run
end
function A.noteCraft(data)
    local p=A.live
    local run=p and p.workshopRun
    if not run or run.finished or p.offline or p.incompatible or p.build~=run.build or type(data)~="table" or data.isEnchant
        or not C.int(data.quantity) or data.quantity<1 or data.quantity>1000000
        or not run.base[data.itemID] or not A.lastCharacter or A.lastCharacter~=A.call(UnitGUID,"player") then return end
    local pr=A.openProfessionID()
    local source=run.sources and run.sources[data.itemID]
    if pr and (source and not source[pr] or not source and pr~=run.prof) then return end
    C.add(run.made,data.itemID,data.quantity)
    run.planMade=run.planMade or {}
    run.planCrafts=run.planCrafts or {}
    C.add(run.planMade,data.itemID,data.quantity)
    C.add(run.planCrafts,data.itemID,1)
end
-- Once a real scan observes the target, unrelated later crafts must not be
-- included in this run. Reaching a forecast in the planner never closes it.
function A.afterScan(p)
    local run=p.workshopRun
    if not run or p.incompatible or run.finished then return end
    local pr=p.professions[run.prof]
    if pr and pr.skill and pr.skill>=run.target then run.finished=time() end
end

-- These are planning allowances per successful craft, not observed odds.
-- Without an end rank project just one skill-up.
local reserve={[0]=1,[1]=2,[2]=4}
local colors={[0]="Orange",[1]=tr("Gelb","Yellow"),[2]=tr("Grün","Green"),[3]=tr("Grau","Gray")}
-- Use the same verified thresholds in the planner and the per-craft display.
-- Never infer a percentage from a color-only planning allowance.
local function bandsFor(r)
    if r.catalogBands and r.canSkillUp==true then return A.skillBands(r) or r.catalogBands end
    if not r.learned or r.canSkillUp~=true or not C.int(r.observedSkill) then return end
    local bands=A.skillBands(r)
    if bands then return bands end
    local yellow=r.observedYellow
    local source=tr("Farbwechsel","Observed color change")
    -- Verified Forever recipe thresholds (see docs/DATA-SOURCES.md).
    if not yellow and ((r.id==3861 and r.trivial==200) or (r.id==3768 and r.trivial==155)) then
        yellow=r.id==3768 and 130 or 170
        source=tr("Rezeptgrenzen","Recipe thresholds")
    end
    if not C.int(yellow) or not C.int(r.trivial) or yellow>=r.trivial then return end
    local green=floor((yellow+r.trivial)/2)
    local rank=r.observedSkill
    if rank>=r.trivial or r.difficulty~=(rank<yellow and 0 or rank<green and 1 or 2) then return end
    return {yellow=yellow,green=green,grey=r.trivial,source=source}
end
-- At the profession cap WoW can report canSkillUp=false for every recipe.
-- That says nothing about the colour once the cap rises. Only a gray colour
-- or a rank at the recipe's gray limit keeps such an observation at zero.
-- Scans record the cap. Older records lack it. The current cap is then an
-- upper bound of the cap at the scan.
function A.capBlocked(r,cap)
    if type(r)~="table" or r.canSkillUp~=false then return false end
    local rank=r.observedSkill
    local limit=C.int(r.observedCap) and r.observedCap or cap
    if not C.int(rank) or not C.int(limit) or rank<limit then return false end
    if r.difficulty~=0 and r.difficulty~=1 and r.difficulty~=2 then return false end
    return not (C.int(r.trivial) and r.trivial>0 and rank>=r.trivial)
end
function A.skillChance(r,rank,cap)
    if not r or not C.int(rank) then return end
    if cap and rank>=cap then return 0,tr("Skillmaximum","Skill cap") end
    if r.difficulty==3 or C.int(r.trivial) and r.trivial>0 and rank>=r.trivial then
        return 0,colors[3]
    end
    if not r.learned and (not r.learnAt or rank<r.learnAt) then return end
    if r.canSkillUp~=true or rank~=r.observedSkill then return end
    if r.skillBands then
        return A.estimatedChance(r.skillBands,rank),r.skillBands.source
    end
    if r.difficulty==0 then return 10000,tr("Oranges Rezept","Orange recipe") end
end
function A.oddsText(bp)
    if not bp then return "—" end
    return (bp>0 and "≈ " or "")..A.amount(bp/100).." %"
end
local function skillInputs(q,o,tick)
    q.names={}
    local count=0
    for _,r in pairs(q.recipes) do
        if r.output then q.names[r.output]=r.name end
        if o.prof and r.prof==o.prof and C.int(o.skill) then
            if r.learned then count=count+1 end
            -- Fall back to the observed colour. Catalog thresholds already
            -- replaced the observation, including recipes without skill points.
            if not q.offline and not r.catalogBands and r.points~=0 and A.capBlocked(r,o.cap) then
                r.canSkillUp=true
            end
            if not q.offline then r.skillBands=bandsFor(r) end
            if not r.prob and not r.p then
                local eligible=r.canSkillUp==true and r.difficulty~=3 and (not r.catalog or r.points>0)
                local observed=C.int(r.observedSkill) and r.observedSkill or o.skill
                local stop=C.int(r.trivial) and r.trivial>0 and r.trivial
                r.start=max(observed,r.learnAt or 0)
                if not r.catalog then r.points=math.max(1,C.int(r.points) and r.points or 1) end
                r.stop=stop or (r.skillBands and r.skillBands.grey) or observed+1
                if eligible and r.stop>o.skill then
                    r.estimated=true
                    local bp=r.skillBands and A.estimatedChance(r.skillBands,o.skill)
                    r.tries=A.reserveAttempts(bp) or reserve[r.difficulty] or 1
                    r.p=bp and bp/10000 or 1/r.tries
                else
                    -- Unspecified odds are unknown, distinct from a known
                    -- zero chance. Only a client-confirmed gray recipe is zero.
                    r.p=nil
                end
            end
            -- Do not let a scenario revive a recipe the client already shows as gray.
            if not q.offline then
                if r.canSkillUp==false or r.difficulty==3 then r.p=0 r.prob=nil end
                if C.int(r.trivial) and r.trivial>0 then r.stop=min(r.stop or r.trivial,r.trivial) end
            end
        end
        tick()
    end
    return count
end
local function remaining(q,p,o,out,tick)
    local run=p.workshopRun
    local free={}
    if not run or p.offline or p.incompatible or run.prof~=o.prof or run.target~=o.target
        or run.build~=p.build or not o.target or not o.skill then return free,{},{} end
    for id,n in pairs(run.made) do
        local bags=units(p.stock,id)
        local new=min(n,max(0,bags-run.base[id]))
        -- Units assigned to a future recipe already appear under Shopping.
        local left=new-units(out.inventory,id)
        if left>0 then free[id]=left end
    end
    -- Wait for the observed rank. Projected skill gains never release current
    -- stock for sale. A price update can change the remaining route.
    if o.skill<o.target then return free,{},{} end
    local pricing=A.copy(q)
    pricing.saleRates=A.saleRates(p,q.market,free,tick)
    local actual=A.planSurplus(pricing,o,free)
    return actual.keep,actual.sell,actual.holdReason,actual.revenue,actual.vendorSell
end

local function noPlan(skill)
    return {skill=skill,crafts=0,steps={},actions={},inventory={},shopping={},vendor={},
        buyCost={},vendorCost={},made={},used={},keep={},sell={},sales={},vendorSell={},vendorRevenue=0,holdReason={}}
end
local function stopReason(out)
    if not out.reason or out.reason=="work_limit" or out.reason=="trainer" then return out.reason end
    local by={}
    for _,why in pairs(out.blocked or {}) do by[why]=true end
    for _,why in ipairs({"work_limit","budget","price","depth","time","requirement","cooldown","ingredients","trainer","probability","threshold"}) do
        if by[why] then return why end
    end
    return out.reason
end

-- Inspect just the next blocked craft. The selected path may already have
-- consumed stock and AH tiers, or made some of the materials itself. Asking
-- for a direct quote never explores new routes or changes the saved ledger.
local function materialIssue(x,out,r)
    local reason=C.check(x,r,true)
    if reason then return reason end
    local cost=out.cash or 0
    local function quote(id,need)
        local bags=max(0,units(x.p.stock,id)-units(out.inventory,id))
        local spare=max(0,units(out.made,id)-units(out.used,id))
        local buy=need-bags-spare
        if buy<=0 then return 0 end
        local ledger=C.ledger()
        ledger.shopping[id]=units(out.shopping,id)
        ledger.vendorSpare=out.vendorSpare
        local order,why=C.buy(x,ledger,id,buy)
        return order and order.cash,why
    end
    local bp=r.skillBands and A.estimatedChance(r.skillBands,out.skill)
    local tries=bp and A.reserveFirst(bp,min(r.points or 1,x.o.target-out.skill),x.o.target-x.o.skill) or r.tries or 1
    for _,id in ipairs(C.keys(r.inputs or {})) do
        if not C.int(r.inputs[id]) or r.inputs[id]==0 then return "ingredients" end
        local need=r.inputs[id]*tries
        local best,why=quote(id,need)
        local item=id
        for _,other in ipairs((r.alternatives or {})[id] or {}) do
            local amount,err=quote(other,need)
            if amount and (not best or amount<best) then best=amount
            elseif not best and why=="price" and err=="depth" then why,item=err,other end
        end
        if not best then return why,item end
        cost=cost+best
    end
    -- A failed unpriced alternative can mask a priced but unaffordable one.
    if x.o.budget and cost>x.o.budget then return "budget" end
end

local function diagnose(report)
    local out,fixed=report.out,report.fixed
    if out.trainingItem then return out.reason,out.trainingItem end
    local reason=stopReason(out)
    if reason~="price" and reason~="depth" then return reason end
    local opts=A.copy(report.o)
    opts.chain=false
    local x=C.new(report.q,opts,true)
    local blocked=out.blocked or {}
    report.priceBlocks={}
    local fallback,first,item
    for _,id in ipairs(C.keys(blocked)) do
        if blocked[id]=="price" or blocked[id]=="depth" then
            local r=report.q.recipes[id]
            if r then
                local why,material=materialIssue(x,out,r)
                if why=="price" or why=="depth" then
                    report.priceBlocks[id]=true
                    if not first then first,item=why,material end
                elseif not why and fixed and fixed.priceBlocks and fixed.priceBlocks[id] then
                    -- Another recipe may still lack prices. One now covered
                    -- option is enough to invite a new manual calculation.
                    return "recheck"
                elseif why then fallback=fallback or why end
            end
        end
    end
    return first or fallback or "no_route",item
end

-- The solver only runs for a deliberate plan request. Browsing the book or
-- reconciling actual results at the target requires no route search.
local function workshop(p,prof,tick,projection,calculate,fixed)
    tick=tick or idle
    -- Capture the objective before projection yields to the UI.
    local o=A.copy(p.options)
    o.mode=A.routeMode(p)
    local q=projection or A.project(p,tick)
    q.professions=q.professions or {}
    local pr=q.professions[prof]
    o.leveling,o.prof,o.tick=true,prof,tick
    o.scenario,o.stock="reserve",true
    if not p.offline and o.known==nil then o.known=false end
    -- Older profiles may still carry the retired toggle.
    o.chain=true
    o.saleCap=o.saleCap or 5
    o.skill,o.cap=A.startSkill(q,prof),pr and pr.cap
    local target=A.goal(q,prof)
    o.target=target and max(o.skill,target)
    q.training=coursesFor(q,prof)
    -- Forecast the level needed later without advancing the observed rank.
    local level=q.level or 0
    local cap=o.cap
    while cap and target and cap<target do
        local t=q.training[cap]
        if not t or not C.int(t.cap) or t.cap<=cap then break end
        if t.forecast then level=max(level,t.level) end
        cap=t.cap
    end
    -- A catalogue quote can exceed today's balance. Explicit budgets still apply.
    if not pr or not A.hasCatalog(p,prof) then o.budget=o.budget or q.gold
    else o.gather=gathering[prof] end
    local known=skillInputs(q,o,tick)
    local done=target and pr.skill>=target
    if done or fixed and fixed.target~=target then fixed=nil end
    local out
    if calculate then
        -- Price the full catalogue but expand only relevant recipes. The
        -- solver's bounded work budget should not go to inaccessible patterns.
        local book=A.copy(q)
        book.level=level
        book.recipes={}
        local outputs={}
        for id,r in pairs(q.recipes) do
            if not r.catalog or r.learned or (o.known==false and C.int(r.unlock)
                and r.learnAt and r.learnAt<(o.target or 0) and r.prof==prof) then
                book.recipes[id]=r
                if r.output then outputs[r.output]=true end
            end
        end
        book.saleRates=A.saleRates(p,q.market,outputs,tick)
        out=A.plan(book,o)
    elseif fixed then
        o.mode=fixed.o.mode
        out=fixed.out
    else out=noPlan(o.skill) end
    local report={q=q,prof=prof,pr=pr,o=o,out=out,known=known,target=target,
        requiredLevel=level>(q.level or 0) and level or nil}
    report.catalog=A.catalogCount(p,prof)
    report.fixed=fixed
    report.stop,report.missingItem=diagnose(report)
    report.unplanned=not calculate and not fixed and not done
    report.preview=target and not C.int((p.targets or {})[prof])
    report.done=done
    if report.done then o.target=target end
    report.held,report.actual,report.holdReason,report.readyRevenue,report.actualVendor=remaining(q,p,o,out,tick)
    report.actualVendor=report.actualVendor or {}
    if fixed then report.estimated=fixed.estimated
    elseif calculate then
        for _,step in ipairs(out.steps) do
            local recipe=q.recipes[step.id]
            if recipe and recipe.estimated then report.estimated=true end
        end
    end
    return report
end
function A.workshop(p,prof,tick,projection)
    return workshop(p,prof,tick,projection,true)
end
function A.inspectWorkshop(p,prof,tick,projection,fixed)
    return workshop(p,prof,tick,projection,false,fixed)
end

local function priceInfo(q,id)
    local source=(q.source or {})[id]
    if not source then return tr("Preis fehlt","No price") end
    if source=="manual" then source=tr("Manuell","Manual") end
    if source=="sync" then source=tr("Datenpaket","Data pack") end
    local stamp=(q.stamps or {})[id]
    local age=stamp and max(0,time()-stamp)
    return source,age and (age<60 and "< 1 min" or age<3600 and floor(age/60).." min" or floor(age/3600).." h") or "—"
end
local function names(q,ids)
    local labels={}
    for id,n in pairs(ids or {}) do
        if n>0 then labels[#labels+1]=n.."× "..A.itemTitle(q,id) end
    end
    table.sort(labels)
    return #labels>0 and table.concat(labels,", ") or "—"
end
local function merge(dst,src)
    for id,n in pairs(src or {}) do C.add(dst,id,n) end
end
local function skillSummary(r)
    local label=colors[r.difficulty] or tr("Farbe unbekannt","Color unknown")
    if r.p==0 then return label.."  ||  "..tr("Kein Skillpunkt","No skill gain") end
    if not r.tries then return label end
    return label.."  ||  "..r.tries.."× "..tr("für +","for +")..r.points
end
local function skillDetails(r)
    local limit=C.int(r.trivial) and r.trivial>0 and r.trivial or "—"
    local text=tr("Skillgrenze   ","Skill limit   ")..limit
    local bp=A.skillChance(r,r.observedSkill)
    if bp then
        text=text.."\n"..tr("Chance bei ","Chance at ")..r.observedSkill.."   "..A.oddsText(bp)
    end
    return text
end
-- Keep the chronological ledger intact. Only the display combines all
-- prerequisite actions for a given recipe across the whole route.
local function operation(r)
    return {r.name,item=r.output,id=r.id,icon=r.icon,crafts=0,needs={},training=0,
        disposition={used=0,sell=0,vendorSell=0,keep=0},
        toLearn=r.learned==false,materialPlan={buys={},vendor={},fromCrafts={},shared={}}}
end
-- A line can have multiple destinations. Count units of its own output, not
-- crafts or the entire step's surplus (which may contain other products).
local destinations={
    {"used",tr("Bedarf","Reuse"),"9bd8f1"},
    {"keep",tr("Behalten","Keep"),"e6e3db"},
    {"sell","AH","7de3ba"},
    {"vendorSell",tr("Händler","Vendor"),"ffcc6b"},
}
local function useText(row)
    local labels,sort={},{}
    for _,dest in ipairs(destinations) do
        local n=row.disposition[dest[1]]
        if n>0 then
            labels[#labels+1]="|cff"..dest[3]..dest[2].." "..n.."×|r"
            sort[#sort+1]=dest[2]
        end
    end
    if not labels[1] then
        -- Variable yields do not justify a quantity or a sale estimate.
        local label=row.item and tr("Behalten","Keep") or "—"
        return label,label
    end
    return table.concat(labels,"\n"),table.concat(sort," ")
end
-- Shared with the live price cells, tooltips and sorting in PlannerUI.
local path={use=6,net=7,sold=8,supply=9}
A.pathIndex=path
local function skillGroups(out,q,tick)
    local groups,parts,byID={},{},{}
    local function craft(step)
        local row=groups[#groups]
        if not row or row.id~=step.id or row.to~=step.from or step.trainTo or (step.training or 0)>0 then
            local r=q.recipes[step.id]
            row=operation(r)
            row.from,row.group,row.attempts,row.cash,row.net=step.from,#groups+1,0,0,0
            row.sold,row.stock,row.kept,row.used,row.buys,row.vendor,row.fromCrafts,row.vendorSell={},{},{},{},{},{},{},{}
            row.alternatives,row.estimated=step.alternatives,r.estimated
            row.trainTo=step.trainTo
            row.bp=step.bp
            row.course=step.trainTo and q.training[step.from]
            groups[#groups+1]=row
        end
        row.crafts=row.crafts+step.crafts
        row.to=step.to
        row.attempts=row.attempts+step.count
        row.cash=row.cash+step.cash row.net=row.net+step.net
        row.training=row.training+step.training
        merge(row.sold,step.sell) merge(row.stock,step.stock) merge(row.kept,step.keep)
        merge(row.vendorSell,step.vendorSell)
        merge(row.used,step.used) merge(row.buys,step.shopping) merge(row.vendor,step.vendor)
        merge(row.fromCrafts,step.fromCrafts)
        local consumers={}
        for _,act in ipairs(step.actions or {}) do
            local target=row
            if act.sub then
                target=byID[act.id]
                if not target then
                    target=operation(q.recipes[act.id])
                    target.prerequisite=true
                    byID[act.id]=target
                    parts[#parts+1]=target
                end
                target.crafts=target.crafts+act.crafts
            end
            if act.made then
                for _,dest in ipairs(destinations) do
                    local key=dest[1]
                    target.disposition[key]=target.disposition[key]+act[key]
                end
            end
            for id,n in pairs(act.inputs or q.recipes[act.id].inputs or {}) do
                C.add(target.needs,id,n*act.crafts)
                -- Step ledgers do not split purchases between two recipes
                -- consuming the same item. Never attribute that quantity twice.
                local owner=consumers[id]
                if owner and owner~=target then
                    owner.materialPlan.shared[id]=true
                    target.materialPlan.shared[id]=true
                else consumers[id]=target end
            end
            tick()
        end
        for id,owner in pairs(consumers) do
            local sources=owner.materialPlan
            C.add(sources.buys,id,units(step.shopping,id))
            C.add(sources.vendor,id,units(step.vendor,id))
            C.add(sources.fromCrafts,id,units(step.fromCrafts,id))
        end
        tick()
    end
    for _,step in ipairs(out.steps or {}) do
        if step.gather then
            local fee=step.cash>0 and step.cash or nil
            groups[#groups+1]={step.gather,A.skillRange(step.from,step.to),"—","—",money(fee),"—",money(fee),"—","—",
                sort={[2]=step.from,[5]=fee,[path.net]=fee},
                gather=true,icon=136248,from=step.from,to=step.to,cash=fee,net=fee,training=step.training,
                trainTo=step.trainTo,course=step.trainTo and q.training[step.from],
                detail=tr("Manuell bis zum angegebenen Skill sammeln. Die benötigte Anzahl ist unbekannt.",
                    "Gather manually to the indicated skill. The number of attempts is unknown.")}
        else craft(step) end
    end
    return groups,parts
end
-- One chance per grouped recipe. At the current rank use the latest
-- observation. For later ranks use the first attempt of the planned step.
function A.pathChance(report,row)
    if not row.id then return end
    local q=report.q
    local current=q.recipes[row.id]
    local recipe=(report.fixed or report).q.recipes[row.id]
    local pr=q.professions and q.professions[recipe.prof] or {}
    local bp=A.skillChance(current,pr.skill,pr.cap)
    local difficulty=current and current.difficulty
    if row.from and row.bp and recipe.skillBands and pr.skill and row.from>=pr.skill
        and (row.from>pr.skill or row.from>=(pr.cap or math.huge)) then
        bp=row.bp
        local bands=recipe.skillBands
        difficulty=row.from<bands.yellow and 0 or row.from<bands.green and 1 or 2
    end
    row[3],row.sort[3],row.chanceDifficulty=A.oddsText(bp),bp,difficulty
end
-- Bags can cover a component in the first step, so the recipe making it
-- may occur later in the ledger. Put it ahead of its consumers here.
local function liveProgress(report,liveReport)
    local p=A.p
    local live=liveReport or report
    local skill=live and live.o and live.o.skill
    local run=p and p==A.live and not p.offline and p.workshopRun
    if run and (run.prof~=report.prof or run.target~=report.target or run.build~=p.build) then run=nil end
    local pool={}
    if run and type(run.planCrafts)=="table" then
        for id,n in pairs(run.planCrafts) do pool[id]=n end
    end
    return skill,pool,live and live.q and live.q.stock
end
local doneMark="|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12:0:0|t "
local function applyRowProgress(rows,skill,pool,target)
    local consumed={}
    -- First evaluate regular skill steps so prerequisites know if all consumers are done.
    local maxConsumerTo={}
    for _,row in ipairs(rows) do
        if not row.prerequisite and not row.gather then
            for id in pairs(row.needs or {}) do
                if C.int(row.to) and (not maxConsumerTo[id] or row.to>maxConsumerTo[id]) then
                    maxConsumerTo[id]=row.to
                end
            end
        end
    end
    for _,row in ipairs(rows) do
        if not row.gather then
            local planned=row.crafts or 0
            local avail=row.item and (pool[row.item] or 0) or 0
            local usedCrafts=min(planned,avail)
            if row.item and usedCrafts>0 then pool[row.item]=avail-usedCrafts end
            local worked=false
            if row.prerequisite then
                local consumerTo=row.item and maxConsumerTo[row.item]
                worked=(planned>0 and usedCrafts>=planned)
                    or (C.int(skill) and C.int(target) and skill>=target)
                    or (C.int(skill) and C.int(consumerTo) and skill>=consumerTo)
            else
                worked=(C.int(skill) and C.int(row.to) and skill>=row.to)
                    or (planned>0 and usedCrafts>=planned)
            end
            row.doneCrafts=usedCrafts
            row.worked=worked
            if worked then
                row[4]=doneMark..(usedCrafts>0 and usedCrafts or planned).."×"
            elseif usedCrafts>0 then
                row[4]=usedCrafts.."/"..planned.."×"
            end
            local doneRatio=worked and 1 or (planned>0 and usedCrafts>0 and usedCrafts/planned or 0)
            if doneRatio>0 then
                for id,need in pairs(row.needs or {}) do
                    if C.int(need) and need>0 then
                        consumed[id]=(consumed[id] or 0)+floor(need*doneRatio+.5)
                    end
                end
            end
        end
    end
    return consumed
end
local function routeRows(report,tick,liveReport)
    local out,q=report.out,report.q
    local groups,parts=skillGroups(out,q,tick)
    local makers,seen,rows={},{},{}
    for _,part in ipairs(parts) do
        makers[part.item]=makers[part.item] or {}
        table.insert(makers[part.item],part)
    end
    local function visit(part)
        if seen[part] then return end
        seen[part]=true
        for _,item in ipairs(C.keys(part.needs)) do
            for _,dep in ipairs(makers[item] or {}) do visit(dep) end
        end
        rows[#rows+1]=part
        tick()
    end
    for _,part in ipairs(parts) do visit(part) end
    for _,row in ipairs(groups) do rows[#rows+1]=row end
    local lessons={}
    local function describe(row)
        -- A tier change can split one recipe into two rows. The recipe
        -- itself only needs to be learned once, before its first use.
        if row.toLearn then
            row.toLearn=not lessons[row.id]
            lessons[row.id]=true
        end
        row[2]=row.prerequisite and tr("Vorstufe","Prerequisite") or A.skillRange(row.from,row.to)
        row[4]=row.crafts.."×"
        row[5]=row.prerequisite and tr("Enthalten","Included") or money(row.cash)
        row[path.sold],row[path.supply]="—","—"
        row[path.net]=row.prerequisite and "—" or money(row.net)
        row.sort={[2]=row.from,[4]=row.crafts,[5]=row.cash,[path.net]=row.net}
        row[path.use],row.sort[path.use]=useText(row)
        A.pathChance(report,row)
        local recipe=q.recipes[row.id]
        if row.estimated then row.difficulty=recipe.difficulty end
        if row.toLearn then row.subtext=tr("Zu lernen","To learn")
        elseif not row.prerequisite then
            row.subtext=row.group..".  "..(row.estimated and skillSummary(recipe)
                or tr("Versuche Ø ","Avg. crafts ")..A.amount(row.attempts))
        end
        local details={}
        if row.training>0 then details[#details+1]=tr("Ausbildung   ","Training   ")..money(row.training) end
        if row.prerequisite then
            details[#details+1]=tr("Kosten in den Skillschritten enthalten.","Cost included in the skill steps.")
            details[#details+1]=names(q,row.needs)
        else
            if row.estimated then details[#details+1]=skillDetails(recipe) end
            details[#details+1]=tr("Aus der Tasche   ","From bags   ")..names(q,row.stock)
            if next(row.fromCrafts) then
                details[#details+1]=tr("Aus Vorstufen   ","From previous crafts   ")..names(q,row.fromCrafts)
            end
            details[#details+1]=tr("AH-Einkauf   ","Buy from AH   ")..names(q,row.buys)
            details[#details+1]=tr("Händler   ","Vendor   ")..names(q,row.vendor)
            details[#details+1]=tr("Weiterverarbeiten   ","Reuse   ")..names(q,row.used)
            details[#details+1]=tr("Behalten   ","Keep   ")..names(q,row.kept)
            details[#details+1]=tr("AH-Verkauf   ","Sell at AH   ")..names(q,row.sold)
            if next(row.vendorSell) then
                details[#details+1]=tr("Händlerverkauf   ","Sell to vendor   ")..names(q,row.vendorSell)
            end
            if next(row.sold) or next(row.vendorSell) then
                details[#details+1]=tr("Erlös nach Gebühren   ","After fees   ")..money(row.cash-row.net)
            end
            local alternatives={}
            for _,id in ipairs(row.alternatives or {}) do alternatives[#alternatives+1]=q.recipes[id].name end
            if #alternatives>0 then details[#details+1]=tr("Alternativen   ","Alternatives   ")..table.concat(alternatives,", ") end
        end
        if not recipe.yield then details[#details+1]=tr("Variable oder unbekannte Ausgabe. Kein Erlös angesetzt.","Variable or unknown yield. No sale assumed.") end
        row.detail=table.concat(details,"\n")
        tick()
    end
    for index,row in ipairs(rows) do
        row.order=index
        if not row.gather then describe(row) end
    end
    local skill,pool=liveProgress(report,liveReport)
    applyRowProgress(rows,skill,pool,report.target)
    return rows
end
-- BEGIN TRAINER RECIPES
-- Adapted from Efficient Games (efficient.games), CC BY 4.0, eg-link-output-wowf 7ae4f66.
local trainerRecipes={
    [40]={ -- Poisons
        [2835]=130, [2837]=170, [3420]=1, [3421]=230, [5763]=100, [6510]=150, [8687]=120, [8691]=160,
        [8694]=170, [11341]=200, [11342]=240, [11343]=280, [11357]=210, [11358]=250, [11400]=240, [13220]=140,
        [13228]=180, [13229]=220, [13230]=260,
    },
    [129]={ -- First Aid
        [3276]=40, [3277]=80, [3278]=115, [7928]=150, [7934]=80, [1230117]=20, [1244431]=1, [1244432]=55,
        [1244433]=110, [1259342]=90, [1259347]=120,
    },
    [164]={ -- Blacksmithing
        [2661]=30, [2662]=15, [2664]=65, [2665]=40, [2666]=45, [2668]=80, [2670]=80, [2672]=95,
        [2674]=100, [2675]=120, [2737]=15, [2738]=20, [2739]=25, [2740]=85, [2741]=90, [2742]=95,
        [3116]=40, [3117]=100, [3292]=70, [3293]=30, [3294]=45, [3296]=105, [3319]=20, [3320]=25,
        [3323]=35, [3324]=35, [3326]=50, [3328]=85, [3331]=105, [3333]=110, [3337]=100, [3491]=80,
        [3501]=140, [3502]=145, [3506]=130, [3508]=155, [6517]=85, [7223]=160, [7408]=40, [7817]=70,
        [7818]=75, [8768]=125, [8880]=25, [9916]=175, [9918]=175, [9920]=175, [9921]=175, [9926]=180,
        [9928]=180, [9931]=185, [9935]=190, [9959]=205, [9961]=205, [9968]=210, [9983]=25, [9985]=100,
        [9986]=105, [9987]=110, [9993]=185, [10001]=205, [10003]=210, [10007]=220, [10011]=225, [10015]=235,
        [14379]=125, [14380]=175, [15972]=155, [16639]=225, [16640]=225, [16641]=225, [19666]=75, [19667]=125,
        [19668]=175, [19669]=250, [20201]=250, [1230171]=20, [1252229]=35, [1252230]=35, [1252231]=35, [1252305]=150,
        [1252306]=150, [1252307]=150, [1252308]=150, [1252309]=150,
    },
    [165]={ -- Leatherworking
        [2153]=15, [2159]=50, [2160]=35, [2161]=50, [2162]=40, [2165]=75, [2166]=95, [2167]=75,
        [2168]=85, [3753]=25, [3756]=40, [3759]=50, [3760]=125, [3761]=60, [3763]=55, [3764]=120,
        [3766]=100, [3768]=105, [3770]=110, [3774]=135, [3776]=155, [3780]=125, [3816]=30, [3817]=75,
        [3818]=125, [6661]=165, [7135]=90, [7147]=135, [7151]=150, [7156]=165, [9060]=25, [9062]=25,
        [9065]=45, [9068]=70, [9074]=95, [9145]=100, [9193]=125, [9194]=125, [9196]=150, [9198]=155,
        [9201]=160, [9206]=170, [10482]=175, [10487]=175, [10499]=180, [10507]=180, [10511]=185, [10518]=185,
        [10548]=205, [10552]=205, [10556]=210, [10558]=210, [14930]=200, [14932]=200, [19047]=225, [19058]=225,
        [20648]=75, [20649]=125, [20650]=175, [22331]=225, [1229432]=20, [1255075]=150, [1255076]=150, [1255077]=150,
        [1255078]=150, [1255079]=150, [1255080]=150, [1255081]=150, [1255143]=35, [1255144]=35, [1255145]=35, [1255146]=35,
    },
    [171]={ -- Alchemy
        [2329]=15, [2331]=25, [2332]=40, [2334]=50, [3170]=15, [3171]=90, [3173]=120, [3176]=125,
        [3177]=130, [3448]=165, [3450]=175, [3452]=160, [7179]=90, [7836]=80, [7837]=130, [7841]=100,
        [7845]=140, [11448]=205, [11449]=185, [11450]=195, [11451]=205, [11460]=230, [11461]=235, [11465]=235,
        [11467]=240, [11478]=250, [12609]=200, [15833]=230, [17551]=250, [22808]=215, [1230564]=20, [1249630]=40,
        [1249631]=120, [1249632]=215, [1249633]=40,
    },
    [182]={ -- Herbalism
        [1229705]=20,
    },
    [185]={ -- Cooking
        [2539]=10, [2541]=50, [2544]=75, [2546]=80, [4094]=175, [6499]=50, [6500]=125, [21175]=200,
        [1229737]=20,
    },
    [186]={ -- Mining
        [2658]=75, [2659]=65, [3304]=65, [3307]=125, [3308]=155, [3569]=165, [10097]=175, [10098]=230,
        [16153]=250, [1230161]=20, [1249637]=275, [1306126]=300,
    },
    [197]={ -- Tailoring
        [2385]=10, [2386]=40, [2392]=25, [2393]=1, [2394]=25, [2395]=40, [2396]=40, [2397]=35,
        [2399]=60, [2401]=70, [2402]=55, [2406]=80, [2964]=55, [3755]=5, [3757]=50, [3813]=125,
        [3839]=100, [3840]=25, [3841]=35, [3842]=45, [3843]=60, [3845]=55, [3848]=85, [3850]=85,
        [3852]=105, [3855]=100, [3859]=125, [3861]=150, [3865]=140, [3866]=85, [3871]=135, [3914]=25,
        [6521]=70, [6690]=110, [7623]=25, [7624]=25, [8465]=25, [8467]=85, [8483]=125, [8489]=140,
        [8758]=115, [8760]=120, [8762]=125, [8764]=135, [8766]=140, [8770]=155, [8772]=140, [8774]=145,
        [8776]=15, [8791]=150, [8799]=160, [8804]=175, [12045]=20, [12046]=50, [12048]=170, [12049]=170,
        [12050]=175, [12053]=180, [12061]=180, [12065]=190, [12067]=190, [12069]=190, [12070]=190, [12072]=190,
        [12073]=190, [12074]=190, [12077]=195, [12079]=195, [12088]=200, [12092]=205, [18401]=205, [18402]=210,
        [1229504]=20, [1257368]=35, [1257369]=35, [1257426]=150, [1257427]=150, [1257428]=150, [1257429]=150, [1257430]=150,
        [1257431]=150, [1263425]=20,
    },
    [202]={ -- Engineering
        [3922]=30, [3923]=30, [3924]=50, [3925]=50, [3926]=65, [3929]=75, [3930]=75, [3931]=75,
        [3932]=85, [3934]=100, [3936]=105, [3937]=105, [3938]=105, [3941]=120, [3942]=125, [3945]=125,
        [3946]=125, [3947]=125, [3949]=130, [3950]=140, [3953]=145, [3955]=150, [3956]=150, [3958]=160,
        [3961]=170, [3962]=175, [3963]=175, [3965]=185, [3967]=190, [3973]=90, [3977]=60, [3978]=110,
        [6458]=135, [7430]=50, [8334]=100, [9271]=150, [12584]=150, [12585]=175, [12586]=175, [12589]=195,
        [12590]=175, [12591]=200, [12594]=205, [12595]=205, [12596]=210, [12599]=215, [12603]=215, [12618]=230,
        [12619]=235, [12621]=245, [12622]=245, [15255]=200, [19567]=250, [19788]=250, [23070]=250, [1230656]=20,
        [1249634]=120,
    },
    [333]={ -- Enchanting
        [7420]=15, [7426]=40, [7454]=45, [7457]=50, [7745]=100, [7748]=60, [7771]=70, [7779]=80,
        [7788]=90, [7795]=100, [7857]=120, [7861]=125, [7863]=125, [13378]=105, [13421]=115, [13485]=130,
        [13501]=130, [13503]=140, [13529]=145, [13538]=140, [13607]=145, [13622]=150, [13626]=150, [13628]=150,
        [13631]=155, [13635]=155, [13637]=160, [13640]=160, [13642]=165, [13644]=170, [13648]=170, [13657]=175,
        [13659]=180, [13661]=180, [13663]=185, [13693]=195, [13695]=200, [13700]=200, [13702]=200, [13746]=205,
        [13794]=205, [13815]=210, [13822]=210, [13836]=215, [13858]=220, [13887]=225, [13890]=225, [14293]=10,
        [14807]=70, [14809]=155, [14810]=175, [1230643]=20,
    },
    [356]={ -- Fishing
        [1229745]=20,
    },
    [393]={ -- Skinning
        [1229517]=20,
    },
}
-- END TRAINER RECIPES

-- BEGIN TRAINER FEES
-- Adapted from Efficient Games (efficient.games), CC BY 4.0, eg-link-output-wowf 7ae4f66.
local trainerFees={
    [2153]=50, [2159]=250, [2160]=100, [2161]=100, [2162]=100, [2165]=250, [2166]=450, [2167]=350,
    [2168]=350, [2329]=50, [2331]=100, [2332]=150, [2334]=250, [2385]=50, [2386]=200, [2392]=50,
    [2393]=25, [2394]=50, [2395]=300, [2396]=200, [2397]=200, [2399]=300, [2401]=300, [2402]=250,
    [2406]=200, [2539]=50, [2541]=100, [2544]=200, [2546]=150, [2658]=200, [2659]=200, [2661]=100,
    [2662]=50, [2664]=500, [2665]=100, [2666]=200, [2668]=300, [2670]=500, [2672]=500, [2674]=1000,
    [2675]=1000, [2737]=50, [2738]=50, [2739]=50, [2740]=200, [2741]=200, [2742]=200, [2835]=9000,
    [2837]=16000, [2964]=100, [3116]=100, [3117]=1000, [3170]=50, [3171]=500, [3173]=1500, [3176]=1500,
    [3177]=2000, [3276]=100, [3277]=250, [3278]=1000, [3292]=500, [3293]=250, [3294]=500, [3296]=1000,
    [3304]=50, [3307]=500, [3308]=2500, [3319]=50, [3320]=100, [3323]=100, [3324]=200, [3326]=250,
    [3328]=500, [3331]=500, [3333]=1000, [3337]=1000, [3420]=4300, [3421]=44000, [3448]=5000, [3450]=6000,
    [3452]=5000, [3491]=600, [3501]=1000, [3502]=1250, [3506]=5000, [3508]=7500, [3569]=2500, [3753]=75,
    [3755]=100, [3756]=150, [3757]=200, [3759]=200, [3760]=600, [3761]=350, [3763]=300, [3764]=500,
    [3766]=400, [3768]=500, [3770]=500, [3774]=1000, [3776]=1200, [3780]=750, [3813]=800, [3816]=50,
    [3817]=200, [3818]=500, [3839]=500, [3840]=100, [3841]=200, [3842]=300, [3843]=400, [3845]=300,
    [3848]=500, [3850]=500, [3852]=750, [3855]=750, [3859]=750, [3861]=1000, [3865]=1000, [3866]=250,
    [3871]=500, [3914]=50, [3922]=115, [3923]=130, [3924]=150, [3925]=150, [3926]=225, [3929]=250,
    [3930]=250, [3931]=250, [3932]=300, [3934]=400, [3936]=420, [3937]=450, [3938]=450, [3941]=500,
    [3942]=500, [3945]=500, [3946]=500, [3947]=300, [3949]=550, [3950]=600, [3953]=600, [3955]=750,
    [3956]=750, [3958]=800, [3961]=900, [3962]=1000, [3963]=1000, [3965]=1200, [3967]=1400, [3973]=300,
    [3977]=200, [3978]=475, [5763]=6000, [6458]=400, [6499]=100, [6500]=300, [6510]=14000, [6517]=800,
    [6521]=400, [6661]=2000, [6690]=1000, [7135]=400, [7147]=1000, [7151]=1200, [7156]=2400, [7179]=450,
    [7223]=1000, [7408]=300, [7420]=50, [7426]=100, [7430]=150, [7454]=100, [7457]=250, [7623]=50,
    [7624]=50, [7745]=500, [7748]=250, [7771]=200, [7779]=400, [7788]=500, [7795]=1000, [7817]=200,
    [7818]=100, [7836]=250, [7837]=1000, [7841]=1000, [7845]=3000, [7857]=1000, [7861]=1250, [7863]=1400,
    [7928]=5000, [7934]=250, [8334]=300, [8465]=50, [8467]=250, [8483]=500, [8489]=750, [8687]=8000,
    [8691]=15000, [8694]=16000, [8758]=600, [8760]=600, [8762]=750, [8764]=900, [8766]=1000, [8768]=250,
    [8770]=1000, [8772]=1000, [8774]=1000, [8776]=50, [8791]=2500, [8799]=3000, [8804]=5000, [8880]=100,
    [9060]=100, [9062]=100, [9065]=150, [9068]=400, [9074]=500, [9145]=500, [9193]=500, [9194]=500,
    [9196]=1500, [9198]=2000, [9201]=2000, [9206]=2500, [9271]=500, [9916]=2500, [9918]=2500, [9920]=2500,
    [9921]=2500, [9926]=5000, [9928]=5000, [9931]=5000, [9935]=5000, [9959]=15000, [9961]=15000, [9968]=20000,
    [9983]=100, [9985]=250, [9986]=500, [9987]=500, [9993]=10000, [10001]=15000, [10097]=5000, [10098]=10000,
    [10482]=2000, [10487]=2000, [10499]=3000, [10507]=3000, [10511]=3000, [10518]=3500, [10548]=4000, [10552]=4000,
    [10556]=4500, [10558]=4500, [11341]=23000, [11342]=45000, [11343]=51000, [11357]=25000, [11358]=46000, [11400]=45000,
    [11448]=9000, [11449]=6500, [11450]=7500, [11451]=8000, [11460]=5000, [11461]=10000, [11465]=12000, [11467]=12000,
    [11478]=14000, [12045]=50, [12046]=300, [12048]=4000, [12049]=4000, [12050]=4000, [12053]=5000, [12061]=2500,
    [12065]=5000, [12067]=5000, [12069]=5000, [12070]=5000, [12584]=1000, [12585]=1000, [12586]=1000, [12589]=1300,
    [12590]=1000, [12591]=1500, [12594]=1600, [12595]=1600, [12596]=1700, [12599]=1800, [12603]=1800, [12609]=8000,
    [12618]=2200, [12619]=2400, [12621]=2800, [12622]=2800, [13220]=13000, [13228]=19000, [13229]=43000, [13230]=48000,
    [13378]=600, [13421]=800, [13485]=1500, [13501]=1500, [13503]=2000, [13529]=2400, [13538]=2500, [13607]=2400,
    [13622]=2500, [13626]=2500, [13628]=2500, [13631]=2600, [13635]=2600, [13637]=2800, [13640]=2700, [13642]=2800,
    [13644]=2800, [13648]=2800, [13657]=3000, [13659]=3200, [13661]=3600, [13663]=3800, [13693]=4000, [13695]=4000,
    [13700]=4000, [13702]=4000, [13746]=4200, [13794]=4200, [13815]=4400, [13822]=4400, [13836]=4600, [13858]=4800,
    [13887]=5000, [13890]=5000, [14293]=50, [14379]=250, [14380]=2500, [14807]=200, [14809]=2600, [14810]=3000,
    [14930]=3600, [14932]=3600, [15255]=1500, [15833]=10000, [15972]=7500, [16153]=20000, [16639]=10000, [16640]=10000,
    [16641]=10000, [17551]=15000, [19047]=5000, [19058]=5000, [19567]=4000, [19666]=100, [19667]=250, [19668]=2500,
    [19669]=10000, [19788]=4000, [20201]=10000, [20648]=500, [20649]=1000, [20650]=4000, [21175]=4000, [22331]=5000,
    [22808]=10000, [23070]=5000, [1229432]=100, [1229504]=100, [1229517]=100, [1229705]=100, [1229737]=100, [1229745]=100,
    [1230117]=100, [1230161]=100, [1230171]=100, [1230564]=100, [1230643]=100, [1230656]=100, [1244431]=100, [1244432]=150,
    [1244433]=800, [1249630]=150, [1249631]=1500, [1249632]=10000, [1249633]=150, [1249634]=500, [1249637]=50000, [1252229]=100,
    [1252230]=100, [1252231]=100, [1252305]=4250, [1252306]=4250, [1252307]=4250, [1252308]=4250, [1252309]=4250, [1255075]=2000,
    [1255076]=2000, [1255077]=2000, [1255078]=2000, [1255079]=2000, [1255080]=2000, [1255081]=2000, [1255143]=500, [1255144]=500,
    [1255145]=500, [1255146]=500, [1257368]=500, [1257369]=500, [1257426]=1450, [1257427]=1450, [1257428]=1450, [1257429]=1450,
    [1257430]=1450, [1257431]=1450, [1259342]=250, [1259347]=1200, [1263425]=100, [1306126]=50000,
}
-- END TRAINER FEES

-- A quoted price from this character takes precedence over a historical fee.
function A.trainingOffer(p,prof,id)
    local seen=p.trainerOffers and p.trainerOffers[id]
    local rank=tonumber(p.build)==71619 and trainerRecipes[prof] and trainerRecipes[prof][id]
    if type(seen)=="table" and seen.prof==prof and seen.build==p.build and C.int(seen.rank) then
        if C.int(seen.cost) then return seen.rank,seen.cost,true end
        if rank==seen.rank then return rank,trainerFees[id] end
        return seen.rank
    end
    if rank then return rank,trainerFees[id] end
    if prof==129 and tonumber(p.build)==71619 and triageLessons[id] then
        return triageLessons[id],0,false,"triage"
    end
end

local function trainerSource(q,r)
    if q.offline or q.incompatible or not q.build then return end
    local live=A.live
    local seen=live and live.build==q.build and live.trainerOffers and live.trainerOffers[r.id]
    local rank,observed
    if type(seen)=="table" and seen.build==q.build and seen.prof==r.prof and C.int(seen.rank) then
        rank,observed=seen.rank,true
    elseif tonumber(q.build)==71619 and trainerRecipes[r.prof] then
        rank=trainerRecipes[r.prof][r.id]
    end
    if not rank then return end
    local label=tr("Lehrer","Trainer")
    local text=rank>0 and (label..A.fieldSeparator.."Skill "..rank) or label
    return label,text,observed and tr("Beim Lehrer gesehen","Seen at a trainer")
        or tr("Lehrerangebote aus WoW Forever 1.60.1","Trainer offers from WoW Forever 1.60.1")
end

-- Look up a spell, never a service index, an item or a localized recipe
-- name. Skill names come from the same client as GetProfessionInfo.
local trainer=CreateFrame("Frame")
trainer:RegisterEvent("TRAINER_SHOW")
trainer:RegisterEvent("TRAINER_UPDATE")
trainer:SetScript("OnEvent",function()
    local p=A.live
    local tooltip=C_TooltipInfo and C_TooltipInfo.GetTrainerService
    if not p or p.offline or p.incompatible or not p.build or A.lastCharacter~=UnitGUID("player")
        or type(tooltip)~="function" or type(GetTrainerServiceSkillReq)~="function"
        or type(GetNumTrainerServices)~="function" then return end
    local ok,count=pcall(GetNumTrainerServices)
    if not ok or not C.int(count) or count<1 or count>1000 then return end
    local profs={}
    for id,pr in pairs(p.professions) do
        if pr.name and pr.name~="" then profs[pr.name]=id end
    end
    local changed=false
    for index=1,count do
        local valid,name,rank=pcall(GetTrainerServiceSkillReq,index)
        local prof=valid and profs[name]
        if prof and C.int(rank) and rank>0 and rank<=1000 then
            local success,info=pcall(tooltip,index)
            if success and type(info)=="table" then
                local spell=Enum and Enum.TooltipDataType and Enum.TooltipDataType.Spell
                local id=info.spellID or info.id
                if (info.type==nil or (spell and info.type==spell)) and C.int(id) and id>0
                    and (not p.recipes[id] or p.recipes[id].prof==prof) then
                    p.trainerOffers=p.trainerOffers or {}
                    local old=p.trainerOffers[id]
                    local okCost,cost
                    if type(GetTrainerServiceCost)=="function" then okCost,cost=pcall(GetTrainerServiceCost,index) end
                    if not okCost or not C.int(cost) or cost<=0 or cost>10000000000 then
                        cost=nil
                        if type(old)=="table" and old.build==p.build and old.prof==prof and old.rank==rank then
                            cost=old.cost
                        end
                    end
                    if type(old)~="table" or old.build~=p.build or old.prof~=prof or old.rank~=rank or old.cost~=cost then
                        p.trainerOffers[id]={build=p.build,prof=prof,rank=rank,cost=cost}
                        changed=true
                    end
                end
            end
        end
    end
    if changed and A.view==1 and A.p==p then A.refresh(false,"trainer") end
end)

local function recipeOrigin(r,q)
    if r.trainingSource=="triage" then
        local name=tr("Arzt nach Triage","Doctor after Triage")
        return name,name..A.fieldSeparator.."Skill "..r.learnAt
    end
    if r.trainingSource or r.pattern then
        local source=r.pattern and tr("Rezeptvorlage","Pattern") or tr("Lehrer","Trainer")
        local label=source..A.fieldSeparator.."Skill "..r.learnAt
        if r.pattern then label=label.."\n"..A.itemTitle(q,r.pattern).." (#"..r.pattern..")" end
        if r.unlock then
            label=label..A.fieldSeparator..(r.pattern and r.unlock==0 and tr("In der Tasche","In bags") or money(r.unlock))
        end
        return source,label,r.trainingSource=="catalog" and tr("Beobachtete Lerngebühr","Observed training fee") or nil
    end
    local note=type(r.source)=="string" and r.source:match("^%s*(.-)%s*$")
    local source=type(r.source)=="number" and _G["BATTLE_PET_SOURCE_"..r.source]
    local text=r.sourceLocale==GetLocale() and r.sourceText
    if note and note~="" then
        local own=tr("Eigene Angabe || ","Your note || ")..note
        if r.unlock then own=own.."   "..money(r.unlock) end
        return note,text and own.."\n"..text or own
    end
    local unknown=tr("Unbekannt","Unknown")
    if text==unknown or text==_G.UNKNOWN or text=="Unknown" then text=nil end
    if type(source)~="string" or source=="" or source==unknown or source==_G.UNKNOWN then
        if text then
            -- A localized tooltip can contain a short heading but no source ID.
            local label=text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):match("^%s*([^:\n|]+)")
            source=label and #label<=22 and label or tr("Siehe Details","See details")
        else
            local label,description,proof=trainerSource(q,r)
            if label then return label,description,proof end
            source=unknown
        end
    end
    return source,text or source
end

-- A route can revisit a recipe and can use subcrafts from another profession.
-- Count only planned actions in the selected path, in first-use order.
local function recipeRows(report,tick)
    local plan=report.fixed or report
    local rows,byID={},{}
    local function record(id,count,inputs,main)
        local planned=plan.q.recipes[id]
        if not planned then return end
        local row=byID[id]
        if not row then
            local r=report.q.recipes[id] or planned
            local source,text,proof=recipeOrigin(r,report.q)
            local status=r.learned and tr("Erlernt","Learned") or tr("Zu lernen","To learn")
            local profession=report.q.professions[r.prof] or plan.q.professions[r.prof]
            row={r.name,status,nil,source,id,id=id,item=planned.output,icon=r.icon,
                sourceName=source,sourceText=text,sourceProof=proof,crafts=0,needs={},sort={},
                subtext=profession and profession.name or skillSummary(r),
                difficulty=r.difficulty,learned=r.learned,yield=r.yield,trivial=r.trivial,
                skill=profession and profession.skill,yellow=r.skillBands and r.skillBands.yellow}
            row.detail=r.name.."   #"..id.."\n"..status..A.fieldSeparator..row.subtext.."\n"..text
            if proof then row.detail=row.detail.."\n"..proof end
            if r.required and r.required[1] then row.detail=row.detail.."\n"..table.concat(r.required,", ") end
            rows[#rows+1]=row
            byID[id]=row
        end
        if main then row.main=true else row.part=true end
        row.crafts=row.crafts+count
        for item,qty in pairs(inputs or planned.inputs or {}) do C.add(row.needs,item,qty*count) end
        row[3],row.sort[3]=row.crafts.."×",row.crafts
        tick()
    end
    for _,step in ipairs(plan.out.steps or {}) do
        local main=false
        for _,act in ipairs(step.actions or {}) do
            record(act.id,act.crafts,act.inputs,act.id==step.id)
            if act.id==step.id then main=true end
        end
        if not main and not step.gather then record(step.id,step.crafts,step.inputs,true) end
    end
    if #rows==0 then return rows,A.planMessage(report) end
    return rows
end

local function products(report,view,tick)
    local q,out=report.q,report.out
    local ids=A.copy(out.made)
    for id in pairs(report.held) do ids[id]=true end
    for id in pairs(report.actual) do ids[id]=true end
    for id in pairs(report.actualVendor or {}) do ids[id]=true end
    local rows={}
    for _,id in ipairs(C.keys(ids)) do
        local hold,sell=units(out.keep,id),units(out.sell,id)
        local done,kept=units(report.actual,id),units(report.held,id)
        local vendor,readyVendor=units(out.vendorSell,id),units(report.actualVendor,id)
        local label=A.itemTitle(q,id)
        -- out.keep already excludes both the next recipe's inputs and planned
        -- sales. held is the unallocated bag surplus from the start of this plan.
        if view==7 and hold+kept>0 then
            local why=(report.holdReason or {})[id] or out.holdReason[id]
            local message=kept>0 and not report.done and tr("Bis zum Ziel behalten","Keep until target") or
                why and A.reason(why) or tr("Überschuss","Surplus")
            local detail
            if report.done then
                detail=message.."\n"..tr("Nach Abschluss behalten   ","Keep after completion   ")..kept.."\n"..
                    tr("Für AH-Verkauf frei   ","Ready for AH sale   ")..done
                if readyVendor>0 then detail=detail.."\n"..tr("Händlerverkauf   ","Sell to vendor   ")..readyVendor end
            else
                detail=message.."\n"..tr("Geplanter Rest   ","Projected leftovers   ")..hold.."\n"..
                    tr("Schon übrig   ","Already spare   ")..kept.."\n"..
                    tr("Insgesamt behalten   ","Total to keep   ")..(hold+kept)
            end
            rows[#rows+1]={label,hold,kept,hold+kept,item=id,subtext=message,detail=detail}
        elseif view==8 and sell+done>0 then
            local sale=out.sales[id]
            local price=q.prices[id]
            local gross=(sell+done)*price
            local fee=sale and sale.fee or C.fee(gross,q.fee)
            local losses=(sell+done)*(q.lost or 0)
            local revenue=gross-fee-losses
            local source,age=priceInfo(q,id)
            local cap=(q.limit or {})[id] or report.o.saleCap
            local info="#"..id..A.fieldSeparator..source
            if age and age~="—" then info=info..A.fieldSeparator..tr("vor "..age,age.." ago") end
            rows[#rows+1]={label,sell,done,money(price),money(revenue),item=id,subtext=info,
                sort={[4]=price,[5]=revenue},
                sale={gross=gross,fee=fee,rate=q.fee,losses=losses,cap=cap,source=source,age=age},
                detail=tr("Brutto   ","Gross   ")..money(gross).."\n"..tr("AH-Gebühr   ","AH cut   ")..money(fee).."\n"..
                tr("Verlust   ","Loss   ")..money(losses).."\n"..tr("Nach Gebühren   ","After fees   ")..money(revenue).."\n"..
                tr("Stücklimit   ","Unit limit   ")..cap}
        end
        if view==8 and vendor+readyVendor>0 then
            local unit=q.npc[id]
            local revenue=(vendor+readyVendor)*unit
            local source=tr("Händler","Vendor")
            rows[#rows+1]={label,vendor,readyVendor,money(unit),money(revenue),item=id,
                subtext="#"..id..A.fieldSeparator..source,sort={[4]=unit,[5]=revenue},
                sale={vendor=true,source=source,gross=revenue,fee=0,losses=0},
                detail=source..A.fieldSeparator..money(revenue)}
        end
        tick()
    end
    return rows
end
-- Index the actual chosen reagents once, in route order, including parts.
-- A recipe may occur across several skill levels and several groups.
local function shoppingUses(q,out,tick)
    local byItem={}
    local function record(id,r,count)
        local list=byItem[id]
        if not list then list={byRecipe={},total=0} byItem[id]=list end
        local entry=list.byRecipe[r.id]
        if not entry then
            entry={id=r.id,item=r.output,icon=r.icon,name=r.name,count=0}
            list.byRecipe[r.id]=entry
            list[#list+1]=entry
        end
        entry.count=entry.count+count
        list.total=list.total+count
    end
    local patterns={}
    for _,step in ipairs(out.steps or {}) do
        local t=step.trainTo and q.training[step.from]
        if t and t.book then
            local rank={id=t.spell,name=tr("Ausbildung bis ","Training to ")..t.cap}
            record(t.book,rank,1)
        end
        if t and t.materials then
            local quest={id=t.spell,name=tr("Quest für Kochkunst 300","Artisan Cooking quest")}
            for id,n in pairs(t.materials) do record(id,quest,n) end
        end
    end
    for _,action in ipairs(out.actions or {}) do
        local r=q.recipes[action.id]
        if r then
            if r.pattern and not patterns[r.id] then
                patterns[r.id]=true
                record(r.pattern,r,1)
            end
            for id,n in pairs(action.inputs or r.inputs or {}) do
                record(id,r,n*action.crafts)
            end
        end
        tick()
    end
    return byItem
end
local function materialRows(report,view,tick,liveReport)
    local q,out=report.q,report.out
    local uses=view==3 and shoppingUses(q,out,tick)
    local consumed,liveStock={},nil
    if view==3 and liveReport and not liveReport.done then
        local skill,pool,stock=liveProgress(report,liveReport)
        liveStock=stock
        local groups,parts=skillGroups(out,q,tick)
        local combined={}
        for _,part in ipairs(parts) do combined[#combined+1]=part end
        for _,row in ipairs(groups) do combined[#combined+1]=row end
        consumed=applyRowProgress(combined,skill,pool,report.target)
    end
    local ids=A.copy(out.inventory)
    for _,t in ipairs({out.shopping,out.vendor}) do for id in pairs(t) do ids[id]=true end end
    if view==9 then
        for _,r in pairs(q.recipes) do
            if r.prof==report.prof then
                if r.output then ids[r.output]=true end
                if r.pattern then ids[r.pattern]=true end
                for id in pairs(r.inputs or {}) do ids[id]=true end
                for _,alts in pairs(r.alternatives or {}) do for _,id in ipairs(alts) do ids[id]=true end end
            end
        end
    end
    local rows={}
    for _,id in ipairs(C.keys(ids)) do
        local label=A.itemTitle(q,id)
        local plannedBags,used,plannedAh,plannedV=units(q.stock,id),units(out.inventory,id),units(out.shopping,id),units(out.vendor,id)
        local bags=liveStock and units(liveStock,id) or plannedBags
        local price,npc=q.prices[id],(q.vendor or {})[id]
        local source,age=priceInfo(q,id)
        local bundle=q.vendorBundles and q.vendorBundles[id]
        local ah,v,cash=plannedAh,plannedV,units(out.buyCost,id)+units(out.vendorCost,id)
        local leftSpare=units(out.vendorSpare,id)
        if view==3 and liveStock then
            local rawNeed=used+plannedAh+max(0,plannedV-leftSpare)
            local remainingNeed=max(0,rawNeed-units(consumed,id))
            local missing=max(0,remainingNeed-bags)
            if missing==0 then
                ah,v,cash,leftSpare=0,0,0,0
            elseif plannedV>0 and plannedAh==0 then
                if bundle and bundle.size>0 then
                    local packs=math.ceil(missing/bundle.size)
                    v,ah,cash,leftSpare=packs*bundle.size,0,packs*bundle.cost,packs*bundle.size-missing
                else
                    v,ah,leftSpare=missing,0,0
                    cash=v==plannedV and units(out.vendorCost,id)
                        or (npc and v*npc or floor(units(out.vendorCost,id)*v/plannedV+.5))
                end
            elseif plannedAh>0 and plannedV==0 then
                ah,v,leftSpare=missing,0,0
                cash=ah==plannedAh and units(out.buyCost,id)
                    or floor(units(out.buyCost,id)*ah/plannedAh+.5)
            else
                -- Mixed vendor + AH: cover vendor portion first, remainder via AH.
                local vNeed=min(missing,plannedV)
                local vCost=0
                if vNeed>0 and bundle and bundle.size>0 then
                    local packs=math.ceil(vNeed/bundle.size)
                    v,vCost,leftSpare=packs*bundle.size,packs*bundle.cost,packs*bundle.size-vNeed
                elseif vNeed>0 then
                    v,leftSpare=vNeed,0
                    vCost=v==plannedV and units(out.vendorCost,id)
                        or (npc and v*npc or floor(units(out.vendorCost,id)*v/plannedV+.5))
                else
                    v,leftSpare=0,0
                end
                ah=max(0,missing-v)
                local ahCost=ah==0 and 0 or ah==plannedAh and units(out.buyCost,id)
                    or (plannedAh>0 and floor(units(out.buyCost,id)*ah/plannedAh+.5) or (price and ah*price or 0))
                cash=vCost+ahCost
            end
        end
        local row
        local vendor=tr("Händler","Vendor")
        if view==9 then
            row={label,money(price),source,age or "—",money(npc),item=id,sort={[2]=price,[5]=npc},
                subtext="#"..id,missing=not price and not npc}
        else
            local orders={}
            if ah>0 then orders[#orders+1]="AH "..ah.."×" end
            if v>0 then orders[#orders+1]=vendor.." "..v.."×" end
            local buyTotal=ah+v
            local worked=buyTotal==0
            local sub=#orders>0 and table.concat(orders,A.fieldSeparator)
                or ((plannedAh+plannedV)>0 and tr("Erledigt","Ready") or tr("Aus den Taschen","From bags"))
            row={label,bags,worked and (doneMark.."0") or buyTotal,money(cash),item=id,worked=worked,
                sort={[2]=bags,[3]=buyTotal,[4]=cash},subtext=sub}
            row.purchase={ah=ah,vendor=v,used=used,bundle=bundle,left=leftSpare,
                source=source,age=age,price=price,npc=npc,uses=uses[id] or {},
                auctionCost=ah>0 and (ah==plannedAh and units(out.buyCost,id) or (plannedAh>0 and floor(units(out.buyCost,id)*ah/plannedAh+.5) or 0)) or 0,
                vendorCost=v>0 and (cash-(ah>0 and (ah==plannedAh and units(out.buyCost,id) or (plannedAh>0 and floor(units(out.buyCost,id)*ah/plannedAh+.5) or 0)) or 0)) or 0}
        end
        local inventory=tr("Tasche   ","Bags   ")..bags
        if view==9 and used>0 then inventory=inventory..A.fieldSeparator..tr("genutzt   ","used   ")..used end
        local info={label.."  #"..id,inventory}
        if ah>0 then info[#info+1]="AH   "..ah.."×   "..money(row.purchase and row.purchase.auctionCost or out.buyCost[id] or 0) end
        if ah>0 or view==9 then info[#info+1]=source.."   "..money(price).."   "..(age or "") end
        if v>0 then info[#info+1]=vendor.."   "..v.."×   "..money(row.purchase and row.purchase.vendorCost or out.vendorCost[id] or 0) end
        if bundle then
            local kind=bundle.source=="manual" and tr("Eigener Preis","Manual price")
                or bundle.source=="merchant" and tr("Letzter Händlerpreis","Last vendor price")
                or tr("Händler-Basispreis","Base vendor price")
            if row.purchase then row.purchase.vendorSource=kind end
            info[#info+1]=kind..A.fieldSeparator..bundle.size.."×   "..money(bundle.cost)
            if leftSpare>0 then info[#info+1]=tr("Aus Packung übrig   ","Left from pack   ")..leftSpare.."×" end
        elseif npc and (v>0 or view==9) then
            info[#info+1]=tr("Händler/Stk.   ","Vendor/unit   ")..money(npc)
        end
        row.detail=table.concat(info,"\n")
        rows[#rows+1]=row
        tick()
    end
    if view==9 then
        table.sort(rows,function(a,b)
            if a.missing~=b.missing then return a.missing end
            return a.item<b.item
        end)
    end
    return rows
end
-- At the target the planned steps disappear. Keep each product visible
-- once, using only confirmed output still in bags above the starting stock.
local function completedRows(report,tick)
    local rows,items={},{}
    for _,amounts in ipairs({report.held,report.actual,report.actualVendor}) do
        for id,n in pairs(amounts) do if n>0 then items[id]=true end end
    end
    for _,id in ipairs(C.keys(items)) do
        local use={used=0,keep=units(report.held,id),sell=units(report.actual,id),
            vendorSell=units(report.actualVendor,id)}
        local row={A.itemTitle(report.q,id),"—","—","—","—","","—","—","—",
            item=id,completed=true,order=#rows+1,disposition=use,sort={}}
        row[path.use],row.sort[path.use]=useText(row)
        rows[#rows+1]=row
        tick()
    end
    return rows
end
A.views[2]={tr("Skillroute","Skill path"),tr("Rezept","Recipe"),"Skill",tr("Skillpunktchance","Skill-up chance"),
    tr("Anzahl","Crafts"),tr("Kosten","Spend"),tr("Verwendung","Use"),tr("Netto","Net"),tr("Absatz/Tag (AH)","Sold/day (AH)"),tr("Im AH","In AH")}
A.views[3]={tr("Einkauf","Shopping"),tr("Material","Material"),tr("Tasche","In bags"),tr("Kaufen","Buy"),tr("Kosten","Cost")}
A.views[7]={tr("Behalten","Keep"),tr("Produkt","Product"),tr("Geplant","Planned"),tr("Schon übrig","Already spare"),tr("Behalten","To keep")}
A.views[8]={tr("Verkauf","Sales"),tr("Produkt","Product"),tr("Geplant","Planned"),tr("Jetzt frei","Ready"),tr("Preis/Stk.","Price/unit"),tr("Erlös","Proceeds")}
A.views[9]={tr("Preise","Prices"),tr("Gegenstand","Item"),tr("Preis/Stk.","Price/unit"),tr("Quelle","Source"),tr("Alter","Age"),tr("Händler","Vendor")}
function A.planRows(report,view,tick)
    tick=tick or idle
    if view==1 then return recipeRows(report,tick) end
    if view==2 and report.unplanned and not report.q.offline then
        local q=report.q
        local needsProfessions=not report.pr or not (q.scanned or q.professionsChecked or next(q.targets or {}))
        local hint=A.startupHint(needsProfessions,q.needsAuctionScan)
        if hint then return {},hint end
    end
    -- A quote change must never combine a historical quantity or fee with a
    -- different live price. Use the same snapshot for all planned amounts.
    local liveReport=report
    if view==2 or view==3 or view==7 or view==8 then
        if report.unplanned then return {},A.planMessage(report) end
        report=report.fixed or report
    end
    if view==2 then
        if liveReport.done then return completedRows(liveReport,tick) end
        return routeRows(report,tick,liveReport)
    end
    if view==7 or view==8 then return products(report,view,tick) end
    if view==3 or view==9 then return materialRows(report,view,tick,liveReport) end
    local rows,_,empty=A.rows(report.q,view,report.prof,1,tick)
    return rows,empty
end
function A.planMessage(report)
    local out,o,pr=report.out,report.o,report.pr
    if not pr or not report.target then return tr("Berufe scannen und Beruf wählen.","Scan Professions and choose a profession.") end
    if report.done then
        if report.preview then return tr("Aktuelles Skillmaximum erreicht.","Current skill cap reached.") end
        return tr("Ziel erreicht. Keine bestätigten Überschüsse in der Tasche.","Target reached. No confirmed surplus in your bags.")
    end
    if report.known==0 and (report.catalog or 0)==0 and not out.steps[1] then
        return tr("Keine Rezeptdaten. Öffne den Beruf über K, um eigene Rezepte einzulesen.",
            "No recipe data. Open the profession via K to read your own recipes.")
    end
    if report.unplanned then return tr("Ziel eingeben und auf Route planen klicken.","Choose a target and click Plan Route.") end
    if out.reason then
        local reason=report.stop or stopReason(out)
        local message=A.reason(reason)
        if reason=="recheck" then
            return tr("Neue Preise oder Bestände. Klicke auf Route planen.","New prices or stock. Click Plan Route.")
        end
        if (reason=="price" or reason=="depth") and report.missingItem then
            local id=report.missingItem
            local title=A.itemTitle(report.q,id)
            message=message..A.fieldSeparator..title..(title=="#"..id and "" or " (#"..id..")")
        end
        if reason=="threshold" or reason=="zero" or reason=="probability" then
            message=o.known and tr("Nur erlernte Rezepte. /po known off erlaubt Lernschritte.",
                "Learned recipes only. Use /po known off to allow training.")
                or tr("Keine belegten Folgeschritte mit passender Skillchance und Lernkosten.",
                    "No eligible next recipe with known skill chance and learning cost.")
        end
        return tr("Bis ","To ")..(out.skill or o.skill)..A.fieldSeparator..message
    end
    if out.gather then return out.gather..A.fieldSeparator..tr("Manueller Abschnitt","Manual step") end
    return ""
end
