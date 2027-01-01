local name,A=...
local tr=A.t
function A.demoProfile(i)
    local p={offline="DEMO",demo=i,prices={[1]=192,[2]=193,[5]=228,[6]=192,[7]=108,[8]=1498},fee=500,
        professions={},recipes={},stock={[7]=8},level=28,gold=500000,updated=time(),priceTime=time()}
    local function prof(id,title) p.professions[id]={name=title,skill=150,cap=225,bonus=0} end
    local function add(id,pr,title,qty,inputs,learned)
        p.recipes[id]={id=id,name=title,output=id,yield=qty,prof=pr,inputs=inputs,p=.5,points=1,learned=learned,seconds=3,start=150,stop=180,source="DEMO"}
    end
    if i==1 then
        prof(20,tr("Ingenieurskunst","Engineering"))
        prof(30,tr("Lederverarbeitung","Leatherworking"))
        add(8,20,tr("Bronzerahmen","Bronze Framework"),1,{[5]=2,[6]=1,[7]=1},true)
        add(9,30,tr("Muster fehlt","Missing pattern"),1,{[7]=6},false)
    else
        prof(10,tr("Bergbau","Mining"))
        add(3,10,tr("Kupfer","Copper"),1,{[1]=1},true)
        add(4,10,tr("Zinn","Tin"),1,{[2]=1},true)
        add(5,10,tr("Bronze","Bronze"),2,{[3]=1,[4]=1},true)
    end
    p.market="demo:eu:normal:horde:fixture"
    p.metrics={[8]={daily=620,hours=9,age=60,confidence=82,competition=12,median=1450}}
    p.tiers={[8]={{900,2},{1498,120}}}
    p.vendor={[6]=210}
    p.npc={[8]=985}
    p.limit={[8]=100}
    if i==1 then
        p.recipes[9].unlock=200
        p.recipes[9].source=tr("Muster","Pattern")
    else
        for _,r in pairs(p.recipes) do r.kind="smelt" end
    end
    p.options={}
    return p
end

local S,C=A.skin,A.calc
local min,max,floor=math.min,math.max,math.floor
local prof,request,revision
local ui={offset=0,detailPage=1,selected=1,version=0,rows={},data={}}
-- One immutable route per profession for the current client session. These
-- contain projections of other addons' prices and never enter SavedVariables.
local plans=setmetatable({},{__mode="k"})
A.controls=ui
A.view=2
local pageSize=8
local columns={0,304,434,539,706,854}
local path=A.pathIndex
local pathColumns={0,297,402,536,616,750,898,1032,1152,S.width-34}
local shopColumns={0,544,756,968,S.width-34}
local order={2,3,1}
local function selectProfession(p,id)
    if not p then return end
    local book=p.professions
    prof=book[id] and id or book[prof] and prof or book[p.verified] and p.verified or C.keys(book)[1]
    ui.prof=prof
end
local function closeProfessionMenu()
    if ui.professionMenu then ui.professionMenu:Hide() end
end
local function reset()
    closeProfessionMenu()
    if ui.materialDialog then ui.materialDialog:Hide() end
    S.closeHelp(ui)
    request=nil
    if ui.preferences then ui.preferences:Hide() end
    if ui.market then ui.market:Hide() end
    ui.offset,ui.detailPage,ui.selected,ui.column=0,1,1,nil
    ui.dirty=nil
    ui.rows,ui.data={},{}
end
local function notify(s)
    ui.notice=s
    if ui.feedback then
        ui.feedback:SetText(s or "")
        if s and s~="" then ui.feedback:Show() else ui.feedback:Hide() end
        S.refreshFooter(ui,A.p)
    end
end
-- Choosing a route never opens a native recipe book or starts a calculation.
local function chooseProfession(id)
    closeProfessionMenu()
    local p=A.p
    if not p or p.incompatible or not id or not p.professions[id] or id==prof then return end
    ui.target:ClearFocus()
    selectProfession(p,id)
    reset() A.view=2 A.refresh()
end
local function rankText(pr)
    return pr and ((pr.skill or "?").." / "..(pr.cap or "?")) or "—"
end
local professionWidth=370
local function professionEntry(i)
    local w=professionWidth-8
    local b=S.place(CreateFrame("Button",nil,ui.professionMenu),ui.professionMenu,4,4+(i-1)*34,w,33)
    b.bg=S.box(b,0,0,w,33,S.panel)
    b.mark=S.box(b,0,0,3,33,S.gold,"BORDER")
    b.label=S.label(b,14,0,w-120,33,13,S.text)
    b.rank=S.label(b,w-103,0,90,33,12,S.muted,"RIGHT")
    S.box(b,0,0,w,33,S.gold,"HIGHLIGHT"):SetAlpha(.13)
    b:SetScript("OnClick",function(self)
        if not ui.professionMenu:IsShown() or not self:IsShown() then return end
        if ui.professionMenu.owner~=A.p then closeProfessionMenu() return end
        chooseProfession(self.profID)
    end)
    ui.professionEntries[i]=b
    return b
end
local function paintProfessions(p)
    local menu=ui.professionMenu
    if not p or p.incompatible or not next(p.professions) then closeProfessionMenu() return end
    local ids=C.keys(p.professions)
    local height=#ids*34+7
    menu:SetHeight(height)
    menu.edge:SetHeight(height)
    menu.fill:SetHeight(height-2)
    menu.owner=p
    for i,id in ipairs(ids) do
        local b=ui.professionEntries[i] or professionEntry(i)
        local pr=p.professions[id]
        local selected=id==prof
        b.profID=id
        b.label:SetText(pr.name or tostring(id))
        b.rank:SetText(rankText(pr))
        b.label:SetTextColor(unpack(selected and S.gold or S.text))
        b.rank:SetTextColor(unpack(selected and S.gold or S.muted))
        S.tint(b.bg,selected and {.215,.181,.135} or S.panel)
        if selected then b.mark:Show() else b.mark:Hide() end
        b:Show()
    end
    for i=#ids+1,#ui.professionEntries do
        local b=ui.professionEntries[i]
        b.profID=nil
        b:Hide()
    end
    menu:Show()
end
local function buildProfessionMenu(f)
    local menu=S.frame(f,17,108,professionWidth,1)
    ui.professionMenu,ui.professionEntries=menu,{}
    menu:SetFrameLevel((f:GetFrameLevel() or 0)+15)
    menu:EnableMouse(true)
    menu:EnableMouseWheel(true)
    menu.edge=S.box(menu,0,0,professionWidth,1,{.61,.46,.25})
    menu.fill=S.box(menu,1,1,professionWidth-2,1,S.bg,"BORDER")
    menu:Hide()
    ui.profession=S.button(f,17,75,professionWidth,31,"",function()
        if menu:IsShown() then closeProfessionMenu() return end
        ui.preferences:Hide()
        ui.target:ClearFocus()
        ui.price:ClearFocus()
        paintProfessions(A.p)
    end)
    -- Draw the caret without relying on glyphs missing from the game font.
    for i=0,4 do S.box(ui.profession,professionWidth-26+i,13+i,10-2*i,1,S.gold,"OVERLAY") end
    menu:SetScript("OnEvent",function()
        if menu:IsShown() and not menu:IsMouseOver() and not ui.profession:IsMouseOver() then
            closeProfessionMenu()
        end
    end)
    menu:RegisterEvent("GLOBAL_MOUSE_DOWN")
end
local function changeView(view)
    if view==7 or view==8 then view=2 end
    closeProfessionMenu()
    ui.materialDialog:Hide()
    S.closeHelp(ui)
    ui.market:Hide()
    ui.preferences:Hide()
    ui.offset,ui.selected,ui.detailPage,ui.column=0,1,1,nil
    A.view=view
    ui.rows,ui.data={},{}
    A.refresh(true)
end
local function plan(n)
    local p=A.p
    if not p or p.incompatible then return false end
    local ok,message=A.setGoal(p,prof,n)
    if not ok then notify(message) return false end
    if ui.target then ui.target:ClearFocus() end
    reset() A.view=2
    request=prof
    return true
end
local function apply()
    if plan(tonumber(ui.target:GetText())) then A.refresh() end
end

