local _,A=...
local S={gold={1,.8,.42},text={.94,.92,.865},muted={.69,.74,.78},mint={.49,.89,.73},
    warn={1,.57,.4},line={.24,.25,.26},bg={.069,.082,.10},panel={.101,.119,.14}}
A.skin=S
S.width,S.height=1276,668
function S.place(v,parent,x,y,w,h)
    v:SetSize(w,h)
    v:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    return v
end
function S.tint(t,c,a) t:SetColorTexture(c[1],c[2],c[3],a or 1) end
function S.box(parent,x,y,w,h,c,layer,sub)
    local t=S.place(parent:CreateTexture(nil,layer or "BACKGROUND",nil,sub or 1),parent,x,y,w,h)
    S.tint(t,c)
    return t
end
function S.frame(p,x,y,w,h)
    return S.place(CreateFrame("Frame",nil,p),p,x,y,w,h)
end
function S.label(p,x,y,w,h,size,color,align,text)
    local l=S.place(p:CreateFontString(nil,"OVERLAY","GameFontHighlight"),p,x,y,w,h)
    if STANDARD_TEXT_FONT then l:SetFont(STANDARD_TEXT_FONT,size or 12,"") end
    l:SetJustifyH(align or "LEFT") l:SetJustifyV("MIDDLE")
    l:SetTextColor(unpack(color or S.text))
    l:SetShadowOffset(1,-1) l:SetWordWrap(false)
    if text then l:SetText(text) end
    return l
end
local function hideTip(self)
    if not GameTooltip.GetOwner or GameTooltip:GetOwner()==nil or GameTooltip:GetOwner()==self then
        GameTooltip:Hide()
    end
end
function S.tip(b,get)
    local hook=b:GetScript("OnEnter") and b.HookScript or b.SetScript
    hook(b,"OnEnter",function(self)
        local text=type(get)=="string" and get or get()
        if not text or text=="" then return end
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:SetText(text,1,.92,.74,1,true)
        GameTooltip:Show()
    end)
    hook=b:GetScript("OnLeave") and b.HookScript or b.SetScript
    hook(b,"OnLeave",hideTip)
end
-- Resolve the current row on enter, since scrolling reuses the same buttons.
function S.itemTip(widget,get)
    widget:SetScript("OnEnter",function(self)
        local item,spell=get()
        GameTooltip:Hide()
        if not item and not spell then return end
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        local setter=item and GameTooltip.SetItemByID or (not item and GameTooltip.SetSpellByID)
        local ok=false
        if type(setter)=="function" then ok=pcall(setter,GameTooltip,item or spell) end
        if not ok and type(GameTooltip.SetHyperlink)=="function" then
            ok=pcall(GameTooltip.SetHyperlink,GameTooltip,(item and "item:" or "spell:")..(item or spell))
        end
        if ok then GameTooltip:Show() else GameTooltip:Hide() end
    end)
    widget:SetScript("OnLeave",hideTip)
end
-- Keep the game's red panel artwork and built-in pressed/disabled states.
-- Only column headings are part of the table surface.
function S.button(p,x,y,w,h,title,click,style)
    local column=style=="column"
    local ok,b
    if not column then ok,b=pcall(CreateFrame,"Button",nil,p,"UIPanelButtonTemplate") end
    if not ok or not b then
        b=CreateFrame("Button",nil,p)
        if column then
            S.box(b,0,0,w,h,{.136,.155,.18})
        else
            S.box(b,0,0,w,h,{.71,.55,.32})
            local face=S.box(b,1,1,w-2,h-2,{.44,.095,.06},"BORDER")
            b:SetScript("OnMouseDown",function() S.tint(face,{.27,.04,.03}) end)
            b:SetScript("OnMouseUp",function() S.tint(face,{.44,.095,.06}) end)
            b:SetScript("OnDisable",function() S.tint(face,{.17,.16,.15}) end)
            b:SetScript("OnEnable",function() S.tint(face,{.44,.095,.06}) end)
        end
        local text=S.label(b,3,0,w-6,h,12,column and S.text or S.gold,"CENTER")
        function b:SetText(s) text:SetText(s) end
        function b:GetText() return text:GetText() end
        local hi=S.box(b,0,0,w,h,S.gold,"HIGHLIGHT")
        hi:SetAlpha(.15)
    end
    S.place(b,p,x,y,w,h)
    b:SetText(title)
    if style=="choice" then
        local bar=S.box(b,8,h-6,w-16,2,S.gold,"OVERLAY")
        function b:Select(on)
            if on then bar:Show() else bar:Hide() end
            if ok and GameFontNormal and GameFontHighlight then
                self:SetNormalFontObject(on and GameFontNormal or GameFontHighlight)
            end
        end
        b:Select(false)
    end
    b:SetScript("OnClick",function(self) GameTooltip:Hide() click(self) end)
    return b
