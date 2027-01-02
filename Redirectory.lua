-- Redirectory.lua — universal per-game script loader for rbxscripts
-- Drop this ONE file into Xeno auto-execute. It detects the current game
-- (PlaceId / GameId) and runs the matching scripts straight from the repo.
--
-- Repo: https://github.com/KevinAwesomeCoding/rbxscripts
-- Layout:
--   Redirectory.lua                              <- this loader (only autoexec file needed)
--   scripts/<game>/<script>.luau                 <- per-game scripts (each self-gates too)
--
-- Runtime config (set before/after, read live on each load):
--   getgenv().RedirectoryConfig.disabled = { trivia_auto = true }   -- skip a script by name
--   getgenv().RedirectoryConfig.force = { "trivia_solver" }         -- extra names to force-load for this place/GameId
--   getgenv().Redirectory.reload(name)                              -- re-fetch + re-run one script
--   getgenv().Redirectory.loadFor(placeId)                          -- load for another id manually
--   getgenv().Redirectory.cacheClear()                              -- drop local cache files

local BRANCH = "main"
local RAW_BASE = "https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/" .. BRANCH .. "/"
local CACHE_DIR = "rbxscripts_cache"

-- =====================================================================
-- Executor shims (Xeno / Auto Excite / generic Luau)
-- =====================================================================
local function genv()
    if type(getgenv) == "function" then
        local ok, e = pcall(getgenv)
        if ok and e then return e end
    end
    if type(getfenv) == "function" then
        local ok, e = pcall(getfenv, 0)
        if ok and e then return e end
    end
    return _G
end
local G = genv()

local function can_fs()
    return type(isfile) == "function"
        and type(readfile) == "function"
        and type(writefile) == "function"
end

local function cache_path(repo_path)
    return CACHE_DIR .. "/" .. repo_path:gsub("/", "__")
end

local function usable_body(body)
    if type(body) ~= "string" or #body == 0 then return false end
    local head = body:sub(1, 64):lower()
    if head:match("^%s*404") or head:match("^%s*<!doctype") or head:match("^%s*<html") then
        return false
    end
    return true
end

local function http_get(url)
    if type(game.HttpGet) == "function" then
        local ok, body = pcall(function() return game:HttpGet(url) end)
        if ok and usable_body(body) then return body end
    end
    local req = nil
    if type(request) == "function" then
        req = request
    elseif type(http_request) == "function" then
        req = http_request
    elseif type(syn) == "table" and type(syn.request) == "function" then
        req = function(t) return syn.request(t) end
    end
    if req then
        local ok, res = pcall(req, { Url = url, Method = "GET" })
        if ok and type(res) == "table" then
            local status = res.StatusCode or res.status or res.Status
            local ok_status = status == nil or (tonumber(status) or 0) >= 200 and (tonumber(status) or 0) < 300
            if ok_status then
                local body = res.Body or res.body
                if usable_body(body) then return body end
            end
        end
    end
    return nil
end

-- =====================================================================
-- Universal keepalive — anti-AFK + auto-reconnect for every script load.
-- Installed the moment any registered script executes. Survives teleports
-- via queue_on_teleport when the executor supports it.
-- =====================================================================
local Keepalive = {
    active = false,
    placeId = game.PlaceId,
    jobId = game.JobId,
    gameId = game.GameId,
    interval = 60,
    pulses = 0,
    ticks = 0,
    lastPulse = 0,
    idledHooks = 0,
    lastBeat = os.clock(),
    staleLimit = 30,
    reconnectCooldown = 8,
    backoff = 8,
    reconnectAttempts = 0,
    reconnecting = false,
    retryScheduled = false,
    lastTeleportFail = nil,
    teleportPending = false,
    teleportMode = "instance", -- next reconnect: same-server instance, then new server
    lastTeleportMode = nil,
    idledConn = nil,
    pendingReset = false,
    lastReason = nil,
    pulseSource = "none",
    vu = nil,
    buttonClicks = 0,
    connections = {},
}

local function keepalive_fn(name)
    local f = G[name]
    if type(f) == "function" then return f end
    local ok, f2 = pcall(function() return _G[name] end)
    if ok and type(f2) == "function" then return f2 end
    return nil
end

