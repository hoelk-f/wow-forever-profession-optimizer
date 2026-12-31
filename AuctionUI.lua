-- Local auction browser. No operation on the list issues an auction query.
local addon,A=...
local S,tr=A.skin,A.t
local floor,min,max=math.floor,math.min,math.max
local W,H,perPage=800,538,8
local ui={filter=1,column=5,desc=true,offset=0,rows={},version=0,filters={},headers={},list={}}
A.scannerUI=ui
local opened,anchor
local columns={tr("Produkt","Product"),tr("Preis/Stk.","Price/unit"),tr("Zum Vorscan","vs prev. scan"),tr("Auktionen","Auctions"),tr("Im AH","In AH")}
local function amount(n)
    return tostring(n or 0):reverse():gsub("(%d%d%d)","%1 "):reverse():gsub("^ ","")
end
local function clock(n)
    return string.format("%d:%02d",floor(n/60),n%60)
end
local function age(at)
    local n=max(0,time()-at)
    if n<60 then return tr("gerade eben","just now") end
    if n<3600 then return floor(n/60).." min" end
    if n<86400 then return floor(n/3600).." h" end
    return tr("veraltet","expired")
end
local function delta(n)
    if not n then return "—" end
    return (n>0 and "+" or "")..A.plannerMoney(n)
end
local function show(widget,on)
    if on then widget:Show() else widget:Hide() end
end
-- string.lower leaves multi-byte capitals alone. Fold Ä, Ö and Ü as well.
local function fold(s)
    return (s:lower():gsub("\195\132","\195\164"):gsub("\195\150","\195\182"):gsub("\195\156","\195\188"))
end
-- Read only names the client already holds. Uncached items are requested
-- per visible row instead of querying every item of a full scan.
local function cachedName(id)
    local item=C_Item
    if type(item)~="table" or type(item.IsItemDataCachedByID)~="function"
        or A.call(item.IsItemDataCachedByID,id)~=true then return end
    local name=A.call(item.GetItemInfo,id)
    if type(name)=="string" and name~="" then return name end
end
local loads={}
local function rename(id,name)
    local row=ui.unnamed and ui.unnamed[id]
    if not row then return end
    local label=fold(name)
    row[1],row.title,row.term=label,name,label.."\n"..id
    ui.unnamed[id],ui.renamed,row.retryName,loads[id]=nil,true,nil,nil
end
-- At most one lookup per visible item every 15 seconds.
local function requestName(row,retry)
    local id,now=row.id,time()
    if not ui.unnamed or ui.unnamed[id]~=row or (loads[id] or 0)>now then return end
    loads[id]=now+15
    -- A failed or missing item event gets one retry while still visible.
    row.retryName=not retry and loads[id] or nil
    local item=type(C_Item)=="table" and C_Item or {}
    local name=A.call(item.GetItemInfo,id)
    if type(name)=="string" and name~="" then rename(id,name)
    else A.call(item.RequestLoadItemDataByID,id) end
end
local function rgb(hex,a)
    local n=tonumber(hex,16)
    return {floor(n/65536)/255,floor(n/256)%256/255,n%256/255,a or 1}
end
local c={text=rgb("FAF6ED"),line=rgb("45494F"),muted=rgb("CACCCD"),dim=rgb("A0A7AE"),
    gold=rgb("F2C577"),brass=rgb("B58D52"),accent=rgb("FFD387"),rule=rgb("333940"),ice=rgb("A8D9EE")}
local function atlas(p,key,layer,x,y,w,h,add)
    local lookup=C_Texture and C_Texture.GetAtlasInfo or GetAtlasInfo
    if not lookup or not lookup(key) then return end
    local t=S.place(p:CreateTexture(nil,layer),p,x,y,w,h)
    t:SetAtlas(key,false)
    if add then t:SetBlendMode("ADD") end
    return t
end
local function widget(kind,parent,template)
    local ok,w=pcall(CreateFrame,kind,nil,parent,template)
    if ok and w then return w end
    return CreateFrame(kind,nil,parent)
end
local stampFormat=tr("%d.%m. %H:%M","%m/%d %H:%M")
local function stamp(at)
    return date and date(stampFormat,at) or age(at)