end
function S.edit(p,x,y,w,h,limit,numbers)
    local b=S.place(CreateFrame("EditBox",nil,p),p,x,y,w,h)
    S.box(b,0,0,w,h,{.34,.32,.27},"BACKGROUND")
    S.box(b,1,1,w-2,h-2,{.047,.057,.068},"BACKGROUND",2)
    b:SetAutoFocus(false) b:SetMaxLetters(limit)
    b:SetFontObject(GameFontHighlight)
    b:SetTextInsets(7,7,0,0)
    if numbers then b:SetNumeric(true) b:SetJustifyH("CENTER") end
    b:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    b:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    return b
end
function S.marketField(p,x,y,w,placeholder,change)
    local box=S.frame(p,x,y,w,32)
    local edge=S.box(box,0,0,w,32,S.line)
    S.box(box,1,1,w-2,30,{.063,.075,.094},"BORDER")
    local e=S.place(CreateFrame("EditBox",nil,box),box,1,1,w-2,30)
    e:SetAutoFocus(false) e:SetMaxLetters(80)
    e:SetFontObject(GameFontHighlight)
    if STANDARD_TEXT_FONT then e:SetFont(STANDARD_TEXT_FONT,14,"") end
    e:SetTextColor(unpack(S.text)) e:SetTextInsets(8,8,1,1)
    local hint=S.label(box,9,0,w-16,32,13,S.muted,nil,placeholder)
    local focused=false
    local function update()
        if e:GetText()=="" and not focused then hint:Show() else hint:Hide() end
    end
    e:SetScript("OnTextChanged",function() update() change() end)
    e:SetScript("OnEditFocusGained",function() focused=true update() S.tint(edge,S.gold) end)
    e:SetScript("OnEditFocusLost",function() focused=false update() S.tint(edge,S.line) end)
    return e
end
function S.marketCheck(p,y,title,color,click)
    local b=S.place(CreateFrame("Button",nil,p),p,26,y,568,34)
    local ok,check=pcall(CreateFrame,"CheckButton",nil,b,"UICheckButtonTemplate")
    if ok and check then
        b.check=S.place(check,b,0,3,28,28)
        check:EnableMouse(false)
    end
    b.label=S.label(b,34,0,531,34,13,S.muted)
    local function paint(hover)
        b.label:SetTextColor(unpack(hover and S.text or b.checked and color or S.muted))
    end
    function b:Select(on)
        self.checked=on==true
        if ok and check then check:SetChecked(self.checked) end
        local prefix=ok and check and "" or self.checked and "[x]  " or "[ ]  "
        self.label:SetText(prefix..title)
        paint(false)
    end
    b:Select(false)
    b:SetScript("OnEnter",function() paint(true) end)
    b:SetScript("OnLeave",function() paint(false) end)
    b:SetScript("OnClick",function(self) GameTooltip:Hide() click(self) end)
    return b
