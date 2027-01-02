--!nocheck
-- Purgatory OP assistant.
-- Invincible (local Shield attribute blocks the client-side damage report),
-- Kill Aura (CombatServer with configurable attack mode, radius, attack delay,
-- target priority, max targets per burst and duplicate-target damage
-- multiplier), per-flag combat modifiers, Auto Upgrades, Auto Retry.
-- Config persists to purgatory_op.json when writefile is available.
--
-- Runs in both Purgatory places (universe 7612376466):
--   lobby   111510466699934 - Auto Farm run start + quest/reward claiming
--   in-game 71184132329621  - combat panel, killaura, auto retry
local LOBBY_PLACE = 111510466699934
local INGAME_PLACE = 71184132329621
if game.GameId ~= 7612376466 then
    return
end
local IS_LOBBY = game.PlaceId == LOBBY_PLACE
local IS_INGAME = game.PlaceId == INGAME_PLACE
if not IS_LOBBY and not IS_INGAME then
    return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local localPlayer = Players.LocalPlayer
if not localPlayer then
    repeat task.wait(0.1) until Players.LocalPlayer
    localPlayer = Players.LocalPlayer
end
local env = type(getgenv) == "function" and getgenv() or _G

if type(env.PURGATORY_OP) == "table" and type(env.PURGATORY_OP.unload) == "function" then
    pcall(env.PURGATORY_OP.unload)
end

local CONFIG_FILE = "purgatory_op.json"

local state = {
    running = true,
    -- toggles
    godmode = true,
    killaura = true,
    autoupgrade = true,
    autoretry = true,
    autofarm = false,         -- lobby: auto-start runs; in-game: implies killaura/upgrade/retry
    autoClaim = true,         -- lobby: claim completed quests + available daily/playtime rewards
    autobuy = false,          -- lobby: auto-buy shop items (OFF by default - flip with B or the panel)
    buyDelay = 0.25,          -- seconds between purchase attempts
    buySwords = true,
    buyEffects = true,
    buyEmotes = true,
    buyAnims = true,
    buyContracts = true,
    buyMastery = true,
    -- kill aura tuning
    attackMode = "slam",      -- "slam" | "melee" | "both" | "all"
    attackDelay = 0.08,       -- seconds between attack bursts
    killRadius = 0,           -- studs from player; 0 = unlimited
    damageMultiplier = 8,     -- duplicate target entries per enemy (1-4096)
    maxTargets = 0,           -- enemies hit per burst; 0 = all
    targetPriority = "nearest", -- "nearest" | "lowest" | "highest"
    useRiposte = true,        -- +3 dmg per entry when Riposte owned
    useCyclone = true,        -- cyclone attack modifier
    useBackstab = false,
    useDismantle = false,
    -- auto farm tuning
    farmMode = "classic",     -- "classic" | "gauntlet"
    farmHell = false,
    farmCorruption = false,
    autoHideUpgradeUi = true,
    -- stats
    attacks = 0,
    upgrades = 0,
    retries = 0,
    farmRuns = 0,
    farmPoints = 0,
    farmClaims = 0,
    buyCount = 0,
    buySpent = 0,
    shopOwned = 0,
    shopTotal = 0,
    lastBuy = nil,
    balance = 0,               -- last known Points balance (set live in lobby)
    lastUpgrade = nil,
    connections = {},
    gui = nil,
    buttons = {},
    rows = {},
    logFile = nil,
}

local MODE_CYCLE = { "slam", "melee", "both", "all" }
local MULT_CYCLE = { 1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024 }
local RADIUS_CYCLE = { 10, 15, 20, 25, 30, 40, 60, 100, 150, 0 }
local DELAY_CYCLE = { 0.5, 0.25, 0.15, 0.1, 0.08, 0.05, 0.03, 0.02, 0.01 }
local MAXTARGET_CYCLE = { 0, 1, 2, 3, 5, 8, 12, 20, 35, 50 }
local PRIORITY_CYCLE = { "nearest", "lowest", "highest" }
local FARM_MODE_CYCLE = { "classic", "gauntlet" }
local BUY_DELAY_CYCLE = { 0.5, 0.35, 0.25, 0.15, 0.1 }
local TOTAL_ENTRY_CAP = 8192
local MAX_MULTIPLIER = 4096

-- Mirrors of the server tables (DailyRewardConfig / QuestConfig) used by the
-- lobby auto-claim loop.
local QUEST_GOALS = {
    Kills = 30, Damage = 3500, Corrupted = 12, Waves = 7, Upgrades = 8,
    Boss = 1, Gauntlet = 4, Modifier = 4, Standing = 6, Healthy = 5,
    Dodges = 15, Flawless = 3, Melee = 60, Slam = 20, Lunge = 20,
    SlamKills = 8, LungeKills = 8, Special = 1,
}
local PLAYTIME_REWARDS = {
    { Minutes = 5, Points = 500 },
    { Minutes = 10, Points = 1000 },
    { Minutes = 20, Points = 1500 },
    { Minutes = 30, Points = 2000 },
    { Minutes = 60, Points = 3000 },
    { Minutes = 120, Points = 5000 },
}

local function clampNumber(value, lo, hi, fallback)
    local n = tonumber(value)
    if not n then
        return fallback
    end
    return math.clamp(n, lo, hi)
end

local function logLine(msg)
    if type(state.logFile) ~= "string" or type(writefile) ~= "function" then
        return
    end
    local prev = ""
    if type(isfile) == "function" and type(readfile) == "function" then
        pcall(function()
            if isfile(state.logFile) then
                prev = readfile(state.logFile) or ""
            end
        end)
    end
    pcall(writefile, state.logFile, prev .. "[" .. os.date("%H:%M:%S") .. "] " .. msg .. "\n")
end

-- Prefer offensive/OP picks first, then survivability, then whatever is offered.
local UPGRADE_PRIORITY = {
    -- multi-target / flat damage
    "Cyclone", "Cleave", "Eclipse", "Bloodlust", "Might", "Power", "Precision",
    "Adrenaline", "Assassin", "Giantslayer", "Riposte", "Domino", "Bundle",
    "Chain", "Cascade", "Flow", "Rhythm", "Bane", "Force", "Shatter",
    "Cataclysm", "Blackhole", "Concentration", "War Cry", "Parry", "Reaper",
    "Phantom Step",
    -- attack speed / mobility
    "Haste", "Fury", "Range", "Focus", "Stride", "Technique", "Wraithstep",
    -- survival / sustain
    "Second Wind", "Vitality", "Fortitude", "Juggernaut", "Survivor",
    "Solace", "Thorns", "Untouchable", "Perfect Dodge", "Ninjastep",
    "Reflex", "Momentum", "Awareness", "Instinct", "Evade", "Maestro",
}

local function getSRE()
    return ReplicatedStorage:FindFirstChild("SRE")
end

local function getCharRoot()
    local char = localPlayer.Character
    if not char then
        return nil
    end
    local root = char:FindFirstChild("HumanoidRootPart")
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    if not root or not humanoid or humanoid.Health <= 0 then
        return nil
    end
    return root
end

local function getMainGui()
    local pg = localPlayer:FindFirstChild("PlayerGui")
    return pg and pg:FindFirstChild("MainGui")
end