local function keepalive_vu()
    if Keepalive.vu then return Keepalive.vu end
    local ok, vu = pcall(function() return game:GetService("VirtualUser") end)
    if ok and vu then
        Keepalive.vu = vu
        return vu
    end
    return nil
end

-- Real input injection beats every other anti-AFK trick: VirtualUser events
-- are indistinguishable from the player pressing a button to Roblox's idle
-- detector (works even if the game ignores synthetic key events).
local function keepalive_pulse()
    if not Keepalive.active then return end
    Keepalive.pulses = Keepalive.pulses + 1
    Keepalive.lastPulse = os.clock()
    local done = false
    local vu = keepalive_vu()
    if vu then
        pcall(function() vu:CaptureController() end)
        pcall(function() vu:ClickButton2(Vector2.new(0, 0)) end)
        Keepalive.pulseSource = "virtualuser"
        done = true
    end
    local mmr = keepalive_fn("mousemoverel")
    if mmr then
        pcall(mmr, 1, 0)
        pcall(mmr, -1, 0)
        done = true
    end
    local kp, kr = keepalive_fn("keypress"), keepalive_fn("keyrelease")
    if kp and kr then
        pcall(function()
            kp(0x20)
            task.wait(0.05)
            kr(0x20)
        end)
        done = true
    end
    if not done then Keepalive.pulseSource = "none" end
end

local function keepalive_bootstrap_code()
    local url = RAW_BASE .. "Redirectory.lua"
    return ([[
local url = %q
local env = type(getgenv) == "function" and getgenv() or _G
if type(env.Redirectory) == "table" then
    env.Redirectory.loaded = {}
end
local body
local ok, got = pcall(function() return game:HttpGet(url) end)
if ok and type(got) == "string" and #got > 0
    and not got:lower():match("^%%s*404") and not got:lower():match("^%%s*<!doctype") then
    body = got
end
if not body and type(isfile) == "function" and type(readfile) == "function" then
    for _, path in ipairs({ "rbxscripts_cache/rbxscripts_bundle.lua", "rbxscripts_cache/Redirectory.lua" }) do
        local okc, c = pcall(function()
            if isfile(path) then return readfile(path) end
        end)
        if okc and type(c) == "string" and #c > 0 then
            body = c
            break
        end
    end
end
if body then
    local chunk = loadstring(body)
    if chunk then pcall(chunk) end
end
]]):format(url)
end

local function keepalive_queue_on_teleport()
    local q = keepalive_fn("queue_on_teleport")
    if not q then return false end
    pcall(q, keepalive_bootstrap_code())
    return true
end

-- Roblox's own disconnect screen has a Reconnect button. Firing its click
-- connections (getconnections) is the most reliable rejoin path because
-- TeleportService can be flaky while the connection is dead.
local function keepalive_find_reconnect_button()
    local ok, coreGui = pcall(function() return game:GetService("CoreGui") end)
    if not ok or not coreGui then return nil end
    for _, d in ipairs(coreGui:GetDescendants()) do
        if d:IsA("TextButton") then
            local t = tostring(d.Text):lower()
            if t:find("reconnect", 1, true) or t:find("rejoin", 1, true) or t:find("retry", 1, true) then
                local cur = d
                local visible = true
                while cur and cur ~= coreGui do
                    if cur:IsA("GuiObject") and cur.Visible == false then visible = false break end
                    if cur:IsA("ScreenGui") and cur.Enabled == false then visible = false break end
                    cur = cur.Parent
                end
                if visible then return d end
            end
        end
    end
    return nil
end

local function keepalive_try_reconnect_button()
    local btn = keepalive_find_reconnect_button()
    if not btn then return false end
    local gc = keepalive_fn("getconnections")
    if not gc then return false end
    local ok, conns = pcall(gc, btn.MouseButton1Click)
    if not ok or type(conns) ~= "table" then return false end
    local fired = false
    for _, c in ipairs(conns) do
        local fok = pcall(function()
            if type(c.Fire) == "function" then c:Fire() else c.Function(btn) end
        end)
        if fok then
            fired = true
            Keepalive.buttonClicks = Keepalive.buttonClicks + 1
        end
    end
    return fired
end