end
function S.icon(p,x,y,size)
    local edge=S.box(p,x,y,size,size,{.34,.29,.20},"BORDER")
    local t=S.place(p:CreateTexture(nil,"ARTWORK"),p,x+1,y+1,size-2,size-2)
    t:SetTexCoord(.07,.93,.07,.93)
    return function(row)
        local icon=row and (row.icon or row.item and A.call(C_Item and C_Item.GetItemIconByID,row.item))
        if row then
            local dim=row.worked==true
            edge:Show() t:Show() t:SetTexture(icon or 134400)
            if t.SetDesaturated then t:SetDesaturated(dim) end
            if t.SetAlpha then t:SetAlpha(dim and .55 or 1) end
            S.tint(edge,dim and {.26,.27,.28} or {.34,.29,.20})
        else edge:Hide() t:Hide() end
    end
end
function S.window(name,w,h,title)
    title=title or A.displayName
    local ok,f=pcall(CreateFrame,"Frame",name,UIParent,"PortraitFrameTemplate")
    if not ok or not f then f=CreateFrame("Frame",name,UIParent) end
    f:Hide() f:SetSize(w,h) f:SetPoint("CENTER",UIParent,"CENTER",0,0)
    function f:Fit(factor)
        local fit=math.max(.01,math.min((UIParent:GetWidth()-14)/w,(UIParent:GetHeight()-14)/h))
        local actual=math.min(factor,fit)
        self:SetScale(actual)
        return actual,fit
    end
    f:Fit(1)
    A.setupSuiteWindow(f) f:SetClampedToScreen(true) f:SetMovable(true) f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",function(self) self:StartMoving() end)
    f:SetScript("OnDragStop",function(self) self:StopMovingOrSizing() end)
    if f.SetPortraitToUnit then f:SetPortraitToUnit("player") end
    if f.SetTitle then f:SetTitle(title) end
    if f.CloseButton and type(f.CloseButton)~="function" then
        f.CloseButton:SetScript("OnClick",function() f:Hide() end)
    else
        S.box(f,0,0,w,h,S.bg,"BACKGROUND",-2)
        S.label(f,26,0,w-52,22,14,S.gold,"CENTER",title)
        S.button(f,w-26,1,24,21,"×",function() f:Hide() end)
    end
    table.insert(UISpecialFrames,name)
    S.box(f,6,23,w-12,h-29,S.bg,"BACKGROUND",3)
    return f
end

local tr=A.t
local sep=A.fieldSeparator
local scanColor={.66,.86,.96}
local function scanTime(at)
    local elapsed=math.max(0,time()-at)
    local age=tr("gerade eben","just now")
    if elapsed>=60 then
        local n=elapsed>=3600 and math.floor(elapsed/3600).." h" or math.floor(elapsed/60).." min"
        age=tr("vor "..n,n.." ago")
    end
    local stamp=date and date(tr("%d.%m. %H:%M","%m/%d %H:%M"),at)
    return stamp and stamp..sep..age or age
end
-- Use the same live, market-scoped snapshots and tie break as the planner.
-- The browser also retains expired scans, which must not appear as live prices.
local function footerText(p)
    if p.offline then return p.offline,S.muted end
    local own,shared=A.nativeSnapshot(p),A.externalAuction(p)
    local other=shared and (not own or shared.at>own.at)
    local scan=other and shared or own
    if scan then
        local title=(other and "CI" or A.displayName)..tr("-Vollscan"," Full Scan")
        local amount=tostring(scan.priced):reverse():gsub("(%d%d%d)","%1 "):reverse():gsub("^ ","")
        local unit=scan.priced==1 and tr(" Preis"," price") or tr(" Preise"," prices")
        return title..sep..scanTime(scan.at)..sep..amount..unit,scanColor
    end
    local status,expires=A.priceStatus(p),A.expires(p)
    local empty=tr("Noch kein aktueller Vollscan","No current full scan")
    -- A price refresh can still be in progress when a scan expires.
    if status~="-" and status~=tr("Keine Preise","No prices") and (not expires or time()<expires)
        and not status:find("CI",1,true) and not status:find(A.displayName,1,true) then
        return tr("Preise","Prices")..sep..status:gsub(" || ",sep)..sep..empty,S.muted
    end
    return empty..sep..tr("Öffne im Auktionshaus den Reiter PO Scan.","Open PO Scan at the auction house."),S.muted
