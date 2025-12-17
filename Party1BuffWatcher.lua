-- PartyBuffsWatcher
-- Shows tracked buffs for party1..party5 (including player) with:
--  - one icon per buff across the top (count under each icon, shown as missing/total)
--  - a names grid below (3 names per row)
--  - modernized backdrop and border
--  - member names colored by class
local addonName = ...

--------------------------------------------------
-- SavedVariables
--------------------------------------------------
PartyBuffsWatcherDB = PartyBuffsWatcherDB or {
    textSize = 14,
    showBackgroundAlways = false,
    locked = false,
    position = nil,
    debug = false,
    units = { "party1", "party2", "party3", "party4", "party5" }, -- saved party units (player added at runtime)
}

--------------------------------------------------
-- Player info
--------------------------------------------------
local _, PLAYER_CLASS = UnitClass("player")

--------------------------------------------------
-- Buff definitions
-- Add altIDs = { ... } if your client uses alternate spell IDs
-- Set alwaysShow = true to force showing even if no provider exists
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
-- Configurable layout values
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
    if PartyBuffsWatcherDB.debug then
        print("|cffffff00PartyBuffsWatcher:|r", ...)
    end
end

--------------------------------------------------
-- Robust aura iteration (supports AuraUtil.ForEachAura and UnitAura fallback)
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
-- Provider detection
--------------------------------------------------
local function IsProviderInGroup(providers)
    if not providers or #providers == 0 then return false end
    for _, cls in ipairs(providers) do
        if cls == PLAYER_CLASS then return true end
    end
    if not IsInGroup() then return false end
    local prefix = IsInRaid() and "raid" or "party"
    local count = GetNumGroupMembers()
    for i = 1, count do
        local unit = prefix .. i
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
-- Unit buff checks (by spellID, altIDs, or name)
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
    if not info.alwaysShow and not IsProviderInGroup(info.providers) then return false end
    return true
end

--------------------------------------------------
-- Collect missing buffs for a list of units
-- Returns list of { info = info, target = unit }
--------------------------------------------------
local function GetMissingBuffsForUnits(units)
    local missing = {}
    for _, unit in ipairs(units) do
        if unit and (unit == "player" or UnitExists(unit)) then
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
local f = CreateFrame("Frame", "PartyBuffsWatcherFrame", UIParent, "BackdropTemplate")
-- dynamic width based on number of buffs; set a sensible default
local DEFAULT_WIDTH = math.max(420, (#BUFF_INFO * (ICON_SIZE + ICON_SPACING)) + PADDING * 2)
local DEFAULT_HEIGHT = 220
f:SetSize(DEFAULT_WIDTH, DEFAULT_HEIGHT)
f:SetPoint("CENTER")
f:SetFrameStrata("HIGH")
f:SetMovable(true)
f:SetUserPlaced(true)
f:SetClampedToScreen(true)

-- Modern textured backdrop and subtle border
f:SetBackdrop({
    bgFile = "Interface\\FrameGeneral\\UI-Background-Marble", -- textured background
    edgeFile = "Interface\\AddOns\\Blizzard_DebugTools\\Textures\\UI-Tooltip-Border", -- nicer border
    tile = true, tileSize = 64, edgeSize = 16,
    insets = { left = 8, right = 8, top = 8, bottom = 8 },
})
f:SetBackdropColor(0.06, 0.06, 0.07, 0.92) -- slightly dark, high-contrast
f:SetBackdropBorderColor(0.12, 0.12, 0.14, 0.95)

-- Title bar
f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -10)
f.title:SetTextColor(0.9, 0.9, 0.95)
f.title:SetText("Party Buffs Watcher")

-- Close button (optional)
f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

-- Drag handle area (transparent)
f.dragHandle = CreateFrame("Frame", nil, f)
f.dragHandle:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
f.dragHandle:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
f.dragHandle:SetHeight(28)
f.dragHandle:EnableMouse(true)
f.dragHandle:SetScript("OnMouseDown", function(self, button)
    if button == "LeftButton" then
        if PartyBuffsWatcherDB.locked and not IsShiftKeyDown() then return end
        if InCombatLockdown() then return end
        f:StartMoving()
    end
end)
f.dragHandle:SetScript("OnMouseUp", function(self)
    f:StopMovingOrSizing()
    local point, _, relativePoint, x, y = f:GetPoint(1)
    if point then
        PartyBuffsWatcherDB.position = { point = point, relativePoint = relativePoint, x = x, y = y }
    end
end)

-- Container frames
f.iconRow = CreateFrame("Frame", nil, f)
f.iconRow:SetPoint("TOP", f, "TOP", 0, -44)
f.iconRow:SetHeight(ICON_SIZE + 24)
f.iconRow:SetWidth(f:GetWidth() - PADDING * 2)

f.nameGrid = CreateFrame("Frame", nil, f)
f.nameGrid:SetPoint("TOP", f.iconRow, "BOTTOM", 0, -12)
f.nameGrid:SetPoint("LEFT", f, "LEFT", PADDING, 0)
f.nameGrid:SetPoint("RIGHT", f, "RIGHT", -PADDING, 0)
f.nameGrid:SetPoint("BOTTOM", f, "BOTTOM", 0, PADDING)

-- Title underline / separator
f.sep = f:CreateTexture(nil, "ARTWORK")
f.sep:SetColorTexture(0.18, 0.18, 0.2, 0.9)
f.sep:SetHeight(1)
f.sep:SetPoint("TOPLEFT", f.iconRow, "BOTTOMLEFT", 0, -6)
f.sep:SetPoint("TOPRIGHT", f.iconRow, "BOTTOMRIGHT", 0, -6)

-- Text summary line (small)
f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
f.summary:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PADDING, PADDING - 2)
f.summary:SetTextColor(0.85, 0.85, 0.9)

