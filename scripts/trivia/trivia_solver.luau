-- trivia_solver.luau — Trivia! Roblox Game Show solver + GUI (L27 Dev)
-- Draggable panel, answer overlay, speed/variance controls, auto-join farming.
-- Executor: Auto Excite / Xeno / any Luau executor. Works in menu place 5946155382 and stage 103489531869549.

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local HS = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local UserInputService = game:GetService("UserInputService")
local LP = Players.LocalPlayer

-- =====================================================================
-- Executor compatibility shims
-- getgenv : getgenv -> getfenv(0) -> _G
-- UI host : gethui -> get_hidden_gui -> CoreGui -> PlayerGui
-- storage : isfile/readfile/writefile only if the executor exposes them
-- HTTP    : request -> http_request -> syn.request -> none (falls back to cache/first choice)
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

local function ui_parent()
    if type(gethui) == "function" then
        local ok, p = pcall(gethui)
        if ok and p then return p end
    end
    if type(get_hidden_gui) == "function" then
        local ok, p = pcall(get_hidden_gui)
        if ok and p then return p end
    end
    local ok, cg = pcall(function() return game:GetService("CoreGui") end)
    if ok and cg then return cg end
    return LP:WaitForChild("PlayerGui")
end

local function has_fs()
    return type(isfile) == "function" and type(readfile) == "function" and type(writefile) == "function"
end

local _http_req = nil
if type(request) == "function" then
    _http_req = request
elseif type(http_request) == "function" then
    _http_req = http_request
elseif type(syn) == "table" and type(syn.request) == "function" then
    _http_req = function(t) return syn.request(t) end
end

local MENU_PLACE = 5946155382
local STAGE_PLACE = 103489531869549

-- =====================================================================
-- Game gate: only run inside Trivia! (menu or stage)
-- =====================================================================
if game.PlaceId ~= MENU_PLACE and game.PlaceId ~= STAGE_PLACE then
    print(("[trivia_solver] wrong game (%s) - not loading"):format(tostring(game.PlaceId)))
    return
end

local CACHE_FILE = "trivia_answers.json"
local CFG_FILE = "trivia_solver_cfg.json"

-- =====================================================================
-- Config
-- =====================================================================
local cfg = {
    auto_solver = true,
    auto_buzz = true,
    auto_next = true,
    auto_join = false,
    public_match = true,
    fallback_solo = true,
    solo_after = 25,
    buzz_delay = 0.15,
    buzz_variance = 0.10,
    buzz_settle = true,
    answer_delay = 0.30,
    answer_variance = 0.20,
    next_delay = 1.5,
    question_wait = 6,
    show_overlay = false,
    panel_visible = true,
    pos_x = 24,
    pos_y = 24,
    ov_x = 1400,
    ov_y = 160,
    tile_strategy = "random",
    -- final wager of each game: percent of the highest allowed wager (0 = never wager)
    wager_pct = 0,
}
if has_fs() and isfile(CFG_FILE) then
    pcall(function()
        local loaded = HS:JSONDecode(readfile(CFG_FILE))
        for k, v in pairs(loaded) do
            if cfg[k] ~= nil then cfg[k] = v end
        end
    end)
else
    -- no filesystem (or first run): keep config in memory across reloads
    local saved = G._trivia_solver_cfg_mem
    if type(saved) == "table" then
        for k, v in pairs(saved) do
            if cfg[k] ~= nil then cfg[k] = v end
        end
    end
end
local function save_cfg()
    G._trivia_solver_cfg_mem = cfg
    if has_fs() then
        pcall(function() writefile(CFG_FILE, HS:JSONEncode(cfg)) end)
    end
end

-- =====================================================================
-- Answer cache
-- =====================================================================
local cache = {}
if has_fs() and isfile(CACHE_FILE) then
    pcall(function() cache = HS:JSONDecode(readfile(CACHE_FILE)) end)
elseif type(G._trivia_cache_mem) == "table" then
    cache = G._trivia_cache_mem
end
local function save_cache()
    G._trivia_cache_mem = cache
    if has_fs() then
        pcall(function() writefile(CACHE_FILE, HS:JSONEncode(cache)) end)
    end
end