end
function S.refreshFooter(ui,p)
    local text=ui.footer
    if not text then return end
    if not p or ui.feedback and ui.feedback:IsShown() then text:Hide() return end
    local value,color=footerText(p)
    if value~=text:GetText() then
        text:SetText(value)
        text:SetTextColor(unpack(color))
    end
    text:Show()
end

function S.closeHelp(ui)
    if ui.helpPanel then ui.helpPanel:Hide() end
end
function S.buildHelp(f,ui)
    ui.footer=S.label(f,19,620,638,28,12,S.muted)
    ui.footer:Hide()
    local shield=S.frame(f,0,0,S.width,S.height)
    ui.helpPanel=shield
    shield:SetFrameLevel((f:GetFrameLevel() or 0)+45)
    shield:EnableMouse(true)
    shield:EnableMouseWheel(true)
    S.box(shield,0,0,S.width,S.height,{.031,.035,.043}):SetAlpha(.78)
    local box=S.frame(shield,326,122,624,424)
    box:EnableMouse(true)
    local border=S.box(box,0,0,624,424,{.54,.41,.25})
    local background=S.box(box,2,2,620,420,S.bg,"BORDER")
    local function fit(height)
        box:ClearAllPoints()
        S.place(box,shield,326,(S.height-height)/2,624,height)
        border:SetHeight(height)
        background:SetHeight(height-4)
    end
    S.box(box,3,3,618,44,S.panel,"BORDER",2)
    local title=S.label(box,24,8,537,31,17,S.gold)
    local function close() S.closeHelp(ui) end
    ui.helpClose=S.button(box,579,10,28,26,"×",close)
    ui.helpDone=S.button(box,461,370,139,32,tr("Schließen","Close"),close)
    shield:SetScript("OnMouseDown",close)

    local page=S.frame(box,20,56,584,301)
    ui.helpPage=page
    local steps={
        {tr("Berufe scannen","Scan professions"),
            tr("Ein Klick aktualisiert Berufe, Fertigkeitsstufen und Tascheninhalt. Der Rezeptkatalog ist bereits enthalten.",
               "One click updates professions, skill levels and bag contents. The recipe catalog is built in.")},
        {tr("Preise laden","Load prices"),
            tr("Wähle dein Auktionshaus in den Einstellungen. Starte im AH unter PO Scan einen Vollscan und lasse das AH geöffnet.",
               "Choose your auction house in Settings. Open PO Scan at the auction house and start a full scan. Keep the auction house open.")},
        {tr("Route planen","Plan your route"),
            tr("Wähle in den Einstellungen dein Planungsziel. Wähle Beruf und Zielstufe und klicke auf Route planen.",
               "Choose a route goal in Settings. Select a profession and a target, then click Plan Route.")},
        {tr("Material prüfen","Check materials"),
            tr("Vergleiche die geplanten Mengen mit deinen Taschen. Umschalt-Klick übernimmt eine Zutat in die AH-Suche. Stelle die Gegenstände im Berufsfenster her.",
               "Check planned quantities against your bags. Shift-click a material to copy it to the auction search. Use the profession window to craft the items.")}
    }
    for i,step in ipairs(steps) do
        local y=(i-1)*74
        S.label(page,5,y+5,35,23,14,S.gold,nil,"0"..i)
        S.label(page,43,y+5,530,23,14,S.text,nil,step[1])
        S.label(page,43,y+26,530,41,13,S.muted,nil,step[2]):SetWordWrap(true)
    end
    local diag=S.frame(box,24,67,576,175)
    ui.diagPage=diag
    local version=S.label(diag,0,8,576,25,14,S.gold)
    local status=S.label(diag,0,40,576,44,13,S.text)
    status:SetWordWrap(true)
    local report=S.edit(diag,0,97,576,34,4096)
    ui.diagText=report
    local function selectReport()
        local ver,build,_,iface=A.call(GetBuildInfo)
        version:SetText("WoW "..(ver or "?")..sep.."Build "..(build or "?")..sep.."Interface "..(iface or "?"))
        status:SetText(A.state or A.openHint)
        report:SetText(A.diagnostic())
        report:SetFocus()
        report:HighlightText()
    end
    report:SetScript("OnEscapePressed",close)
    shield:SetScript("OnHide",function() report:ClearFocus() end)
    local function help()
        report:ClearFocus()
        diag:Hide()
        fit(424)
        title:SetText(tr("Profession Optimizer || Hilfe","Profession Optimizer || Help"))
        page:Show()
        ui.diag:Show() ui.helpDone:Show()
    end
    ui.diagSelect=S.button(diag,0,143,215,32,tr("Bericht markieren","Select report"),selectReport)
    ui.diag=S.button(box,24,370,153,32,tr("Diagnose","Diagnostics"),function()
        page:Hide()
        ui.diag:Hide() ui.helpDone:Hide()
        fit(262)
        title:SetText(tr("Profession Optimizer || Diagnose","Profession Optimizer || Diagnostics"))
        diag:Show()
        selectReport()
    end)
    shield:Hide()
    ui.help=S.button(f,1070,31,30,26,"?",function()
        if shield:IsShown() then close() return end
        ui.preferences:Hide() ui.market:Hide()
        ui.target:ClearFocus() ui.price:ClearFocus()
        help()
        shield:Show()
    end)
    S.tip(ui.help,tr("Hilfe und Diagnose","Help and diagnostics"))
