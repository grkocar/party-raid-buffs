-- RaidBuffsWatcher.lua
-- Raid-only watcher: scans raid1..raidN (up to 40), groups by subgroup (1..8),
-- shows one icon per tracked buff with counts (missing/total) and a grouped name grid below.
-- Member names in the grid are now colored by class.
local addonName = ...

--------------------------------------------------
-- SavedVariables (defaults)
--------------------------------------------------
RaidBuffsWatcherDB = RaidBuffsWatcherDB or {
    textSize = 20,
    showBackgroundAlways = false,
    locked = false,
    position = nil,
    debug = false,
}

--------------------------------------------------
-- Player info
--------------------------------------------------
local _, PLAYER_CLASS = UnitClass("player")

--------------------------------------------------
-- Buff definitions (example)
--------------------------------------------------
local BUFF_INFO = {
    [1126]   = { spellID = 1126,   name = "Mark of the Wild",       icon = 136078,  providers = { "DRUID" } },
    [21562]  = { spellID = 21562,  name = "Power Word: Fortitude",  icon = 135987,  providers = { "PRIEST" } },
    [1459]   = { spellID = 1459,   name = "Arcane Intellect",       icon = 135932,  providers = { "MAGE" } },
    [462854] = { spellID = 462854, name = "Skyfury",                icon = 4630367, providers = { "SHAMAN" } },
    [6673]   = { spellID = 6673,   name = "Battle Shout",           icon = 132333,  providers = { "WARRIOR" } },
    [381752] = { spellID = 381752, name = "Blessing of the Bronze", icon = 4622448, providers = { "EVOKER" }, alwaysShow = true },
}

--------------------------------------------------
-- Layout values
--------------------------------------------------
local ICON_SIZE = 56
local ICON_SPACING = 10
local NAME_FONT = "Fonts\\FRIZQT__.TTF"
local NAME_FONT_SIZE = 12
local NAME_PER_ROW = 3
local NAME_SPACING_X = 8
local NAME_SPACING_Y = 6
local PADDING = 12

--------------------------------------------------
-- Debug helper
--------------------------------------------------
local function DebugPrint(...)
    if RaidBuffsWatcherDB.debug then
        print("|cffffff00RaidBuffsWatcher:|r", ...)
    end
end

--------------------------------------------------
-- Robust aura iteration
--------------------------------------------------
local function ForEachAuraSafe(unit, filter, maxCount, userFunc)
    if AuraUtil and AuraUtil.ForEachAura then
        local ok, err = pcall(function()
            AuraUtil.ForEachAura(unit, filter, maxCount, function(...)
                local first = select(1, ...)
                if type(first) == "table" then
                    local auraData = first
                    userFunc({ spellId = auraData.spellId, name = auraData.name })
                else
                    local name, _, _, _, _, _, _, _, _, spellId = ...
                    userFunc({ spellId = spellId, name = name })
                end
            end)
        end)
        if not ok then DebugPrint("AuraUtil.ForEachAura error:", tostring(err)) end
        return
    end

    if type(UnitAura) == "function" then
        local i = 1
        while true do
            local name, _, _, _, _, _, _, _, _, spellId = UnitAura(unit, i, filter)
            if not name then break end
            userFunc({ spellId = spellId, name = name })
            i = i + 1
        end
        return
    end

    DebugPrint("ForEachAuraSafe: no AuraUtil and UnitAura not available; skipping", unit)
end

--------------------------------------------------
-- Provider detection (checks raid members for provider classes)
--------------------------------------------------
local function IsProviderInRaid(providers)
    if not providers or #providers == 0 then return false end
    for _, cls in ipairs(providers) do
        if cls == PLAYER_CLASS then return true end
    end
    if not IsInRaid() then return false end
    local count = GetNumGroupMembers()
    for i = 1, count do
        local unit = "raid"..i
        if UnitExists(unit) then
            local _, class = UnitClass(unit)
            for _, cls in ipairs(providers) do
                if cls == class then return true end
            end
        end
    end
    return false