-- Show long lists of reagents in pages. Preserve texture escapes in coin strings.
local function lines(text)
    local result={}
    for line in (text or ""):gmatch("[^\n]+") do
        if line:find("|T",1,true) then result[#result+1]=line
        else
            local part=""
            for word in line:gmatch("%S+") do
                if #part>0 and #part+#word>36 then
                    result[#result+1]=part part=""
                end
                part=part..(part=="" and "" or " ")..word
            end
            result[#result+1]=part
        end
    end
    return result
end
local function priceEditor(row)
    ui.price:Hide() ui.save:Hide() ui.priceHint:Hide()
    if not row or not A.report or A.view~=9 or not row.item then return end
    local changed=ui.editItem~=row.item or ui.editOwner~=A.p
    ui.editItem,ui.editOwner=row.item,A.p
    if changed then ui.price:SetText("") end
    ui.priceHint:SetText(tr("Eigener Stückpreis in Kupfer","Manual unit price in copper"))
    ui.priceHint:Show() ui.price:Show() ui.save:Show()
end
local function savePrice()
    local item=ui.editItem
    local row=ui.rows[ui.selected]
    if not row or A.view~=9 or row.item~=item or A.p~=ui.editOwner then return end
    if A.common("price",item.."="..ui.price:GetText()) then
        ui.price:ClearFocus() ui.editItem=nil
        A.refresh()
    else ui.priceHint:SetText(tr("Positiven Kupferbetrag eingeben.","Enter a positive amount in copper.")) end
end
local skillColors={[0]={1,.62,.27},[1]={1,.9,.36},[2]={.47,.9,.45},[3]={.7,.7,.7}}
local function subtitleColor(row)
    return row and skillColors[row.difficulty] or S.muted
end
local function visible(widget,on)
    if on then widget:Show() else widget:Hide() end
end
local function pagination(total,size)
    local pager=A.view==2 and ui.materialPager or ui.detailPager
    ui.pages,ui.prev,ui.next=pager.pages,pager.prev,pager.next
    local pages=max(1,math.ceil(total/size))
    local page=min(ui.detailPage,pages)
    ui.detailPage=page
    ui.pages:SetText(pages>1 and page.." / "..pages or "")
    visible(ui.prev,page>1) visible(ui.next,page<pages)
    ui.priceHint:SetWidth(pages>1 and A.view~=2 and 233 or 347)
    return (page-1)*size
end
local function panelRecipe(row)
    if not row or not row.id or not A.report or A.view~=2 then return end
    local report=A.report.fixed or A.report
    return report.q.recipes[row.id],report.q
end
-- Grouped rows already contain the exact planned quantities, including
-- multiple ranks, the selected alternative ingredients and all reserves.
-- Only the bag column follows live changes until the player requests a plan.
local function showMaterials(row,recipe,q)
    local varying=next(recipe.alternatives or {})~=nil
    local needs=row.needs
    local ids=C.keys(needs)
    local capacity=#ui.materials
    local first=pagination(#ids,capacity)
    local heading=#ids==0 and tr("Keine Zutaten erfasst","No reagents recorded")
        or varying and tr("Geplante Auswahl","Planned choices")
    ui.materialLabel:SetText(heading or "")
    visible(ui.materialLabel,heading)
    ui.materialCount:SetText(#ids>0 and tr("Tasche / Bedarf","Bags / Need") or "")
    for i,slot in ipairs(ui.materials) do
        local id=i<=capacity and ids[first+i] or nil
        slot.item=id
        visible(slot.button,id)
        if id then
            local have=A.report.q.stock[id] or 0
            local need=needs[id]
            local color=have>=need and S.mint or S.warn
            slot.icon({item=id})
            slot.name:SetText(A.itemTitle(q,id))
            slot.qty:SetText(have.." / "..need)
            slot.qty:SetTextColor(unpack(color))
            local sources=row.materialPlan
            local parts={}
            if sources and not sources.shared[id] then
                if sources.fromCrafts[id] then
                    parts[#parts+1]=tr("Vorstufen ","Subcrafts ")..sources.fromCrafts[id].."×"
                end
                if sources.vendor[id] then
                    parts[#parts+1]=tr("Händler ","Vendor ")..sources.vendor[id].."×"
                end
                if sources.buys[id] then parts[#parts+1]="AH "..sources.buys[id].."×" end
            end
            if #parts==0 and q.vendorBundles and q.vendorBundles[id] then parts[1]=tr("Händler","Vendor") end
            local label="Plan "..need.."×"
            if #parts>0 then
                label=label..(#parts>1 and " || " or A.fieldSeparator)..table.concat(parts," + ")
            end
            slot.source:SetText(label)
        end
    end
end
local function recipeDetail(row)
    local recipe,q=panelRecipe(row)
    visible(ui.showMaterials,recipe)
    visible(ui.materialFrame,recipe)
    if not recipe then ui.materialDialog:Hide() return end
    ui.materialIcon(row)
    ui.materialTitle:SetText(row[1])
    ui.materialCrafts:SetText(tr("Herstellungen","Crafts").."  "..row.crafts)
    showMaterials(row,recipe,q)
    return true
end
local function displayFacts(fields,values)
    for i,field in ipairs(fields) do
        local fact=values[i]
        visible(field.frame,fact)
        if fact then
            field.key:SetText(fact[1])
            field.value:SetText(fact[2])
            field.value:SetTextColor(unpack(fact[3] or S.text))
        end
    end
end
local function sourceDetail(row)
    pagination(0,1)
    ui.subtitle:SetText(row.subtext)
    ui.subtitle:SetTextColor(unpack(S.muted))
    ui.originText:SetText(row.sourceText)
    ui.originTip=row.sourceProof and (row.sourceText.."\n"..row.sourceProof) or row.sourceText
    local role=row.main and row.part and tr("Beides","Both") or row.part and tr("Vorstufe","Subcraft")
        or tr("Skillrezept","Skill gain")
    local facts={{tr("Dein Skill","Your skill"),row.skill or "—",S.gold},
        {tr("In der Route","Role in route"),role}}
    if row.yield then facts[#facts+1]={tr("Ergebnis je Vorgang","Items per craft"),row.yield.."×"} end
    if row.yellow then facts[#facts+1]={tr("Gelb ab","Turns yellow at"),row.yellow} end
    if C.int(row.trivial) and row.trivial>0 then facts[#facts+1]={tr("Grau ab","Turns grey at"),row.trivial} end
    displayFacts(ui.recipeFacts,facts)
end
local function detail(row)
    local report=A.report
    local fullWidth=A.view==2 or A.view==3
    visible(ui.detailPanel,not fullWidth)
    visible(ui.recipeHeader,not fullWidth and row and (row.item or row.id))
    visible(ui.textFrame,not fullWidth)
    visible(ui.recipeInfo,row and row.sourceText)
    visible(ui.origin,row and row.sourceText)
    ui.icon(row)
    ui.title:SetText(row and row[1] or tr("Deine Route","Your route"))
    priceEditor(row)
    local recipe=recipeDetail(row)
    ui.subtitle:SetText(recipe and "" or row and (row.subtext or A.views[A.view][1]) or A.displayName)
    if not recipe then ui.subtitle:SetTextColor(unpack(subtitleColor(row))) end
    if recipe then return end
    if fullWidth then
        pagination(0,1)
        return
    end
    if row and row.sourceText then
        ui.textFrame:Hide()
        sourceDetail(row)
        return
    end
    local body=row and row.detail
    if not row and report then
        body=A.planMessage(report)
        if not report.q.market then
            body=body.."\n"..tr("Das AH in den Einstellungen bestätigen.","Confirm your AH in Settings.")
        end
    end
    local text=lines(body)
    local first=pagination(#text,#ui.lines)
    for i,l in ipairs(ui.lines) do l:SetText(text[first+i] or "") end
end
local netExpense={1,.55,.55}
local function netColor(net)
    if not net or net==0 then return S.text end
    return net>0 and netExpense or S.mint
end
local function numberText(n)
    if not n then return "—" end
    return (tostring(n):reverse():gsub("(%d%d%d)","%1 "):reverse():gsub("^ ",""))
end
local function dailyText(n)
    if not n then return "—" end
    local part=n%1000
    return numberText(floor(n/1000))..(part==0 and "" or string.format(",%03d",part):gsub("0+$",""))
end
-- These fields follow the live item and character, never the frozen quote.
-- Repeated outputs share one lookup even when the path spans several tiers.
local function pathFields(rows)
    if A.view~=2 or not A.report then return end
    local found={}
    local readMarket=A.pathMarketReader and A.pathMarketReader(A.p)
    ui.marketExpiry=nil
    for _,row in ipairs(rows) do
        A.pathChance(A.report,row)
        if row.item then
            local data=found[row.item]
            if not data then
                local daily,qty,at,partial,expires
                if readMarket then daily,qty,at,partial,expires=readMarket(row.item) end
                data={daily=daily,qty=qty,at=at,sold=dailyText(daily),listed=(partial and "≥" or "")..numberText(qty)}
                found[row.item]=data
                if expires then ui.marketExpiry=min(ui.marketExpiry or math.huge,expires) end
            end
            row[path.sold],row.sort[path.sold]=data.sold,data.daily
            row[path.supply],row.sort[path.supply]=data.listed,data.qty
            row.supplyAt=data.at
        end
    end
end
-- Keep the time of this product's observation next to its saved quantity.
-- Only touch the small age label when its displayed minute/hour changes.
local function supplyAges()
    if A.view~=2 then return end
    local now=time()
    for i,line in ipairs(ui.list) do
        local row=ui.rows[ui.offset+i]
        local age=row and row.supplyAt and max(0,now-row.supplyAt)
        local text=""
        if age then
            local unit=age>=86400 and floor(age/86400)..tr(" T"," d")
                or age>=3600 and floor(age/3600).." h" or floor(age/60).." min"
            text=age<60 and tr("gerade eben","just now") or tr("vor "..unit,unit.." ago")
        end
        if line.ageText~=text then
            line.ageText=text
            line.supplyAge:SetText(text)
            line.supplyAge:SetTextColor(unpack(age and age>=86400 and S.warn or S.muted))
        end
    end
end
local ice={.66,.85,.96}
local function pathColor(row,k)
    if k==2 and row.prerequisite then return S.gold end
    if k==3 then return row.sort[3] and skillColors[row.chanceDifficulty] or S.muted end
    if k==5 or k==path.net then
        if row.prerequisite or row.completed then return S.muted end
        if k==path.net then return netColor(row.net) end
    end
    if k==path.sold then return row.sort[k] and ice or S.muted end
    if k==path.supply and not row.sort[k] then return S.muted end
end
local workedBg,workedSelected,workedText,workedFocus={.175,.185,.195},{.225,.235,.245},{.55,.58,.61},{.78,.80,.82}
local function draw()
    local n=#ui.rows
    ui.offset=max(0,min(max(0,n-pageSize),ui.offset))
    if n==0 then
        ui.blank:SetText(ui.empty or "") ui.blank:Show()
    else ui.blank:Hide() end
    for i,line in ipairs(ui.list) do
        local pos=ui.offset+i
        local row=ui.rows[pos]
        if row then
            local selected=pos==ui.selected
            local worked=row.worked==true
            S.tint(line.bg,worked and (selected and workedSelected or workedBg)
                or selected and {.215,.181,.135} or row.prerequisite and {.075,.115,.143}
                or i%2==0 and S.panel or {.085,.10,.118})
            local width=ui.columns[2]-1
            -- The quote stays frozen. Learning a spell clears its reminder
            -- even when the profession book was closed at the trainer.
            local current=A.view==2 and A.report and A.report.q.recipes[row.id]
            local toLearn=row.toLearn and not (current and current.learned)
            local training=A.view==2 and row.trainTo
            local single=A.view==2 and not training and not toLearn
            if line.width~=width or line.single~=single then
                line.width,line.single=width,single
                line.leading:SetWidth(width)
                line.cells[1]:ClearAllPoints()
                S.place(line.cells[1],line.leading,49,single and 0 or 3,width-52,single and 42 or 20)
                line.sub:SetWidth(width-52)
                visible(line.sub,not single)
            end
            line.mark:SetShown(selected)
            for k,cell in ipairs(line.cells) do
                cell:SetText(tostring(row[k] or "—"))
                local color=worked and (k==1 and selected and workedFocus or workedText)
                    or k==1 and selected and S.gold or A.view==2 and pathColor(row,k) or
                    row.missing and k==3 and S.warn or S.text
                cell:SetTextColor(unpack(color))
            end
            local subtitle=single and "" or row.subtext or (row.item and "#"..row.item or "")
            if training then
                local course=row.course or {}
                local source=course.source=="book" and tr("Buch bis ","Book to ")
                    or course.source=="quest" and tr("Quest bis ","Quest to ") or tr("Lehrer bis ","Trainer to ")
                subtitle=source..training
                if row.training>0 then subtitle=subtitle..A.fieldSeparator..A.plannerMoney(row.training) end
                if (course.level or 0)>(A.p.level or 0) then
                    subtitle=subtitle..A.fieldSeparator..tr("Stufe ","Level ")..course.level
                end
                if toLearn then subtitle=subtitle..A.fieldSeparator..row.subtext end
            end
            line.sub:SetText(subtitle)
            line.sub:SetTextColor(unpack(worked and workedText or (training or toLearn) and S.gold or subtitleColor(row)))
            line.icon(row)
            line.button:Show()
        else line.button:Hide() end
    end
    supplyAges()
    ui.count:SetText(n>0 and (ui.offset+1).."–"..min(n,ui.offset+pageSize).." / "..n or "0")
    ui.back:SetEnabled(ui.offset>0) ui.forward:SetEnabled(ui.offset+pageSize<n)
    detail(ui.rows[ui.selected])
end
local function tableLayout()
    local headers=A.view==2 and ui.pathHeaders or A.view==3 and ui.shopHeaders or ui.regularHeaders
    if ui.headers==headers then return end
    for _,h in ipairs(ui.headers) do h:Hide() end
    ui.headers=headers
    for _,h in ipairs(headers) do h:Show() end
    ui.feedback:SetWidth(A.view==2 and 840 or A.view==3 and S.width-254 or 638)
    local pos=A.view==2 and pathColumns or A.view==3 and shopColumns or columns
    ui.columns=pos
    local width=pos[#pos]
    for _,line in ipairs(ui.list) do
        line.button:SetWidth(width)
        line.bg:SetWidth(width)
        line.highlight:SetWidth(width)
        visible(line.regularCells[2],pos==columns or pos==pathColumns)
        for i=6,#line.pathCells do visible(line.pathCells[i],pos==pathColumns) end
        visible(line.supplyAge,pos==pathColumns)
        line.cells=pos==pathColumns and line.pathCells or pos==columns and line.regularCells or line.fourCells
        for i=2,#line.cells do
            local cell=line.cells[i]
            cell:ClearAllPoints()
            S.place(cell,line.button,pos[i]+3,0,pos[i+1]-pos[i]-10,i==path.supply and 26 or 42)
        end
    end
    ui.blank:SetWidth(width-52)
    ui.pager:ClearAllPoints()
    ui.pager:SetPoint("TOPLEFT",ui.tableBody,"TOPLEFT",17+width-206,-579)
end
local function displayRows(keepRecipe,selected)
    ui.rows=ui.data
    pathFields(ui.rows)
    local col=ui.column
    if col then
        table.sort(ui.rows,function(a,b)
            -- Preparations stay in dependency order above the skill steps.
            if a.gather or b.gather then
                if a.gather and b.gather then return a.order<b.order end
                return not a.gather
            end
            if a.prerequisite or b.prerequisite then return a.order<b.order end
            local function val(r) return r.sort and r.sort[col] or r[col] or "" end
            local x,y=val(a),val(b)
            if x==y and a.order and b.order then return a.order<b.order end
            if type(x)~=type(y) then return type(x)=="number" end
            if ui.desc then return x>y end
            return x<y
        end)
    end
    ui.empty=ui.noRows
    tableLayout()
    for i,h in ipairs(ui.headers) do
        local title=A.views[A.view][i+1]
        if i==1 and A.view==2 and ui.rows[1] and ui.rows[1].completed then title=tr("Produkt","Product") end
        h:SetText(title..(i==col and (ui.desc and " v" or " ^") or ""))
    end
    -- Preserve the selected recipe when sorting by live metadata.
    if keepRecipe or selected then
        for i,row in ipairs(ui.rows) do
            if row==selected or keepRecipe and row.id==keepRecipe then
                if ui.selected>ui.offset and ui.selected<=ui.offset+pageSize then
                    ui.offset=max(0,ui.offset+i-ui.selected)
                end
                ui.selected=i
                break
            end
        end
    end
    if ui.selected>#ui.rows then ui.selected=1 ui.offset=0 ui.detailPage=1 end
    draw()
end
local function scroll(n)
    ui.offset=ui.offset+n
    draw()
end
local function changeSort(i)
    local selected=A.view==2 and ui.rows[ui.selected]
    ui.desc=ui.column==i and not ui.desc or false
    ui.column=i ui.selected=1 ui.offset=0 ui.detailPage=1
    displayRows(nil,selected)
end

-- The percentage shows the actual fitted size. A temporary display limit
-- must not overwrite the size requested by this character.
local minZoom,maxZoom=55,135
local function resize(step)
    if not A.p or not A.p.options then return end
    local desired=A.p.options.scale
    if not C.int(desired) or desired<minZoom or desired>maxZoom then desired=100 end
    if step then
        if step==0 then desired=100
        elseif step<0 and ui.zoomPercent<=minZoom or step>0 and ui.zoomPercent>=ui.zoomLimit then return
        else desired=min(maxZoom,max(minZoom,ui.zoomPercent+step)) end
        A.p.options.scale=desired
    end
    local actual,fit=A.window:Fit(desired/100)
    -- One physical pixel keeps all four dividers visible at fractional zoom.
    local unit=PixelUtil and PixelUtil.GetPixelToUIUnitFactor and PixelUtil.GetPixelToUIUnitFactor()
    local pixel=(unit or 1)/(A.window:GetEffectiveScale() or actual)
    for i=2,#ui.metrics do ui.metrics[i].divider:SetWidth(pixel) end
    ui.zoomPercent=floor(actual*100+.5)
    ui.zoomLimit=min(maxZoom,floor(fit*100+.5))
    ui.zoom:SetText(ui.zoomPercent.."%")
    ui.less:SetEnabled(ui.zoomPercent>minZoom)
    ui.more:SetEnabled(ui.zoomPercent<ui.zoomLimit)
end
-- Catalog coverage and the character's confirmed recipes are independent.
function A.professionScanTip()
    local hint=tr("Aktualisiert Berufe, Fertigkeitsstufen und Tascheninhalt.",
        "Updates professions, skill levels and bag contents.")
    local p=A.p
    if not p or p.incompatible or not next(p.professions) then return hint end
    local counts={}
    for _,r in pairs(p.recipes or {}) do
        if r.learned==true and p.professions[r.prof] then counts[r.prof]=(counts[r.prof] or 0)+1 end
    end
    local heading=p.unknown and tr("Gespeicherte Berufe","Saved professions") or tr("Erkannte Berufe","Detected professions")
    local lines={hint,"",heading}
    for _,id in ipairs(C.keys(p.professions)) do
        local known=(counts[id] or 0)..tr(" erlernt"," learned")
        local total=A.catalogCount and A.catalogCount(p,id)
        local available=total and total>0 and (", "..total..tr(" im Katalog"," in catalog")) or ""
        lines[#lines+1]=(p.professions[id].name or tostring(id)).." ("..known..available..")"
    end
    return table.concat(lines,"\n")
end
local function toolbar(p)
    resize()
    local pr=p.professions[prof]
    ui.profession:SetText(pr and pr.name or tr("Kein Beruf erkannt","No profession detected"))
    ui.profession:SetEnabled(pr~=nil and not p.incompatible)
    if ui.professionMenu:IsShown() then paintProfessions(p) end
    if ui.last~=p or ui.lastProf~=prof then ui.dirty=nil ui.last,ui.lastProf=p,prof end
    if not ui.dirty then ui.target:SetText(tostring(A.goal(p,prof) or "")) end
    ui.rank:SetText(rankText(pr))
    local part=pr and pr.skill and pr.cap and pr.cap>0 and min(1,pr.skill/pr.cap) or 0
    ui.progress:SetWidth(max(1,part*119))
    ui.progress:SetShown(part>0)
    S.refreshPreferences(ui,p)
    S.refreshFooter(ui,p)
    for v,b in pairs(ui.tabs) do b:Select(v==A.view) end
end
local function quantity(items)
    local n=0
    for _,v in pairs(items) do n=n+v end
    return n
end
local function summary(r)
    local out=r.out
    local has=out.gather or out.crafts and out.crafts>0
    local progress=A.skillRange((r.fixed or r).o.skill,r.target)
    local finish=out.reason and out.skill and (tr("Teilroute bis ","Partial path to ")..out.skill) or
        r.fixed and tr("Geplante Route","Planned route") or tr("Skillziel","Skill target")
    ui.metrics[1].key:SetText(finish)
    ui.metrics[1].text:SetText(progress)
    local planned=r.o.mode=="inventory" and tr("Geplant","Planned crafts") or tr("Ursprünglich geplant","Planned crafts")
    ui.metrics[2].key:SetText(r.fixed and planned or tr("Herstellungen","Crafts"))
    ui.metrics[2].text:SetText(has and out.crafts>0 and (out.crafts.."×") or r.done and tr("Fertig","Done") or "—")
    local complete=r.done and r.readyRevenue
    ui.metrics[3].key:SetText(complete and tr("Behalten","Keep") or tr("Vorab benötigt","Upfront spend"))
    ui.metrics[3].text:SetText(complete and quantity(r.held).."×" or A.plannerMoney(has and out.cash or nil))
    ui.metrics[4].text:SetText(A.plannerMoney(complete or has and out.revenue or nil))
    ui.metrics[5].key:SetText(complete and tr("Zum Verkauf frei","Ready to sell") or tr("Nettokosten ≈","Net cost ≈"))
    ui.metrics[5].text:SetText(complete and (quantity(r.actual)+quantity(r.actualVendor)).."×" or A.plannerMoney(has and out.net or nil))
    ui.metrics[5].text:SetTextColor(unpack(netColor(has and not complete and out.net)))
    ui.metrics[1].key:SetTextColor(unpack(out.reason and S.warn or S.muted))
    S.refreshRouteMode(ui,A.p,r)
    if not ui.dirty then
        local hint={}
        if out.reason and has then hint[1]=A.planMessage(r)
        elseif has then
            local level=(r.fixed or r).requiredLevel
            if level and level>(r.q.level or 0) then hint[#hint+1]=tr("Benötigt Stufe ","Requires level ")..level end
            -- A kept route spends the gold of its planning time. Buying its
            -- materials lowers the current balance but is not a shortfall.
            local gold=(r.fixed or r).q.gold
            if gold and out.cash>gold then
                hint[#hint+1]=tr("Fehlendes Gold ","Short by ")..A.plannerMoney(out.cash-gold)
            end
        end
        notify(hint[1] and table.concat(hint,A.fieldSeparator) or nil)
    end
end
local empties={
    [3]=tr("Keine Materialien für diese Route erfasst.","No materials recorded for this route."),
}
-- Scans replace recipe records, profession records and item information, but
-- mutate the bags in place. Compare values, not table identities or scan times.
local function equal(a,b)
    if a==b then return true end
    if type(a)~="table" or type(b)~="table" then return false end
    for k,v in pairs(a) do
        if k=="cooldown" then
            if (v>0)~= ((b[k] or 0)>0) then return false end
        elseif k~="seenAt" and not equal(v,b[k]) then return false end
    end
    for k in pairs(b) do if k~="seenAt" and a[k]==nil then return false end end
    return true
end
local function inputs(p)
    local stock,bound,items={},{},{}
    local function material(id)
        if not id then return end
        stock[id]=p.stock[id]
        bound[id]=p.boundStock and p.boundStock[id]
        items[id]=A.items[id]
    end
    for _,r in pairs(p.recipes) do
        material(r.output)
        for id in pairs(r.inputs or {}) do material(id) end
        for _,list in pairs(r.alternatives or {}) do for _,id in ipairs(list) do material(id) end end
    end
    local made=A.copy(p.workshopRun and p.workshopRun.made)
    local planCrafts=A.copy(p.workshopRun and p.workshopRun.planCrafts)
    for id in pairs(made) do material(id) end
    local catalog={}
    A.catalogItems(p,catalog,catalog)
    for id in pairs(catalog) do material(id) end
    return {recipes=A.copy(p.recipes),professions=A.copy(p.professions),
        build=p.build,level=p.level,unknown=p.unknown,verified=p.unknown and p.verified,
        gold=p.gold,stock=stock,bound=bound,items=items,made=made,planCrafts=planCrafts,incompatible=p.incompatible}
end
function A.refresh(reuse,trigger,projection,priceToken)
    local f,p=A.window,A.p
    if not f or not f:IsShown() or not p then return end
    selectProfession(p)
    local view,id=A.view,prof
    local calculate=request~=nil and request==id
    request=nil
    if ui.planning and not calculate and ui.owner==p and ui.planning==id then
        ui.pendingView=true
        return
    end
    local cached=not calculate and reuse==true and A.report and A.report.prof==id and ui.owner==p and A.report
    local book=plans[p]
    if not book or book.build~=p.build then book={build=p.build} plans[p]=book end
    for key in pairs(book) do
        if type(key)=="number" and (not p.professions[key] or not p.targets or not p.targets[key]) then book[key]=nil end
    end
    local fixed=book[id]
    local keepVisible=trigger and not calculate and A.report and ui.owner==p and A.report.prof==id
        and ui.lastView==view and trigger~="pending" and A.report
    ui.owner=p
    ui.version=ui.version+1
    local version=ui.version
    ui.probing,ui.planning,ui.pendingView=nil,nil,nil
    if not cached then
        ui.inputs=not p.offline and inputs(p) or nil
    end
    toolbar(p)
    if not keepVisible or p.incompatible then
        A.report=nil
        priceEditor(nil)
    end
    if p.incompatible then
        ui.noRows=A.err ui.data={} displayRows() notify(A.err) return
    end
    local started,steps
    local function tick()
        steps=steps+1
        if steps>=320 or debugprofilestop and debugprofilestop()-started>=4 then coroutine.yield() end
    end
    if calculate then ui.planning=id end
    local co=coroutine.create(function()
        local report=cached
        if calculate then
            A.planCount=(A.planCount or 0)+1
            A.planTrigger="manual"
            report=A.workshop(p,id,tick,projection)
        elseif not report then
            report=A.inspectWorkshop(p,id,tick,projection,fixed)
        end
        -- Rebuilding view 2/3 rows is cheap (no route search) and keeps live
        -- bag updates, craft counters and greyed-out completed rows in sync.
        local data,empty=A.planRows(report,view,tick)
        return report,data,empty
    end)
    local busy=false
    local before=priceToken or A.priceRevision(p)
    local function work()
        if version~=ui.version then return end
        started,steps=debugprofilestop and debugprofilestop() or 0,0
        local ok,r,data,empty=coroutine.resume(co)
        if not ok then
            ui.planning=nil
            if A.testing then error(r) end
            A.err=tr("Berechnung fehlgeschlagen. /po diag","Calculation failed. /po diag")
            ui.data={} ui.noRows=A.err displayRows() notify(A.err)
        elseif coroutine.status(co)=="dead" then
            A.report=r
            ui.lastView=view
            ui.planning=nil
            if calculate then
                -- Separate the saved quote fields from mutable UI metadata.
                local snapshot=A.copy(r)
                snapshot.q=A.copy(r.q)
                snapshot.q.limit=A.copy(r.q.limit)
                book[id]=snapshot
                if p==A.live then
                    local previous=p.workshopRun
                    if A.beginRun(p,id,r.target,r,true)~=previous then ui.inputs=inputs(p) end
                end
            end
            if not cached then revision=before end
            if ui.pendingView then
                ui.pendingView=nil
                A.refresh(false,"pending")
                return
            end
            if not data then
                summary(r)
                if view==2 then
                    displayRows(nil,ui.rows[ui.selected])
                end
                return
            end
            ui.noRows=empty or empties[view] or A.planMessage(r)
            local keepRecipe=view==1 and ui.rows[ui.selected] and ui.rows[ui.selected].id
            ui.data=data
            summary(r)
            displayRows(keepRecipe)
        else
            if calculate and not busy and not keepVisible then
                busy=true
                local text=tr("Berechne Route …","Planning route …")
                ui.data={} ui.noRows=text displayRows() notify(nil)
            end
            C_Timer.After(0,work)
        end
    end
    work()
end
-- A provider notification is a reason to compare quotes, not by itself a
-- change to a recipe's cost. Keep the existing UI live during this check.
local function checkPrices(p,token)
    if ui.probing then return end
    local owner,version,report=p,ui.version,A.report
    ui.probing=true
    local steps,started
    local co=coroutine.create(function()
        return A.project(p,function()
            steps=steps+1
            if steps>=320 or debugprofilestop and debugprofilestop()-started>=4 then coroutine.yield() end
        end)
    end)
    local function check()
        if version~=ui.version then return end
        if owner~=A.p or report~=A.report then ui.probing=nil return end
        steps,started=0,debugprofilestop and debugprofilestop() or 0
        local ok,q=coroutine.resume(co)
        if ok and coroutine.status(co)~="dead" then C_Timer.After(0,check) return end
        ui.probing=nil
        if not ok then
            if A.testing then error(q) end
            A.err=tr("Preisprüfung fehlgeschlagen","Price check failed")
            return
        end
        local latest=A.priceRevision(p)
        -- Projection clears its own expiry marker. A different change can
        -- arrive after a quote was read, while the coroutine is suspended.
        -- Discard that mixed snapshot and retry on the next price check.
        if latest~=token and latest~=token:gsub("|expired$","|-") then
            revision=nil
            return
        end
        local old=report.q
        if q.fee~=old.fee or q.market~=old.market or q.needsAuctionScan~=old.needsAuctionScan
            or not equal(q.prices,old.prices)
            or not equal(q.tiers,old.tiers) or not equal(q.vendorBundles,old.vendorBundles) then
            A.refresh(false,"prices",q,latest)
            return
        end
        revision=latest
        if not equal(q.source,old.source) or not equal(q.stamps,old.stamps) then
            for _,k in ipairs({"source","stamps","metrics","priceSummary","priceTime","undated","inferredMarket"}) do old[k]=q[k] end
            A.refresh(true)
        elseif A.view==2 then
            displayRows(nil,ui.rows[ui.selected])
        end
    end
    check()
end
local function stepTarget(delta)
    local pr=A.p.professions[prof]
    if not pr or not pr.skill then return end
    local start=pr.skill
    local n=tonumber(ui.target:GetText()) or start
    ui.target:SetText(tostring(min(A.ceiling(A.p,prof) or pr.skill,start+600,max(start,n+delta))))
    ui.dirty=true
    notify(tr("Mit Route planen übernehmen.","Confirm with Plan Route."))
end
local function scanProfessions()
    closeProfessionMenu()
    if A.p~=A.live then A.p=A.live reset() end
    A.scan(false,"professions")
end
local function returnToLive()
    local current=A.openProfessionID()
    local previous=prof
    if current then selectProfession(A.live,current) end
    if A.p~=A.live or previous~=prof then reset() end
    A.p=A.live
    A.scan(true)
end
local function buildHeader(f,body)
    local B=S.button
    local wallet=S.frame(f,70,30,420,29)
    wallet:EnableMouse(true)
    ui.identity=S.label(wallet,0,0,420,29,13,S.gold)
    A.bindBalance(ui,wallet)
    S.box(f,17,65,1242,1,S.line,"BORDER")
    buildProfessionMenu(f)
    ui.rank=S.label(f,432,73,125,24,13,S.gold,"CENTER")
    S.box(f,435,102,119,4,S.line,"BORDER")
    ui.progress=S.box(f,435,102,119,4,S.gold,"BORDER",2)
    S.label(f,595,75,85,31,12,S.muted,"RIGHT",tr("Ziel","Target"))
    B(f,692,75,32,31,"−",function() stepTarget(-1) end)
    ui.target=S.edit(f,726,75,105,31,5,true)
    ui.target:SetScript("OnEnterPressed",apply)
    ui.target:SetScript("OnTextChanged",function(_,user)
        if user then ui.dirty=true notify(tr("Mit Route planen übernehmen.","Confirm with Plan Route.")) end
    end)
    B(f,833,75,32,31,"+",function() stepTarget(1) end)
    ui.plan=B(f,884,75,375,31,tr("Route planen","Plan Route"),apply)
    ui.scan=B(f,902,31,156,26,tr("Berufe scannen","Scan Professions"),scanProfessions)
    S.tip(ui.scan,A.professionScanTip)
    S.buildHelp(f,ui)
    S.box(f,1118,33,1,22,S.line,"BORDER")
    ui.less=B(f,1135,31,28,26,"-",function() resize(-10) end)
    ui.zoom=B(f,1164,31,57,26,"",function() resize(0) end)
    ui.more=B(f,1222,31,28,26,"+",function() resize(10) end)
    S.tip(ui.less,tr("Verkleinern","Zoom out"))
    S.tip(ui.zoom,tr("Größe zurücksetzen","Reset zoom"))
    S.tip(ui.more,tr("Vergrößern","Zoom in"))
    f=body
    ui.metrics={}
    local metrics={tr("Skillziel","Skill target"),tr("Herstellungen","Crafts"),tr("Vorab benötigt","Upfront spend"),
        tr("Erlös nach Gebühren ≈","Sales after fees ≈"),tr("Nettokosten ≈","Net cost ≈")}
    S.box(f,17,75,1242,68,S.panel,"BORDER")
    for i,title in ipairs(metrics) do
        local x=18+(i-1)*248
        ui.metrics[i]={key=S.label(f,x+17,80,218,22,12,S.muted,nil,title),
            text=S.label(f,x+17,102,218,33,18,i==4 and S.mint or i==1 and S.gold or S.text,nil,"—"),
            divider=i>1 and S.box(f,x,85,1,48,S.line,"BORDER",2) or nil}
    end
    ui.stockKey=S.label(f,393,80,108,22,12,S.gold,"RIGHT",tr("Aus Taschen","From bags"))
    ui.stockValue=S.label(f,393,102,108,33,18,S.text,"RIGHT","—")
    ui.stockKey:Hide()
    ui.stockValue:Hide()
    ui.tabs={}
    local x=17
    local w=(S.width-34-3*(#order-1))/#order
    for _,v in ipairs(order) do
        ui.tabs[v]=B(f,x,155,w,31,A.views[v][1],function() changeView(v) end,"choice")
        x=x+w+3
    end
end
-- Fill the native Buy search, leaving submission to the player. The frame
-- rejects other tabs; a refusal must never redirect text into a chat draft.
local function isVisible(f)
    if not f or (type(f)~="table" and type(f)~="userdata") then return false end
    if type(f.IsVisible)=="function" then
        local showing=A.call(f.IsVisible,f)
        if showing~=nil then return showing end
    end
    return A.call(f.IsShown,f)
end
local function sendMaterial(row)
    if not row or not row.item or not A.report or A.p.offline or A.p.incompatible then return end
    local id=row.item
    local title,link=A.call(C_Item and C_Item.GetItemInfo,id)
    title=title or (A.items[id] and A.items[id].title)
    local ah=AuctionHouseFrame
    if isVisible(ah) then
        if type(title)~="string" or title=="" then
            A.call(C_Item and C_Item.RequestLoadItemDataByID,id)
            notify(tr("Gegenstand lädt. Bitte erneut klicken.","Item loading. Please click again."))
            return
        end
        local ok,accepted
        local bar=ah.SearchBar
        local box=type(bar)=="table" and bar.SearchBox
        if type(ah.SetSearchText)=="function" then
            ok,accepted=pcall(ah.SetSearchText,ah,title)
        elseif isVisible(bar) and isVisible(box) and type(box.SetText)=="function" then
            ok,accepted=pcall(box.SetText,box,title)
        end
        if ok and accepted~=false then
            if isVisible(box) and type(box.SetFocus)=="function" then pcall(box.SetFocus,box) end
            notify(nil)
        else notify(tr("Öffne im Auktionshaus den Reiter Kaufen.","Open the Buy tab at the auction house.")) end
        return
    end
    local chat=ChatFrameUtil or {}
    local active=chat.GetActiveWindow or ChatEdit_GetActiveWindow
    local insert=chat.InsertLink or ChatEdit_InsertLink
    if type(link)=="string" and link~="" and A.call(active) and type(insert)=="function" then
        local ok,accepted=pcall(insert,link)
        if ok and accepted~=false then notify(nil) return end
    end
    notify(tr("Öffne das AH zum Suchen oder den Chat zum Verlinken.","Open the AH to search or open chat to insert a link."))
end
local function buildTable(f)
    local x,w,y=17,columns[6],198
    ui.tableBody=f
    local pos=columns
    local function headers(layout)
        local buttons={}
        for k=1,#layout-1 do
            local b=S.button(f,x+layout[k],y,layout[k+1]-layout[k]-1,28,"",function() changeSort(k) end,"column")
            if layout~=columns then b:Hide() end
            buttons[k]=b
        end
        return buttons
    end
    ui.regularHeaders,ui.shopHeaders=headers(columns),headers(shopColumns)
    ui.pathHeaders=headers(pathColumns)
    S.tip(ui.pathHeaders[3],tr(
        "Geschätzte Chance pro Herstellung zu Beginn des Schritts. Für Vorstufen gilt der aktuelle Skill.",
        "Estimated chance per craft at the start of the step. Prerequisites use your current skill."))
    S.tip(ui.pathHeaders[path.sold],tr(
        "Durchschnittlich verkaufte Stücke pro Tag und AH in deiner Region. Unter 50 zählt nur der Händlererlös. Ein Strich bedeutet unbekannt.",
        "Average units sold per day per AH in your region. Below 50, only vendor proceeds count. A dash means unknown."))
    S.tip(ui.pathHeaders[path.supply],tr(
        "Gespeicherte Stückzahl und Alter des letzten passenden Vollscans. Fehlt ein Artikel im neuesten Vollscan, gilt der andere gespeicherte Scan (Profession Optimizer oder CI), falls er ihn enthält. Ab 24 Stunden ist das Alter orange. Ein Strich bedeutet unbekannt.",
        "Saved quantity and age of the last matching full scan. If the newest full scan lacks an item, the other saved scan (Profession Optimizer or CI) applies if it lists the item. Ages of 24 hours or more appear in orange. A dash means unknown."))
    S.tip(ui.pathHeaders[path.use],tr(
        "Bedarf ist für spätere Schritte reserviert. Behalten, AH und Händler zeigen die geplanten Mengen. Am Ziel zählen nur bestätigte Überschüsse in der Tasche.",
        "Reuse reserves items for later steps. Keep, AH and Vendor show planned quantities. At the target, only confirmed surplus in your bags counts."))
    ui.headers,ui.columns,ui.list=ui.regularHeaders,columns,{}
    ui.blank=S.label(f,x+26,y+79,w-52,109,14,S.gold,"CENTER")
    ui.blank:SetWordWrap(true)
    for i=1,pageSize do
        local b=S.place(CreateFrame("Button",nil,f),f,x,y+29+(i-1)*43,w,42)
        local line={button=b,cells={},bg=S.box(b,0,0,w,42,S.panel),mark=S.box(b,0,0,3,42,S.gold,"BORDER")}
        line.leading=S.frame(b,0,0,254,42)
        line.leading:EnableMouse(false)
        line.icon=S.icon(line.leading,10,6,30)
        line.cells[1]=S.label(line.leading,49,3,202,20,13,S.text)
        line.sub=S.label(line.leading,49,23,202,15,11,S.muted)
        for k=2,5 do
            line.cells[k]=S.label(b,pos[k]+3,0,pos[k+1]-pos[k]-10,42,12,S.text,"CENTER")
        end
        line.regularCells=line.cells
        line.fourCells={line.cells[1],line.cells[3],line.cells[4],line.cells[5]}
        line.pathCells=A.copy(line.cells)
        for k=6,#pathColumns-1 do
            local cell=S.label(b,pathColumns[k]+3,0,pathColumns[k+1]-pathColumns[k]-10,42,k==path.use and 11 or 12,S.text,"CENTER")
            cell:SetWordWrap(k==path.use)
            cell:Hide()
            line.pathCells[k]=cell
        end
        line.supplyAge=S.label(b,pathColumns[path.supply]+3,23,pathColumns[path.supply+1]-pathColumns[path.supply]-10,15,10,S.muted,"CENTER")
        line.supplyAge:Hide()
        line.highlight=S.box(b,0,0,w,42,S.gold,"HIGHLIGHT")
        line.highlight:SetAlpha(.09)
        local function openPathRecipe(row)
            if A.view~=2 or not row or not C.int(row.id) or row.id<1 or row.gather or row.completed then return end
            if InCombatLockdown and InCombatLockdown() then return end
            local p=A.p
            if not p or p~=A.live or p.offline or p.incompatible then return end
            local current=A.report and A.report.q and A.report.q.recipes and A.report.q.recipes[row.id]
            if row.toLearn and not (current and current.learned) then return end
            local api=C_TradeSkillUI
            if type(api)~="table" then return end
            if type(api.OpenRecipe)=="function" then
                pcall(api.OpenRecipe,row.id)
            elseif type(api.OpenTradeSkill)=="function" then
                local profID=current and current.prof or (A.report and A.report.prof)
                if C.int(profID) then pcall(api.OpenTradeSkill,profID) end
            end
        end
        b:SetScript("OnClick",function(_,button)
            local pos=ui.offset+i
            local row=ui.rows[pos]
            if not row or (button and button~="LeftButton") then return end
            ui.selected=pos ui.detailPage=1 draw()
            if A.view==3 and IsShiftKeyDown and IsShiftKeyDown() then sendMaterial(row)
            elseif A.view==2 then openPathRecipe(row) end
        end)
        S.itemTip(b,function()
            local r=ui.rows[ui.offset+i]
            if r then return r.item,r.id end
        end)
        ui.list[i]=line
    end
    ui.feedback=S.label(f,x+2,573,638,38,12,S.gold)
    ui.feedback:SetWordWrap(true)
    ui.feedback:Hide()
    ui.showMaterials=S.button(f,879,579,148,26,tr("Materialien","Materials"),function()
        if panelRecipe(ui.rows[ui.selected]) then ui.materialDialog:Show() end
    end)
    ui.showMaterials:Hide()
    ui.pager=S.frame(f,x+w-206,579,206,26)
    ui.back=S.button(ui.pager,0,0,29,26,"<",function() scroll(-pageSize) end)
    ui.count=S.label(ui.pager,33,0,138,26,12,S.muted,"CENTER")
    ui.forward=S.button(ui.pager,177,0,29,26,">",function() scroll(pageSize) end)
end

-- The native item header stays in place as the detail content changes.
local function facts(parent,y,count,height)
    local fields={}
    for i=1,count do
        local line=S.frame(parent,0,y+(i-1)*height,347,height)
        if i%2==1 then S.box(line,0,0,347,height,{.077,.092,.109}) end
        fields[i]={frame=line,key=S.label(line,10,0,140,height,12,S.muted),
            value=S.label(line,151,0,186,height,13,S.text,"RIGHT")}
    end
    return fields
end
local function buildRecipePanel(p)
    ui.recipeInfo=S.frame(p,14,66,347,328)
    ui.origin=S.frame(ui.recipeInfo,0,0,347,113)
    S.label(ui.origin,14,7,320,24,13,S.gold,nil,tr("Bezugsquelle","Where to learn"))
    ui.originText=S.label(ui.origin,14,33,320,72,14,S.text)
    ui.originText:SetWordWrap(true)
    ui.originText:SetJustifyV("TOP")
    ui.origin:EnableMouse(true)
    S.tip(ui.origin,function() return ui.originTip end)
    ui.recipeFacts=facts(ui.recipeInfo,125,5,36)
    ui.recipeInfo:Hide() ui.origin:Hide()
end
local function buildDetails(f)
    local p=S.frame(f,884,198,375,405)
    ui.detailPanel=p
    S.box(p,0,0,375,405,S.panel)
    S.box(p,0,0,375,2,{.53,.39,.2},"BORDER")
    ui.icon=S.icon(p,14,15,40)
    ui.title=S.label(p,65,14,301,22,14,S.gold)
    ui.subtitle=S.label(p,65,36,301,19,11,S.muted)
    ui.recipeHeader=S.frame(p,14,10,347,46)
    ui.recipeHeader:EnableMouse(true)
    S.itemTip(ui.recipeHeader,function()
        local row=ui.rows[ui.selected]
        if row then return row.item,row.id end
    end)
    buildRecipePanel(p)
    -- Keep ingredient links and bag counts accessible without a side column.
    local shield=S.frame(A.window,0,0,S.width,S.height)
    ui.materialDialog=shield
    shield:SetFrameLevel((A.window:GetFrameLevel() or 0)+35)
    shield:EnableMouse(true)
    shield:EnableMouseWheel(true)
    S.box(shield,0,0,S.width,S.height,{.031,.035,.043}):SetAlpha(.66)
    local box=S.frame(shield,450,131,375,405)
    box:EnableMouse(true)
    S.box(box,0,0,375,405,{.54,.41,.25})
    S.box(box,2,2,371,401,S.panel,"BORDER")
    local function close() shield:Hide() end
    ui.hideMaterials=S.button(box,341,10,24,24,"x",close)
    shield:SetScript("OnMouseDown",close)
    shield:Hide()
    ui.materialIcon=S.icon(box,14,11,38)
    ui.materialTitle=S.label(box,63,9,270,23,14,S.gold)
    ui.materialCrafts=S.label(box,63,31,270,19,12,S.muted)
    ui.materialHeader=S.frame(box,14,9,317,43)
    ui.materialHeader:EnableMouse(true)
    S.itemTip(ui.materialHeader,function()
        local row=ui.rows[ui.selected]
        if row then return row.item,row.id end
    end)
    ui.materialFrame=S.frame(box,14,57,347,309)
    ui.materialLabel=S.label(ui.materialFrame,3,0,221,19,11,S.gold)
    ui.materialCount=S.label(ui.materialFrame,224,0,117,19,11,S.muted,"RIGHT")
    ui.materials={}
    for i=1,7 do
        local b=S.place(CreateFrame("Button",nil,ui.materialFrame),ui.materialFrame,0,22+(i-1)*41,347,40)
        S.box(b,0,0,347,40,i%2==1 and {.074,.09,.11} or S.panel)
        local hi=S.box(b,0,0,347,40,S.gold,"HIGHLIGHT") hi:SetAlpha(.09)
        local slot={button=b,icon=S.icon(b,5,6,28),name=S.label(b,40,3,213,18,12,S.text),
            source=S.label(b,40,20,213,16,10,S.muted),qty=S.label(b,254,0,87,40,13,S.text,"RIGHT")}
        S.itemTip(b,function() return slot.item end)
        b:SetScript("OnClick",function(_,key)
            if ui.materialFrame:IsShown() and slot.item and key=="LeftButton" and IsShiftKeyDown and IsShiftKeyDown() then
                sendMaterial(slot)
            end
        end)
        ui.materials[i]=slot
    end
    ui.textFrame=S.frame(p,14,68,347,240)
    S.box(ui.textFrame,0,0,347,1,S.line,"BORDER")
    ui.lines={}
    for i=1,10 do ui.lines[i]=S.label(ui.textFrame,2,8+(i-1)*21,343,21,12,S.text) end
    local function page(d) ui.detailPage=max(1,ui.detailPage+d) detail(ui.rows[ui.selected]) end
    local function pager(parent,y)
        parent:EnableMouseWheel(true)
        parent:SetScript("OnMouseWheel",function(_,d) page(-d) end)
        return {pages=S.label(parent,278,y,55,22,11,S.muted,"CENTER"),
            prev=S.button(parent,250,y,25,22,"<",function() page(-1) end),
            next=S.button(parent,336,y,25,22,">",function() page(1) end)}
    end
    ui.detailPager=pager(p,307)
    ui.materialPager=pager(box,371)
    ui.priceHint=S.label(p,14,300,347,27,11,S.muted,"CENTER")
    ui.priceHint:SetWordWrap(true)
    pagination(0,1)
    ui.price=S.edit(p,15,363,138,29,11,true)
    ui.price:SetScript("OnEnterPressed",savePrice)
    ui.save=S.button(p,161,363,199,29,tr("Preis speichern","Save price"),savePrice)
end
-- Keep edits local until the character confirms this auction house and fee.
local function buildMarket(f)
    local shield=S.frame(f,0,0,S.width,S.height)
    ui.market=shield
    shield:SetFrameLevel((f:GetFrameLevel() or 0)+40)
    shield:EnableMouse(true) shield:EnableMouseWheel(true)
    S.box(shield,0,0,S.width,S.height,{.031,.035,.043}):SetAlpha(.78)
    local box=S.frame(shield,(S.width-620)/2,(S.height-564)/2,620,564)
    ui.marketFrame=box
    box:EnableMouse(true)
    S.box(box,0,0,620,564,{.27,.286,.31})
    S.box(box,1,1,618,562,{.094,.11,.133},"BORDER")
    local ok,rim=pcall(CreateFrame,"Frame",nil,box,"DialogBorderDarkTemplate")
    if ok and rim then rim:SetAllPoints(box) rim:EnableMouse(false) end
    S.label(box,26,15,530,28,20,S.gold,nil,tr("Auktionshaus wählen","Choose auction house"))
    S.label(box,26,44,568,20,13,S.muted,nil,tr("Vergleiche die Angaben mit dem Fraktions-AH deiner Figur.",
        "Check these settings against your character’s faction auction house."))
    S.box(box,1,77,618,1,S.line,"BORDER",2)
    S.box(box,1,498,618,1,S.line,"BORDER",2)
    local function hide() shield:Hide() end
    shield:SetScript("OnMouseDown",hide)
    local native,close=pcall(CreateFrame,"Button",nil,box,"UIPanelCloseButton")
    if native and close then
        ui.marketClose=S.place(close,box,576,10,26,26)
        close:SetScript("OnClick",hide)
    else ui.marketClose=S.button(box,576,10,26,26,"×",hide) end
    S.tip(ui.marketClose,tr("Schließen","Close"))
    local scope=S.label(box,26,91,568,24,16,S.text)
    S.label(box,26,133,568,18,12,S.gold,nil,tr("REGELTYP","RULESET"))
    S.label(box,26,214,320,20,13,S.text,nil,tr("AH-Profilname","AH profile name"))
    S.label(box,382,214,220,20,13,S.text,nil,tr("Verkaufsgebühr (%)","Sale fee (%)"))
    ui.marketPreview=S.label(box,26,281,568,22,13,S.muted)
    local notice=S.label(box,26,404,568,52,13,S.gold)
    notice:SetWordWrap(true)
    ui.marketError=S.label(box,26,467,568,26,13,{1,.42,.37})
    local regions={[1]="us",[2]="kr",[3]="eu",[4]="tw"}
    local rules={{"normal","Normal / PvE",145},{"pvp","PvP",82},{"rp","RP",82},{"rppvp","RP-PvP",103},{"hardcore","Hardcore",124}}
    local draft
    local function fail(message,field)
        ui.marketError:SetText(message)
        if field then field:SetFocus() field:HighlightText() end
    end
    local function confirm(on)
        ui.confirm:Select(on)
        ui.marketError:SetText("")
    end
    local function marketKey()
        local slug=ui.profile:GetText():lower()
        if #slug>32 or not slug:match("^[a-z0-9%-]+$") then return end
        return table.concat({"live",draft.region,draft.rule,draft.faction,slug},":")
    end
    local function update()
        if not draft then return end
        confirm(false)
        local key=marketKey()
        if draft.initial and draft.key~=key then
            ui.auctionCheck:Select(key==draft.initial and draft.opted)
        end
        draft.key=key
        ui.marketPreview:SetText(key or tr("1 bis 32 Zeichen, nur a–z, 0–9 und Bindestrich.","Use 1 to 32 characters, a–z, 0–9 or hyphen."))
        if draft.initial and draft.initial~=key then
            notice:SetText(tr("Ein Marktwechsel löscht manuelle Preise und setzt die Freigabe für Auctionator zurück.",
                "Changing markets clears manual prices and resets your Auctionator permission."))
        elseif draft.inherited then
            notice:SetText(tr("Dieses Profil stammt aus einem anderen Scanner. Speichern bestätigt es für Profession Optimizer.",
                "Another scanner supplied this profile. Save to confirm it for Profession Optimizer."))
        else
            notice:SetText(tr("Der Profilname ordnet Preise deinem Markt zu. Das neutrale AH wird nicht unterstützt.",
                "The profile name identifies your price data. Neutral auction houses are unsupported."))
        end
    end
    local function selectRule(rule)
        draft.rule=rule
        for key,b in pairs(ui.rules) do b:Select(key==rule) end
        update()
    end
    ui.rules={}
    local x=26
    for _,info in ipairs(rules) do
        local key,title,width=unpack(info)
        ui.rules[key]=S.button(box,x,158,width,34,title,function() selectRule(key) end,"choice")
        x=x+width+8
    end
    ui.profile=S.marketField(box,26,239,342,tr("z. B. meinprofil","e.g. myprofile"),update)
    ui.fee=S.marketField(box,382,239,212,tr("z. B. 5,00","e.g. 5,00"),update)
    ui.confirm=S.marketCheck(box,315,tr("Ich habe Markt und Gebühr im Spiel geprüft.",
        "I checked this auction house and fee in the game."),S.gold,function(b) confirm(not b.checked) end)
    ui.auctionCheck=S.marketCheck(box,357,tr("Optional fehlende Preise aus Auctionator ergänzen",
        "Fill missing prices from Auctionator (optional)"),S.mint,function(b)
        if not A.skillAuctionAvailable() then b:Hide() return end
        ui.marketError:SetText("")
        b:Select(not b.checked)
    end)
    S.tip(ui.auctionCheck,tr("Der eigene Scanner funktioniert auch ohne Auctionator.",
        "The built-in scanner works without Auctionator."))
    local function save()
        if not shield:IsShown() or not draft then return end
        local p=A.p
        local current,feeNow=A.skillMarket(p)
        if p~=draft.owner or current~=draft.initial or feeNow~=draft.effectiveFee
            or p.market~=draft.market or p.fee~=draft.fee or p.auctionator~=draft.auctionator
            or p.realm~=draft.realm or p.marketRealm~=draft.marketRealm then
            return fail(tr("Profil geändert. Bitte erneut öffnen.","Profile changed. Reopen this dialog."))
        end
        local key=marketKey()
        if not key then return fail(tr("Profilnamen prüfen.","Check the profile name."),ui.profile) end
        if not A.validMarket(p,key) or not p.build then
            return fail(tr("Region, Realm oder Fraktion ungeklärt.","Region, realm or faction unknown."))
        end
        local text=ui.fee:GetText()
        local fee=(text:match("^%d+$") or text:match("^%d+[.,]%d%d?$")) and tonumber((text:gsub(",",".")))
        if not fee or fee>=100 then
            return fail(tr("Gebühr von 0 bis 99,99 % eingeben.","Enter a fee from 0 to 99,99%."),ui.fee)
        end
        if not ui.confirm.checked then return fail(tr("Bitte die Zuordnung bestätigen.","Confirm the market assignment.")) end
        local use=ui.auctionCheck.checked
        local available=A.skillAuctionAvailable()
        local keepOptIn=use and key==p.market and p.auctionator
        if not A.common("market",key.." "..math.floor(fee*100+.5)) then
            return fail(tr("Markt konnte nicht übernommen werden.","Could not save this market."))
        end
        if use and available then A.common("auctionator","on")
        elseif not keepOptIn then A.common("auctionator","off") end
        local scanner=draft.scanner
        hide()
        if scanner then A.openAuction() else A.refresh() end
    end
    ui.marketSave=S.button(box,454,514,140,34,tr("Speichern","Save"),save)
    for _,field in ipairs({ui.profile,ui.fee}) do
        field:SetScript("OnEscapePressed",hide)
        field:SetScript("OnTabPressed",function(self)
            local target=self==ui.profile and ui.fee or ui.profile
            target:SetFocus() target:HighlightText()
        end)
        field:SetScript("OnEnterPressed",function(self) self:ClearFocus() save() end)
    end
    shield:SetScript("OnHide",function()
        draft=nil
        ui.profile:ClearFocus() ui.fee:ClearFocus()
    end)
    function A.showMarket(scanner)
        S.closeHelp(ui)
        ui.preferences:Hide()
        if shield:IsShown() then hide() return end
        local p=A.p
        if p.offline then changeView(9) return end
        local key,fee,inherited=A.skillMarket(p)
        local mode,profile
        if key then mode,profile=key:match("^live:%a+:(%a+):%a+:(.+)$") end
        local region=regions[p.region] or "?"
        local faction=(p.faction or "?"):lower()
        local realm=p.realm
        if realm=="" then realm=p.realmID and ("Realm "..p.realmID) or tr("AH-Profil","AH profile") end
        scope:SetText(region:upper().."   /   "..(realm or "?").."   /   "..(faction=="alliance" and tr("Allianz","Alliance") or p.faction or "?"))
        draft=nil
        ui.profile:SetText(profile or (p.realm or ""):lower():gsub("[^a-z0-9%-]",""):sub(1,32))
        local suggested=fee or 500
        ui.fee:SetText(string.format("%d,%02d",math.floor(suggested/100),suggested%100))
        draft={owner=p,market=p.market,realm=p.realm,marketRealm=p.marketRealm,fee=p.fee,auctionator=p.auctionator,
            key=key,initial=key,effectiveFee=fee,inherited=inherited,region=region,faction=faction,scanner=scanner==true,
            opted=key~=nil and not inherited and (p.auctionator==true or p.auctionator==nil and A.skillAuctionAvailable())}
        visible(ui.auctionCheck,A.skillAuctionAvailable())
        ui.auctionCheck:Select(draft.opted)
        selectRule(mode or "normal")
        shield:Show()
    end
    shield:Hide()
end
local function panel()
    local f=S.window(name.."Window",S.width,S.height)
    A.window=f
    local body=S.frame(f,0,42,S.width,S.height-53)
    buildHeader(f,body) buildDetails(body) buildTable(body)
    buildMarket(f) S.buildPreferences(f,ui)
    resize()
    f:SetScript("OnHide",function()
        closeProfessionMenu()
        S.closeHelp(ui)
        A.releaseSuiteWindow(f)
        ui.market:Hide() ui.preferences:Hide() ui.materialDialog:Hide()
        ui.version=ui.version+1
        A.report=nil request=nil ui.probing=nil ui.planning=nil ui.pendingView=nil
        ui.target:ClearFocus() ui.price:ClearFocus()
    end)
    f:EnableMouseWheel(true)
    f:RegisterEvent("DISPLAY_SIZE_CHANGED")
    f:RegisterEvent("UI_SCALE_CHANGED")
    f:SetScript("OnEvent",function() resize() end)
    f:SetScript("OnMouseWheel",function(_,d) scroll(-d) end)
    local elapsed=0
    f:SetScript("OnUpdate",function(_,dt)
        elapsed=elapsed+dt
        if elapsed<3 or not A.report or ui.planning then return end
        elapsed=0
        S.refreshFooter(ui,A.p)
        if A.view==2 and ui.marketExpiry and time()>=ui.marketExpiry then
            -- A finished route values the actual surplus. Refresh its sale
            -- destinations together with the figures, without a new search.
            if A.report.done then
                ui.marketExpiry=nil
                A.refresh(false,"sales")
                return
            end
            displayRows(nil,ui.rows[ui.selected])
        elseif A.view==2 then
            supplyAges()
        end
        local token=A.priceRevision(A.p)
        if revision~=token then checkPrices(A.p,token) end
    end)
end
function A.openPlanner(id)
    if A.auctionWindow then A.auctionWindow:Hide() end
    if not A.live then A.scan(false) end
    if not A.live then return end
    A.p=A.live
    if not A.window then panel() end
    A.showSuiteWindow(A.window)
    local current=A.openProfessionID()
    selectProfession(A.live,id or current)
    reset() A.view=2
    if current then A.scan(true) else A.refresh() end
end
function A.command(s)
    closeProfessionMenu()
    local op,arg=s:lower():match("^%s*(%S*)%s*(.-)%s*$")
    if op=="help" then
        print(A.displayName.."   /po   scan || ah || live || settings || diag || help || view N || scale 55-135")
        print("price ID=123,ID=456 || clear ID || vendor ID COPPER || limit ID QTY || auctionator on/off || tsm on/off")
        print("market live:eu:normal:horde:meinprofil 500  || "..tr("nur bestätigtes Fraktions-AH, Gebühr in bp","confirmed faction AH only, fee in bp"))
        for _,line in ipairs(A.help) do print(line) end
        return true
    elseif op=="diag" then print(A.diagnostic()) return true
    elseif op=="" and A.window and A.window:IsShown() then A.window:Hide() return true end
    if not A.p then A.scan(false) end
    if not A.p then return false end
    if op=="minimap" then
        local ok=A.extra(op,arg)
        if ui.preferences then S.refreshPreferences(ui,A.p) end
        return ok or false
    end
    if not A.window then panel() end
    if op~="ah" and A.auctionWindow then A.auctionWindow:Hide() end
    if op=="ah" then A.openAuction() return true
    elseif op=="settings" then
        if A.window:IsShown() then A.showSuiteWindow(A.window) else A.openPlanner() end
        ui.showPreferences()
        return true
    elseif op=="demo" then
        local i=arg=="2" and 2 or 1
        A.demos=A.demos or {} A.demos[i]=A.demos[i] or A.demoProfile(i) A.p=A.demos[i]
        prof=nil reset() A.view=1
    elseif op=="scan" then
        A.showSuiteWindow(A.window) scanProfessions() return true
    elseif op=="live" then
        prof=nil A.view=2
        A.showSuiteWindow(A.window) returnToLive() return true
    elseif op=="view" and A.views[tonumber(arg)] then
        A.showSuiteWindow(A.window) changeView(tonumber(arg)) return true
    elseif op=="target" then
        selectProfession(A.p)
        if not plan(tonumber(arg)) then
            if not A.window:IsShown() and ui.notice and ui.notice~="" then print(ui.notice) end
            return false
        end
    elseif op=="scale" and C.int(tonumber(arg)) and tonumber(arg)>=minZoom and tonumber(arg)<=maxZoom then
        A.p.options.scale=tonumber(arg)
        if A.window:IsShown() then resize() return true end
    elseif op~="" then
        if not A.common(op,arg) and not A.extra(op,arg) then A.command("help") return false end
        if op=="reset" then plans[A.p]=nil reset() end
    else A.openPlanner() return true end
    A.showSuiteWindow(A.window) A.refresh()
    return true
end
local key=name:upper()
local function registerSlash(id,command)
    if SlashCmdList[id] or _G["SLASH_"..id.."1"] then return end
    for k,v in pairs(_G) do
        if type(k)=="string" and k:match("^SLASH_") and type(v)=="string" and v:lower()==command then return end
    end
    _G["SLASH_"..id.."1"]=command
    SlashCmdList[id]=A.command
    return true
end
if not registerSlash(key,"/"..A.cmd) then print(A.displayName.." /"..A.cmd.." conflict") end
if not registerSlash(key.."OPT","/profopt") then print(A.displayName.." /profopt conflict") end
if not registerSlash(key.."FULL","/professionoptimizer") then print(A.displayName.." /professionoptimizer conflict") end
-- Never read GetMoney() on PLAYER_LOGOUT: WoW can return 0 during teardown
-- and overwrite the character's last known gold before SavedVariables flush.
local wallet=CreateFrame("Frame")
for _,e in ipairs({"PLAYER_MONEY","PLAYER_ENTERING_WORLD"}) do wallet:RegisterEvent(e) end
wallet:SetScript("OnEvent",function(_,event)
    local p=A.live
    if not p or p.incompatible or A.lastCharacter~=A.call(UnitGUID,"player") then return end
    A.saveBalance(p,A.call(GetMoney),time(),event=="PLAYER_MONEY")
end)
local events=CreateFrame("Frame")
for _,e in ipairs({"PLAYER_LOGIN","TRADE_SKILL_SHOW","TRADE_SKILL_LIST_UPDATE","TRADE_SKILL_DATA_SOURCE_CHANGED","SKILL_LINES_CHANGED","NEW_RECIPE_LEARNED","PLAYER_MONEY","BAG_UPDATE_DELAYED","PLAYER_LEVEL_UP","TRADE_SKILL_CLOSE","BANKFRAME_OPENED","BANKFRAME_CLOSED","ITEM_DATA_LOAD_RESULT","GET_ITEM_INFO_RECEIVED","TRADE_SKILL_ITEM_CRAFTED_RESULT"}) do
    pcall(events.RegisterEvent,events,e)
end
-- One scan at a time. A burst arriving during a multi-frame scan is merged
-- into one follow-up instead of invalidating the active scan on each signal.
local pending,opened,read,active,reason
local function schedule()
    if pending or active or not reason then return end
    pending=true
    C_Timer.After(.35,function()
        local full,trigger=read,reason
        pending,read,reason,active=false,false,nil,true
        A.scan(full,trigger)
    end)
end
function A.onScanReady(p,trigger)
    -- Login detects ranks automatically. Remember a successful manual check
    -- separately from the timestamp of a real recipe-book scan.
    if trigger=="professions" and p and not p.incompatible and not p.unknown and next(p.professions) then
        p.professionsChecked=true
    end
    -- Version 0.4.27 saved hypothetical starts. Keep only the goals.
    if p and not p.incompatible then p.starts=nil end
    active=false
    schedule()
    if not p or not A.window or not A.window:IsShown() then return end
    if not trigger then A.refresh() return end
    if p~=A.p then return end
    -- ui.inputs also describes an unfinished route. A redundant signal must
    -- never cancel a coroutine that has not yet produced its first result.
    if trigger=="professions" or trigger=="NEW_RECIPE_LEARNED" or ui.owner~=p or not equal(ui.inputs,inputs(p)) then
        A.refresh(false,trigger)
        return
    end
    A.unchanged=(A.unchanged or 0)+1
    if A.report then
        local q=A.report.q
        if not equal(q.stock,p.stock) or not equal(q.bank,p.bank) then
            q.stock,q.bank,q.bankTime=A.copy(p.stock),A.copy(p.bank),p.bankTime
            if A.view==2 or A.view==3 or A.view==4 then A.refresh(true) return end
        end
    end
end
events:SetScript("OnEvent",function(_,e,id,success)
    if e=="PLAYER_LOGIN" then A.scan(false) A.updateMinimap() return end
    if e=="TRADE_SKILL_LIST_UPDATE" and A.readingAPI then return end
    if e=="TRADE_SKILL_ITEM_CRAFTED_RESULT" then
        A.noteCraft(id)
    end
    if e=="BANKFRAME_OPENED" then A.bankOpen=true elseif e=="BANKFRAME_CLOSED" then A.bankOpen=false end
    if e=="ITEM_DATA_LOAD_RESULT" or e=="GET_ITEM_INFO_RECEIVED" then
        local requested=A.requested[id]
        if not requested then return end
        if requested~=true and (A.readingAPI or not success or not A.call(C_Item and C_Item.GetItemInfo,id)) then return end
        -- A success signal can precede usable item data. Recheck the item,
        -- but don't immediately issue the same load again from that scan.
        A.requested[id]=time()+5
        if not success then return end
    end
    if e=="TRADE_SKILL_CLOSE" then opened=false read=false
    elseif e:find("TRADE_SKILL") then opened=true read=true
    elseif e=="SKILL_LINES_CHANGED" or e=="NEW_RECIPE_LEARNED" then read=opened end
    -- Spellbook availability is not part of the stored recipe snapshot.
    -- Keep this event across coalesced bag and money notifications.
    if reason~="NEW_RECIPE_LEARNED" then reason=e end
    schedule()
end)