local function keepalive_rejoin(reason)
    local now = os.clock()
    if Keepalive.reconnecting then return false end
    if now - (Keepalive.lastAttempt or 0) < Keepalive.backoff then return false end

    local Players = game:GetService("Players")
    local TeleportService = game:GetService("TeleportService")
    local lp = Players.LocalPlayer
    if not lp then
        -- wait a moment in case LocalPlayer is briefly nil during a join
        task.delay(2, function()
            local p = Players.LocalPlayer
            if p and Keepalive.active and not Keepalive.reconnecting then
                keepalive_rejoin(reason)
            end
        end)
        return false
    end

    Keepalive.lastAttempt = now
    Keepalive.reconnectAttempts = Keepalive.reconnectAttempts + 1
    Keepalive.reconnecting = true
    Keepalive.lastReason = reason
    Keepalive.backoff = math.min(60, 8 * (2 ^ math.min(Keepalive.reconnectAttempts - 1, 3)))
    warn(("[Redirectory] keepalive reconnect #%d (%s) -> place %s job %s"):format(
        Keepalive.reconnectAttempts, tostring(reason),
        tostring(Keepalive.placeId), tostring(Keepalive.jobId)
    ))
    keepalive_queue_on_teleport()

    -- First choice: press Roblox's own Reconnect button if the prompt is up.
    local clicked = false
    pcall(function() clicked = keepalive_try_reconnect_button() end)

    if not clicked then
        Keepalive.teleportPending = true
        task.spawn(function()
            local ok = false
            local usePlace = Keepalive.teleportMode == "place"
                or not Keepalive.jobId or #Keepalive.jobId == 0
            if not usePlace then
                ok = pcall(function()
                    TeleportService:TeleportToPlaceInstance(Keepalive.placeId, Keepalive.jobId, lp)
                end)
                Keepalive.lastTeleportMode = ok and "instance" or nil
            end
            if not ok then
                ok = pcall(function()
                    TeleportService:Teleport(Keepalive.placeId, lp)
                end)
                if ok then Keepalive.lastTeleportMode = "place" end
            end
            if not ok then
                Keepalive.teleportPending = false
                Keepalive.reconnecting = false
                Keepalive.lastAttempt = 0
                warn("[Redirectory] keepalive reconnect teleport call failed; will retry")
            end
        end)
        -- If the teleport neither lands nor reports failure, release the flag.
        task.delay(15, function()
            if Keepalive.teleportPending then Keepalive.teleportPending = false end
        end)
    end

    -- If the teleport never lands, allow another attempt after a grace period.
    task.delay(10, function()
        Keepalive.reconnecting = false
    end)
    return true
end

local function keepalive_scan_error_ui()
    local ok, coreGui = pcall(function() return game:GetService("CoreGui") end)
    if not ok or not coreGui then return false end

    local function is_visible(inst)
        local cur = inst
        while cur and cur ~= coreGui do
            if cur:IsA("GuiObject") and cur.Visible == false then return false end
            if cur:IsA("ScreenGui") and cur.Enabled == false then return false end
            cur = cur.Parent
        end
        return true
    end

    local function text_matches(text)
        if type(text) ~= "string" then return false end
        local t = text:lower()
        if t:find("connection error", 1, true) then return true end
        if t:find("connection lost", 1, true) then return true end
        if t:find("lost connection", 1, true) then return true end
        if t:find("connection to the game", 1, true) then return true end
        if t:find("check your internet", 1, true) then return true end
        if t:find("unable to connect", 1, true) then return true end
        if t:find("you have been disconnected", 1, true) then return true end
        if t:find("you were disconnected", 1, true) then return true end
        if t:find("disconnected from", 1, true) then return true end
        if t:find("server is shutting down", 1, true) then return true end
        if t:find("server is closing", 1, true) then return true end
        return false
    end

    local function name_matches(name)
        local n = tostring(name):lower()
        if n:find("connectionerror", 1, true) then return true end
        if n:find("lostconnection", 1, true) then return true end
        if n:find("connectionlost", 1, true) then return true end
        if n:find("disconnectedprompt", 1, true) then return true end
        if n:find("reconnectprompt", 1, true) then return true end
        -- NOTE: never match the generic "ErrorPrompt" frame. Roblox reuses
        -- RobloxPromptGui.promptOverlay.ErrorPrompt for benign prompts like
        -- "Teleport Failed (Error Code: 773)", which would false-trigger
        -- reconnect loops. Disconnect detection is text-based below.
        return false
    end

    local function scan(instance, depth)
        if depth > 8 then return false end
        for _, child in ipairs(instance:GetChildren()) do
                        if is_visible(child) then

                -- Only visible GUI elements can be a disconnect prompt. A
                -- ModuleScript/Folder that happens to be named "ErrorPrompt"
                -- (CoreGui.RobloxGui.Modules.ErrorPrompt) must never match.
                if (child:IsA("GuiObject") or child:IsA("ScreenGui")) and name_matches(child.Name) then
                    return true
                end
                if child:IsA("TextLabel") or child:IsA("TextButton") then
                    if text_matches(child.Text) then return true end
                    if child:IsA("TextButton") then
                        local bt = tostring(child.Text):lower()
                        if bt:find("reconnect", 1, true) or bt:find("rejoin", 1, true) then return true end
                    end
                end
            end
            if child:IsA("GuiObject") or child:IsA("ScreenGui") or child:IsA("Folder") then
                if scan(child, depth + 1) then return true end
            end
        end
        return false
    end

    return scan(coreGui, 0)