end

local function preference(button,on,enabled)
    button:SetText(on and tr("Ein","On") or tr("Aus","Off"))
    button:Select(on)
    button:SetEnabled(enabled)
end
local objectives={
    net={label=tr("Nettokosten","Net cost"),
        help=tr("Zieht die erwarteten Erlöse beim Händler und im Auktionshaus von deinen Ausgaben ab.",
            "Subtracts estimated vendor and auction house proceeds from your spending.")},
    cash={label=tr("Vorab benötigt","Upfront spend"),
        help=tr("Minimiert das Gold für Materialien, Rezepte und Ausbildung vor dem ersten Verkauf.",
            "Minimizes the gold needed for materials, recipes and training before you sell anything.")},
    fast={label=tr("Schnellste Route","Fastest Route"),
        help=tr("Plant möglichst wenige Herstellungen inklusive Vorprodukten und Reserve. Zukäufe können mehr Gold kosten.",
            "Minimizes crafts, including intermediate steps and reserve attempts. Buying materials may cost more.")},
    inventory={label=tr("Vorräte zuerst","Inventory First"),
        help=tr("Nutzt mehr aus deinen Taschen, mit höchstens 10 % mehr Gold vorab und ohne zusätzliche Herstellungen.",
            "Uses more from your bags for at most 10% more upfront gold and without extra crafts.")}
}
function S.refreshRouteMode(ui,p,report)
    local mode=A.routeMode(p)
    for key,button in pairs(ui.routeModes) do
        button:Select(key==mode)
        button:SetEnabled(not p.incompatible)
    end
    ui.routeDescription:SetText(objectives[mode].help)
    -- Highlight the objective used for the displayed plan.
    local active=report and not report.done and not report.unplanned and report.o.mode or mode
    local highlight=not (report and report.done)
    ui.metrics[2].key:SetTextColor(unpack(highlight and active=="fast" and S.gold or S.muted))
    local bags=highlight and active=="inventory"
    ui.metrics[2].key:SetWidth(bags and 104 or 218)
    ui.metrics[2].text:SetWidth(bags and 104 or 218)
    if bags then
        local used=report and not report.unplanned and report.out.stockUsed
        ui.stockValue:SetText(used and (used.."×") or "—")
        ui.stockKey:Show()
        ui.stockValue:Show()
    else
        ui.stockKey:Hide()
        ui.stockValue:Hide()
    end
    ui.metrics[3].key:SetTextColor(unpack(highlight and active=="cash" and S.gold or S.muted))
    ui.metrics[5].key:SetTextColor(unpack(highlight and active=="net" and S.gold or S.muted))
