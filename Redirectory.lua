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

local function http_get(url)
    if type(game.HttpGet) == "function" then
        local ok, body = pcall(function() return game:HttpGet(url) end)
        if ok and type(body) == "string" and #body > 0 then return body end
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
            local body = res.Body or res.body
            if type(body) == "string" and #body > 0 then return body end
        end
    end
    return nil
end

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

-- Run for the current game
State.loadFor(game.PlaceId)