end

--------------------------------------------------
-- Unit buff checks
--------------------------------------------------
local function UnitHasBuffByInfo(unit, info)
    if not unit or not UnitExists(unit) then return false end

    local ids = {}
    if info.spellID then table.insert(ids, info.spellID) end
    if info.altIDs then
        for _, id in ipairs(info.altIDs) do table.insert(ids, id) end
    end

    local found = false
    ForEachAuraSafe(unit, "HELPFUL", nil, function(aura)
        if not aura then return false end
        if aura.spellId then
            for _, id in ipairs(ids) do
                if aura.spellId == id then found = true; return true end
            end
        end
        if info.name and aura.name and type(aura.name) == "string" and aura.name:lower() == info.name:lower() then
            found = true; return true
        end
    end)

    return found
end

local function UnitNeedsBuff(unit, info)
    if UnitHasBuffByInfo(unit, info) then return false end
    if not info.alwaysShow and not IsProviderInRaid(info.providers) then return false end
    return true
end

--------------------------------------------------
-- Collect missing buffs for a list of units
--------------------------------------------------
local function GetMissingBuffsForUnits(units)
    local missing = {}
    for _, unit in ipairs(units) do
        if unit and UnitExists(unit) then
            for _, info in pairs(BUFF_INFO) do
                if UnitNeedsBuff(unit, info) then
                    table.insert(missing, { info = info, target = unit })
                end
            end
        end
    end
    return missing
end

--------------------------------------------------
-- UI: main frame with modern backdrop
--------------------------------------------------
local f = CreateFrame("Frame", "RaidBuffsWatcherFrame", UIParent, "BackdropTemplate")
local DEFAULT_WIDTH = math.max(420, (#BUFF_INFO * (ICON_SIZE + ICON_SPACING)) + PADDING * 2)
local DEFAULT_HEIGHT = 260
f:SetSize(DEFAULT_WIDTH, DEFAULT_HEIGHT)
f:SetPoint("CENTER")
f:SetFrameStrata("HIGH")
f:SetMovable(true)
f:SetUserPlaced(true)
f:SetClampedToScreen(true)

f:SetBackdrop({
    bgFile = "Interface\\FrameGeneral\\UI-Background-Marble",
    edgeFile = "Interface\\AddOns\\Blizzard_DebugTools\\Textures\\UI-Tooltip-Border",
    tile = true, tileSize = 64, edgeSize = 16,
    insets = { left = 8, right = 8, top = 8, bottom = 8 },
})
f:SetBackdropColor(0.06, 0.06, 0.07, 0.92)
f:SetBackdropBorderColor(0.12, 0.12, 0.14, 0.95)

f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -10)
f.title:SetTextColor(0.9, 0.9, 0.95)
f.title:SetText("Raid Buffs Watcher (Raid Only)")

f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

f.dragHandle = CreateFrame("Frame", nil, f)
f.dragHandle:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
f.dragHandle:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
f.dragHandle:SetHeight(28)
f.dragHandle:EnableMouse(true)
f.dragHandle:SetScript("OnMouseDown", function(self, button)
    if button == "LeftButton" then
        if RaidBuffsWatcherDB.locked and not IsShiftKeyDown() then return end
        if InCombatLockdown() then return end
        f:StartMoving()
    end
end)
f.dragHandle:SetScript("OnMouseUp", function(self)
    f:StopMovingOrSizing()
    local point, _, relativePoint, x, y = f:GetPoint(1)
    if point then
        RaidBuffsWatcherDB.position = { point = point, relativePoint = relativePoint, x = x, y = y }
    end
end)

-- Containers
f.iconRow = CreateFrame("Frame", nil, f)
f.iconRow:SetPoint("TOP", f, "TOP", 0, -44)
f.iconRow:SetHeight(ICON_SIZE + 24)
f.iconRow:SetWidth(f:GetWidth() - PADDING * 2)

f.nameGrid = CreateFrame("Frame", nil, f)
f.nameGrid:SetPoint("TOP", f.iconRow, "BOTTOM", 0, -12)
f.nameGrid:SetPoint("LEFT", f, "LEFT", PADDING, 0)
f.nameGrid:SetPoint("RIGHT", f, "RIGHT", -PADDING, 0)
f.nameGrid:SetPoint("BOTTOM", f, "BOTTOM", 0, PADDING)

f.sep = f:CreateTexture(nil, "ARTWORK")
f.sep:SetColorTexture(0.18, 0.18, 0.2, 0.9)
f.sep:SetHeight(1)
f.sep:SetPoint("TOPLEFT", f.iconRow, "BOTTOMLEFT", 0, -6)
f.sep:SetPoint("TOPRIGHT", f.iconRow, "BOTTOMRIGHT", 0, -6)

f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
f.summary:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PADDING, PADDING - 2)
f.summary:SetTextColor(0.85, 0.85, 0.9)