end

local function keepalive_install()
    if Keepalive.active then return true end
    Keepalive.active = true

    -- Cache a copy of this loader so the queued rejoin bootstrap still works offline.
    if can_fs() then
        pcall(function()
            if type(makefolder) == "function" then pcall(makefolder, CACHE_DIR) end
            local cache_file = CACHE_DIR .. "/Redirectory.lua"
            if SELF_URL then cache_file = CACHE_DIR .. "/rbxscripts_bundle.lua" end
            if not isfile(cache_file) then
                local body = http_get(SELF_URL or (RAW_BASE .. "Redirectory.lua"))
                if usable_body(body) then writefile(cache_file, body) end
            end
        end)
    end

    local Players = game:GetService("Players")
    local RunService = game:GetService("RunService")
    local TeleportService = game:GetService("TeleportService")
    local lp = Players.LocalPlayer

    local function track(conn)
        if conn then table.insert(Keepalive.connections, conn) end
        return conn
    end

    -- Anti-AFK: hook Idled and also pulse on an interval as a fallback.
    -- LocalPlayer can be nil when autoexec runs very early on a join/rejoin,
    -- so poll until it exists instead of giving up on the Idled hook.
    local function hookIdled()
        if Keepalive.idledConn ~= nil then return true end
        local p = Players.LocalPlayer
        if not p then return false end
        pcall(function()
            Keepalive.idledConn = track(p.Idled:Connect(function()
                Keepalive.idledHooks = Keepalive.idledHooks + 1
                keepalive_pulse()
            end))
        end)
        if Keepalive.idledConn ~= nil then
            Keepalive.idledHooks = math.max(Keepalive.idledHooks, 1)
        end
        return Keepalive.idledConn ~= nil
    end
    hookIdled()
    if Keepalive.idledConn == nil then
        task.spawn(function()
            while Keepalive.active and Keepalive.idledConn == nil do
                task.wait(0.5)
                hookIdled()
            end
        end)
    end

    -- Teleport failures (including rejoin attempts) retry automatically, but
    -- only one retry is scheduled at a time and the backoff clock is kept -
    -- otherwise a persistently failing teleport turns into a retry storm.
    pcall(function()
        track(TeleportService.TeleportInitFailed:Connect(function(player, result, err, placeId)
            if player ~= Players.LocalPlayer then return end
            Keepalive.lastTeleportFail = os.clock()
            if not Keepalive.teleportPending then
                -- A teleport started by the game itself failed (lobby/game
                -- transitions). That is not our reconnect attempt: never
                -- schedule a rejoin for it.
                warn(("[Redirectory] game teleport failed (%s: %s) - ignored"):format(
                    tostring(result), tostring(err)
                ))
                return
            end
            Keepalive.teleportPending = false
            warn(("[Redirectory] keepalive teleport failed (%s: %s)"):format(
                tostring(result), tostring(err)
            ))
            Keepalive.lastAttempt = os.clock()
            Keepalive.reconnecting = false
            -- Rotate fallback: same-server instance -> new server -> repeat.
            if Keepalive.lastTeleportMode == "instance" then
                Keepalive.teleportMode = "place"
            else
                Keepalive.teleportMode = "instance"
            end
            if Keepalive.retryScheduled then return end
            Keepalive.retryScheduled = true
            task.delay(Keepalive.backoff, function()
                Keepalive.retryScheduled = false
                if Keepalive.active then keepalive_rejoin("teleport retry") end
            end)
        end))
    end)

    Keepalive.installedAt = os.clock()
    Keepalive.lastBeat = os.clock()

    -- Arm the loader on ANY teleport/rejoin (game-driven or ours), not only on
    -- a keepalive reconnect. If the executor re-runs queued code on the new
    -- server, everything comes back even if autoexec misses the join.
    keepalive_queue_on_teleport()

    -- Heartbeat health is tracked here (runs whenever the engine ticks);
    -- the watchdog thread below compares against os.clock() so a stalled /
    -- frozen game loop is actually detectable.
    pcall(function()
        track(RunService.Heartbeat:Connect(function()
            if not Keepalive.active then return end
            Keepalive.lastBeat = os.clock()
            Keepalive.ticks = Keepalive.ticks + 1
        end))
    end)

    -- Independent anti-AFK pulse loop + disconnect watchdog. Runs on real
    -- wall time so it works even when the game loop stalls.
    task.spawn(function()
        -- Give the game a few seconds to stabilize, then start pulsing.
        task.wait(5)
        local nextPulse = os.clock()
        local nextScan = os.clock() + 2
        while Keepalive.active do
            local now = os.clock()
            -- Same VM across a teleport: keep the tracked place/job current.
            if game.PlaceId ~= Keepalive.placeId or game.JobId ~= Keepalive.jobId then
                Keepalive.placeId = game.PlaceId
                Keepalive.jobId = game.JobId
                Keepalive.gameId = game.GameId
                Keepalive.reconnecting = false
                Keepalive.teleportPending = false
                Keepalive.retryScheduled = false
                nextScan = now + 3
            end
            if now >= nextPulse then
                nextPulse = now + Keepalive.interval
                keepalive_pulse()
            end
            if now >= nextScan then
                nextScan = now + 2
                if not Keepalive.reconnecting and not Keepalive.teleportPending then
                    local okScan, hit = pcall(keepalive_scan_error_ui)
                    if okScan and hit then
                        keepalive_rejoin("disconnect error UI")
                    end
                end
            end
            local age = now - Keepalive.lastBeat
            if age > Keepalive.staleLimit and not Keepalive.reconnecting and not Keepalive.teleportPending then
                local loadedOk = true
                pcall(function() loadedOk = game:IsLoaded() end)
                if loadedOk and Players.LocalPlayer ~= nil then
                    keepalive_rejoin(("heartbeat stalled %.0fs"):format(age))
                end
            end
            task.wait(0.5)
        end
    end)

    return true
