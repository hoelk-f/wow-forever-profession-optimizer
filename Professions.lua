-- Forever 1.60.1. The K overview and the crafting page share ProfessionsFrame.
-- Never modify its tabs, binding, recipe selection or secure profession buttons.
local _,A=...
local tr=A.t
A.displayName="Profession Optimizer"
local function inCombat()
    return InCombatLockdown and InCombatLockdown()
end

local roots={}
local function attach(parent,isBook)
    if not parent or not parent.GetFrameLevel or inCombat() then return end
    local key=isBook and "bookLauncher" or "professionLauncher"
    if roots[key]==parent then return end
    if A[key] then A[key]:Hide() end
    local button=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    roots[key]=parent
    A[key]=button
    -- Right end of the title strip. Leave the close button and recipe controls free.
    button:SetText(A.displayName)
    local fs=button.GetFontString and button:GetFontString()
    local textW=fs and fs.GetStringWidth and fs:GetStringWidth() or 0
    button:SetSize(math.max(156,math.min(186,math.ceil(textW+24))),20)
    button:SetPoint("TOPRIGHT",parent,"TOPRIGHT",-38,-1)
    button:SetFrameLevel(math.max(520,(parent:GetFrameLevel() or 0)+1))
    button:RegisterForClicks("LeftButtonUp")
    button:SetScript("OnEnter",function(b)
        GameTooltip:SetOwner(b,"ANCHOR_RIGHT")
        GameTooltip:SetText(tr("Zielskill wählen und Route berechnen","Choose a target skill and plan your route"))
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave",function(b)
        if not GameTooltip.GetOwner or GameTooltip:GetOwner()==nil or GameTooltip:GetOwner()==b then
            GameTooltip:Hide()
        end
    end)
    button:SetScript("OnClick",function(self)
        GameTooltip:Hide()
        if self~=A[key] or inCombat() or not parent:IsShown() then return end
        local prof
        if not isBook then prof=A.openProfessionID() end
        A.openPlanner(prof)
    end)
end
local events=CreateFrame("Frame")
for _,e in ipairs({"PLAYER_LOGIN","ADDON_LOADED","PLAYER_REGEN_ENABLED","TRADE_SKILL_SHOW"}) do
    events:RegisterEvent(e)
end
events:SetScript("OnEvent",function(_,event,addon)
    if event=="ADDON_LOADED" and addon~="Blizzard_Professions" and addon~="Blizzard_ProfessionsBook" then return end
    attach(ProfessionsFrame,false)
    attach(ProfessionsBookFrame,true)
end)