f.iconWidgets = {}
f.nameWidgets = {}

local function ClearWidgets()
    for _, w in ipairs(f.iconWidgets) do if w then w:Hide() end end
    wipe(f.iconWidgets)
    for _, w in ipairs(f.nameWidgets) do if w then w:Hide() end end
    wipe(f.nameWidgets)
end

--------------------------------------------------
-- Build icons (one per buff) with missing/total under each icon
-- entries: { info = info, targets = {unit,...}, targetCount = n }
-- totalCount: total raid size (e.g., 40)
--------------------------------------------------
local function BuildIcons(entries, totalCount)
    for _, w in ipairs(f.iconWidgets) do if w then w:Hide() end end
    wipe(f.iconWidgets)

    if #entries == 0 then return end

    local totalWidth = (#entries * ICON_SIZE) + ((#entries - 1) * ICON_SPACING)
    local startX = -totalWidth / 2 + ICON_SIZE / 2

    for i, entry in ipairs(entries) do
        local x = startX + (i - 1) * (ICON_SIZE + ICON_SPACING)

        local btn = CreateFrame("Button", nil, f.iconRow)
        btn:SetSize(ICON_SIZE, ICON_SIZE)
        btn:SetPoint("CENTER", f.iconRow, "CENTER", x, 0)

        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetAllPoints()
        btn.icon:SetTexture(entry.info.icon or 134400)
        btn.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

        btn.border = btn:CreateTexture(nil, "OVERLAY")
        btn.border:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
        btn.border:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
        btn.border:SetTexture("Interface\\Buttons\\WHITE8X8")
        btn.border:SetVertexColor(0, 0, 0, 0.6)

        btn.countText = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.countText:SetPoint("TOP", btn, "BOTTOM", 0, -4)
        btn.countText:SetTextColor(1, 0.82, 0.2)
        local missing = tonumber(entry.targetCount or 0)
        local total = tonumber(totalCount or 0)
        btn.countText:SetText(string.format("%d/%d", missing, total))

        btn:SetScript("OnEnter", function()
            GameTooltip:SetOwner(btn, "ANCHOR_TOP")
            GameTooltip:AddLine(entry.info.name or "<unknown>", 1, 0.9, 0.6)
            if entry.info.providers and #entry.info.providers > 0 then
                GameTooltip:AddLine("Providers: " .. table.concat(entry.info.providers, ", "), 0.8, 0.8, 0.8)
            end
            GameTooltip:AddLine(string.format("Missing: %d/%d", missing, total), 0.95, 0.95, 0.9)
            if entry.targets and #entry.targets > 0 then
                local names = {}
                for _, u in ipairs(entry.targets) do table.insert(names, UnitName(u) or u) end
                GameTooltip:AddLine("Missing on: " .. table.concat(names, ", "), 0.95, 0.95, 0.9, true)
            end
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

        table.insert(f.iconWidgets, btn)
    end
end

--------------------------------------------------
-- Build name grid grouped by subgroup
-- Names are colored by class using RAID_CLASS_COLORS when available
--------------------------------------------------
local function BuildNameGridGrouped(subgroupMap)
    for _, w in ipairs(f.nameWidgets) do if w then w:Hide() end end
    wipe(f.nameWidgets)

    local keys = {}
    keys[#keys+1] = 0
    for sg = 1, 8 do table.insert(keys, sg) end

    local colCount = NAME_PER_ROW
    local gridWidth = f.nameGrid:GetWidth()
    local cellWidth = math.floor((gridWidth - (colCount - 1) * NAME_SPACING_X) / colCount)

    local yOffset = 0
    local totalRows = 0

    for _, sg in ipairs(keys) do
        local units = subgroupMap[sg]
        if units and #units > 0 then
            if sg ~= 0 then
                local header = f.nameGrid:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                header:SetFont(NAME_FONT, NAME_FONT_SIZE, "OUTLINE")
                header:SetPoint("TOPLEFT", f.nameGrid, "TOPLEFT", 0, -yOffset)
                header:SetText("Group " .. tostring(sg) .. ":")
                header:SetTextColor(0.9, 0.9, 0.9)
                table.insert(f.nameWidgets, header)
                yOffset = yOffset + NAME_FONT_SIZE + NAME_SPACING_Y
                totalRows = totalRows + 1
            end

            for i, unit in ipairs(units) do
                local idx = (i - 1)
                local row = math.floor(idx / colCount)
                local col = idx % colCount
                local x = col * (cellWidth + NAME_SPACING_X)
                local y = -yOffset - row * (NAME_FONT_SIZE + NAME_SPACING_Y)

                local nameFrame = CreateFrame("Frame", nil, f.nameGrid)
                nameFrame:SetSize(cellWidth, NAME_FONT_SIZE + 6)
                nameFrame:SetPoint("TOPLEFT", f.nameGrid, "TOPLEFT", x, y)

                nameFrame.text = nameFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                nameFrame.text:SetFont(NAME_FONT, NAME_FONT_SIZE, "OUTLINE")
                nameFrame.text:SetPoint("LEFT", nameFrame, "LEFT", 4, 0)
                local display = UnitName(unit) or unit
                nameFrame.text:SetText(display)

                -- color by class token if available
                local _, classToken = UnitClass(unit)
                if classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken] then
                    local col = RAID_CLASS_COLORS[classToken]
                    nameFrame.text:SetTextColor(col.r, col.g, col.b)
                else
                    -- fallback: try GetClassColor (if available) or white
                    if GetClassColor then
                        local r, g, b = GetClassColor(classToken or "PRIEST")
                        if r and g and b then
                            nameFrame.text:SetTextColor(r, g, b)
                        else
                            nameFrame.text:SetTextColor(1, 1, 1)
                        end
                    else
                        nameFrame.text:SetTextColor(1, 1, 1)
                    end
                end

                table.insert(f.nameWidgets, nameFrame)
            end

            local rowsForGroup = math.ceil(#units / colCount)
            yOffset = yOffset + rowsForGroup * (NAME_FONT_SIZE + NAME_SPACING_Y)
            totalRows = totalRows + rowsForGroup
        end
    end

    local neededHeight = totalRows * (NAME_FONT_SIZE + NAME_SPACING_Y) + PADDING
    neededHeight = math.max(neededHeight, 40)
    f.nameGrid:SetHeight(neededHeight)
end

--------------------------------------------------
-- Visibility helpers
--------------------------------------------------
local function SetVisible(visible)
    if visible then
        f:Show()
    else
        ClearWidgets()
        f.summary:SetText("")
        f:Hide()
    end
end

local function UpdateLockVisual()
    if RaidBuffsWatcherDB.locked then
        f:SetBackdropBorderColor(0.6, 0.2, 0.2, 1)
    else
        f:SetBackdropBorderColor(0.12, 0.12, 0.14, 0.95)
    end
end

--------------------------------------------------
-- Build unit list for raid only (raid1..raidN)
--------------------------------------------------
local function BuildRaidUnitList()
    local units = {}
    if not IsInRaid() then return units end
    local num = GetNumGroupMembers()
    for i = 1, num do
        local name = select(1, GetRaidRosterInfo(i))
        local unit = "raid"..i
        if name and UnitExists(unit) then
            table.insert(units, unit)
        end
    end
    return units
end

--------------------------------------------------
-- Update logic
--------------------------------------------------
local lastUpdate = 0
local THROTTLE = 0.5

local function UpdateBuffStatus()
    if (GetTime() - lastUpdate) < THROTTLE then return end
    lastUpdate = GetTime()

    if InCombatLockdown() then
        if RaidBuffsWatcherDB.showBackgroundAlways then
            f.summary:SetText("")
            SetVisible(true)
        else
            SetVisible(false)
        end
        return
    end

    local units = BuildRaidUnitList()
    if #units == 0 then
        if RaidBuffsWatcherDB.showBackgroundAlways then
            f.summary:SetText("Not in a raid")
            SetVisible(true)
        else
            SetVisible(false)
        end
        return
    end

    local missingEntries = GetMissingBuffsForUnits(units)
    if #missingEntries == 0 then
        if RaidBuffsWatcherDB.showBackgroundAlways then
            ClearWidgets()
            f.summary:SetText("All tracked buffs present")
            SetVisible(true)
        else
            SetVisible(false)
        end
        return
    end

    -- Aggregate missingEntries by spellID
    local aggregated = {}
    for _, entry in ipairs(missingEntries) do
        local sid = tostring(entry.info.spellID)
        if not aggregated[sid] then
            aggregated[sid] = { info = entry.info, targets = {}, targetCount = 0 }
        end
        table.insert(aggregated[sid].targets, entry.target)
        aggregated[sid].targetCount = aggregated[sid].targetCount + 1
    end

    -- Convert aggregated map to ordered array following BUFF_INFO order where possible
    local iconList = {}
    for _, info in pairs(BUFF_INFO) do
        local sid = tostring(info.spellID)
        if aggregated[sid] then
            table.insert(iconList, aggregated[sid])
            aggregated[sid] = nil
        end
    end
    for _, v in pairs(aggregated) do table.insert(iconList, v) end

    -- current raid size for display (GetNumGroupMembers returns 0 if not in raid)
    local raidSize = IsInRaid() and GetNumGroupMembers() or 0

    BuildIcons(iconList, raidSize)

    -- Build name list grouped by subgroup
    local nameSet = {}
    local subgroupMap = {} -- subgroup -> { unit, ... }
    for _, entry in ipairs(missingEntries) do
        if not nameSet[entry.target] then
            nameSet[entry.target] = true
            local subgroup = 0
            if entry.target:match("^raid%d+$") then
                local idx = tonumber(entry.target:match("%d+"))
                if idx then
                    local _, _, sg = GetRaidRosterInfo(idx)
                    subgroup = sg or 0
                end
            end
            subgroupMap[subgroup] = subgroupMap[subgroup] or {}
            table.insert(subgroupMap[subgroup], entry.target)
        end
    end

    BuildNameGridGrouped(subgroupMap)

    -- Summary text (now shows missing/total for each buff)
    local parts = {}
    for _, it in ipairs(iconList) do
        table.insert(parts, string.format("%s [%d/%d]", (it.info.name or "<unknown>"), it.targetCount or 0, raidSize))
    end
    f.summary:SetText(table.concat(parts, "  |  "))

    -- Resize frame width to fit icons if needed
    local neededWidth = math.max(DEFAULT_WIDTH, (#iconList * (ICON_SIZE + ICON_SPACING)) + PADDING * 2)
    f:SetWidth(neededWidth)
    f.iconRow:SetWidth(neededWidth - PADDING * 2)

    SetVisible(true)
end

--------------------------------------------------
-- Events and initialization
--------------------------------------------------
local initialized = false

local function TryInitialize()
    if initialized then return end
    if not ( (AuraUtil and AuraUtil.ForEachAura) or (type(UnitAura) == "function") ) then
        DebugPrint("APIs not ready; retrying initialization")
        C_Timer.After(0.5, TryInitialize)
        return
    end
    if RaidBuffsWatcherDB.position and RaidBuffsWatcherDB.position.point then
        f:ClearAllPoints()
        f:SetPoint(RaidBuffsWatcherDB.position.point, UIParent, RaidBuffsWatcherDB.position.relativePoint or RaidBuffsWatcherDB.position.point, RaidBuffsWatcherDB.position.x or 0, RaidBuffsWatcherDB.position.y or 0)
    end
    UpdateLockVisual()
    UpdateBuffStatus()
    initialized = true
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:RegisterEvent("GROUP_ROSTER_UPDATE")
watcher:RegisterEvent("UNIT_AURA")
watcher:RegisterEvent("UNIT_INVENTORY_CHANGED")
watcher:RegisterEvent("RAID_ROSTER_UPDATE")

watcher:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_LOGIN" then TryInitialize(); return end
    if event == "PLAYER_ENTERING_WORLD" then UpdateLockVisual() end
    if event == "UNIT_AURA" and unit and not unit:match("^raid%d$") then return end
    if not initialized then TryInitialize(); return end
    UpdateBuffStatus()
    C_Timer.After(0.6, UpdateBuffStatus)
end)

-- Periodic fallback
local updater = CreateFrame("Frame")
local elapsed = 0
updater:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed >= THROTTLE then
        elapsed = 0
        if initialized then UpdateBuffStatus() else TryInitialize() end
    end
end)

--------------------------------------------------
-- Slash commands
--------------------------------------------------
SLASH_RAIDBUFFSWATCH1 = "/rbw"
SLASH_RAIDBUFFSWATCH2 = "/raidbw"
SlashCmdList["RAIDBUFFSWATCH"] = function(msg)
    msg = (msg or ""):gsub("^%s*(.-)%s*$", "%1"):lower()
    if msg == "bg" then
        RaidBuffsWatcherDB.showBackgroundAlways = not RaidBuffsWatcherDB.showBackgroundAlways
        print("RaidBuffsWatcher background always visible:", RaidBuffsWatcherDB.showBackgroundAlways and "ON" or "OFF")
        UpdateBuffStatus()
    elseif msg == "lock" then
        RaidBuffsWatcherDB.locked = not RaidBuffsWatcherDB.locked
        UpdateLockVisual()
        print("RaidBuffsWatcher locked:", RaidBuffsWatcherDB.locked and "YES" or "NO")
    elseif msg == "debug" then
        RaidBuffsWatcherDB.debug = not RaidBuffsWatcherDB.debug
        print("RaidBuffsWatcher debug:", RaidBuffsWatcherDB.debug and "ENABLED" or "DISABLED")
    elseif msg == "resetpos" then
        RaidBuffsWatcherDB.position = nil
        f:ClearAllPoints()
        f:SetPoint("CENTER")
        print("RaidBuffsWatcher position reset.")
        UpdateBuffStatus()
    else
        print("RaidBuffsWatcher commands:")
        print("/rbw bg - toggle always-visible background")
        print("/rbw lock - toggle drag lock")
        print("/rbw debug - toggle debug prints")
        print("/rbw resetpos - reset window to center")
    end
end

-- initial attempt
TryInitialize()
