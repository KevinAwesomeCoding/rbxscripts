-- trivia_auto.luau — auto-answer bot for "Trivia!" / "Trivia Stage" (L27 Dev)
-- Client-side executor script (Xeno):
--   * watches ReplicatedStorage.question as the typewriter runs (keeps the longest text)
--   * buzzes in automatically when the buzzer opens
--   * when the 4 choices arrive, scores each choice against Wikipedia + DuckDuckGo results
--   * submits the pick through Remotes.Server.answerSubmitted
--   * caches confirmed answers (host "The answer was ...") in trivia_answers.json
--   * optionally picks the next board tile automatically

-- Game gate: only run inside Trivia! (menu or stage)
local MENU_PLACE = 5946155382
local STAGE_PLACE = 103489531869549
if game.PlaceId ~= MENU_PLACE and game.PlaceId ~= STAGE_PLACE then
    print(("[trivia_auto] wrong game (%s) - not loading"):format(tostring(game.PlaceId)))
    return
end

local RS = game:GetService("ReplicatedStorage")
local HS = game:GetService("HttpService")
local rem = RS:WaitForChild("Remotes")
local client = rem:WaitForChild("Client")
local server = rem:WaitForChild("Server")

local CACHE_FILE = "trivia_answers.json"
local cache = {}
if isfile and isfile(CACHE_FILE) then
    pcall(function() cache = HS:JSONDecode(readfile(CACHE_FILE)) end)
end
local function save_cache()
    pcall(function() writefile(CACHE_FILE, HS:JSONEncode(cache)) end)
end

