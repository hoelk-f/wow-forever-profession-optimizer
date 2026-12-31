local name,A=...
A.cmd="po" A.saved=name.."DB"
local tr=A.t
A.views={
    {tr("Rezepte","Recipes"),tr("Rezept","Recipe"),"Status",tr("Vorgänge","Crafts"),tr("Bezugsquelle","Source"),tr("Rezept-ID","Recipe ID")},
    {tr("Skillroute","Skill path"),tr("Rezept","Recipe"),"Skill",tr("Versuche Ø","Avg. crafts"),tr("Einkauf","Cash"),tr("Netto","Net")},
    A.shopTab,A.stockTab,
    {tr("Abdeckung","Coverage"),tr("Beruf","Profession"),"Skill",tr("Erlernt","Learned"),tr("Mit Planwert","With estimate"),tr("Schema","Schema")},
    {tr("Sammeln","Gathering"),tr("Ressource","Resource"),tr("Beruf","Profession"),"Skill",tr("Ab","From"),tr("Gebiet","Area")}
}
A.minimapConfig={
    title="Profession Optimizer",angle=315,icon="Interface\\Icons\\INV_Scroll_04",
    right="help",hint=tr("Rechtsklick für Hilfe","Right-click for help")
}
A.help={"target N || budget COPPER || reset",
    "known on/off || minimap on/off",
    "seconds RECIPE N || trainer PROF CAP NEW COST LEVEL",
    "gather PROF ITEM SKILL AREA || unlock RECIPE COPPER SOURCE"}
function A.extra(op,arg)
    local p=A.p
    local o=p.options
    if op=="minimap" and (arg=="on" or arg=="off") and A.live then
        A.live.minimapHidden=arg=="off"
        A.updateMinimap()
    elseif op=="budget" and arg:match("^%d+$") and tonumber(arg)<=10000000000 then
        o[op]=tonumber(arg) A.view=2
    elseif op=="known" and (arg=="on" or arg=="off") then o[op]=arg=="on"
    elseif op=="reset" then p.options={} p.scenarios={} p.courses={} p.targets=nil p.starts=nil p.workshopRun=nil
    elseif op=="trainer" then
        local prof,cap,new,cost,level=arg:match("^(%d+) (%d+) (%d+) (%d+) (%d+)$")
        prof=tonumber(prof)
        if not p.professions[prof] or not cap or tonumber(new)<=tonumber(cap) or tonumber(new)>10000 or tonumber(cost)>10000000000 or tonumber(level)>1000 then return end
        p.courses=p.courses or {}
        p.courses[prof]=p.courses[prof] or {}
        p.courses[prof][tonumber(cap)]={cap=tonumber(new),cost=tonumber(cost),level=tonumber(level)}
    elseif op=="gather" then
        local prof,item,skill,area=arg:match("^(%d+) (%d+) (%d+) ([^|]+)$")
        prof,item,skill=tonumber(prof),tonumber(item),tonumber(skill)
        if not p.professions[prof] or item<=0 or item>2147483647 or skill>10000 or #area>64 then return end
        p.resources=p.resources or {}
        p.resources[prof]=p.resources[prof] or {}
        p.resources[prof][item]={skill=skill,area=area,at=time()}
        A.view=6
    elseif op=="seconds" or op=="unlock" then
        local id,tail=arg:match("^(%d+) (.+)$")
        id=tonumber(id)
        if not id or not p.recipes[id] and not (A.catalogEntry and A.catalogEntry(p,id)) then return end
        p.scenarios=p.scenarios or {}
        local row=p.scenarios[id] or {}
        if op=="unlock" then
            local cost,source=tail:match("^(%d+) ([^|]+)$")
            if not cost or tonumber(cost)>10000000000 or #source>64 then return end
            row.unlock=tonumber(cost) row.source=source
        elseif tail:match("^%d+$") and tonumber(tail)>0 and tonumber(tail)<100000 then row.seconds=tonumber(tail)
        else return end
        p.scenarios[id]=row
    else return end
    return true
end
local function coverage(p,prof)
    local rows={}
    for id,pr in pairs(p.professions) do
        if not prof or prof==id then
            local known,odds,data=0,0,0
            for _,r in pairs(p.recipes) do
                if r.prof==id and r.learned then
                    known=known+1
                    if (r.p or 0)>0 or r.prob then odds=odds+1 end
                    if next(r.inputs) then data=data+1 end
                end
            end
            rows[#rows+1]={pr.name,pr.skill,known,odds,data,detail=pr.name.." #"..id.." || "..tr("Nur beobachtete Rezepte. Keine geprüfte Quelle für Sammelgebiete oder garantierte Skillchancen.",
                "Observed recipes only. No verified source for gathering areas or guaranteed skill gains.")}
        end
    end
    return rows,tr("Nur beobachtete Daten","Observed data only")
end
function A.rows(p,view,prof,n,tick)
    if view==4 then return A.stockRows(p,tick) end
    if view==5 then return coverage(p,prof) end
    local rows={}
    if view==6 then
        for id,items in pairs(p.resources or {}) do
            local pr=p.professions[id]
            if pr and (not prof or prof==id) then
                for item,entry in pairs(items) do
                    rows[#rows+1]={A.item(p,item),pr.name,pr.skill,entry.skill,entry.area,item=item,
                        detail=tr("Eigene Beobachtung","Own observation").." || "..A.age(entry.at).." || "..entry.area}
                end
            end
        end
        return rows,"gather PROF ITEM SKILL AREA",tr("Keine belegten Fundorte. Eigene Beobachtung über gather erfassen.","No verified locations. Add your observations with gather.")
    end
    return rows
end