end
function S.refreshPreferences(ui,p)
    A.updateBalance(ui,p)
    ui.source:SetText(A.marketLabel(A.skillMarket(p)))
    S.refreshRouteMode(ui,p,A.report)
    preference(ui.minimapToggle,A.live and not A.live.minimapHidden,A.live~=nil and not A.live.incompatible)
end
function S.buildPreferences(f,ui)
    local box=S.frame(f,578,64,454,325)
    ui.preferences=box
    box:SetFrameLevel((f:GetFrameLevel() or 0)+20)
    box:EnableMouse(true)
    S.box(box,0,0,454,325,{.54,.41,.25})
    S.box(box,2,2,450,321,S.bg,"BORDER")
    S.box(box,3,3,448,35,S.panel,"BORDER",2)
    S.label(box,17,5,334,30,15,S.gold,nil,tr("Profession Optimizer || Einstellungen","Profession Optimizer || Settings"))
    ui.preferencesClose=S.button(box,417,8,26,25,"×",function() box:Hide() end)
    S.label(box,17,46,155,25,14,S.text,nil,tr("Planungsziel","Route goal"))
    S.label(box,177,46,260,25,12,S.muted,"RIGHT",tr("Gilt ab der nächsten Planung","Applies to your next plan"))
    ui.routeModes={}
    for i,key in ipairs(A.routeModes) do
        local function choose()
            local p=A.p
            if not p or p.incompatible then return end
            p.options.routeMode=key
            S.refreshRouteMode(ui,p,A.report)
        end
        local x,y=17+((i-1)%2)*214,76+math.floor((i-1)/2)*40
        ui.routeModes[key]=S.button(box,x,y,206,32,objectives[key].label,choose,"choice")
    end
    ui.routeDescription=S.label(box,17,153,420,39,13,S.muted)
    ui.routeDescription:SetWordWrap(true)
    S.box(box,17,201,420,1,S.line,"BORDER",2)
    S.label(box,17,213,257,25,14,S.text,nil,tr("Symbol an der Minikarte","Minimap icon"))
    S.label(box,17,238,365,22,12,S.muted,nil,tr("Gilt für diese Figur.","Applies to this character."))
    ui.minimapToggle=S.button(box,339,214,98,28,"",function()
        if not A.live or A.live.incompatible then return end
        A.extra("minimap",A.live.minimapHidden and "on" or "off")
        S.refreshPreferences(ui,A.p)
    end,"choice")
    S.box(box,17,267,420,1,S.line,"BORDER",2)
    S.label(box,17,279,163,29,14,S.text,nil,tr("Auktionshaus","Auction house"))
    ui.source=S.button(box,182,278,255,31,"",function() A.showMarket(false) end)
    S.tip(ui.source,tr("Auktionshaus einrichten","Configure your auction house"))
    box:Hide()
    function ui.showPreferences()
        if not A.p then return end
        S.closeHelp(ui)
        ui.fee:ClearFocus()
        ui.market:Hide()
        ui.target:ClearFocus()
        ui.price:ClearFocus()
        S.refreshPreferences(ui,A.p)
        box:Show()
    end
    ui.settings=S.button(f,721,31,168,26,tr("Einstellungen","Settings"),function()
        if box:IsShown() then box:Hide() else ui.showPreferences() end
    end)
end