local function norm(q)
    return (tostring(q):lower():gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

local status = {
    state = "idle",
    question = "",
    choices = {},
    pick = nil,
    scores = nil,
    correct = nil,
    answered = 0,
    correct_count = 0,
    cache_size = 0,
    auto_next = true,
}
for k, v in pairs(cache) do status.cache_size += 1 end
getgenv().trivia_auto_status = status

local current_question = ""
local typed_max = ""
local current_choices = nil
local pending_pick = nil
local answered_this_round = false

-- ---------- question capture ----------
-- The question StringValue grows while the typewriter runs, then scrolls (drops
-- leading characters), so keep the longest text ever seen for this question.
local function on_question_changed()
    local v = RS.question.Value
    if v == "" then return end
    if #v >= #typed_max then typed_max = v end
    current_question = typed_max
    status.question = typed_max
end
if not getgenv()._trivia_qconn then
    getgenv()._trivia_qconn = RS.question:GetPropertyChangedSignal("Value"):Connect(on_question_changed)
end
pcall(function() current_question = RS.question.Value; typed_max = current_question end)

local function wait_for_question(limit)
    local stable = 0
    local last = ""
    local elapsed = 0
    while elapsed < (limit or 6) do
        local v = typed_max
        if v ~= "" and v == last then stable += 1 else stable = 0 end
        last = v
        if #v > 8 and stable >= 2 then break end
        task.wait(0.05)
        elapsed += 0.05
    end
    return typed_max
end

-- ---------- web scoring ----------
local function http_get(url)
    local ok, res = pcall(function()
        return request({ Url = url, Method = "GET", Headers = { ["User-Agent"] = "Mozilla/5.0" } })
    end)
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
    local s = html:gsub("<[^>]->", " ")
    s = s:gsub("&#x27;", "'"):gsub("&quot;", '"'):gsub("&amp;", "&"):gsub("&#39;", "'")
    return s
end

local function score_choices(q, choices)
    local scores = {}
    for _, c in ipairs(choices) do scores[c] = { wiki = 0, ddg = 0, score = 0 } end
    -- one Wikipedia search for the question itself; the top snippets mention the answer
    local wiki = http_get("https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch="
        .. HS:UrlEncode(q) .. "&format=json&srlimit=3&srprop=snippet")
    if wiki then
        local text = strip_tags(wiki)
        for _, c in ipairs(choices) do
            scores[c].wiki = count_plain(text, c)
        end
    end
    -- one DuckDuckGo lite search for the question
    local ddg = http_get("https://lite.duckduckgo.com/lite/?q=" .. HS:UrlEncode(q))
    if ddg then
        local text = strip_tags(ddg)
        for _, c in ipairs(choices) do
            scores[c].ddg = count_plain(text, c)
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

getgenv().trivia_score_test = score_choices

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

-- ---------- main answer routine ----------
local function answer_round(choices)
    if answered_this_round then return end
    answered_this_round = true
    status.state = "reading question"
    current_choices = choices
    status.choices = choices
    local q = wait_for_question(6)
    status.question = q
    local pick, scores = nil, nil
    local source = "cache"
    local cached = find_cached(q)
    if cached then pick = match_choice(cached, choices) end
    if not pick then
        source = "web"
        status.state = "searching"
        local ok, best, sc = pcall(score_choices, q, choices)
        if ok and best then pick, scores = best, sc end
        if not pick then pick = choices[1] end
    end
    status.pick = pick
    status.scores = scores
    status.correct = nil
    status.source = source
    status.state = "answering"
    pending_pick = pick
    server.answerSubmitted:FireServer(pick)
    status.answered += 1
    task.wait(0.5)
    status.state = "answered (" .. tostring(pick) .. ")"
end

-- ---------- auto next question ----------
local function auto_pick_question()
    local p = game:GetService("Players").LocalPlayer
    local pg = p:FindFirstChild("PlayerGui")
    local tb = pg and pg:FindFirstChild("triviaBoard")
    local avail = {}
    for _ = 1, 20 do
        if tb then
            for _, d in ipairs(tb:GetDescendants()) do
                if d:IsA("TextButton") and d.Name:match("^category%d+_%d+$") and d.Visible and d.Interactable then
                    avail[#avail + 1] = d.Name
                end
            end
        end
        if #avail > 0 then break end
        task.wait(0.5)
        pg = p:FindFirstChild("PlayerGui")
        tb = pg and pg:FindFirstChild("triviaBoard")
    end
    if #avail == 0 then return end
    local name = avail[math.random(1, #avail)]
    status.state = "picking " .. name
    pcall(function() server.promptSelected:FireServer(name) end)
end

-- ---------- event wiring ----------
if not getgenv()._trivia_hooked then
    getgenv()._trivia_hooked = true

    client.displayQuestion.OnClientEvent:Connect(function()
        current_question = ""
        typed_max = RS.question.Value or ""
        current_choices = nil
        pending_pick = nil
        answered_this_round = false
        status.question = ""
        status.choices = {}
        status.pick = nil
        status.scores = nil
        status.correct = nil
        status.state = "question shown"
    end)

    client.toggleBuzzer.OnClientEvent:Connect(function(show)
        if show then
            if getgenv().trivia_auto_buzz == false then
                status.state = "buzzer open (auto-buzz off)"
                return
            end
            status.state = "buzzing"
            task.spawn(function()
                -- do not buzz mid-typewriter; wait for the question text to settle
                local last, stable = "", 0
                local deadline = os.clock() + 2.5
                while os.clock() < deadline do
                    local v = RS.question.Value
                    if v ~= last then last = v; stable = 0 else stable += 1 end
                    local done = #v > 10 and (v:find("[%?%.%!:]$") ~= nil or stable >= 3)
                    if done then break end
                    task.wait(0.05)
                end
                pcall(function() server.buzzIn:FireServer() end)
            end)
        else
            if not answered_this_round and status.state == "buzzing" then
                status.state = "missed buzz"
            end
        end
    end)

    client.toggleAnswerBox.OnClientEvent:Connect(function(show, choices)
        if show and type(choices) == "table" and #choices >= 2 then
            task.spawn(function() answer_round(choices) end)
        end
    end)

    client.hostMsg.OnClientEvent:Connect(function(msg)
        local text = tostring(msg)
        local ans = text:match("The answer was <font[^>]*>([^<]+)</font>")
        if ans then
            status.correct = ans
            local key = norm(status.question)
            if #key > 8 then
                cache[key] = ans
                status.cache_size += 1
                save_cache()
            end
            if pending_pick then
                if norm(pending_pick) == norm(ans) or (norm(ans):find(norm(pending_pick), 1, true) and #norm(pending_pick) > 2) then
                    status.correct_count += 1
                end
            end
            status.state = "revealed: " .. ans
            pending_pick = nil
        elseif text:lower():find("choose the next question", 1, true) and status.auto_next then
            task.defer(function()
                task.wait(1.5)
                auto_pick_question()
            end)
        end
    end)
end

status.state = "ready"
return "trivia auto solver loaded"