end

function Keepalive.status()
    return ("active=%s place=%s job=%s pulses=%d src=%s idledHooks=%d reconnectAttempts=%d reconnecting=%s teleportPending=%s lastReason=%s backoff=%s"):format(
        tostring(Keepalive.active), tostring(Keepalive.placeId), tostring(Keepalive.jobId),
        Keepalive.pulses, tostring(Keepalive.pulseSource), Keepalive.idledHooks,
        Keepalive.reconnectAttempts, tostring(Keepalive.reconnecting), tostring(Keepalive.teleportPending),
        tostring(Keepalive.lastReason), tostring(Keepalive.backoff)
    )
end

function Keepalive.rejoin(reason)
    return keepalive_rejoin(reason or "manual")
end

function Keepalive.pulse()
    keepalive_pulse()
end

function Keepalive.unload()
    Keepalive.active = false
    for _, conn in ipairs(Keepalive.connections) do
        pcall(function() conn:Disconnect() end)
    end
    Keepalive.connections = {}
    if G.RedirectoryKeepalive == Keepalive then
        G.RedirectoryKeepalive = nil
    end
end

local previousKeepalive = G.RedirectoryKeepalive
if type(previousKeepalive) == "table" and previousKeepalive ~= Keepalive and type(previousKeepalive.unload) == "function" then
    pcall(previousKeepalive.unload)
end
G.RedirectoryKeepalive = Keepalive