local function norm(q)
    return (tostring(q):lower():gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function rand_delay(base, variance)
    base = tonumber(base) or 0
    variance = tonumber(variance) or 0
    if variance <= 0 then return math.max(0, base) end
    return math.max(0, base + (math.random() * 2 - 1) * variance)
end

-- =====================================================================
-- Shared status (visible from console / other scripts)
-- =====================================================================
local status = {
    state = "loading",
    question = "",
    choices = {},
    pick = nil,
    scores = nil,
    correct = nil,
    answered = 0,
    correct_count = 0,
    wrong_count = 0,
    streak = 0,
    best_streak = 0,
    cache_size = 0,
    source = nil,
    submit_at = nil,
    history = {},
    coins = 0,
    queue = nil,
    in_stage = game.PlaceId == STAGE_PLACE,
    solver_on = cfg.auto_solver,
    overlay = cfg.show_overlay,
}
for _ in pairs(cache) do status.cache_size += 1 end
G.trivia_auto_status = status

local typed_max = ""
local current_choices = nil
local pending_pick = nil
local pending_question = nil
local answered_this_round = false
local round_seq = 0
local buzz_token = 0
local last_buzz_at = 0
local stage_played = false
-- liveness for the stall watchdog: bumped by every round event (question, buzzer, answer box,
-- host message, reveal, tile pick). The watchdog only acts when the whole match has been
-- silent for a long stretch, never during start-up / intro / bonus / wager screens.
local last_event_at = os.clock()
local function note_event()
    last_event_at = os.clock()
end

-- =====================================================================
-- Remotes (wait with timeout; menu place also has them)
-- =====================================================================
local rem = RS:WaitForChild("Remotes", 8)
local client = rem and rem:FindFirstChild("Client")
local server = rem and rem:FindFirstChild("Server")
local questionValue = RS:WaitForChild("question", 2)

-- =====================================================================
-- Question capture
-- =====================================================================
local function read_gui_question()
    local ok, txt = pcall(function()
        local q = LP.PlayerGui.triviaBoard.questionDisplay.question
        return q.Text
    end)
    if ok and type(txt) == "string" then return txt end
    return ""
end

local function capture_question()
    local v = ""
    if questionValue then v = tostring(questionValue.Value or "") end
    local g = read_gui_question()
    if #g > #v and (#v == 0 or g:sub(1, #v) == v) then v = g end
    if v ~= "" then
        if typed_max == "" or v:sub(1, #typed_max) == typed_max or typed_max:sub(1, #v) == v then
            if #v >= #typed_max then typed_max = v end
        else
            -- a different question began; drop the old buffered text
            typed_max = v
        end
    end
    status.question = typed_max
end

if questionValue then
    questionValue:GetPropertyChangedSignal("Value"):Connect(capture_question)
    pcall(capture_question)
end

local function wait_for_question(limit)
    local stable, last = 0, ""
    local start = os.clock()
    while os.clock() - start < (limit or cfg.question_wait) do
        capture_question()
        local v = typed_max
        if v ~= "" and v == last then stable += 1 else stable = 0 end
        last = v
        if #v > 8 and (stable >= 6 or (v:find("[%?%.%!:]$") and stable >= 3)) then break end
        task.wait(0.05)
    end
    return typed_max
end

-- =====================================================================
-- Web scoring (DuckDuckGo lite + Wikipedia)
-- =====================================================================
local function http_get(url)
    if not _http_req then return nil end
    local ok, res = pcall(_http_req, {
        Url = url,
        Method = "GET",
        Headers = { ["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" },
    })
    if not ok or not res or res.StatusCode ~= 200 then return nil end
    return tostring(res.Body or "")
end

local function count_plain(hay, needle)
    if not hay or not needle or #needle < 2 then return 0 end
    local low, nl = hay:lower(), needle:lower()
    local n, i = 0, 1
    while true do
        local a, b = low:find(nl, i, true)
        if not a then break end
        n += 1
        i = b + 1
    end
    return n
end

local function strip_tags(html)
    local s = html:gsub("<script[^>]->.-</script>", " "):gsub("<style[^>]->.-</style>", " ")
    s = s:gsub("<[^>]->", " ")
    s = s:gsub("&#x27;", "'"):gsub("&quot;", '"'):gsub("&amp;", "&"):gsub("&#39;", "'"):gsub("&nbsp;", " ")
    return s
end

local function score_choices(q, choices)
    local scores = {}
    for _, c in ipairs(choices) do scores[c] = { wiki = 0, ddg = 0, score = 0 } end
    local queries = { q }
    -- strip leading interrogatives for a cleaner search
    local compact = q:gsub("^(What|Which|Who|Where|When|How|In|The)%s+", "")
    if compact ~= q and #compact > 6 then queries[#queries + 1] = compact end
    for _, query in ipairs(queries) do
        local wiki = http_get("https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch="
            .. HS:UrlEncode(query) .. "&format=json&srlimit=3&srprop=snippet")
        if wiki then
            local text = strip_tags(wiki)
            for _, c in ipairs(choices) do scores[c].wiki += count_plain(text, c) end
        end
        local ddg = http_get("https://lite.duckduckgo.com/lite/?q=" .. HS:UrlEncode(query))
        if ddg then
            local text = strip_tags(ddg)
            for _, c in ipairs(choices) do scores[c].ddg += count_plain(text, c) end
        end
    end
    local best, best_score = nil, -1
    for _, c in ipairs(choices) do
        local s = scores[c].wiki * 2 + scores[c].ddg
        scores[c].score = s
        if s > best_score then best, best_score = c, s end
    end
    return best, scores
end
G.trivia_score_test = score_choices

local function find_cached(q)
    return cache[norm(q)]
end

local function match_choice(pick, choices)
    if not pick then return nil end
    local np = norm(pick)
    for _, c in ipairs(choices) do
        if norm(c) == np then return c end
    end
    for _, c in ipairs(choices) do
        if norm(c):find(np, 1, true) or np:find(norm(c), 1, true) then return c end
    end
    return nil
end

-- GUI hooks are assigned later; defaults are no-ops.
local refresh_gui = function() end
local push_history = function() end

-- =====================================================================
-- Answer routine
-- =====================================================================
local function submit_pick(pick, manual)
    if answered_this_round then return end
    answered_this_round = true
    pending_pick = pick
    status.pick = pick
    status.state = (manual and "manual answer (" or "answered (") .. tostring(pick) .. ")"
    pcall(function() server.answerSubmitted:FireServer(pick) end)
    status.answered += 1
    refresh_gui()
end

local function answer_round(choices)
    round_seq += 1
    local rid = round_seq
    local round_t0 = os.clock() - 1.0 -- buzz-in this round counts if it fired just before the box
    answered_this_round = false
    pending_pick = nil
    current_choices = choices
    status.choices = choices
    status.pick = nil
    status.scores = nil
    status.correct = nil
    status.source = nil
    status.submit_at = nil
    status.state = "reading question"
    refresh_gui()
    task.spawn(function()
        task.wait(0.1)
        local q = wait_for_question(cfg.question_wait)
        if rid ~= round_seq then return end
        status.question = q
        pending_question = q
        local pick, scores, source = nil, nil, "cache"
        local cached = find_cached(q)
        if cached then pick = match_choice(cached, choices) end
        if not pick then
            source = "web"
            status.state = "searching"
            refresh_gui()
            local ok, best, sc = pcall(score_choices, q, choices)
            if rid ~= round_seq then return end
            if ok and best then pick, scores = best, sc end
            if not pick then pick = choices[1] end
        end
        status.pick = pick
        status.scores = scores
        status.source = source
        status.state = "answer ready"
        refresh_gui()
        if not cfg.auto_solver then return end
        local delay = rand_delay(cfg.answer_delay, cfg.answer_variance)
        status.submit_at = os.clock() + delay
        status.state = string.format("submitting in %.2fs", delay)
        refresh_gui()
        task.wait(delay)
        if rid ~= round_seq or answered_this_round then return end
        -- in a public match the answer box can be visible before the buzz-in window opens;
        -- the server silently ignores answerSubmitted until we have buzzed in, so hold the
        -- pick until buzzIn was sent this round (or drop it if the window never opened)
        local wait_until = os.clock() + 3
        while last_buzz_at < round_t0 and os.clock() < wait_until do
            if rid ~= round_seq then return end
            task.wait(0.05)
        end
        if rid ~= round_seq or answered_this_round then return end
        if last_buzz_at < round_t0 then
            status.state = "buzz missed - skipped"
            refresh_gui()
            return
        end
        submit_pick(pick, false)
    end)
end

-- =====================================================================
-- Round events
-- =====================================================================
-- reload support: drop previous listeners and any previous panel instance
if G._trivia_solver_conns then
    for _, c in ipairs(G._trivia_solver_conns) do
        pcall(function() c:Disconnect() end)
    end
end
G._trivia_solver_conns = {}
local conns = G._trivia_solver_conns
local function track(conn)
    table.insert(conns, conn)
    return conn
end
G._trivia_solver_gen = (G._trivia_solver_gen or 0) + 1
local my_gen = G._trivia_solver_gen
pcall(function()
    local old = ui_parent():FindFirstChild("TriviaSolverGUI")
    if old then old:Destroy() end
end)
pcall(function()
    local old = LP:FindFirstChild("PlayerGui") and LP.PlayerGui:FindFirstChild("TriviaSolverGUI")
    if old then old:Destroy() end
end)

local evDisplay = client and client:FindFirstChild("displayQuestion")
local evBuzzer = client and client:FindFirstChild("toggleBuzzer")
local evAnswer = client and client:FindFirstChild("toggleAnswerBox")
local evHost = client and client:FindFirstChild("hostMsg")

if evDisplay then
    track(evDisplay.OnClientEvent:Connect(function()
        note_event()
        -- a new question cancels any in-flight answer round or buzz from the previous one
        -- (public matches overlap: humans answer while our scoring HTTP call is still out)
        round_seq += 1
        buzz_token += 1
        if type(questionValue) == "Instance" then typed_max = tostring(questionValue.Value or "") else typed_max = "" end
        current_choices = nil
        pending_pick = nil
        answered_this_round = false
        status.question = typed_max
        status.choices = {}
        status.pick = nil
        status.scores = nil
        status.correct = nil
        status.submit_at = nil
        status.state = "question shown"
        refresh_gui()
    end))
end

if evBuzzer then
    track(evBuzzer.OnClientEvent:Connect(function(show)
        if show then
            note_event()
            if not cfg.auto_buzz or not cfg.auto_solver then
                status.state = "buzzer open (auto-buzz off)"
                refresh_gui()
                return
            end
            buzz_token += 1
            local token = buzz_token
            task.spawn(function()
                local d = rand_delay(cfg.buzz_delay, cfg.buzz_variance)
                status.state = string.format("buzzing in %.2fs", d)
                refresh_gui()
                task.wait(d)
                if token ~= buzz_token then return end
                -- wait for the question typewriter to finish before buzzing so the
                -- text is never cut off mid-word (buzzing early freezes the typewriter)
                if cfg.buzz_settle then
                    local last, stable = "", 0
                    local deadline = os.clock() + 10
                    while os.clock() < deadline do
                        local v = questionValue and tostring(questionValue.Value) or ""
                        local g = read_gui_question()
                        if #g > #v then v = g end
                        if v ~= last then last = v; stable = 0 else stable += 1 end
                        if #v > 10 and (stable >= 3 or (v:find("[%?%.%!:]$") and stable >= 2)) then break end
                        task.wait(0.05)
                    end
                    if token ~= buzz_token then return end
                end
                last_buzz_at = os.clock()
                pcall(function() server.buzzIn:FireServer() end)
                if not answered_this_round and not current_choices then
                    status.state = "buzzed in"
                    refresh_gui()
                end
            end)
        end
    end))
end

if evAnswer then
    track(evAnswer.OnClientEvent:Connect(function(show, choices)
        if show and type(choices) == "table" and #choices >= 2 then
            note_event()
            stage_played = true
            task.spawn(function() answer_round(choices) end)
        end
    end))
end

if evHost then
    track(evHost.OnClientEvent:Connect(function(msg)
        note_event()
        local text = tostring(msg)
        local ans = text:match("The answer was <font[^>]*>([^<]+)</font>")
        if ans then
            status.correct = ans
            -- cache only against the question that was actually active when we answered;
            -- a reveal arriving with no live pick belongs to an earlier round (or a
            -- trailing host message) and must not poison the cache.
            local key = pending_question and norm(pending_question) or ""
            if pending_pick ~= nil and #key > 12 and key:find("%?") then
                if cache[key] == nil then status.cache_size += 1 end
                cache[key] = ans
                save_cache()
            end
            pending_question = nil
            local ok = pending_pick ~= nil and (norm(pending_pick) == norm(ans)
                or (norm(ans):find(norm(pending_pick), 1, true) and #norm(pending_pick) > 2))
            if pending_pick ~= nil then
                if ok then
                    status.correct_count += 1
                    status.streak += 1
                    if status.streak > status.best_streak then status.best_streak = status.streak end
                else
                    status.wrong_count += 1
                    status.streak = 0
                end
                push_history(status.question, pending_pick, ans, ok)
            end
            status.state = "revealed: " .. tostring(ans)
            pending_pick = nil
            refresh_gui()
        else
            local low = text:lower()
            local coins = text:match("(%d[%d,]*)%s*coins?") or text:match("coins?[^%d]*(%d[%d,]*)")
            if not coins and (low:find("earns") or low:find("gain") or low:find("reward")) then
                local dollar = text:match("%$(%d[%d,]*)") or text:match("%$(%d[%d,]*)</font>")
                if dollar then coins = dollar end
            end
            if coins then
                status.coins += tonumber((coins:gsub(",", ""))) or 0
                refresh_gui()
            end
            if text:lower():find("choose the next question", 1, true) and cfg.auto_next then
                task.defer(function()
                    task.wait(cfg.next_delay)
                    if cfg.auto_next and os.clock() - (G._last_tile_pick or 0) > 2.5 then
                        pick_next_tile()
                    end
                end)
            end
        end
    end))
end

-- =====================================================================
-- Auto next tile
-- =====================================================================
function pick_next_tile()
    local avail = {}
    local tb = LP.PlayerGui:FindFirstChild("triviaBoard")
    for _ = 1, 20 do
        avail = {}
        tb = LP.PlayerGui:FindFirstChild("triviaBoard")
        if tb then
            for _, d in ipairs(tb:GetDescendants()) do
                if d:IsA("TextButton") and d.Name:match("^category%d+_%d+$") and d.Visible and d.Interactable then
                    avail[#avail + 1] = d.Name
                end
            end
        end
        if #avail > 0 then break end
        task.wait(0.5)
    end
    if #avail == 0 then return end
    local name = avail[math.random(1, #avail)]
    if cfg.tile_strategy == "highest" or cfg.tile_strategy == "lowest" then
        table.sort(avail, function(a, b)
            local va = tonumber(a:match("_(%d+)$")) or 0
            local vb = tonumber(b:match("_(%d+)$")) or 0
            if cfg.tile_strategy == "highest" then return va > vb end
            return va < vb
        end)
        name = avail[1]
    end
    if os.clock() - (G._last_tile_pick or 0) < 2.5 then return end
    G._last_tile_pick = os.clock()
    note_event()
    status.state = "picking " .. name
    refresh_gui()
    pcall(function() server.promptSelected:FireServer(name) end)
end

-- =====================================================================
-- GUI helpers
-- =====================================================================
local function new(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props or {}) do inst[k] = v end
    if parent then inst.Parent = parent end
    return inst
end

local C = {
    bg = Color3.fromRGB(15, 16, 21),
    panel = Color3.fromRGB(24, 26, 33),
    panel2 = Color3.fromRGB(33, 36, 47),
    stroke = Color3.fromRGB(54, 58, 74),
    gold = Color3.fromRGB(255, 195, 44),
    green = Color3.fromRGB(74, 222, 128),
    red = Color3.fromRGB(248, 113, 113),
    muted = Color3.fromRGB(148, 156, 174),
    text = Color3.fromRGB(236, 239, 246),
}

local gui = new("ScreenGui", {
    Name = "TriviaSolverGUI",
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    DisplayOrder = 900,
})
pcall(function() gui.Parent = ui_parent() end)
if not gui.Parent then pcall(function() gui.Parent = LP:WaitForChild("PlayerGui") end) end
gui.Enabled = true

local function add_corner(inst, radius)
    return new("UICorner", { CornerRadius = UDim.new(0, radius) }, inst)
end
local function add_stroke(inst, color, thickness)
    return new("UIStroke", { Color = color or C.stroke, Thickness = thickness or 1 }, inst)
end
local function dragify(frame, handle, on_end)
    local dragging, start_input, start_pos = false, nil, nil
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            start_input = input.Position
            start_pos = frame.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    if on_end then on_end() end
                end
            end)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - start_input
            frame.Position = UDim2.new(0, start_pos.X.Offset + delta.X, 0, start_pos.Y.Offset + delta.Y)
        end
    end)
end

-- =====================================================================
-- Main panel
-- =====================================================================
local panel = new("Frame", {
    Name = "Panel",
    Size = UDim2.fromOffset(360, 678),
    Position = UDim2.fromOffset(cfg.pos_x, cfg.pos_y),
    BackgroundColor3 = C.bg,
    BorderSizePixel = 0,
}, gui)
add_corner(panel, 12)
add_stroke(panel, C.stroke, 1)
panel.Visible = cfg.panel_visible
dragify(panel, panel, function() end)

local header = new("Frame", {
    Name = "Header",
    Size = UDim2.new(1, 0, 0, 36),
    BackgroundColor3 = C.bg,
    BorderSizePixel = 0,
}, panel)
add_corner(header, 12)
dragify(panel, header, function()
    cfg.pos_x = math.floor(panel.Position.X.Offset)
    cfg.pos_y = math.floor(panel.Position.Y.Offset)
    save_cfg()
end)

new("Frame", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, 0), BackgroundColor3 = C.stroke, BorderSizePixel = 0 }, header)
new("TextLabel", {
    Position = UDim2.fromOffset(14, 0), Size = UDim2.new(0, 160, 1, 0),
    BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 13,
    TextColor3 = C.gold, TextXAlignment = Enum.TextXAlignment.Left, Text = "TRIVIA SOLVER",
}, header)
local dot = new("Frame", { Position = UDim2.fromOffset(158, 14), Size = UDim2.fromOffset(8, 8), BackgroundColor3 = C.green, BorderSizePixel = 0 }, header)
add_corner(dot, 99)

local minBtn = new("TextButton", {
    Position = UDim2.new(1, -66, 0, 4), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = C.panel,
    BorderSizePixel = 0, Text = "-", Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = C.muted,
}, header)
add_corner(minBtn, 6)
local closeBtn = new("TextButton", {
    Position = UDim2.new(1, -34, 0, 4), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = C.panel,
    BorderSizePixel = 0, Text = "x", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.muted,
}, header)
add_corner(closeBtn, 6)

local body = new("Frame", {
    Name = "Body", Position = UDim2.fromOffset(0, 36), Size = UDim2.new(1, 0, 1, -36),
    BackgroundTransparency = 1, BorderSizePixel = 0,
}, panel)

minBtn.MouseButton1Click:Connect(function()
    body.Visible = not body.Visible
    panel.Size = body.Visible and UDim2.fromOffset(360, 648) or UDim2.fromOffset(360, 36)
    minBtn.Text = body.Visible and "-" or "+"
end)
closeBtn.MouseButton1Click:Connect(function()
    cfg.panel_visible = false
    save_cfg()
    panel.Visible = false
end)

-- status row ----------------------------------------------------------
local statusLabel = new("TextLabel", {
    Position = UDim2.fromOffset(14, 8), Size = UDim2.new(0, 232, 0, 18),
    BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 11,
    TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Left, Text = "idle", TextTruncate = Enum.TextTruncate.AtEnd,
}, body)
local sourceLabel = new("TextLabel", {
    Position = UDim2.new(1, -116, 0, 8), Size = UDim2.fromOffset(102, 18),
    BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 11,
    TextColor3 = C.gold, TextXAlignment = Enum.TextXAlignment.Right, Text = "",
}, body)

-- question box ---------------------------------------------------------
local qBox = new("Frame", {
    Position = UDim2.fromOffset(12, 32), Size = UDim2.new(1, -24, 0, 56),
    BackgroundColor3 = C.panel, BorderSizePixel = 0,
}, body)
add_corner(qBox, 8)
add_stroke(qBox, C.stroke, 1)
local qLabel = new("TextLabel", {
    Position = UDim2.fromOffset(8, 4), Size = UDim2.new(1, -16, 1, -8),
    BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true,
    TextColor3 = C.text, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
    Text = "Waiting for question...",
}, qBox)

-- answer box ------------------------------------------------------------
local aBox = new("Frame", {
    Position = UDim2.fromOffset(12, 94), Size = UDim2.new(1, -24, 0, 52),
    BackgroundColor3 = C.panel2, BorderSizePixel = 0,
}, body)
add_corner(aBox, 8)
add_stroke(aBox, C.gold, 1)
new("TextLabel", {
    Position = UDim2.fromOffset(10, 4), Size = UDim2.fromOffset(120, 12),
    BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 9, TextColor3 = C.gold,
    TextXAlignment = Enum.TextXAlignment.Left, Text = "ANSWER",
}, aBox)
local answerLabel = new("TextLabel", {
    Position = UDim2.fromOffset(10, 17), Size = UDim2.new(1, -20, 0, 28),
    BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 19, TextColor3 = C.green,
    TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Text = "-",
}, aBox)

-- choices ---------------------------------------------------------------
local choiceBtns = {}
for i = 1, 4 do
    local btn = new("TextButton", {
        Position = UDim2.fromOffset(12, 154 + (i - 1) * 26), Size = UDim2.new(1, -24, 0, 23),
        BackgroundColor3 = C.panel, BorderSizePixel = 0, AutoButtonColor = true,
        Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, Text = "", Visible = false,
    }, body)
    add_corner(btn, 6)
    local pad = new("Frame", { Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = C.stroke, BorderSizePixel = 0 }, btn)
    add_corner(pad, 6)
    btn.MouseButton1Click:Connect(function()
        if current_choices and not answered_this_round then
            submit_pick(btn.Text:match("^%s*(.-)%s*$"), true)
        end
    end)
    choiceBtns[i] = { btn = btn, pad = pad }
end

-- stats ------------------------------------------------------------------
local statsLabel = new("TextLabel", {
    Position = UDim2.fromOffset(14, 262), Size = UDim2.new(1, -28, 0, 18),
    BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 11,
    TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Left, Text = "",
}, body)
new("Frame", { Position = UDim2.fromOffset(12, 286), Size = UDim2.new(1, -24, 0, 1), BackgroundColor3 = C.stroke, BorderSizePixel = 0 }, body)

-- toggles ---------------------------------------------------------------
local toggle_rows = {}
local function make_toggle(label, key, y, on_change)
    local row = new("Frame", {
        Position = UDim2.fromOffset(12, y), Size = UDim2.new(1, -24, 0, 22),
        BackgroundTransparency = 1, BorderSizePixel = 0,
    }, body)
    new("TextLabel", {
        Position = UDim2.fromOffset(2, 0), Size = UDim2.new(1, -50, 1, 0),
        BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 12,
        TextColor3 = C.text, TextXAlignment = Enum.TextXAlignment.Left, Text = label,
    }, row)
    local track = new("TextButton", {
        Position = UDim2.new(1, -38, 0, 2), Size = UDim2.fromOffset(38, 18),
        BackgroundColor3 = C.panel2, BorderSizePixel = 0, Text = "", AutoButtonColor = false,
    }, row)
    add_corner(track, 99)
    local knob = new("Frame", {
        Position = UDim2.fromOffset(2, 2), Size = UDim2.fromOffset(14, 14),
        BackgroundColor3 = C.muted, BorderSizePixel = 0,
    }, track)
    add_corner(knob, 99)
    local function refresh()
        local on = cfg[key] == true
        track.BackgroundColor3 = on and C.gold or C.panel2
        knob.BackgroundColor3 = on and C.bg or C.muted
        knob.Position = on and UDim2.fromOffset(22, 2) or UDim2.fromOffset(2, 2)
    end
    track.MouseButton1Click:Connect(function()
        cfg[key] = not cfg[key]
        if key == "show_overlay" then status.overlay = cfg.show_overlay end
        if key == "auto_solver" then status.solver_on = cfg.auto_solver end
        save_cfg()
        refresh()
        if on_change then on_change(cfg[key]) end
        refresh_gui()
    end)
    refresh()
    toggle_rows[key] = refresh
    return row
end

make_toggle("Auto solve + submit", "auto_solver", 294)
make_toggle("Auto buzz in", "auto_buzz", 318)
make_toggle("Auto next tile", "auto_next", 342)
make_toggle("Auto join public + solo fallback", "auto_join", 366)
make_toggle("Side answer overlay", "show_overlay", 390)

-- sliders ----------------------------------------------------------------
local function make_slider(label, key, min, max, step, y, fmt)
    local row = new("Frame", {
        Position = UDim2.fromOffset(12, y), Size = UDim2.new(1, -24, 0, 26),
        BackgroundTransparency = 1, BorderSizePixel = 0,
    }, body)
    new("TextLabel", {
        Position = UDim2.fromOffset(2, 0), Size = UDim2.fromOffset(112, 26),
        BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 11,
        TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Left, Text = label,
    }, row)
    local track = new("TextButton", {
        Position = UDim2.fromOffset(114, 5), Size = UDim2.fromOffset(138, 16),
        BackgroundTransparency = 1, BorderSizePixel = 0, Text = "", AutoButtonColor = false,
    }, row)
    local bar = new("Frame", {
        Position = UDim2.fromOffset(2, 5), Size = UDim2.fromOffset(134, 6),
        BackgroundColor3 = C.panel2, BorderSizePixel = 0,
    }, track)
    add_corner(bar, 99)
    local fill = new("Frame", {
        Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(0, 6),
        BackgroundColor3 = C.gold, BorderSizePixel = 0,
    }, bar)
    add_corner(fill, 99)
    local knob = new("Frame", {
        Position = UDim2.fromOffset(0, -3), Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = C.text, BorderSizePixel = 0, ZIndex = 2,
    }, bar)
    add_corner(knob, 99)
    local valLabel = new("TextLabel", {
        Position = UDim2.new(1, -54, 0, 0), Size = UDim2.fromOffset(54, 26),
        BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 11,
        TextColor3 = C.gold, TextXAlignment = Enum.TextXAlignment.Right, Text = "",
    }, row)
    local function clamp_val(v)
        v = math.floor((v - min) / step + 0.5) * step + min
        return math.clamp(v, min, max)
    end
    local function refresh()
        local v = tonumber(cfg[key]) or min
        local t = math.clamp((v - min) / (max - min), 0, 1)
        fill.Size = UDim2.fromOffset(math.floor(bar.AbsoluteSize.X * t + 0.5), 6)
        knob.Position = UDim2.fromOffset(math.floor(bar.AbsoluteSize.X * t + 0.5) - 6, -3)
        valLabel.Text = fmt and fmt(v) or string.format("%.2f", v)
    end
    local dragging = false
    local function set_from_x(x)
        local tx = bar.AbsolutePosition.X
        local tw = bar.AbsoluteSize.X
        local t = math.clamp((x - tx) / math.max(tw, 1), 0, 1)
        cfg[key] = clamp_val(min + t * (max - min))
        refresh()
    end
    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            set_from_x(input.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            set_from_x(input.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
            save_cfg()
        end
    end)
    task.defer(function()
        task.wait(0.2)
        refresh()
    end)
    refresh()
    return refresh
end

make_slider("Answer speed", "answer_delay", 0, 5, 0.05, 416, function(v) return string.format("%.2fs", v) end)
make_slider("Answer variance", "answer_variance", 0, 3, 0.05, 444, function(v) return string.format("+/- %.2fs", v) end)
make_slider("Buzz speed", "buzz_delay", 0, 2, 0.05, 472, function(v) return string.format("%.2fs", v) end)
make_slider("Buzz variance", "buzz_variance", 0, 1, 0.05, 500, function(v) return string.format("+/- %.2fs", v) end)
make_slider("Wager % of max", "wager_pct", 0, 100, 5, 528, function(v) return string.format("%d%%", math.floor(v + 0.5)) end)

-- action buttons ---------------------------------------------------------
local function make_button(text, x, w, fn)
    local btn = new("TextButton", {
        Position = UDim2.fromOffset(x, 562), Size = UDim2.fromOffset(w, 26),
        BackgroundColor3 = C.panel2, BorderSizePixel = 0, AutoButtonColor = true,
        Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.text, Text = text,
    }, body)
    add_corner(btn, 6)
    add_stroke(btn, C.stroke, 1)
    btn.MouseButton1Click:Connect(function() pcall(fn) end)
    return btn
end

make_button("Re-solve", 12, 90, function()
    if current_choices and not answered_this_round then
        answer_round(current_choices)
    elseif cfg.auto_next then
        pick_next_tile()
    end
end)
make_button("Requeue", 108, 80, function()
    if game.PlaceId ~= MENU_PLACE then
        pcall(function() TeleportService:Teleport(MENU_PLACE) end)
    else
        local r = RS:FindFirstChild("Remotes")
        local s = r and r:FindFirstChild("Server")
        if s then
            pcall(function() s.leaveQueue:InvokeServer() end)
            pcall(function() s.joinQueue:InvokeServer(cfg.public_match and "quickPlay" or "soloPlay") end)
        end
    end
end)
make_button("Tile: random", 194, 80, function() end)
make_button("Reset pos", 280, 68, function()
    panel.Position = UDim2.fromOffset(24, 24)
    cfg.pos_x, cfg.pos_y = 24, 24
    save_cfg()
end)
local tileBtn = body:GetChildren()[#body:GetChildren() - 1]
-- the tile strategy button is the one created at x=194; cycle strategies instead
for _, ch in ipairs(body:GetChildren()) do
    if ch:IsA("TextButton") and ch.Position.X.Offset == 194 and ch.Text == "Tile: random" then
        tileBtn = ch
        tileBtn.MouseButton1Click:Connect(function()
            local order = { "random", "highest", "lowest" }
            local i = 1
            for k, v in ipairs(order) do if v == cfg.tile_strategy then i = k end end
            cfg.tile_strategy = order[i % #order + 1]
            tileBtn.Text = "Tile: " .. cfg.tile_strategy
            save_cfg()
        end)
    end
end

-- history ----------------------------------------------------------------
local historyLabel = new("TextLabel", {
    Position = UDim2.fromOffset(14, 594), Size = UDim2.new(1, -28, 0, 52),
    BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 10,
    TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true, Text = "",
}, body)
local tipLabel = new("TextLabel", {
    Position = UDim2.fromOffset(12, 650), Size = UDim2.new(1, -24, 0, 16),
    BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 9,
    TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Center,
    Text = "F2 hide panel  |  F3 toggle overlay  |  click a choice to answer manually",
}, body)

-- side answer overlay ----------------------------------------------------
local overlay = new("Frame", {
    Name = "AnswerOverlay",
    Size = UDim2.fromOffset(228, 74),
    Position = UDim2.fromOffset(cfg.ov_x, cfg.ov_y),
    BackgroundColor3 = C.bg, BorderSizePixel = 0, Visible = false,
}, gui)
add_corner(overlay, 10)
add_stroke(overlay, C.gold, 1)
dragify(overlay, overlay, function()
    cfg.ov_x = math.floor(overlay.Position.X.Offset)
    cfg.ov_y = math.floor(overlay.Position.Y.Offset)
    save_cfg()
end)
local ovCaption = new("TextLabel", {
    Position = UDim2.fromOffset(12, 6), Size = UDim2.fromOffset(120, 12),
    BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 9,
    TextColor3 = C.gold, TextXAlignment = Enum.TextXAlignment.Left, Text = "ANSWER",
}, overlay)
local ovAnswer = new("TextLabel", {
    Position = UDim2.fromOffset(12, 22), Size = UDim2.new(1, -24, 0, 30),
    BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 18,
    TextColor3 = C.green, TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd, Text = "",
}, overlay)
local ovHint = new("TextLabel", {
    Position = UDim2.fromOffset(12, 54), Size = UDim2.new(1, -24, 0, 14),
    BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 9,
    TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Left, Text = "",
}, overlay)

-- =====================================================================
-- Keybinds
-- =====================================================================
UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == Enum.KeyCode.F2 then
        cfg.panel_visible = not cfg.panel_visible
        panel.Visible = cfg.panel_visible
        save_cfg()
    elseif input.KeyCode == Enum.KeyCode.F3 then
        cfg.show_overlay = not cfg.show_overlay
        status.overlay = cfg.show_overlay
        save_cfg()
        if toggle_rows.show_overlay then toggle_rows.show_overlay() end
        refresh_gui()
    end
end)

-- =====================================================================
-- History
-- =====================================================================
push_history = function(q, pick, correct, ok)
    table.insert(status.history, 1, {
        q = tostring(q):sub(1, 90), pick = tostring(pick), correct = tostring(correct), ok = ok == true,
    })
    if #status.history > 12 then table.remove(status.history) end
end

-- =====================================================================
-- Auto join / farming loop
-- =====================================================================
local join_state = { queued = false, mode = nil, since = 0 }
local function auto_join_tick()
    if not cfg.auto_join then
        if join_state.queued then join_state.queued = false; status.queue = nil end
        return
    end
    local r = RS:FindFirstChild("Remotes")
    local s = r and r:FindFirstChild("Server")
    if not s then return end
    if game.PlaceId == MENU_PLACE then
        if not join_state.queued then
            local mode = cfg.public_match and "quickPlay" or "soloPlay"
            local ok, res = pcall(function() return s.joinQueue:InvokeServer(mode) end)
            if ok and res then
                join_state.queued = true
                join_state.mode = mode
                join_state.since = os.clock()
                status.queue = mode
                status.state = "queued: " .. mode
            elseif ok and cfg.public_match and cfg.fallback_solo then
                local ok2, res2 = pcall(function() return s.joinQueue:InvokeServer("soloPlay") end)
                if ok2 and res2 then
                    join_state.queued = true
                    join_state.mode = "soloPlay"
                    join_state.since = os.clock()
                    status.queue = "soloPlay"
                end
            end
        elseif join_state.mode == "quickPlay" and cfg.fallback_solo and os.clock() - join_state.since > cfg.solo_after then
            pcall(function() s.leaveQueue:InvokeServer() end)
            task.wait(0.4)
            local ok2, res2 = pcall(function() return s.joinQueue:InvokeServer("soloPlay") end)
            if ok2 and res2 then
                join_state.mode = "soloPlay"
                join_state.since = os.clock()
                status.queue = "soloPlay"
            end
        end
    elseif game.PlaceId == STAGE_PLACE then
        join_state.stage_since = join_state.stage_since or os.clock()
        -- auto-accept the "other players left, claim the game?" prompt:
        -- fire the same remote the Yes button uses (no mouse simulation needed), once per dialog
        local lpl = LP.PlayerGui:FindFirstChild("lastPlayerLeft")
        if lpl and lpl.Enabled then
            if not join_state.lpl_handled then
                join_state.lpl_handled = true
                pcall(function() s.lastPlayerLeftWin:FireServer() end)
                pcall(function() lpl:Destroy() end)
            end
        else
            join_state.lpl_handled = false
        end
        -- final wager screen: submit a zero wager instead of stalling on the timer
        local menu = LP.PlayerGui:FindFirstChild("Menu")
        local main = menu and menu:FindFirstChild("main")
        local ws = main and main:FindFirstChild("WagerSelector")
        if ws then
            -- first sighting: snapshot the selector so the max-wager field can be inspected
            if not G._trivia_wager_dump then
                local d = {}
                local function push(s2) d[#d + 1] = s2 end
                for _, x in ipairs(ws:GetDescendants()) do
                    if x:IsA("ValueBase") then
                        push(x.ClassName .. ":" .. x.Name .. "=" .. tostring(x.Value))
                    elseif x:IsA("TextLabel") or x:IsA("TextButton") then
                        push(x.ClassName .. ":" .. x.Name .. "~" .. tostring(x.Text):sub(1, 30))
                    end
                end
                for k, v in pairs(ws:GetAttributes()) do push("attr:" .. tostring(k) .. "=" .. tostring(v)) end
                for k, v in pairs(main:GetAttributes()) do push("mainattr:" .. tostring(k) .. "=" .. tostring(v)) end
                G._trivia_wager_dump = d
            end
            local wagerAmount = ws:FindFirstChild("amount") and ws.amount:FindFirstChild("wagerAmount")
            -- max wager: any max/total/coins value carried by the selector (caps are game-side)
            local wager_max = tonumber(G._trivia_wager_max) or 0
            for _, x in ipairs(ws:GetDescendants()) do
                if x:IsA("ValueBase") and x.Name ~= "wagerAmount" then
                    local n = x.Name:lower()
                    if n:find("max") or n:find("total") or n:find("coin") or n:find("bank") or n:find("score") then
                        wager_max = math.max(wager_max, tonumber(x.Value) or 0)
                    end
                end
            end
            local pct = math.clamp(tonumber(cfg.wager_pct) or 0, 0, 100)
            local want = 0
            if pct > 0 and wager_max > 0 then
                want = math.floor(wager_max * pct / 100 + 0.5)
            end
            pcall(function() s.wagerSubmit:FireServer(want) end)
            pcall(function() ws:Destroy() end)
            G._trivia_wager_last = { pct = pct, max = wager_max, sent = want }
            status.state = string.format("wager %d sent (%d%% of max %d)", want, math.floor(pct + 0.5), wager_max)
            refresh_gui()
        end
        -- farming: the board only marks tiles Interactable while it is actually our turn to
        -- pick, so key the pick off tile state instead of our own status string (a stale
        -- "buzzed in" state after a mid-round player-leave used to freeze picking forever)
        if cfg.auto_next and cfg.auto_solver then
            local tb = LP.PlayerGui:FindFirstChild("triviaBoard")
            local n = 0
            if tb then
                for _, d in ipairs(tb:GetDescendants()) do
                    if d:IsA("TextButton") and d.Name:match("^category%d+_%d+$") and d.Interactable then n += 1 end
                end
            end
            if n > 0 and os.clock() - (G._last_tile_pick or 0) > 3 then
                pick_next_tile()
            end
        end
        -- stall watchdog: only bail when the board is up, nothing is playable, no dialog or
        -- wager screen is pending, we are not mid-answer, and no round event has fired for
        -- 75s. Match intros, turn hand-offs and bonus transitions can sit at zero playable
        -- tiles for a long time; a fixed 20s countdown teleported players out of live matches.
        local tb2 = LP.PlayerGui:FindFirstChild("triviaBoard")
        local playable = 0
        if tb2 then
            for _, d in ipairs(tb2:GetDescendants()) do
                if d:IsA("TextButton") and d.Name:match("^category%d+_%d+$") and d.Interactable then playable += 1 end
            end
        end
        local wager_pending = main ~= nil and main:FindFirstChild("WagerSelector") ~= nil
        if playable > 0 then join_state.armed = true end
        -- never act before a match has really begun: arm only once a tile has been playable
        -- this match, or after 90s in the stage as a last resort. mid-answer states are not
        -- a guard: the 75s silence window already covers a genuinely pending answer.
        local armed = join_state.armed or (os.clock() - join_state.stage_since > 90)
        if armed and tb2 and playable == 0 and not (lpl and lpl.Enabled) and not wager_pending then
            if os.clock() - last_event_at > 75 then
                last_event_at = os.clock() -- one bail per silence window
                status.state = "stalled - requeueing"
                refresh_gui()
                pcall(function() TeleportService:Teleport(MENU_PLACE) end)
            end
        end
    end
end

-- =====================================================================
-- GUI refresh loop
-- =====================================================================
refresh_gui = function()
    if not gui.Parent then return end
    local st = status.state
    statusLabel.Text = st
    if st:find("revealed") or st:find("missed") then
        dot.BackgroundColor3 = C.red
    elseif st:find("answer ready") or st:find("submitting") or st:find("buzzed") or st:find("answered") then
        dot.BackgroundColor3 = C.green
    elseif st:find("searching") or st:find("reading") or st:find("buzzing") then
        dot.BackgroundColor3 = C.gold
    else
        dot.BackgroundColor3 = C.muted
    end
    sourceLabel.Text = status.source and ("src: " .. status.source) or (status.queue and ("queue: " .. status.queue) or "")

    qLabel.Text = (#status.question > 0) and status.question or "Waiting for question..."
    if #status.question > 0 then qLabel.TextColor3 = C.text else qLabel.TextColor3 = C.muted end

    if status.pick then
        answerLabel.Text = tostring(status.pick)
        answerLabel.TextColor3 = C.green
    else
        answerLabel.Text = "-"
        answerLabel.TextColor3 = C.muted
    end

    -- overlay
    overlay.Visible = cfg.show_overlay and status.pick ~= nil
    if overlay.Visible then
        ovAnswer.Text = tostring(status.pick)
        local hint = "waiting" 
        if status.submit_at then
            local remain = status.submit_at - os.clock()
            hint = remain > 0 and string.format("submitting in %.1fs", remain) or "submitting..."
        elseif status.state == "revealed: " .. tostring(status.correct) then
            hint = "correct: " .. tostring(status.correct)
        else
            hint = st
        end
        ovHint.Text = hint
        ovAnswer.Text = tostring(status.pick)
    end

    -- choices
    for i = 1, 4 do
        local row = choiceBtns[i]
        local c = current_choices and current_choices[i]
        if c then
            local sc = status.scores and status.scores[c]
            local suffix = ""
            if sc then suffix = string.format("   (score %d)", sc.score) end
            row.btn.Visible = true
            row.btn.Text = c .. suffix
            if status.pick == c then
                row.btn.BackgroundColor3 = C.panel2
                row.btn.TextColor3 = C.gold
                row.pad.BackgroundColor3 = C.gold
            else
                row.btn.BackgroundColor3 = C.panel
                row.btn.TextColor3 = C.text
                row.pad.BackgroundColor3 = C.stroke
            end
        else
            row.btn.Visible = false
        end
    end
    -- if the round has ended, keep showing choices dimmed until next round
    if status.correct and current_choices then
        for i = 1, 4 do
            local c = current_choices[i]
            if c and norm(c) == norm(status.correct) then
                choiceBtns[i].btn.TextColor3 = C.green
                choiceBtns[i].pad.BackgroundColor3 = C.green
            end
        end
    end

    local total = status.correct_count + status.wrong_count
    local acc = total > 0 and math.floor(status.correct_count / total * 100 + 0.5) or 0
    statsLabel.Text = string.format("Correct %d/%d (%d%%)  |  streak %d (best %d)  |  cache %d  |  coins %d",
        status.correct_count, total, acc, status.streak, status.best_streak, status.cache_size, status.coins)

    local lines = {}
    for i = 1, math.min(3, #status.history) do
        local h = status.history[i]
        lines[#lines + 1] = (h.ok and "[OK] " or "[XX] ") .. h.pick .. " -> " .. h.correct
    end
    historyLabel.Text = #lines > 0 and ("History:\n" .. table.concat(lines, "\n")) or "History: empty"

    if tileBtn and tileBtn.Text:find("Tile:") then
        tileBtn.Text = "Tile: " .. cfg.tile_strategy
    end
end

task.spawn(function()
    while G._trivia_solver_gen == my_gen do
        task.wait(2)
        pcall(auto_join_tick)
    end
end)
task.spawn(function()
    while G._trivia_solver_gen == my_gen do
        task.wait(0.1)
        pcall(refresh_gui)
    end
end)

status.state = "ready"
refresh_gui()
return "trivia solver loaded"