local function hideUpgradeUi()
    if not state.autoHideUpgradeUi then
        return
    end
    local mainGui = getMainGui()
    local up = mainGui and mainGui:FindFirstChild("UpgradeSelect")
    if not up then
        return
    end
    for _, name in ipairs({ "Options", "SelectInfo", "SelectBtn", "BlockBtn" }) do
        local gui = up:FindFirstChild(name)
        if gui and gui:IsA("GuiObject") then
            gui.Visible = false
        end
    end
end

-- =====================================================================
-- Kill Aura
-- =====================================================================
local function getAttackableEnemies(root)
    local enemies = workspace:FindFirstChild("Enemies")
    if not enemies then
        return {}
    end
    local radius = tonumber(state.killRadius) or 0
    local list = {}
    for _, model in ipairs(enemies:GetChildren()) do
        if model:IsA("Model") and model:GetAttribute("Attackable") then
            local humanoid = model:FindFirstChildOfClass("Humanoid")
            local enemyRoot = model:FindFirstChild("HumanoidRootPart")
            if humanoid and enemyRoot and humanoid.Health > 0 then
                local dist = (enemyRoot.Position - root.Position).Magnitude
                if radius <= 0 or dist <= radius then
                    list[#list + 1] = {
                        model = model,
                        humanoid = humanoid,
                        root = enemyRoot,
                        dist = dist,
                    }
                end
            end
        end
    end

    local priority = state.targetPriority
    if priority == "lowest" then
        table.sort(list, function(a, b)
            return a.humanoid.Health < b.humanoid.Health
        end)
    elseif priority == "highest" then
        table.sort(list, function(a, b)
            return a.humanoid.Health > b.humanoid.Health
        end)
    else
        table.sort(list, function(a, b)
            return a.dist < b.dist
        end)
    end

    local maxTargets = math.floor(tonumber(state.maxTargets) or 0)
    if maxTargets > 0 and #list > maxTargets then
        local trimmed = {}
        for i = 1, maxTargets do
            trimmed[i] = list[i]
        end
        return trimmed
    end
    return list
end

local function buildTargetList(entries)
    local multiplier = math.clamp(math.floor(tonumber(state.damageMultiplier) or 1), 1, MAX_MULTIPLIER)
    local targets = {}
    local total = 0
    local cap = math.max(TOTAL_ENTRY_CAP, multiplier)
    for _, entry in ipairs(entries) do
        for _ = 1, multiplier do
            if total >= cap then
                return targets
            end
            total += 1
            targets[total] = entry.model
        end
    end
    return targets
end

local function buildModifiers(root, entries)
    local first = entries[1]
    return {
        rootPos = root.Position,
        dismantle = state.useDismantle == true,
        backstab = state.useBackstab == true,
        riposte = state.useRiposte == true,
        cyclone = state.useCyclone == true,
        momentumStacks = tonumber(localPlayer:GetAttribute("MomentumStacks")) or 0,
        closestRoot = (state.useDismantle and first) and first.root or nil,
    }
end

local function fireAttack(combat, targets, attackType, mods)
    local ok = pcall(function()
        combat:FireServer(targets, attackType, mods)
    end)
    if ok then
        state.attacks += 1
    end
end

local function attackEnemies(sre)
    if not sre then
        return
    end
    local root = getCharRoot()
    if not root then
        return
    end
    if localPlayer:GetAttribute("ActionsDisabled") then
        return
    end
    local combat = sre:FindFirstChild("CombatServer")
    if not combat then
        return
    end
    local entries = getAttackableEnemies(root)
    if #entries == 0 then
        return
    end
    local targets = buildTargetList(entries)
    if #targets == 0 then
        return
    end
    local mods = buildModifiers(root, entries)
    local mode = state.attackMode
    if mode == "slam" or mode == "both" or mode == "all" then
        fireAttack(combat, targets, "Slam", mods)
    end
    if mode == "melee" or mode == "both" or mode == "all" then
        fireAttack(combat, targets, "Melee", mods)
    end
    if mode == "all" then
        fireAttack(combat, targets, "Lunge", mods)
        fireAttack(combat, targets, "Cleave", mods)
    end
end