-- storage for dynamic widgets
f.iconWidgets = {}
f.nameWidgets = {}

local function ClearWidgets()
    for _, w in ipairs(f.iconWidgets) do
        if w then w:Hide() end
    end
    wipe(f.iconWidgets)
    for _, w in ipairs(f.nameWidgets) do
        if w then w:Hide() end
    end
    wipe(f.nameWidgets)
end

--------------------------------------------------
-- Build icons (one per buff) with count under each icon
-- entries: { info = info, targets = {unit,...}, targetCount = n, totalCount = m }
--------------------------------------------------
local function BuildIcons(entries)
    -- clear previous
    for _, w in ipairs(f.iconWidgets) do if w then w:Hide() end end
    wipe(f.iconWidgets)

    if #entries == 0 then return end

    -- compute total width needed and center icons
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

        -- subtle icon border
        btn.border = btn:CreateTexture(nil, "OVERLAY")
        btn.border:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
        btn.border:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
        btn.border:SetTexture("Interface\\Buttons\\WHITE8X8")
        btn.border:SetVertexColor(0, 0, 0, 0.6)

        -- count text under icon: show missing/total (e.g., "1/5")
        btn.countText = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.countText:SetPoint("TOP", btn, "BOTTOM", 0, -4)
        btn.countText:SetTextColor(1, 0.82, 0.2)
        local missing = tonumber(entry.targetCount or 0) or 0
        local total = tonumber(entry.totalCount or 0) or 0
        btn.countText:SetText(string.format("%d/%d", missing, total))

        -- tooltip shows who is missing
        btn:SetScript("OnEnter", function()
            GameTooltip:SetOwner(btn, "ANCHOR_TOP")
            GameTooltip:AddLine(entry.info.name or "<unknown>", 1, 0.9, 0.6)
            if entry.info.providers and #entry.info.providers > 0 then
                GameTooltip:AddLine("Providers: " .. table.concat(entry.info.providers, ", "), 0.8, 0.8, 0.8)
            end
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
-- Build name grid: 3 names per row, grows downward
-- names: array of unit tokens (e.g., "player", "party1")
-- Names are colored by class using RAID_CLASS_COLORS when available
--------------------------------------------------
local function BuildNameGrid(names)
    -- clear previous
    for _, w in ipairs(f.nameWidgets) do if w then w:Hide() end end
    wipe(f.nameWidgets)

    if #names == 0 then return end

    local colCount = NAME_PER_ROW
    local row = 0
    local col = 0

    -- compute cell width
    local gridWidth = f.nameGrid:GetWidth()
    local cellWidth = math.floor((gridWidth - (colCount - 1) * NAME_SPACING_X) / colCount)

    for i, unit in ipairs(names) do
        col = ((i - 1) % colCount)
        row = math.floor((i - 1) / colCount)

        local x = col * (cellWidth + NAME_SPACING_X)
        local y = -row * (NAME_FONT_SIZE + NAME_SPACING_Y)

        local nameFrame = CreateFrame("Frame", nil, f.nameGrid)
        nameFrame:SetSize(cellWidth, NAME_FONT_SIZE + 6)
        nameFrame:SetPoint("TOPLEFT", f.nameGrid, "TOPLEFT", x, y)

        nameFrame.text = nameFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        nameFrame.text:SetFont(NAME_FONT, NAME_FONT_SIZE, "OUTLINE")
        nameFrame.text:SetPoint("LEFT", nameFrame, "LEFT", 4, 0)
        local display = (unit == "player") and UnitName("player") or (UnitName(unit) or unit)
        nameFrame.text:SetText(display)

        -- color by class token if available
        local _, classToken = UnitClass(unit == "player" and "player" or unit)
        if classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken] then
            local col = RAID_CLASS_COLORS[classToken]
            nameFrame.text:SetTextColor(col.r, col.g, col.b)
        else
            -- fallback: try GetClassColor (if available) or white
            if GetClassColor then
                local r, g, b = GetClassColor(classToken or PLAYER_CLASS)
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

    -- adjust frame height to fit rows
    local rows = math.ceil(#names / colCount)
    local neededHeight = rows * (NAME_FONT_SIZE + NAME_SPACING_Y) + PADDING
    -- ensure minimum
    neededHeight = math.max(neededHeight, 40)
    -- set nameGrid height (it is anchored to bottom)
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
    if PartyBuffsWatcherDB.locked then
        f:SetBackdropBorderColor(0.6, 0.2, 0.2, 1)
    else
        f:SetBackdropBorderColor(0.12, 0.12, 0.14, 0.95)
    end
end

--------------------------------------------------
-- Load gating: only run when solo or in party (non-raid)
--------------------------------------------------
local function ShouldLoadForGroup()
    -- Solo
    if not IsInGroup() then return true end
    -- Party (group but not raid)
    if IsInGroup() and not IsInRaid() then return true end
    -- Raid: do not load
    return false
end

--------------------------------------------------
-- Update logic
--------------------------------------------------
local lastUpdate = 0
local THROTTLE = 0.5

local function UpdateBuffStatus()
    -- ensure we only run when solo/party
    if not ShouldLoadForGroup() then
        -- hide if we are in raid
        if PartyBuffsWatcherDB.showBackgroundAlways then
            f.summary:SetText("")
            SetVisible(true)
        else
            SetVisible(false)
        end
        return
    end

    if (GetTime() - lastUpdate) < THROTTLE then return end
    lastUpdate = GetTime()

    if InCombatLockdown() then
        if PartyBuffsWatcherDB.showBackgroundAlways then
            f.summary:SetText("")
            SetVisible(true)
        else
            SetVisible(false)
        end
        return
    end

    -- Build unit list: ensure player is always included, then add saved party units (avoid duplicates)
    local units = {}
    local seen = {}
    table.insert(units, "player"); seen["player"] = true
    for _, u in ipairs(PartyBuffsWatcherDB.units or {}) do
        if u and not seen[u] and (u == "player" or UnitExists(u)) then
            table.insert(units, u); seen[u] = true
        end
    end

    if #units == 0 then
        if PartyBuffsWatcherDB.showBackgroundAlways then
            f.summary:SetText("No party members")
            SetVisible(true)
        else
            SetVisible(false)
        end
        return
    end

    local missingEntries = GetMissingBuffsForUnits(units)
    if #missingEntries == 0 then
        if PartyBuffsWatcherDB.showBackgroundAlways then
            ClearWidgets()
            f.summary:SetText("All tracked buffs present")
            SetVisible(true)
        else
            SetVisible(false)
        end
        return
    end

    -- Aggregate missingEntries by spellID: collect targets and counts
    local aggregated = {}
    local totalUnits = #units
    for _, entry in ipairs(missingEntries) do
        local sid = tostring(entry.info.spellID)
        if not aggregated[sid] then
            aggregated[sid] = { info = entry.info, targets = {}, targetCount = 0, totalCount = totalUnits }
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

    -- Build icons
    BuildIcons(iconList)

    -- Build name list: unique list of targets missing any buff (preserve order)
    local nameSet = {}
    local nameList = {}
    for _, entry in ipairs(missingEntries) do
        if not nameSet[entry.target] then
            nameSet[entry.target] = true
            table.insert(nameList, entry.target)
        end
    end

    BuildNameGrid(nameList)

    -- Summary text: show missing/total for each buff
    local parts = {}
    for _, it in ipairs(iconList) do
        local missing = tonumber(it.targetCount or 0) or 0
        local total = tonumber(it.totalCount or 0) or 0
        table.insert(parts, (it.info.name or "<unknown>") .. " [" .. tostring(missing) .. "/" .. tostring(total) .. "]")
    end
    f.summary:SetText(table.concat(parts, "  |  "))

    -- Resize frame width to fit icons if needed
    local neededWidth = math.max(DEFAULT_WIDTH, (#iconList * (ICON_SIZE + ICON_SPACING)) + PADDING * 2)
    f:SetWidth(neededWidth)
    f.iconRow:SetWidth(neededWidth - PADDING * 2)

    SetVisible(true)
end

--------------------------------------------------
-- Events and initialization (gated by group type)
--------------------------------------------------
local initialized = false

local function TryInitialize()
    if initialized then return end
    if not ShouldLoadForGroup() then
        DebugPrint("In raid; skipping initialization")
        return
    end
    if not ( (AuraUtil and AuraUtil.ForEachAura) or (type(UnitAura) == "function") ) then
        DebugPrint("APIs not ready; retrying initialization")
        C_Timer.After(0.5, TryInitialize)
        return
    end
    -- restore position if present
    if PartyBuffsWatcherDB.position and PartyBuffsWatcherDB.position.point then
        f:ClearAllPoints()
        f:SetPoint(PartyBuffsWatcherDB.position.point, UIParent, PartyBuffsWatcherDB.position.relativePoint or PartyBuffsWatcherDB.position.point, PartyBuffsWatcherDB.position.x or 0, PartyBuffsWatcherDB.position.y or 0)
    end
    UpdateLockVisual()
    UpdateBuffStatus()
    initialized = true
end

-- Active events (those that drive frequent updates)
local function RegisterActiveEvents(watcher)
    watcher:RegisterEvent("UNIT_AURA")
    watcher:RegisterEvent("UNIT_INVENTORY_CHANGED")
    watcher:RegisterEvent("GROUP_ROSTER_UPDATE") -- keep roster updates active to detect raid transitions
end

local function UnregisterActiveEvents(watcher)
    watcher:UnregisterEvent("UNIT_AURA")
    watcher:UnregisterEvent("UNIT_INVENTORY_CHANGED")
    -- keep GROUP_ROSTER_UPDATE registered on the main watcher so we can detect leaving raid
    -- but if you prefer to fully disable, uncomment the next line:
    -- watcher:UnregisterEvent("GROUP_ROSTER_UPDATE")
end

local watcher = CreateFrame("Frame")

-- Always listen for login/entering world and roster changes so we can decide whether to enable/disable
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:RegisterEvent("GROUP_ROSTER_UPDATE")

watcher:SetScript("OnEvent", function(_, event, unit)
    -- GROUP_ROSTER_UPDATE: check for transitions between party and raid
    if event == "GROUP_ROSTER_UPDATE" then
        if ShouldLoadForGroup() then
            -- if we were not initialized or active, enable active events and initialize
            if not initialized then
                RegisterActiveEvents(watcher)
                TryInitialize()
            else
                -- already initialized; just update status
                UpdateBuffStatus()
            end
        else
            -- entered raid: hide and stop active updates
            DebugPrint("Detected raid; disabling active updates")
            UnregisterActiveEvents(watcher)
            initialized = false
            if PartyBuffsWatcherDB.showBackgroundAlways then
                f.summary:SetText("")
                SetVisible(true)
            else
                SetVisible(false)
            end
        end
        return
    end

    if event == "PLAYER_LOGIN" then
        -- On login decide whether to register active events
        if ShouldLoadForGroup() then
            RegisterActiveEvents(watcher)
        else
            UnregisterActiveEvents(watcher)
        end
        TryInitialize()
        return
    end

    if event == "PLAYER_ENTERING_WORLD" then
        UpdateLockVisual()
        -- fall through to update if appropriate
    end

    -- UNIT_AURA handler: ignore irrelevant units
    if event == "UNIT_AURA" and unit and not (unit == "player" or unit:match("^party%d$")) then return end

    -- If we are not in the allowed group type, skip heavy updates
    if not ShouldLoadForGroup() then return end

    if not initialized then TryInitialize() end
    UpdateBuffStatus()
    C_Timer.After(0.6, UpdateBuffStatus)
end)

-- Periodic fallback (throttled)
local updater = CreateFrame("Frame")
local elapsed = 0
updater:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed >= THROTTLE then
        elapsed = 0
        if ShouldLoadForGroup() then
            if not initialized then TryInitialize() else UpdateBuffStatus() end
        else
            -- ensure hidden when in raid
            if PartyBuffsWatcherDB.showBackgroundAlways then
                f.summary:SetText("")
                SetVisible(true)
            else
                SetVisible(false)
            end
        end
    end
end)

--------------------------------------------------
-- Slash commands
--------------------------------------------------
SLASH_PARTYBUFFSWATCH1 = "/pbw"
SLASH_PARTYBUFFSWATCH2 = "/partybw"
SlashCmdList["PARTYBUFFSWATCH"] = function(msg)
    msg = (msg or ""):gsub("^%s*(.-)%s*$", "%1"):lower()
    if msg == "bg" then
        PartyBuffsWatcherDB.showBackgroundAlways = not PartyBuffsWatcherDB.showBackgroundAlways
        print("PartyBuffsWatcher background always visible:", PartyBuffsWatcherDB.showBackgroundAlways and "ON" or "OFF")
        UpdateBuffStatus()
    elseif msg == "lock" then
        PartyBuffsWatcherDB.locked = not PartyBuffsWatcherDB.locked
        UpdateLockVisual()
        print("PartyBuffsWatcher locked:", PartyBuffsWatcherDB.locked and "YES" or "NO")
    elseif msg == "debug" then
        PartyBuffsWatcherDB.debug = not PartyBuffsWatcherDB.debug
        print("PartyBuffsWatcher debug:", PartyBuffsWatcherDB.debug and "ENABLED" or "DISABLED")
    elseif msg == "resetpos" then
        PartyBuffsWatcherDB.position = nil
        f:ClearAllPoints()
        f:SetPoint("CENTER")
        print("PartyBuffsWatcher position reset.")
        UpdateBuffStatus()
    else
        print("PartyBuffsWatcher commands:")
        print("/pbw bg - toggle always-visible background")
        print("/pbw lock - toggle drag lock")
        print("/pbw debug - toggle debug prints")
        print("/pbw resetpos - reset window to center")
    end
end

-- initial attempt
TryInitialize()