end
local function signed(n)
    return not n and c.dim or n<0 and S.warn or n>0 and S.mint or c.text
end
local chartSkin={place=S.place,frame=S.frame,fill=S.box,rgb=rgb,tip=S.tip}
function chartSkin.text(p,x,y,w,h,text,color,size,align)
    return S.label(p,x,y,w,h,size,color,align,text)
end
function chartSkin.hover(owner,text)
    GameTooltip:SetOwner(owner,"ANCHOR_RIGHT")
    GameTooltip:SetText(text,1,.95,.8,1,true)
    GameTooltip:Show()
end
function chartSkin.paint(tex,color)
    tex:SetColorTexture(unpack(color))
end
function chartSkin.inset(p,x,y,w,h)
    local frame=S.place(widget("Frame",p,"InsetFrameTemplate"),p,x,y,w,h)
    S.box(frame,3,3,w-6,h-6,S.bg)
    return frame
end
function chartSkin.button(p,x,y,w,h,label,click)
    local b=S.button(p,x,y,w,h,label,click,"choice")
    function b:Style(style) self:Select(style=="active") end
    return b
end
local function percent(n) return string.format("%.1f%%",n):gsub("%.",",") end
local _,_,buildGraph,renderGraph=A.chartKit(chartSkin,c,A.plannerMoney,percent,signed,stamp)
local function unitPrice(value)
    if A.calc.int(value) and value>0 and value<=10000000000 then return value end
end
local function change(scan,id,price)
    if not price then return end
    if scan.previous then
        local before=unitPrice(scan.previous[id])
        if before then return price-before end
        return
    end
    local diff=scan.changes and scan.changes[id]
    if type(diff)=="number" and unitPrice(price-diff) then return diff end
end
local watchLabel=tr("Merkliste","Watchlist")
local function draw()
    local n=#ui.rows
    local compact=n>0 and not ui.hideTrend
    perPage=compact and 4 or 8
    if compact~=ui.compact then
        ui.compact=compact
        ui.table:ClearAllPoints()
        S.place(ui.table,A.auctionWindow,19,compact and 281 or 101,761,compact and 215 or 395)
    end
    ui.offset=max(0,min(max(0,(math.ceil(n/perPage)-1)*perPage),ui.offset))
    local current=ui.rows[ui.offset+1]
    for i=1,perPage do
        local row=ui.rows[ui.offset+i]
        if row and row.id==ui.selected then current=row break end
    end
    ui.selected=current and current.id
    local tracked=A.trackedItems(A.live)
    local pins=0
    local total=ui.all and #ui.all or 0
    for id in pairs(tracked) do
        pins=pins+1
        if ui.filter==4 and (not ui.scan or not ui.scan.units[id]) then total=total+1 end
    end
    ui.filters[4]:SetText(watchLabel..(pins>0 and "  "..pins or ""))
    show(ui.toggle,current)
    ui.toggle:SetText(ui.hideTrend and tr("Verlauf ein","Show chart") or tr("Verlauf aus","Hide chart"))
    ui.toggle:Select(not ui.hideTrend)
    renderGraph(ui.chart,current and {current.title,item=current.id},compact)
    for k,b in ipairs(ui.headers) do
        b.caption:SetTextColor(unpack(ui.column==k and c.gold or c.muted))
        show(b.asc,ui.column==k and not ui.desc)
        show(b.desc,ui.column==k and ui.desc)
    end
    for i,slot in ipairs(ui.list) do
        local row=i<=perPage and ui.rows[ui.offset+i]
        slot.item=row and row.id
        if row then
            requestName(row)
            local change=row[3]
            local chosen=row.id==ui.selected
            show(slot.mark,chosen) show(slot.selected,chosen)
            slot.star:SetTracked(tracked[row.id]~=nil)
            slot.name:SetTextColor(unpack(chosen and c.gold or c.text))
            slot.icon({item=row.id})
            slot.name:SetText(row.title)
            local category=ui.products[row.id] and tr("Produkt","Product") or ui.materials[row.id] and tr("Material","Material")
            slot.code:SetText("#"..row.id..(category and A.fieldSeparator..category or ""))
            slot.code:SetTextColor(unpack(tracked[row.id] and c.gold or c.dim))
            slot.price:SetText(A.plannerMoney(row[2]))
            slot.change:SetText(delta(change))
            slot.change:SetTextColor(unpack(signed(change)))
            slot.lots:SetText(row[4] and amount(row[4]) or "—")
            slot.qty:SetText(row[5] and amount(row[5]) or "—")
            slot.button:Show()
        else slot.button:Hide() end
    end
    ui.prev:SetEnabled(ui.offset>0)
    ui.next:SetEnabled(ui.offset+perPage<n)
    ui.pages:SetText(not ui.loading and A.entryRange(ui.offset,perPage,n,total,amount) or "")
    show(ui.empty,n==0)
    if n==0 then
        local label
        if ui.loading then label=tr("Lese Preisliste …","Reading price list …")
        elseif not ui.scan then
            label=tr("Öffne das Auktionshaus und starte einen Vollscan.","Visit the auction house and start a full scan.")
        elseif ui.search:GetText()~="" then label=tr("Keine Treffer für diese Suche.","No matching items.")
        elseif ui.filter==4 then label=tr("Klicke auf den Stern vor einem Artikel.","Click the star next to an item.")
        elseif ui.filter~=1 then label=tr("Keine passenden Angebote für deine Berufe.",
            "No matching listings for your professions.")
        else label=tr("Keine Angebote.","No listings.") end
        ui.empty:SetText(label)
    end
    ui.note:SetText(ui.selected and "#"..ui.selected or "")