-- =====================================================================
-- Auto Upgrade
-- =====================================================================
local function pickUpgrade(offers)
    local available = {}
    local ordered = {}
    for _, offer in ipairs(offers) do
        if type(offer) == "table" and type(offer[1]) == "string" then
            available[offer[1]] = true
            ordered[#ordered + 1] = offer[1]
        end
    end
    for _, name in ipairs(UPGRADE_PRIORITY) do
        if available[name] then
            return name
        end
    end
    return ordered[1]
end

local function installUpgradeHook(cre)
    if not cre then
        return
    end
    local upgradeEvent = cre:FindFirstChild("UpgradeSelect")
    if not upgradeEvent or not upgradeEvent:IsA("RemoteEvent") then
        return
    end
    local conn
    conn = upgradeEvent.OnClientEvent:Connect(function(offers, token)
        if not state.running or not (state.autoupgrade or state.autofarm) then
            return
        end
        if type(offers) ~= "table" or #offers == 0 then
            return
        end
        local choice = pickUpgrade(offers)
        if not choice then
            return
        end
        local sre = getSRE()
        local selected = sre and sre:FindFirstChild("UpgradeSelected")
        if not selected then
            return
        end
        local ok = pcall(function()
            selected:FireServer(choice, token)
        end)
        if ok then
            state.upgrades += 1
            state.lastUpgrade = choice
            task.defer(hideUpgradeUi)
        end
    end)
    table.insert(state.connections, conn)
end

-- =====================================================================
-- Auto Retry
-- =====================================================================
local nextRetryAt = 0

local function autoRetryTick(sre)
    if not state.running or not (state.autoretry or state.autofarm) then
        return
    end
    local now = os.clock()
    if now < nextRetryAt then
        return
    end
    local mainGui = getMainGui()
    if not mainGui or mainGui:GetAttribute("RunEnded") ~= true then
        return
    end
    local btns = mainGui:FindFirstChild("GameEndBtns")
    if not btns then
        return
    end
    local retry = btns:FindFirstChild("RetryBtn")
    if retry and retry:IsA("GuiObject") and retry.Visible and sre and sre:FindFirstChild("Retry") then
        local ok = pcall(function()
            sre.Retry:FireServer()
        end)
        if ok then
            nextRetryAt = now + 5
            state.retries += 1
            logLine("retry fired (RunEnded)")
        end
        return
    end
    local start = btns:FindFirstChild("StartBtn")
    if start and start:IsA("GuiObject") and start.Visible and sre and sre:FindFirstChild("StartGame") then
        local ok = pcall(function()
            sre:FindFirstChild("StartGame"):FireServer()
        end)
        if ok then
            nextRetryAt = now + 5
            state.retries += 1
            logLine("start fired (RunEnded)")
        end
    end
end

-- =====================================================================
-- Config helpers
-- =====================================================================
local function stepCycle(list, current, dir)
    local idx
    for i, value in ipairs(list) do
        if value == current then
            idx = i
            break
        end
    end
    if not idx then
        local curNum = tonumber(current)
        if curNum then
            local best, bestDist
            for i, value in ipairs(list) do
                local num = tonumber(value)
                if num then
                    local d = math.abs(num - curNum)
                    if not bestDist or d < bestDist then
                        best, bestDist = i, d
                    end
                end
            end
            idx = best or 1
        else
            idx = 1
        end
    end
    local n = #list
    local nextIdx = ((idx - 1 + dir) % n) + 1
    return list[nextIdx]
end

local function normalizeMode(value)
    local v = string.lower(tostring(value or ""))
    for _, mode in ipairs(MODE_CYCLE) do
        if mode == v then
            return v
        end
    end
    return state.attackMode
end

local function normalizePriority(value)
    local v = string.lower(tostring(value or ""))
    for _, p in ipairs(PRIORITY_CYCLE) do
        if p == v then
            return v
        end
    end
    return state.targetPriority
end

local SETTERS = {
    godmode = function(v) state.godmode = v == true end,
    killaura = function(v) state.killaura = v == true end,
    autoupgrade = function(v) state.autoupgrade = v == true end,
    autoretry = function(v) state.autoretry = v == true end,
    autofarm = function(v) state.autofarm = v == true end,
    autoClaim = function(v) state.autoClaim = v == true end,
    autobuy = function(v) state.autobuy = v == true end,
    buySwords = function(v) state.buySwords = v == true end,
    buyEffects = function(v) state.buyEffects = v == true end,
    buyEmotes = function(v) state.buyEmotes = v == true end,
    buyAnims = function(v) state.buyAnims = v == true end,
    buyContracts = function(v) state.buyContracts = v == true end,
    buyMastery = function(v) state.buyMastery = v == true end,
    buyDelay = function(v) state.buyDelay = clampNumber(v, 0.05, 5, 0.25) end,
    farmMode = function(v)
        local val = string.lower(tostring(v or ""))
        for _, mode in ipairs(FARM_MODE_CYCLE) do
            if mode == val then
                state.farmMode = val
                return
            end
        end
    end,
    farmHell = function(v) state.farmHell = v == true end,
    farmCorruption = function(v) state.farmCorruption = v == true end,
    useRiposte = function(v) state.useRiposte = v == true end,
    useCyclone = function(v) state.useCyclone = v == true end,
    useBackstab = function(v) state.useBackstab = v == true end,
    useDismantle = function(v) state.useDismantle = v == true end,
    attackMode = function(v) state.attackMode = normalizeMode(v) end,
    targetPriority = function(v) state.targetPriority = normalizePriority(v) end,
    attackDelay = function(v) state.attackDelay = clampNumber(v, 0.005, 2, 0.08) end,
    killRadius = function(v) state.killRadius = clampNumber(v, 0, 5000, 0) end,
    damageMultiplier = function(v) state.damageMultiplier = math.floor(clampNumber(v, 1, MAX_MULTIPLIER, 8)) end,
    maxTargets = function(v) state.maxTargets = math.floor(clampNumber(v, 0, 200, 0)) end,
}

local PERSIST_KEYS = {
    "godmode", "killaura", "autoupgrade", "autoretry",
    "autofarm", "autoClaim", "autobuy", "buyDelay",
    "buySwords", "buyEffects", "buyEmotes", "buyAnims", "buyContracts", "buyMastery",
    "farmMode", "farmHell", "farmCorruption",
    "attackMode", "attackDelay", "killRadius", "damageMultiplier",
    "maxTargets", "targetPriority",
    "useRiposte", "useCyclone", "useBackstab", "useDismantle",
}

local function saveConfig()
    if type(writefile) ~= "function" then
        return
    end
    local data = {}
    for _, key in ipairs(PERSIST_KEYS) do
        data[key] = state[key]
    end
    data.farmRuns = state.farmRuns
    data.farmPoints = state.farmPoints
    data.farmClaims = state.farmClaims
    data.buyCount = state.buyCount
    data.buySpent = state.buySpent
    data.shopOwned = state.shopOwned
    data.shopTotal = state.shopTotal
    data.balance = state.balance
    local ok, encoded = pcall(function()
        local http = game:GetService("HttpService")
        return http:JSONEncode(data)
    end)
    if not ok or type(encoded) ~= "string" then
        return
    end
    pcall(writefile, CONFIG_FILE, encoded)
end

local function loadConfig()
    if type(readfile) ~= "function" or type(isfile) ~= "function" then
        return
    end
    local ok, decoded = pcall(function()
        if not isfile(CONFIG_FILE) then
            return nil
        end
        local raw = readfile(CONFIG_FILE)
        if type(raw) ~= "string" then
            return nil
        end
        return game:GetService("HttpService"):JSONDecode(raw)
    end)
    if not ok or type(decoded) ~= "table" then
        return
    end
    for _, key in ipairs(PERSIST_KEYS) do
        if decoded[key] ~= nil and SETTERS[key] then
            SETTERS[key](decoded[key])
        end
    end
    state.farmRuns = math.max(0, math.floor(tonumber(decoded.farmRuns) or state.farmRuns or 0))
    state.farmPoints = math.max(0, math.floor(tonumber(decoded.farmPoints) or state.farmPoints or 0))
    state.farmClaims = math.max(0, math.floor(tonumber(decoded.farmClaims) or state.farmClaims or 0))
    state.buyCount = math.max(0, math.floor(tonumber(decoded.buyCount) or state.buyCount or 0))
    state.buySpent = math.max(0, math.floor(tonumber(decoded.buySpent) or state.buySpent or 0))
    state.shopOwned = math.max(0, math.floor(tonumber(decoded.shopOwned) or state.shopOwned or 0))
    state.shopTotal = math.max(0, math.floor(tonumber(decoded.shopTotal) or state.shopTotal or 0))
    state.balance = math.max(0, math.floor(tonumber(decoded.balance) or state.balance or 0))
end

local refreshPanel

local function refreshBalance()
    local now = tonumber(localPlayer:GetAttribute("Points"))
    if now == nil then
        return nil
    end
    local n = math.max(0, math.floor(now))
    if n ~= state.balance then
        state.balance = n
        saveConfig()
        pcall(refreshPanel)
    end
    return n
end

-- =====================================================================
-- Minimal toggle/config panel
-- =====================================================================
local TOGGLES = {
    { key = "godmode", label = "Invincible", hotkey = Enum.KeyCode.G },
    { key = "killaura", label = "Kill Aura", hotkey = Enum.KeyCode.K },
    { key = "autoupgrade", label = "Auto Upgrades", hotkey = Enum.KeyCode.U },
    { key = "autoretry", label = "Auto Retry", hotkey = Enum.KeyCode.R },
    { key = "autofarm", label = "Auto Farm", hotkey = Enum.KeyCode.F },
    { key = "autoClaim", label = "Auto Claim", hotkey = Enum.KeyCode.C },
    { key = "autobuy", label = "Auto Buy", hotkey = Enum.KeyCode.B },
}

local BUY_TOGGLES = {
    { key = "buySwords", label = "Swords" },
    { key = "buyEffects", label = "Effects" },
    { key = "buyEmotes", label = "Emotes" },
    { key = "buyAnims", label = "Anims" },
    { key = "buyContracts", label = "Contracts" },
    { key = "buyMastery", label = "Mastery" },
}

local FLAG_TOGGLES = {
    { key = "useRiposte", label = "Riposte (+3)" },
    { key = "useCyclone", label = "Cyclone" },
    { key = "useBackstab", label = "Backstab" },
    { key = "useDismantle", label = "Dismantle" },
}

local FARM_TOGGLES = {
    { key = "farmHell", label = "Hell Mod" },
    { key = "farmCorruption", label = "Corruption Mod" },
}

local CONFIG_ROWS = {
    {
        key = "attackMode",
        label = "Attack Mode",
        step = function(dir)
            state.attackMode = stepCycle(MODE_CYCLE, state.attackMode, dir)
        end,
        value = function() return string.upper(state.attackMode) end,
    },
    {
        key = "damageMultiplier",
        label = "Damage Multi",
        step = function(dir)
            state.damageMultiplier = stepCycle(MULT_CYCLE, math.floor(tonumber(state.damageMultiplier) or 1), dir)
        end,
        value = function() return "x" .. tostring(math.floor(tonumber(state.damageMultiplier) or 1)) end,
    },
    {
        key = "killRadius",
        label = "Aura Radius",
        step = function(dir)
            state.killRadius = stepCycle(RADIUS_CYCLE, tonumber(state.killRadius) or 0, dir)
        end,
        value = function()
            local r = tonumber(state.killRadius) or 0
            return r == 0 and "INF" or (tostring(r) .. " studs")
        end,
    },
    {
        key = "attackDelay",
        label = "Attack Delay",
        step = function(dir)
            state.attackDelay = stepCycle(DELAY_CYCLE, tonumber(state.attackDelay) or 0.08, dir)
        end,
        value = function() return string.format("%.3fs", tonumber(state.attackDelay) or 0.08) end,
    },
    {
        key = "maxTargets",
        label = "Max Targets",
        step = function(dir)
            state.maxTargets = stepCycle(MAXTARGET_CYCLE, math.floor(tonumber(state.maxTargets) or 0), dir)
        end,
        value = function()
            local m = math.floor(tonumber(state.maxTargets) or 0)
            return m == 0 and "ALL" or tostring(m)
        end,
    },
    {
        key = "targetPriority",
        label = "Priority",
        step = function(dir)
            state.targetPriority = stepCycle(PRIORITY_CYCLE, state.targetPriority, dir)
        end,
        value = function() return string.upper(state.targetPriority) end,
    },
    {
        key = "farmMode",
        label = "Farm Mode",
        step = function(dir)
            state.farmMode = stepCycle(FARM_MODE_CYCLE, state.farmMode, dir)
        end,
        value = function() return string.upper(state.farmMode) end,
    },
    {
        key = "buyDelay",
        label = "Buy Delay",
        step = function(dir)
            state.buyDelay = stepCycle(BUY_DELAY_CYCLE, tonumber(state.buyDelay) or 0.25, dir)
        end,
        value = function() return string.format("%.2fs", tonumber(state.buyDelay) or 0.25) end,
    },
}

refreshPanel = function()
    for key, button in pairs(state.buttons) do
        local on = state[key] == true
        button.BackgroundColor3 = on and Color3.fromRGB(38, 128, 72) or Color3.fromRGB(110, 42, 42)
        local mark = button:FindFirstChild("Mark")
        if mark then
            mark.Text = on and "ON" or "OFF"
        end
    end
    for _, row in ipairs(state.rows) do
        local valueLabel = row.frame:FindFirstChild("Value")
        if valueLabel and row.config.value then
            valueLabel.Text = row.config.value()
        end
    end
end

local function applyChange(save)
    refreshPanel()
    if save then
        saveConfig()
    end
end

function state.toggle(key)
    if type(state[key]) ~= "boolean" then
        return false
    end
    state[key] = not state[key]
    if key == "godmode" and not state.godmode then
        pcall(function()
            if localPlayer:GetAttribute("Shield") == true then
                localPlayer:SetAttribute("Shield", false)
            end
        end)
    end
    applyChange(true)
    return state[key]
end

function state.stepRow(key, dir)
    for _, config in ipairs(CONFIG_ROWS) do
        if config.key == key then
            config.step(dir or 1)
            applyChange(true)
            return true
        end
    end
    return false
end

local function buildPanel()
    local pg = localPlayer:FindFirstChild("PlayerGui")
    if not pg then
        return
    end
    local existing = pg:FindFirstChild("PurgatoryOP")
    if existing then
        existing:Destroy()
    end
    local gui = Instance.new("ScreenGui")
    gui.Name = "PurgatoryOP"
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 9999
    gui.IgnoreGuiInset = true
    gui.Parent = pg

    local frame = Instance.new("Frame")
    frame.Name = "Panel"
    frame.Size = UDim2.fromOffset(308, 584)
    frame.Position = UDim2.new(1, -320, 0, 96)
    frame.BackgroundColor3 = Color3.fromRGB(18, 20, 26)
    frame.BackgroundTransparency = 0.08
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Draggable = true
    frame.Parent = gui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 24)
    title.BackgroundColor3 = Color3.fromRGB(32, 36, 48)
    title.BorderSizePixel = 0
    title.Text = "PURGATORY OP"
    title.TextColor3 = Color3.fromRGB(255, 225, 120)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 14
    title.Parent = frame

    local status = Instance.new("TextLabel")
    status.Name = "Status"
    status.Position = UDim2.new(0, 0, 1, -64)
    status.Size = UDim2.new(1, 0, 0, 62)
    status.BackgroundTransparency = 1
    status.TextColor3 = Color3.fromRGB(170, 180, 200)
    status.Font = Enum.Font.Code
    status.TextSize = 11
    status.Text = ""
    status.Parent = frame

    local y = 30
    for _, item in ipairs(TOGGLES) do
        local button = Instance.new("TextButton")
        button.Name = item.key
        button.Size = UDim2.new(1, -16, 0, 26)
        button.Position = UDim2.fromOffset(8, y)
        button.BackgroundColor3 = Color3.fromRGB(110, 42, 42)
        button.BorderSizePixel = 0
        button.AutoButtonColor = true
        button.Font = Enum.Font.Gotham
        button.TextSize = 12
        button.TextColor3 = Color3.fromRGB(240, 240, 245)
        button.Text = item.label .. "  [" .. item.hotkey.Name .. "]"
        button.TextXAlignment = Enum.TextXAlignment.Left
        button.Parent = frame

        local mark = Instance.new("TextLabel")
        mark.Name = "Mark"
        mark.Size = UDim2.new(0, 44, 1, 0)
        mark.Position = UDim2.new(1, -48, 0, 0)
        mark.BackgroundTransparency = 1
        mark.Font = Enum.Font.GothamBold
        mark.TextSize = 11
        mark.TextColor3 = Color3.fromRGB(255, 255, 255)
        mark.Text = "ON"
        mark.Parent = button

        button.MouseButton1Click:Connect(function()
            state.toggle(item.key)
        end)

        state.buttons[item.key] = button
        y += 28
    end

    local sep = Instance.new("Frame")
    sep.Size = UDim2.new(1, -16, 0, 1)
    sep.Position = UDim2.fromOffset(8, y + 1)
    sep.BackgroundColor3 = Color3.fromRGB(60, 66, 82)
    sep.BorderSizePixel = 0
    sep.Parent = frame
    y += 6

    for _, config in ipairs(CONFIG_ROWS) do
        local row = Instance.new("Frame")
        row.Name = "cfg_" .. config.key
        row.Size = UDim2.new(1, -16, 0, 25)
        row.Position = UDim2.fromOffset(8, y)
        row.BackgroundColor3 = Color3.fromRGB(34, 38, 50)
        row.BorderSizePixel = 0
        row.Parent = frame

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(0, 104, 1, 0)
        label.Position = UDim2.fromOffset(8, 0)
        label.BackgroundTransparency = 1
        label.Font = Enum.Font.Gotham
        label.TextSize = 11
        label.TextColor3 = Color3.fromRGB(210, 216, 230)
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Text = config.label
        label.Parent = row

        local valueLabel = Instance.new("TextLabel")
        valueLabel.Name = "Value"
        valueLabel.Size = UDim2.new(0, 96, 1, 0)
        valueLabel.Position = UDim2.new(1, -150, 0, 0)
        valueLabel.BackgroundTransparency = 1
        valueLabel.Font = Enum.Font.GothamBold
        valueLabel.TextSize = 11
        valueLabel.TextColor3 = Color3.fromRGB(255, 225, 120)
        valueLabel.TextXAlignment = Enum.TextXAlignment.Center
        valueLabel.Text = ""
        valueLabel.Parent = row

        local function stepButton(text, posX, dir)
            local btn = Instance.new("TextButton")
            btn.Name = dir < 0 and "Dec" or "Inc"
            btn.Size = UDim2.fromOffset(26, 21)
            btn.Position = UDim2.new(1, posX, 0.5, -10)
            btn.BackgroundColor3 = Color3.fromRGB(56, 62, 80)
            btn.BorderSizePixel = 0
            btn.AutoButtonColor = true
            btn.Font = Enum.Font.GothamBold
            btn.TextSize = 13
            btn.TextColor3 = Color3.fromRGB(240, 240, 245)
            btn.Text = text
            btn.Parent = row
            btn.MouseButton1Click:Connect(function()
                state.stepRow(config.key, dir)
            end)
            return btn
        end

        stepButton("-", -52, -1)
        stepButton("+", -8, 1)

        state.rows[#state.rows + 1] = { config = config, frame = row }
        y += 27
    end

    y += 2
    local flagHeader = Instance.new("TextLabel")
    flagHeader.Size = UDim2.new(1, -16, 0, 16)
    flagHeader.Position = UDim2.fromOffset(10, y)
    flagHeader.BackgroundTransparency = 1
    flagHeader.Font = Enum.Font.GothamBold
    flagHeader.TextSize = 10
    flagHeader.TextColor3 = Color3.fromRGB(130, 140, 165)
    flagHeader.TextXAlignment = Enum.TextXAlignment.Left
    flagHeader.Text = "COMBAT FLAGS"
    flagHeader.Parent = frame
    y += 18

    for i, item in ipairs(FLAG_TOGGLES) do
        local col = (i - 1) % 2
        local rowIdx = math.floor((i - 1) / 2)
        local button = Instance.new("TextButton")
        button.Name = item.key
        button.Size = UDim2.new(0.5, -10, 0, 23)
        button.Position = UDim2.fromOffset(8 + col * 150, y + rowIdx * 25)
        button.BackgroundColor3 = Color3.fromRGB(110, 42, 42)
        button.BorderSizePixel = 0
        button.AutoButtonColor = true
        button.Font = Enum.Font.Gotham
        button.TextSize = 11
        button.TextColor3 = Color3.fromRGB(240, 240, 245)
        button.Text = item.label
        button.TextXAlignment = Enum.TextXAlignment.Left
        button.Parent = frame

        local mark = Instance.new("TextLabel")
        mark.Name = "Mark"
        mark.Size = UDim2.new(0, 34, 1, 0)
        mark.Position = UDim2.new(1, -36, 0, 0)
        mark.BackgroundTransparency = 1
        mark.Font = Enum.Font.GothamBold
        mark.TextSize = 10
        mark.TextColor3 = Color3.fromRGB(255, 255, 255)
        mark.Text = "ON"
        mark.Parent = button

        button.MouseButton1Click:Connect(function()
            state.toggle(item.key)
        end)

        state.buttons[item.key] = button
    end

    y = y + math.ceil(#FLAG_TOGGLES / 2) * 25 + 2
    local farmHeader = Instance.new("TextLabel")
    farmHeader.Name = "FarmHeader"
    farmHeader.Size = UDim2.new(1, -16, 0, 16)
    farmHeader.Position = UDim2.fromOffset(10, y)
    farmHeader.BackgroundTransparency = 1
    farmHeader.Font = Enum.Font.GothamBold
    farmHeader.TextSize = 10
    farmHeader.TextColor3 = Color3.fromRGB(130, 140, 165)
    farmHeader.TextXAlignment = Enum.TextXAlignment.Left
    farmHeader.Text = "AUTO FARM"
    farmHeader.Parent = frame
    y += 18

    for i, item in ipairs(FARM_TOGGLES) do
        local col = (i - 1) % 2
        local button = Instance.new("TextButton")
        button.Name = item.key
        button.Size = UDim2.new(0.5, -10, 0, 23)
        button.Position = UDim2.fromOffset(8 + col * 150, y)
        button.BackgroundColor3 = Color3.fromRGB(110, 42, 42)
        button.BorderSizePixel = 0
        button.AutoButtonColor = true
        button.Font = Enum.Font.Gotham
        button.TextSize = 11
        button.TextColor3 = Color3.fromRGB(240, 240, 245)
        button.Text = item.label
        button.TextXAlignment = Enum.TextXAlignment.Left
        button.Parent = frame

        local mark = Instance.new("TextLabel")
        mark.Name = "Mark"
        mark.Size = UDim2.new(0, 34, 1, 0)
        mark.Position = UDim2.new(1, -36, 0, 0)
        mark.BackgroundTransparency = 1
        mark.Font = Enum.Font.GothamBold
        mark.TextSize = 10
        mark.TextColor3 = Color3.fromRGB(255, 255, 255)
        mark.Text = "ON"
        mark.Parent = button

        button.MouseButton1Click:Connect(function()
            state.toggle(item.key)
        end)

        state.buttons[item.key] = button
    end

    y += 6
    local buyHeader = Instance.new("TextLabel")
    buyHeader.Name = "BuyHeader"
    buyHeader.Size = UDim2.new(1, -16, 0, 16)
    buyHeader.Position = UDim2.fromOffset(10, y)
    buyHeader.BackgroundTransparency = 1
    buyHeader.Font = Enum.Font.GothamBold
    buyHeader.TextSize = 10
    buyHeader.TextColor3 = Color3.fromRGB(130, 140, 165)
    buyHeader.TextXAlignment = Enum.TextXAlignment.Left
    buyHeader.Text = "AUTO BUY"
    buyHeader.Parent = frame
    y += 18

    for i, item in ipairs(BUY_TOGGLES) do
        local col = (i - 1) % 3
        local rowIdx = math.floor((i - 1) / 3)
        local button = Instance.new("TextButton")
        button.Name = item.key
        button.Size = UDim2.new(1 / 3, -9, 0, 23)
        button.Position = UDim2.fromOffset(8 + col * 98, y + rowIdx * 25)
        button.BackgroundColor3 = Color3.fromRGB(110, 42, 42)
        button.BorderSizePixel = 0
        button.AutoButtonColor = true
        button.Font = Enum.Font.Gotham
        button.TextSize = 10
        button.TextColor3 = Color3.fromRGB(240, 240, 245)
        button.Text = item.label
        button.Parent = frame

        local mark = Instance.new("TextLabel")
        mark.Name = "Mark"
        mark.Size = UDim2.new(0, 30, 1, 0)
        mark.Position = UDim2.new(1, -32, 0, 0)
        mark.BackgroundTransparency = 1
        mark.Font = Enum.Font.GothamBold
        mark.TextSize = 10
        mark.TextColor3 = Color3.fromRGB(255, 255, 255)
        mark.Text = "ON"
        mark.Parent = button

        button.MouseButton1Click:Connect(function()
            state.toggle(item.key)
        end)

        state.buttons[item.key] = button
    end

    y = y + math.ceil(#BUY_TOGGLES / 3) * 25 + 4
    frame.Size = UDim2.fromOffset(308, y + 70)

    local keyConn = UserInputService.InputBegan:Connect(function(input, processed)
        if processed then
            return
        end
        for _, item in ipairs(TOGGLES) do
            if input.KeyCode == item.hotkey then
                state.toggle(item.key)
                return
            end
        end
    end)
    table.insert(state.connections, keyConn)

    state.gui = gui
    refreshPanel()
end

-- =====================================================================
-- Main loops
-- =====================================================================
local function formatCoins(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    local out = s
    while true do
        local rep
        out, rep = out:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        if rep == 0 then
            break
        end
    end
    return out
end

local function updateStatusLabel()
    local status = state.gui and state.gui:FindFirstChild("Panel") and state.gui.Panel:FindFirstChild("Status")
    if not status then
        return
    end
    refreshBalance()
    local coinText = formatCoins(state.balance)
    if IS_INGAME then
        local humanoid = localPlayer.Character and localPlayer.Character:FindFirstChildOfClass("Humanoid")
        local hp = humanoid and math.floor(humanoid.Health) or 0
        local maxHp = humanoid and math.floor(humanoid.MaxHealth) or 0
        status.Text = ("Coins %s  HP %d/%d  Kills %s\nDmg %s  Atks %d  Ups %d\nRetries %d  Runs %d  Pts +%d"):format(
            coinText, hp, maxHp,
            tostring(localPlayer:GetAttribute("Kills") or 0),
            tostring(localPlayer:GetAttribute("Dmg") or 0),
            state.attacks, state.upgrades,
            state.retries, state.farmRuns, state.farmPoints
        )
    else
        status.Text = ("Coins %s (+%d)  Claims %d\nOwned %d/%d  Spent %s  Bought %d\nRuns %d  %s  AutoFarm %s  Claim %s\nAutoBuy %s  Last %s"):format(
            coinText,
            state.farmPoints, state.farmClaims,
            state.shopOwned, state.shopTotal, formatCoins(state.buySpent), state.buyCount,
            state.farmRuns, string.upper(state.farmMode),
            tostring(state.autofarm), tostring(state.autoClaim),
            state.autobuy and "ON" or "OFF",
            tostring(state.lastBuy or "-")
        )
    end
end

local function startLoops(sre, cre)
    installUpgradeHook(cre)

    local godConn = RunService.Heartbeat:Connect(function()
        if not state.running then
            return
        end
        if state.godmode then
            if localPlayer:GetAttribute("Shield") ~= true then
                localPlayer:SetAttribute("Shield", true)
            end
        end
    end)
    table.insert(state.connections, godConn)

    task.spawn(function()
        while state.running do
            if state.killaura or state.autofarm then
                pcall(attackEnemies, sre)
            end
            task.wait(tonumber(state.attackDelay) or 0.08)
        end
    end)

    task.spawn(function()
        while state.running do
            pcall(autoRetryTick, sre)
            task.wait(0.5)
        end
    end)

    task.spawn(function()
        while state.running do
            updateStatusLabel()
            task.wait(0.5)
        end
    end)
end

-- =====================================================================
-- Lobby Auto Farm: quest/reward claiming + run start
-- =====================================================================
local function claimQuests()
    local srf = ReplicatedStorage:FindFirstChild("SRF")
    local qf = srf and srf:FindFirstChild("LobbyQuestsServer")
    if not qf then
        return 0, false
    end
    local ok, view = pcall(function() return qf:InvokeServer() end)
    if not ok or type(view) ~= "table" then
        return 0, false
    end
    local total, any = 0, false
    for _, id in ipairs(view.Ids or {}) do
        local goal = QUEST_GOALS[id]
        local prog = (view.Progress and tonumber(view.Progress[id])) or 0
        local claimed = view.Claimed and view.Claimed[id] == true
        if goal and not claimed and prog >= goal then
            local ok2, newView, pts = pcall(function()
                return qf:InvokeServer("Claim", id, view.Day)
            end)
            if ok2 and type(newView) == "table" then
                view = newView
                total += tonumber(pts) or 0
                any = true
            end
            task.wait(0.25)
        end
    end
    return total, any
end

local function claimRewards()
    local srf = ReplicatedStorage:FindFirstChild("SRF")
    local rf = srf and srf:FindFirstChild("LobbyRewardsServer")
    if not rf then
        return 0, false
    end
    local ok, view = pcall(function() return rf:InvokeServer() end)
    if not ok or type(view) ~= "table" then
        return 0, false
    end
    local total, any = 0, false
    if view.LoginClaimed ~= true then
        local ok2, newView, pts = pcall(function()
            return rf:InvokeServer("LogIn", view.LoginIndex, view.Day)
        end)
        if ok2 and type(newView) == "table" then
            view = newView
            total += tonumber(pts) or 0
            any = true
        end
        task.wait(0.25)
    end
    local now = workspace:GetServerTimeNow()
    local elapsed = now - (tonumber(view.Started) or now)
    local claimed = view.Claimed or {}
    for i, item in ipairs(PLAYTIME_REWARDS) do
        if claimed[tostring(item.Minutes)] ~= true and elapsed >= item.Minutes * 60 then
            local ok2, newView, pts = pcall(function()
                return rf:InvokeServer("Playtime", i, view.Day)
            end)
            if ok2 and type(newView) == "table" then
                view = newView
                claimed = view.Claimed or claimed
                total += tonumber(pts) or 0
                any = true
            end
            task.wait(0.25)
        end
    end
    return total, any
end

-- =====================================================================
-- Lobby Auto Buy
-- =====================================================================
-- Remote signatures, verified live against the lobby client (2027-01-01):
--   Swords      SRE.UpdSwordsServer:FireServer("Buy", itemName)        12,500
--   Effects     SRE.UpdEffectsServer:FireServer("Buy", itemName)       25,000
--   Emotes      SRE.BuyEmoteServer:FireServer(itemName)                20,000
--   Animations  SRE.UpdAnimsServer:FireServer("Buy", itemName)         75,000
--   Contracts   SRE.ContractsServer:FireServer("Buy", camelName)       40,000
--   Mastery     SRE.UpgradeNodesServer:FireServer("BuyMastery", key, active, revision)
-- Ownership is read straight off the lobby shop UI: grid items lose their
-- "Shade" frame when owned, contract buttons carry an "Owned" attribute,
-- and mastery ranks live in the JSON UpgradeNodes player attribute.
local shopTablesCache = nil

local function getShopTables()
    if shopTablesCache ~= nil then
        return shopTablesCache or nil
    end
    shopTablesCache = false
    local shared = ReplicatedStorage:FindFirstChild("SharedModules")
    local tables = shared and shared:FindFirstChild("Tables")
    if not tables then
        return nil
    end
    local okConfig, config = pcall(function()
        return require(tables.LobbyEconomyConfig)
    end)
    local okMastery, mastery = pcall(function()
        return require(tables.Mastery)
    end)
    if okConfig and okMastery and type(config) == "table" and type(mastery) == "table" then
        shopTablesCache = { prices = config.Prices, mastery = mastery }
    end
    return shopTablesCache or nil
end

local function getShopFrames()
    local pg = localPlayer:FindFirstChild("PlayerGui")
    local mg = pg and pg:FindFirstChild("MainGui")
    local menu = mg and mg:FindFirstChild("Menu")
    return menu and menu:FindFirstChild("Frames")
end

local function readGridOwned(container)
    local owned = {}
    if not container then
        return owned
    end
    local clip = container:FindFirstChild("ScrollClipper")
    local sf = clip and clip:FindFirstChild("ScrollingFrame")
    if not sf then
        return owned
    end
    for _, item in ipairs(sf:GetChildren()) do
        if item:IsA("GuiObject") and item.Name ~= "Template" and item:FindFirstChild("Btn") then
            owned[item.Name] = item:FindFirstChild("Shade") == nil
        end
    end
    return owned
end

local function readContractButtons(frames)
    local list = {}
    local contracts = frames and frames:FindFirstChild("Contracts")
    local main = contracts and contracts:FindFirstChild("MainFolder")
    local grid = main and main:FindFirstChild("Contracts")
    if not grid then
        return list
    end
    local seen = {}
    for _, button in ipairs(grid:GetChildren()) do
        if button.Name ~= "Empty" and not seen[button.Name] then
            seen[button.Name] = true
            list[#list + 1] = {
                name = button.Name,
                camel = string.lower(button.Name:sub(1, 1)) .. button.Name:sub(2),
                owned = button:GetAttribute("Owned") == true,
            }
        end
    end
    return list
end

local function readMasteryState()
    local raw = localPlayer:GetAttribute("UpgradeNodes")
    if type(raw) ~= "string" then
        return nil
    end
    local ok, decoded = pcall(function()
        return game:GetService("HttpService"):JSONDecode(raw)
    end)
    if ok and type(decoded) == "table" then
        return decoded
    end
    return nil
end

local function collectBuyCandidates(sre, frames, tables)
    local list = {}
    local prices = tables.prices

    local function add(cat, id, label, price, fire)
        list[#list + 1] = { cat = cat, id = id, label = label, price = price, fire = fire }
    end

    local cosmetic = frames:FindFirstChild("Cosmetics")
    local cosFrames = cosmetic and cosmetic:FindFirstChild("Frames")

    if state.buySwords and prices.Sword and cosFrames then
        for name, isOwned in pairs(readGridOwned(cosFrames:FindFirstChild("Swords"))) do
            if not isOwned then
                add("swords", "sword:" .. name, name, prices.Sword, function()
                    sre.UpdSwordsServer:FireServer("Buy", name)
                end)
            end
        end
    end
    if state.buyEffects and prices.Effect and cosFrames then
        for name, isOwned in pairs(readGridOwned(cosFrames:FindFirstChild("Effects"))) do
            if not isOwned then
                add("effects", "effect:" .. name, name, prices.Effect, function()
                    sre.UpdEffectsServer:FireServer("Buy", name)
                end)
            end
        end
    end
    if state.buyAnims and prices.Animation and cosFrames then
        for name, isOwned in pairs(readGridOwned(cosFrames:FindFirstChild("Animations"))) do
            if not isOwned then
                add("anims", "anim:" .. name, name, prices.Animation, function()
                    sre.UpdAnimsServer:FireServer("Buy", name)
                end)
            end
        end
    end
    if state.buyEmotes and prices.Emote then
        for name, isOwned in pairs(readGridOwned(frames:FindFirstChild("Emotes"))) do
            if not isOwned then
                add("emotes", "emote:" .. name, name, prices.Emote, function()
                    sre.BuyEmoteServer:FireServer(name)
                end)
            end
        end
    end
    if state.buyContracts and prices.Contract then
        for _, contract in ipairs(readContractButtons(frames)) do
            if not contract.owned then
                local fillerName = contract.camel
                add("contracts", "contract:" .. fillerName, contract.name, prices.Contract, function()
                    sre.ContractsServer:FireServer("Buy", fillerName)
                end)
            end
        end
    end
    if state.buyMastery and tables.mastery then
        local mstate = readMasteryState()
        if mstate then
            for _, key in ipairs(tables.mastery.Order) do
                local price = tables.mastery.price(mstate, key)
                if price then
                    local mkey = key
                    add("mastery", "mastery:" .. mkey, mkey, price, function()
                        local fresh = readMasteryState()
                        if not fresh then
                            return false
                        end
                        sre.UpgradeNodesServer:FireServer("BuyMastery", mkey, fresh.active, fresh.revision or 0)
                    end)
                end
            end
        end
    end

    table.sort(list, function(a, b)
        if a.price == b.price then
            return a.id < b.id
        end
        return a.price < b.price
    end)
    return list
end

local buyTracker = {
    pendingId = nil,
    pendingLabel = nil,
    pendingPrice = 0,
    pendingAt = 0,
    pendingBalance = 0,
    strikes = {},
    blockedUntil = {},
}

local function autoBuyTick(sre)
    local frames = getShopFrames()
    local tables = getShopTables()
    if not frames or not tables then
        return
    end
    local balance = tonumber(localPlayer:GetAttribute("Points"))
    if not balance then
        return
    end
    local now = os.clock()

    if buyTracker.pendingId then
        local id = buyTracker.pendingId
        if balance < buyTracker.pendingBalance then
            local spent = buyTracker.pendingBalance - balance
            state.buyCount += 1
            state.buySpent += spent
            state.lastBuy = buyTracker.pendingLabel
            buyTracker.strikes[id] = nil
            buyTracker.pendingId = nil
            logLine("bought " .. tostring(buyTracker.pendingLabel) .. " for " .. tostring(spent))
            saveConfig()
        elseif now - buyTracker.pendingAt > 1.5 then
            local strikes = (buyTracker.strikes[id] or 0) + 1
            buyTracker.strikes[id] = strikes
            if strikes >= 2 then
                buyTracker.blockedUntil[id] = now + 60
                logLine("buy rejected, cooling down: " .. id)
            end
            buyTracker.pendingId = nil
        else
            return
        end
    end

    if not state.autobuy then
        return
    end
    local candidates = collectBuyCandidates(sre, frames, tables)
    local pick
    for _, candidate in ipairs(candidates) do
        if candidate.price <= balance
            and (buyTracker.blockedUntil[candidate.id] or 0) <= now
        then
            pick = candidate
            break
        end
    end
    if not pick then
        return
    end
    local ok = pcall(pick.fire)
    if ok then
        buyTracker.pendingId = pick.id
        buyTracker.pendingLabel = pick.label
        buyTracker.pendingPrice = pick.price
        buyTracker.pendingAt = now
        buyTracker.pendingBalance = balance
    end
end

local function refreshShopSummary()
    local frames = getShopFrames()
    if not frames then
        return
    end
    local owned, total = 0, 0
    local cosmetic = frames:FindFirstChild("Cosmetics")
    local cosFrames = cosmetic and cosmetic:FindFirstChild("Frames")
    for _, name in ipairs({ "Swords", "Effects", "Animations" }) do
        local container = cosFrames and cosFrames:FindFirstChild(name)
        for _, isOwned in pairs(readGridOwned(container)) do
            total += 1
            if isOwned then
                owned += 1
            end
        end
    end
    for _, isOwned in pairs(readGridOwned(frames:FindFirstChild("Emotes"))) do
        total += 1
        if isOwned then
            owned += 1
        end
    end
    for _, contract in ipairs(readContractButtons(frames)) do
        total += 1
        if contract.owned then
            owned += 1
        end
    end
    local tables = getShopTables()
    local mstate = readMasteryState()
    if tables and tables.mastery and mstate then
        for _, key in ipairs(tables.mastery.Order) do
            local maxRank = #tables.mastery.Entries[key].Prices
            total += maxRank
            owned += math.clamp(math.floor(tonumber(tables.mastery.rank(mstate, key)) or 0), 0, maxRank)
        end
    end
    if owned ~= state.shopOwned or total ~= state.shopTotal then
        state.shopOwned = owned
        state.shopTotal = total
        saveConfig()
    end
end

local function startLobby(sre, cre)
    local lastPoints = refreshBalance()
    local function trackPoints()
        local now = refreshBalance()
        if now == nil then
            return
        end
        if lastPoints ~= nil and now > lastPoints then
            state.farmPoints += (now - lastPoints)
            saveConfig()
        end
        lastPoints = now
    end
    table.insert(state.connections, localPlayer:GetAttributeChangedSignal("Points"):Connect(trackPoints))
    trackPoints()

    local nextClaimAt = os.clock() + 2
    local nextStartAt = os.clock() + 12
    local armAt = nil
    local pendingStartAt = nil

    task.spawn(function()
        while state.running do
            local now = os.clock()
            if state.autoClaim and now >= nextClaimAt then
                nextClaimAt = now + 20
                local ok, gained, any = pcall(function()
                    local g1, a1 = claimQuests()
                    local g2, a2 = claimRewards()
                    return g1 + g2, a1 or a2
                end)
                if ok and any then
                    state.farmClaims += 1
                    saveConfig()
                    logLine("claimed " .. tostring(gained) .. " points")
                end
            end

            if state.autofarm then
                armAt = armAt or now
            else
                armAt = nil
                pendingStartAt = nil
            end

            -- Two-phase start: arm + save the run counter first, let the
            -- executor flush purgatory_op.json (~6s), then fire TpGame.
            if state.autofarm and not pendingStartAt and now >= nextStartAt and now >= armAt + 10 then
                pendingStartAt = now + 8
                state.farmRuns += 1
                saveConfig()
                logLine("arming run " .. tostring(state.farmMode))
            end
            if pendingStartAt and state.autofarm and now >= pendingStartAt then
                pendingStartAt = nil
                nextStartAt = now + 40
                local modeArg = state.farmMode == "gauntlet" and "Gauntlet" or "Classic"
                local ok = pcall(function()
                    sre.TpGame:FireServer(modeArg, {
                        hell = state.farmHell == true,
                        corruption = state.farmCorruption == true,
                    })
                end)
                if ok then
                    logLine("start run " .. modeArg)
                end
            end
            task.wait(1)
        end
    end)

    task.spawn(function()
        while state.running do
            updateStatusLabel()
            task.wait(0.5)
        end
    end)

    task.spawn(function()
        while state.running do
            pcall(refreshShopSummary)
            task.wait(2)
        end
    end)

    task.spawn(function()
        while state.running do
            if state.autobuy or buyTracker.pendingId then
                pcall(autoBuyTick, sre)
            end
            task.wait(math.max(0.05, tonumber(state.buyDelay) or 0.25))
        end
    end)
end

function state.set(key, value)
    local setter = SETTERS[key]
    if not setter then
        return false
    end
    setter(value)
    if key == "godmode" and not state.godmode then
        pcall(function()
            if localPlayer:GetAttribute("Shield") == true then
                localPlayer:SetAttribute("Shield", false)
            end
        end)
    end
    applyChange(true)
    return true
end

function state.status()
    return ("place=%s coins=%d autofarm=%s autoClaim=%s autobuy=%s buyDelay=%.2f buyCats=S:%s E:%s M:%s A:%s C:%s K:%s buyCount=%d buySpent=%d owned=%d/%d lastBuy=%s farmMode=%s hell=%s corruption=%s farmRuns=%d farmPoints=%d claims=%d | godmode=%s killaura=%s mode=%s mult=x%d radius=%s delay=%.3f maxtargets=%s priority=%s flags=R:%s C:%s B:%s D:%s attacks=%d upgrades=%d retries=%d last=%s"):format(
        IS_LOBBY and "lobby" or "ingame",
        math.floor(tonumber(state.balance) or 0),
        tostring(state.autofarm), tostring(state.autoClaim),
        tostring(state.autobuy), tonumber(state.buyDelay) or 0.25,
        tostring(state.buySwords), tostring(state.buyEffects), tostring(state.buyEmotes),
        tostring(state.buyAnims), tostring(state.buyContracts), tostring(state.buyMastery),
        state.buyCount, state.buySpent, state.shopOwned, state.shopTotal,
        tostring(state.lastBuy),
        tostring(state.farmMode),
        tostring(state.farmHell), tostring(state.farmCorruption),
        state.farmRuns, state.farmPoints, state.farmClaims,
        tostring(state.godmode), tostring(state.killaura), tostring(state.attackMode),
        math.floor(tonumber(state.damageMultiplier) or 1),
        (tonumber(state.killRadius) or 0) == 0 and "INF" or tostring(state.killRadius),
        tonumber(state.attackDelay) or 0.08,
        (tonumber(state.maxTargets) or 0) == 0 and "ALL" or tostring(state.maxTargets),
        tostring(state.targetPriority),
        tostring(state.useRiposte), tostring(state.useCyclone),
        tostring(state.useBackstab), tostring(state.useDismantle),
        state.attacks, state.upgrades, state.retries,
        tostring(state.lastUpgrade)
    )
end

function state.unload()
    state.running = false
    for _, conn in ipairs(state.connections) do
        pcall(function() conn:Disconnect() end)
    end
    state.connections = {}
    if state.gui then
        pcall(function() state.gui:Destroy() end)
    end
    state.gui = nil
    if env.PURGATORY_OP == state then
        env.PURGATORY_OP = nil
    end
end

loadConfig()
env.PURGATORY_OP = state

task.spawn(function()
    local sre = ReplicatedStorage:WaitForChild("SRE", 20)
    if not sre or not state.running then
        return
    end
    local cre = ReplicatedStorage:WaitForChild("CRE", 10)
    pcall(buildPanel)
    if IS_INGAME then
        startLoops(sre, cre)
    else
        startLobby(sre, cre)
    end
    if type(warn) == "function" then
        warn("[purgatory-op] active - " .. state.status())
    end
end)