-- =====================================================================
-- Registry — add a game by appending an entry.
--   name     : unique key (also the disable flag in RedirectoryConfig.disabled)
--   places   : PlaceId list that should run it
--   games    : UniverseId (GameId) list that should run it
--   files    : repo-relative paths OR full URLs (https://...)
-- =====================================================================
local REGISTRY = {
    {
        name = "trivia_solver",
        places = { 5946155382, 103489531869549 },
        games = {},
        files = { "scripts/trivia/trivia_solver.luau" },
    },
    {
        -- Older Trivia helper. Disabled by default: it hooks the same remotes
        -- as trivia_solver and would double-fire. Enable with:
        --   getgenv().RedirectoryConfig.disabled.trivia_auto = false
        name = "trivia_auto",
        default_disabled = true,
        places = { 5946155382, 103489531869549 },
        games = {},
        files = { "scripts/trivia/trivia_auto.luau" },
    },
    {
        name = "minesweeper_auto",
        places = { 7871169780 },
        games = { 3047037061 },
        files = { "scripts/minesweeper/minesweeper_auto.luau" },
    },
    {
        name = "duck_clicker",
        places = { 133170104821581 },
        games = {},
        files = { "scripts/read-a-book/duck_clicker.luau" },
    },
    {
        name = "park_a_car",
        places = { 113720203996283 },
        games = {},
        files = { "scripts/park-a-car/Park a Car Script.lua" },
    },
    {
        name = "lucky_block_pet",
        places = { 89469502395769 },
        games = {},
        files = { "scripts/lucky-block/Kick a Lucky Block Equip Best Pet.lua" },
    },
    {
        -- Legacy pastefy mirror of the lucky block script; off unless enabled.
        name = "lucky_block_pet_pastefy",
        default_disabled = true,
        places = { 89469502395769 },
        games = {},
        files = { "https://pastefy.app/AtOZNoxR/raw" },
    },
    {
        name = "lookdown",
        places = { 10148749921 },
        games = { 10148749921 },
        files = { "scripts/lookdown/lookdown.lua" },
    },
    {
        name = "bed_brawl",
        places = { 88731063470782 },
        games = { 10775003394 },
        files = { "scripts/bed-brawl/bed_brawl.luau" },
    },
    {
        name = "purgatory_anti_afk",
        places = { 111510466699934 },
        games = { 7612376466 },
        files = { "scripts/purgatory/anti_afk.luau" },
    },
    {
        name = "purgatory_op",
        places = { 111510466699934 },
        games = { 7612376466 },
        files = { "scripts/purgatory/op.luau" },
    },
    {
        name = "escape13_anti_afk",
        places = { 109877974698369 },
        games = { 10769941703 },
        files = { "scripts/13-days-to-escape/anti_afk.luau" },
    },
    {
        name = "escape13_assist",
        places = { 109877974698369 },
        games = { 10769941703 },
        files = { "scripts/13-days-to-escape/escape_assist.luau" },
    },
    {
        -- v6 auto-farm: runs on join (optimal n=10 slow backflip combo, ~15k/bank).
        name = "rbc_money",
        places = { 86643068378208 },
        games = { 10778887318 },
        files = { "scripts/realistic-bike-crashes/money_farm.luau" },
    },
}

-- =====================================================================
-- State
-- =====================================================================
local State = G.Redirectory
if type(State) ~= "table" then
    State = {}
    G.Redirectory = State
end
State.loaded = type(State.loaded) == "table" and State.loaded or {}
if State.jobId ~= game.JobId then
    -- New server/job in the same VM: scripts must reload for this server.
    State.loaded = {}
    State.jobId = game.JobId
end
Keepalive.placeId = game.PlaceId
Keepalive.jobId = game.JobId
Keepalive.gameId = game.GameId

local Config = G.RedirectoryConfig
if type(Config) ~= "table" then
    Config = {}
    G.RedirectoryConfig = Config
end
if type(Config.disabled) ~= "table" then Config.disabled = {} end
if type(Config.force) ~= "table" then Config.force = {} end

for _, entry in ipairs(REGISTRY) do
    if entry.default_disabled and Config.disabled[entry.name] == nil then
        Config.disabled[entry.name] = true
    end
end

local function is_url(file)
    return file:match("^https?://") ~= nil
end

local function url_for(file)
    if is_url(file) then return file end
    return RAW_BASE .. file:gsub(" ", "%%20")
end

local function fetch(file)
    local url = url_for(file)
    local path = is_url(file) and ("remote__" .. file:gsub("[^%w%.%-_]", "_")) or file
    local cpath = cache_path(path)

    local body = http_get(url)
    if body then
        if can_fs() then
            pcall(function()
                if type(makefolder) == "function" then pcall(makefolder, CACHE_DIR) end
                writefile(cpath, body)
            end)
        end
        return body, "network"
    end

    if can_fs() then
        local ok, cached = pcall(function()
            if isfile(cpath) then return readfile(cpath) end
        end)
        if ok and type(cached) == "string" and #cached > 0 then
            return cached, "cache"
        end
    end

    return nil, "unreachable"
end

local function run_entry(entry, force)
    if not force and Config.disabled[entry.name] then
        print(("[Redirectory] %s disabled - skipped"):format(entry.name))
        return
    end
    keepalive_install()
    for _, file in ipairs(entry.files) do
        local key = entry.name .. "::" .. file
        if State.loaded[key] then
            print(("[Redirectory] %s already loaded - skipped"):format(entry.name))
        else
            local body, src = fetch(file)
            if not body then
                warn(("[Redirectory] %s failed to fetch (%s) - %s"):format(entry.name, tostring(src), url_for(file)))
            else
                local chunk, compile_err = loadstring(body, "=" .. entry.name)
                if not chunk then
                    warn(("[Redirectory] %s compile error: %s"):format(entry.name, tostring(compile_err)))
                else
                    State.loaded[key] = true
                    local ok, err = pcall(chunk)
                    if ok then
                        print(("[Redirectory] %s loaded (%s)"):format(entry.name, src))
                    else
                        warn(("[Redirectory] %s runtime error: %s"):format(entry.name, tostring(err)))
                    end
                end
            end
        end
    end
end

local function matches(entry, place_id, game_id)
    for _, id in ipairs(entry.places) do
        if id == place_id then return true end
    end
    for _, id in ipairs(entry.games) do
        if id == game_id then return true end
    end
    return false
end

local function load_for(place_id, game_id)
    local ran = 0
    local forced = {}
    for _, name in ipairs(Config.force) do forced[name] = true end

    for _, entry in ipairs(REGISTRY) do
        local hit = matches(entry, place_id, game_id) or forced[entry.name]
        if hit then
            ran += 1
            run_entry(entry, forced[entry.name])
        end
    end

    if ran == 0 then
        print(("[Redirectory] no script registered for PlaceId %s / GameId %s"):format(tostring(place_id), tostring(game_id)))
    end
    return ran
end

-- Public API
function State.loadFor(place_id)
    return load_for(place_id or game.PlaceId, game.GameId)
end

function State.reload(name)
    for _, entry in ipairs(REGISTRY) do
        if entry.name == name then
            for _, file in ipairs(entry.files) do
                State.loaded[entry.name .. "::" .. file] = nil
            end
            run_entry(entry, true)
            return true
        end
    end
    warn("[Redirectory] unknown script name: " .. tostring(name))
    return false
end

function State.cacheClear()
    if not can_fs() then return false end
    for _, entry in ipairs(REGISTRY) do
        for _, file in ipairs(entry.files) do
            local path = is_url(file) and ("remote__" .. file:gsub("[^%w%.%-_]", "_")) or file
            pcall(function()
                local cpath = cache_path(path)
                if isfile(cpath) and type(delfile) == "function" then delfile(cpath) end
            end)
        end
    end
    return true
end

function State.keepaliveStatus()
    return Keepalive.status()
end

function State.rejoin(reason)
    return Keepalive.rejoin(reason)
end

State.keepalive = Keepalive

function State.list()
    local out = {}
    for _, entry in ipairs(REGISTRY) do
        out[#out + 1] = {
            name = entry.name,
            places = entry.places,
            games = entry.games,
            disabled = Config.disabled[entry.name] == true,
        }
    end
    return out
end

-- Always install the keepalive, even if the current game has no registered
-- script (anti-AFK + auto-reconnect must run everywhere).
keepalive_install()

-- Run for the current game
State.loadFor(game.PlaceId)