end



-- Filtering and merge sorting are cancellable. Reuse prepared rows while
-- typing, without touching the planner or the last completed price snapshot.
-- Each frame gets a few milliseconds; the current rows stay until the new
-- list is ready.
local function query(rebuild,keepPage)
    ui.version=ui.version+1
    ui.searchToken=nil
    local version,scan=ui.version,ui.scan
    if rebuild then ui.all=nil end
    ui.loading=scan~=nil
    if not scan and ui.filter~=4 then
        ui.offset,ui.selected,ui.rows=0,nil,{}
        draw()
        return
    end
    if not keepPage and #ui.rows==0 then
        ui.offset,ui.selected=0,nil
        draw()
    end
    local term=fold(ui.search:GetText()):match("^%s*(.-)%s*$")
    local filter,column,desc=ui.filter,ui.column,ui.desc
    local timer=type(debugprofilestop)=="function" and type(debugprofilestop())=="number" and debugprofilestop
    local steps,started=0,0
    local work=coroutine.create(function()
        local function tick()
            steps=steps+1
            if timer then
                if steps%64==0 and timer()-started>=3 then coroutine.yield() end
            elseif steps>=1200 then coroutine.yield() end
        end
        -- A profession can be opened after the price list was prepared.
        local product,material={},{}
        A.catalogItems(A.live,material,product)
        do
            for _,r in pairs(A.live.recipes) do
                if r.learned then
                    if r.output then product[r.output]=true end
                    for id in pairs(r.inputs or {}) do material[id]=true end
                    for _,list in pairs(r.alternatives or {}) do
                        for _,id in ipairs(list) do material[id]=true end
                    end
                end
                tick()
            end
        end
        ui.products,ui.materials=product,material
        if not ui.all then
            local out={}
            ui.unnamed,ui.renamed={},nil
            for id,n in A.auctionUnits(scan) do
                if A.calc.int(id) and id>0 and id<=2147483647 and A.calc.int(n) and n>0 then
                    local name=scan.names[id] or (A.items[id] and A.items[id].title) or cachedName(id)
                    local missing=type(name)~="string" or name==""
                    if missing then name="#"..id end
                    local price=unitPrice(scan.prices[id])
                    local lots=scan.auctions[id]
                    if not A.calc.int(lots) or lots<1 or lots>n then lots=nil end
                    local label=fold(name)
                    out[#out+1]={label,price,change(scan,id,price),lots,n,id=id,title=name,
                        term=label.."\n"..id}
                    if missing then ui.unnamed[id]=out[#out] end
                end
                tick()
            end
            ui.all=out
        end
        local rows,tmp={},{}
        local tracked=A.trackedItems(A.live)
        if filter==4 then
            for id,pin in pairs(tracked) do
                if not scan or not scan.units[id] then
                    local name=pin.name or "#"..id
                    local label=fold(name)
                    if term=="" or (label.."\n"..id):find(term,1,true) then
                        rows[#rows+1]={label,id=id,title=name}
                    end
                end
            end
        end
        for _,r in ipairs(ui.all) do
            if (filter==1 or filter==2 and product[r.id] or filter==3 and material[r.id]
                or filter==4 and tracked[r.id])
                and (term=="" or r.term:find(term,1,true)) then rows[#rows+1]=r end
            tick()
        end
        local function before(a,b)
            local x,y=a[column],b[column]
            if x==y then return a.id<b.id end
            if x==nil then return false end
            if y==nil then return true end
            if desc then return x>y end
            return x<y
        end
        local width,n=1,#rows
        while width<n do
            for i=1,n,width*2 do
                local mid,last=min(n,i+width-1),min(n,i+2*width-1)
                local left,right=i,mid+1
                for k=i,last do
                    if right>last or left<=mid and before(rows[left],rows[right]) then
                        tmp[k]=rows[left] left=left+1
                    else tmp[k]=rows[right] right=right+1 end
                    tick()
                end
            end
            rows,tmp=tmp,rows
            width=width*2
        end
        return rows
    end)
    local function step()
        if version~=ui.version or not A.auctionWindow:IsShown() then return end
        steps,started=0,timer and timer() or 0
        local ok,rows=coroutine.resume(work)
        if not ok then
            ui.loading=false
            if A.testing then error(rows) end
            ui.rows={}
            draw()
            ui.empty:SetText(tr("Preisliste nicht verfügbar.","Price list unavailable."))
        elseif coroutine.status(work)=="dead" then
            if not keepPage then ui.offset,ui.selected=0,nil end
            ui.rows=rows ui.loading=false draw()
        else C_Timer.After(0,step) end
    end
    step()
end

local states={
    ready=tr("Bereit zum Scannen","Ready to scan"),
    closed=tr("Auktionshaus öffnen","Visit the auction house"),
    market=tr("Fraktions-AH bestätigen","Confirm your faction AH"),
    waiting=tr("Warte auf Auktionsdaten …","Waiting for auction data …"),
    reading=tr("Lese Auktionen …","Reading auctions …"),
    busy=tr("Auktionshaus beschäftigt","Auction house busy"),
    unsupported=tr("Vollscan nicht verfügbar","Full scan unavailable"),
}
local issues={
    cancelled=tr("Scan abgebrochen","Scan cancelled"),
    denied=tr("Anfrage abgelehnt","Request declined"),
    incomplete=tr("Scan fehlgeschlagen","Scan failed"),
    timeout=tr("Zeitüberschreitung","Scan timed out"),
}
local readIssues={
    noResponse=tr("Keine Antwort vom AH","No reply from auction house"),
    stalled=tr("Einlesen blieb stehen","Reading auctions stalled"),
    api=tr("AH-Daten nicht verfügbar","Auction data unavailable"),
    count=tr("Anzahl der Auktionen fehlt","Auction count unavailable"),
    empty=tr("Keine Auktionen empfangen","No auctions received"),
    changed=tr("Auktionsliste hat sich geändert","Auction list changed"),
    inactive=tr("Keine aktiven Auktionen","No active auctions"),
    item=tr("Ungültige Artikel-ID","Invalid item ID"),
    status=tr("Ungültiger Auktionsstatus","Invalid auction status"),
    quantity=tr("Ungültige Stückzahl","Invalid stack size"),
    buyout=tr("Ungültiger Sofortkaufpreis","Invalid buyout price"),
    read=tr("Auktion nicht lesbar","Auction unavailable"),
    internal=tr("Fehler beim Einlesen","Could not process scan"),
}
function A.updateScanner()
    if not A.auctionWindow or not A.auctionWindow:IsShown() then return end
    local mode,wait,issue,job,last,code=A.nativeStatus(A.live)
    if ui.scan~=last then
        ui.scan,ui.reopen=last,nil
        query(true)
    elseif ui.reopen then
        -- Same scan as before closing: filter and sort the prepared items.
        ui.reopen,ui.renamed=nil,nil
        query()
    end
    if not ui.loading and ui.unnamed then
        local now=time()
        for i=1,perPage do
            local row=ui.rows[ui.offset+i]
            if row and row.retryName and row.retryName<=now then requestName(row,true) end
        end
    end
    if ui.renamed and not ui.loading then
        -- Coalesce item cache events without interrupting an active sort.
        ui.renamed=nil
        if ui.column==1 or ui.search:GetText()~="" then query(false,true) else draw() end
    end
    local working=mode=="waiting" or mode=="reading"
    show(ui.start,not working)
    show(ui.cancel,working)
    ui.start:SetEnabled(mode=="ready" or mode=="market")
    ui.start:SetText(mode=="market" and tr("AH festlegen","Set AH") or tr("Vollscan starten","Start full scan"))
    local message=states[mode] or tr("Nächster Scan in ","Next scan in ")..clock(wait)
    if job and job.retrying then message=tr("Prüfe fehlende Daten …","Rechecking missing data …") end
    if job then message=message.."   "..floor(job.index*100/job.size).."%" end
    ui.state:SetText(message)
    ui.state:SetTextColor(unpack(mode=="ready" and S.mint or working and c.ice or c.gold))
    show(ui.progress,job~=nil)
    if job then ui.progress:SetWidth(max(1,280*job.index/max(1,job.size))) end
    local source=last and last.nextUnit and "CI" or tr("Vollscan","Full scan")
    local status=readIssues[code] or issues[issue] or working and tr("AH geöffnet lassen.","Keep the auction house open.")
        or last and (source..A.fieldSeparator..(date and stamp(last.at)..A.fieldSeparator or "")..age(last.at))
        or tr("Noch kein Vollscan","No full scan yet")
    ui.stamp:SetText(status)
    ui.stamp:SetTextColor(unpack(issue and S.warn or c.muted))
    ui.summary=last and (amount(last.count)..tr(" Artikel"," items")..A.fieldSeparator..amount(last.total)..tr(" Stück"," units"))
        or tr("Für einen Vollscan das AH geöffnet lassen.","Keep the auction house open while scanning.")
    if issue=="incomplete" or issue=="timeout" then
        ui.summary=status..(last and tr("\nLetzter Vollscan bleibt erhalten.","\nPrevious full scan retained.") or "")
            ..tr("\nDetails unter ? / Diagnose.","\nSee ? / Diagnostics.")
    end
end
local function planner(configure)
    A.auctionWindow:Hide()
    if not A.window then A.openPlanner()
    else A.showSuiteWindow(A.window) A.refresh() end
    if configure then A.showMarket(true) end
end
local function page(direction)
    ui.offset=ui.offset+direction*perPage
    draw()
end
local function build()
    local f=S.window(addon.."AuctionWindow",W,H,tr("Auktionshaus","Auction House").."  –  Profession Optimizer")
    A.auctionWindow=f
    f:SetScript("OnDragStart",function(self) if not opened then self:StartMoving() end end)
    f:SetScript("OnDragStop",function(self) if not opened then self:StopMovingOrSizing() end end)
    ui.start=S.button(f,68,31,149,27,"",function()
        local mode=A.nativeStatus(A.live)
        if mode=="market" then planner(true)
        elseif mode=="ready" then A.startNativeScan() end
    end)
    ui.cancel=S.button(f,68,31,149,27,tr("Abbrechen","Cancel"),function() A.cancelNativeScan() end)
    local info=S.frame(f,225,24,280,39)
    info:EnableMouse(true)
    ui.state=S.label(info,0,1,280,19,13,c.gold,"CENTER")
    ui.stamp=S.label(info,0,19,280,17,11,c.muted,"CENTER")
    ui.progress=S.box(info,0,36,1,2,S.mint)
    S.tip(info,function() return ui.summary end)
    ui.toggle=S.button(f,651,31,130,27,"",function()
        ui.hideTrend=not ui.hideTrend
        -- Keep the selected item visible as the page size changes.
        for i=1,perPage do
            local row=ui.rows[ui.offset+i]
            if row and row.id==ui.selected then
                local n=ui.hideTrend and 8 or 4
                ui.offset=floor((ui.offset+i-1)/n)*n
                break
            end
        end
        draw()
    end,"choice")
    ui.search=S.edit(f,19,63,288,34,80)
    local lens=atlas(ui.search,"common-search-magnifyingglass","ARTWORK",9,10,14,14)
    local start=lens and 31 or 9
    ui.search:SetTextInsets(start,31,0,0)
    ui.placeholder=S.label(ui.search,start,0,251-start,34,13,c.dim,nil,tr("Name oder ID suchen","Search name or ID"))
    local function clear() ui.search:SetText("") ui.search:ClearFocus() end
    ui.clear=S.place(CreateFrame("Button",nil,ui.search),ui.search,257,2,28,30)
    if not atlas(ui.clear,"common-search-clearbutton","ARTWORK",7,8,14,14) then
        S.label(ui.clear,0,0,28,30,16,c.gold,"CENTER","×")
    end
    ui.clear:SetScript("OnClick",clear)
    ui.clear:Hide()
    ui.search:SetScript("OnEscapePressed",clear)
    ui.search:SetScript("OnEnterPressed",function(e) e:ClearFocus() end)
    ui.search:SetScript("OnTextChanged",function(e)
        local empty=e:GetText()==""
        show(ui.placeholder,empty) show(ui.clear,not empty)
        if not f:IsShown() then return end
        -- Filter once typing pauses instead of restarting on every key.
        local token={}
        ui.searchToken=token
        C_Timer.After(.25,function()
            if ui.searchToken==token and f:IsShown() then query() end
        end)
    end)
    for i,title in ipairs({tr("Alle","All items"),tr("Produkte","Products"),tr("Materialien","Materials"),watchLabel}) do
        local b=S.button(f,317+(i-1)*116,63,114,34,title,function()
            ui.filter=i
            for k,t in ipairs(ui.filters) do t:Select(k==i) end
            query()
        end,"choice")
        ui.filters[i]=b b:Select(i==ui.filter)
    end
    ui.chart={days=7,buttons={},pool={},isPrice=true}
    buildGraph(f,ui.chart,19,101)
    local grid=S.frame(f,19,101,761,395)
    ui.table=grid
    S.box(grid,0,0,761,33,S.panel,"BORDER")
    local x={0,254,394,526,640,761}
    for i=1,5 do
        local w=x[i+1]-x[i]
        local b=S.place(widget("Button",grid,"ColumnDisplayButtonShortTemplate"),grid,x[i],7,w,19)
        ui.headers[i]=b
        for _,piece in ipairs({b.Left,b.Middle,b.Right}) do
            if type(piece)~="function" then piece:SetAlpha(.25) end
        end
        b.caption=S.label(b,i==1 and 13 or 1,0,w-13,19,12,c.muted,i==1 and "LEFT" or "RIGHT",columns[i])
        b.asc=S.frame(b,w-10,8,7,4) b.desc=S.frame(b,w-10,8,7,4)
        for y=0,3 do
            S.box(b.asc,y,3-y,7-2*y,1,c.gold)
            S.box(b.desc,y,y,7-2*y,1,c.gold)
        end
        b:SetScript("OnClick",function()
            if ui.column==i then ui.desc=not ui.desc else ui.column,ui.desc=i,i~=1 end
            query()
        end)
    end
    for i=1,8 do
        local b=S.place(CreateFrame("Button",nil,grid),grid,0,34+(i-1)*45,761,44)
        S.box(b,0,0,761,44,i%2==1 and S.panel or {.125,.14,.165})
        local stripe=atlas(b,"auctionhouse-rowstripe-"..(i%2==1 and 1 or 2),"BACKGROUND",0,0,761,44)
        if stripe then stripe:SetAlpha(.25) end
        local active=atlas(b,"auctionhouse-ui-row-select","BORDER",0,0,761,44,true)
            or S.box(b,0,0,761,44,{.26,.21,.15},"BORDER")
        active:SetAlpha(.56)
        local hover=atlas(b,"auctionhouse-ui-row-highlight","HIGHLIGHT",0,0,761,44,true)
            or S.box(b,0,0,761,44,S.gold,"HIGHLIGHT")
        hover:SetAlpha(.35)
        local function cell(j,color)
            return S.label(b,x[j]+3,0,x[j+1]-x[j]-15,44,13,color,"RIGHT")
        end
        local slot={button=b,icon=S.icon(b,37,6,32),name=S.label(b,79,3,173,20,13,c.text),
            code=S.label(b,79,22,173,17,11,c.dim),price=cell(2,c.gold),change=cell(3,c.text),
            lots=cell(4,c.muted),qty=cell(5,c.ice),selected=active}
        slot.mark=S.box(b,0,2,2,40,c.gold,"BORDER")
        atlas(b,"auctionhouse-itemicon-small-border","OVERLAY",37,6,32,32)
        slot.star=A.watchStar(b,function()
            if not slot.item or not b:IsShown() then return end
            local ok,reason=A.setTracked(A.live,slot.item,not A.isTracked(A.live,slot.item))
            if not ok then
                ui.note:SetText(reason=="limit" and tr("Merkliste voll","Watchlist full") or tr("Bitte neu scannen.","Please scan again."))
            elseif ui.filter==4 then query(false,true) else draw() end
        end)
        S.itemTip(b,function() return slot.item end)
        b:SetScript("OnClick",function()
            if not slot.item then return end
            ui.selected=slot.item
            draw()
        end)
        ui.list[i]=slot
    end
    ui.empty=S.label(grid,55,120,651,124,15,c.gold,"CENTER")
    ui.empty:SetWordWrap(true)
    ui.planner=S.button(f,19,502,140,26,tr("Optimizer öffnen","Open Optimizer"),function() planner(false) end)
    ui.note=S.label(f,170,501,140,29,11,c.muted)
    ui.pages=S.label(f,320,501,276,29,12,c.muted,"CENTER")
    ui.prev=S.button(f,603,501,33,29,"<",function() page(-1) end)
    S.label(f,639,501,103,29,12,c.text,"CENTER",tr("Blättern","Browse"))
    ui.next=S.button(f,747,501,33,29,">",function() page(1) end)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel",function(_,d) page(-d) end)
    local elapsed=0
    f:SetScript("OnUpdate",function(_,dt)
        elapsed=elapsed+dt
        if elapsed>=1 then elapsed=0 A.updateScanner() end
    end)
    f:SetScript("OnHide",function()
        A.releaseSuiteWindow(f)
        if A.auctionTab then A.auctionTab:Paint(false) end
        ui.search:ClearFocus()
        -- Keep the prepared items of this scan for the next visit.
        ui.version=ui.version+1
        ui.rows,ui.searchToken={},nil
    end)
end

-- The game owns the AH and all its tabs. This independent tab uses only a
-- free part of the lower edge and never changes the game's selected tab.
local function position()
    local f=A.auctionWindow
    if not f then return end
    f:ClearAllPoints()
    local ah=opened and anchor
    if f.SetPortraitToUnit then f:SetPortraitToUnit(ah and "npc" or "player") end
    if ah and ah:IsShown() then
        local parentScale=UIParent:GetEffectiveScale() or 1
        local scale=(ah:GetEffectiveScale() or 1)/max(.01,parentScale)
        local fit=min(ah:GetWidth()/W,ah:GetHeight()/H)
        f:SetScale(fit>0 and fit*scale or 1)
        f:SetPoint("BOTTOMLEFT",ah,"BOTTOMLEFT",0,0)
    else
        local zoom=A.live and A.live.options and A.live.options.scale
        f:Fit((tonumber(zoom) or 100)/100)
        f:SetPoint("CENTER",UIParent,"CENTER",0,0)
    end
end
function A.openAuction()
    if not A.live or A.live.incompatible then return end
    if not A.window or A.p~=A.live then A.openPlanner() end
    if A.window:IsShown() then A.window:Hide() end
    if not A.auctionWindow then build() end
    ui.reopen=true
    position()
    A.showSuiteWindow(A.auctionWindow)
    if A.auctionTab and opened then A.auctionTab:Paint(true) end
    A.updateScanner()
end
local function attach()
    local f=AuctionHouseFrame
    if not f or not opened or InCombatLockdown and InCombatLockdown() then return end
    if f~=anchor then
        if A.auctionTab then A.auctionTab:Hide() end
        anchor=f
        local b=A.createAuctionTab(f,"PO Scan",2,function()
            if A.auctionWindow then A.auctionWindow:Hide() end
        end)
        local function selected()
            return A.auctionWindow and A.auctionWindow:IsShown() or false
        end
        b:SetScript("OnEnter",function(self)
            self:Paint(selected(),true)
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            GameTooltip:SetText(selected() and tr("Zurück zum Auktionshaus","Back to auction house") or
                tr("Profession Optimizer öffnen und Preise am Auktionshaus scannen.","Open Profession Optimizer to scan auction house prices."))
            GameTooltip:Show()
        end)
        local function leave(self)
            self:Paint(selected())
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end
        b:SetScript("OnLeave",leave)
        b:SetScript("OnHide",function(self)
            self:Paint(false)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end)
        b:SetScript("OnClick",function(self)
            leave(self)
            if not opened or anchor~=f or self~=A.auctionTab then return end
            if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
            if selected() then A.auctionWindow:Hide() else A.openAuction() end
        end)
        A.auctionTab=b
    end
    A.auctionTab:Show()
    if A.auctionWindow and A.auctionWindow:IsShown() then position() A.auctionTab:Paint(true) end
end
local events=CreateFrame("Frame")
for _,e in ipairs({"AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED","AUCTION_HOUSE_DISABLED","ADDON_LOADED",
    "PLAYER_LOGOUT","PLAYER_REGEN_ENABLED","GLOBAL_MOUSE_DOWN","UI_SCALE_CHANGED","DISPLAY_SIZE_CHANGED",
    "ITEM_DATA_LOAD_RESULT","GET_ITEM_INFO_RECEIVED"}) do
    pcall(events.RegisterEvent,events,e)
end
events:SetScript("OnEvent",function(_,event,arg,success)
    if event=="ITEM_DATA_LOAD_RESULT" or event=="GET_ITEM_INFO_RECEIVED" then
        if success==false or not ui.unnamed or not ui.unnamed[arg] then return end
        local name=A.call(C_Item and C_Item.GetItemInfo,arg)
        if type(name)=="string" and name~="" then rename(arg,name) end
    elseif event=="AUCTION_HOUSE_SHOW" then
        opened=true attach()
    elseif event=="AUCTION_HOUSE_CLOSED" or event=="AUCTION_HOUSE_DISABLED" or event=="PLAYER_LOGOUT" then
        opened=false
        if A.auctionTab then A.auctionTab:Hide() end
        if A.auctionWindow and A.auctionWindow:IsShown() then A.auctionWindow:Hide() end
    elseif event=="GLOBAL_MOUSE_DOWN" then
        if arg~="LeftButton" or not opened or not anchor or not A.auctionWindow or not A.auctionWindow:IsShown() then return end
        if A.auctionTab and A.auctionTab:IsMouseOver() then return end
        if type(anchor.Tabs)=="table" then
            for _,b in ipairs(anchor.Tabs) do
                if b.IsMouseOver and b:IsMouseOver() then A.auctionWindow:Hide() return end
            end
        end
        if not A.auctionWindow:IsMouseOver() and anchor:IsMouseOver(0,-36,0,0) then A.auctionWindow:Hide() end
    elseif event=="ADDON_LOADED" or event=="PLAYER_REGEN_ENABLED" then
        if opened and (event~="ADDON_LOADED" or arg=="Blizzard_AuctionHouseUI") then attach() end
    elseif A.auctionWindow and A.auctionWindow:IsShown() then position() end
end)
