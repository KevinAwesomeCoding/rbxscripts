--!nocheck
-- spy.luau -- two-way remote spy (outgoing + incoming) for any game
-- Run manually from the executor console (NOT autoexec):
--   loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/scripts/tools/spy.luau"))()
--
-- What recon.luau does NOT cover, this does:
--   * IN  lines: attaches OnClientEvent listeners to every RemoteEvent /
--     UnreliableRemoteEvent in the game and logs the args the SERVER sends.
--     New remotes are picked up automatically (rescan every 2s).
--   * OUT lines: hooks __namecall -> FireServer / InvokeServer calls.
--   * RET lines: return value of every InvokeServer.
-- Colors: amber = outgoing, cyan = incoming, green = invoke return.
-- RightControl hides the panel. Click any line to copy it to clipboard.
-- Console API: getgenv().spy.pause() / .resume() / .filter("text") / .clear()
--              getgenv().spy.lines (raw array)
-- Zero dependencies. Incoming lines show args, not the firing script's stack.

local MAX_LINES = 400
local MAX_REPR = 180
local TEXT_CAP = 2000

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local lp = Players.LocalPlayer

local COL_OUT = Color3.fromRGB(255, 210, 120)
local COL_IN = Color3.fromRGB(120, 220, 255)
local COL_RET = Color3.fromRGB(140, 255, 160)
local COL_SYS = Color3.fromRGB(160, 170, 185)

local state = {
    paused = false,
    filter = "",
    lines = {},
    countIn = 0,
    countOut = 0,
    connected = 0,
}

local function repr(v, depth)
    depth = depth or 0
    local t = typeof(v)
    if t == "string" then
        local s = v
        if #s > MAX_REPR then s = s:sub(1, MAX_REPR) .. "..." end
        return string.format("%q", s)
    elseif t == "Instance" then
        local ok, path = pcall(function() return v:GetFullName() end)
        return v.ClassName .. "(" .. (ok and path or "?") .. ")"
    elseif t == "table" then
        if depth >= 2 then return "{...}" end
        local out, n = {}, 0
        for k, val in pairs(v) do
            n = n + 1
            if n > 10 then
                out[#out + 1] = "..."
                break
            end
            out[#out + 1] = tostring(k) .. "=" .. repr(val, depth + 1)
        end
        return "{" .. table.concat(out, ", ") .. "}"
    end
    local ok, s = pcall(tostring, v)
    return ok and s or t
end

local function argsRepr(packed)
    local parts = {}
    for i = 1, math.min(packed.n, 10) do parts[i] = repr(packed[i]) end
    if packed.n > 10 then parts[#parts + 1] = "..." end
    return table.concat(parts, ",")
end

local function relPath(inst)
    local ok, full = pcall(function() return inst:GetFullName() end)
    if not ok then return tostring(inst) end
    return (full:gsub("^game%.", ""))
end

-- ---------- gui ----------

local function makeGui()
    local parent
    if gethui then
        local ok, hui = pcall(gethui)
        if ok and hui then parent = hui end
    end
    if not parent then
        local ok, pg = pcall(function() return lp:WaitForChild("PlayerGui", 5) end)
        parent = ok and pg or nil
    end
    if not parent then return nil end

    local old = parent:FindFirstChild("spy_panel")
    if old then old:Destroy() end

    local gui = Instance.new("ScreenGui")
    gui.Name = "spy_panel"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999
    gui.Parent = parent

    local frame = Instance.new("Frame")
    frame.Name = "Window"
    frame.Size = UDim2.new(0, 640, 0, 440)
    frame.Position = UDim2.fromOffset(20, 480)
    frame.BackgroundColor3 = Color3.fromRGB(18, 20, 26)
    frame.BackgroundTransparency = 0.05
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Draggable = true
    frame.Parent = gui

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(70, 90, 120)
    stroke.Thickness = 1
    stroke.Parent = frame

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 6)
    corner.Parent = frame

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -12, 0, 28)
    title.Position = UDim2.fromOffset(8, 4)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.Code
    title.TextSize = 14
    title.TextColor3 = Color3.fromRGB(160, 220, 255)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Text = "spy  [RCtrl hides]"
    title.Parent = frame

    local filterBox = Instance.new("TextBox")
    filterBox.Name = "Filter"
    filterBox.Position = UDim2.fromOffset(8, 34)
    filterBox.Size = UDim2.new(0, 200, 0, 24)
    filterBox.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
    filterBox.BorderSizePixel = 0
    filterBox.ClearTextOnFocus = false
    filterBox.Font = Enum.Font.Code
    filterBox.TextSize = 13
    filterBox.TextColor3 = Color3.fromRGB(220, 230, 240)
    filterBox.PlaceholderText = "filter (remote name / arg)"
    filterBox.PlaceholderColor3 = Color3.fromRGB(110, 120, 140)
    filterBox.Text = ""
    filterBox.Parent = frame

    local pauseBtn = Instance.new("TextButton")
    pauseBtn.Name = "Pause"
    pauseBtn.Position = UDim2.new(1, -148, 0, 34)
    pauseBtn.Size = UDim2.fromOffset(64, 24)
    pauseBtn.BackgroundColor3 = Color3.fromRGB(40, 52, 70)
    pauseBtn.BorderSizePixel = 0
    pauseBtn.Font = Enum.Font.Code
    pauseBtn.TextSize = 13
    pauseBtn.TextColor3 = Color3.fromRGB(220, 230, 240)
    pauseBtn.Text = "pause"
    pauseBtn.Parent = frame
    local pc = Instance.new("UICorner")
    pc.CornerRadius = UDim.new(0, 4)
    pc.Parent = pauseBtn

    local dirBtn = Instance.new("TextButton")
    dirBtn.Name = "Dir"
    dirBtn.Position = UDim2.new(1, -80, 0, 34)
    dirBtn.Size = UDim2.fromOffset(72, 24)
    dirBtn.BackgroundColor3 = Color3.fromRGB(40, 52, 70)
    dirBtn.BorderSizePixel = 0
    dirBtn.Font = Enum.Font.Code
    dirBtn.TextSize = 13
    dirBtn.TextColor3 = Color3.fromRGB(220, 230, 240)
    dirBtn.Text = "all"
    dirBtn.Parent = frame
    local dc = Instance.new("UICorner")
    dc.CornerRadius = UDim.new(0, 4)
    dc.Parent = dirBtn

    local scroll = Instance.new("ScrollingFrame")
    scroll.Name = "Log"
    scroll.Position = UDim2.fromOffset(8, 64)
    scroll.Size = UDim2.new(1, -16, 1, -104)
    scroll.BackgroundColor3 = Color3.fromRGB(10, 12, 16)
    scroll.BorderSizePixel = 0
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.CanvasSize = UDim2.fromOffset(0, 0)
    scroll.ScrollBarThickness = 6
    scroll.ScrollBarImageColor3 = Color3.fromRGB(80, 110, 150)
    scroll.Parent = frame

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 2)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = scroll

    local order = 0
    local function addLabel(text, color)
        order = order + 1
        local lbl = Instance.new("TextLabel")
        lbl.LayoutOrder = order
        lbl.Size = UDim2.new(1, -8, 0, 0)
        lbl.AutomaticSize = Enum.AutomaticSize.Y
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.Code
        lbl.TextSize = 12
        lbl.TextWrapped = true
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.TextColor3 = color or Color3.fromRGB(210, 220, 230)
        lbl.Text = text
        lbl.Active = true
        lbl.Parent = scroll
        lbl.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 then
                pcall(function() setclipboard(lbl.Text) end)
                title.Text = "spy  [line copied]"
            end
        end)
        return lbl
    end

    local function makeButton(text, x)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.fromOffset(130, 26)
        btn.Position = UDim2.new(0, 8 + x * 136, 1, -34)
        btn.BackgroundColor3 = Color3.fromRGB(40, 52, 70)
        btn.BorderSizePixel = 0
        btn.Font = Enum.Font.Code
        btn.TextSize = 13
        btn.TextColor3 = Color3.fromRGB(220, 230, 240)
        btn.Text = text
        btn.Parent = frame
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 4)
        c.Parent = btn
        return btn
    end

    local copyBtn = makeButton("Copy log", 0)
    local clearBtn = makeButton("Clear lines", 1)
    local refreshBtn = makeButton("Dump remotes", 2)

    return {
        gui = gui,
        title = title,
        filterBox = filterBox,
        pauseBtn = pauseBtn,
        dirBtn = dirBtn,
        scroll = scroll,
        addLabel = addLabel,
        copyBtn = copyBtn,
        clearBtn = clearBtn,
        refreshBtn = refreshBtn,
    }
end

local ui = makeGui()
local dirFilter = "all"

local function matches(text)
    if dirFilter ~= "all" then
        local tag = text:sub(1, 3)
        if dirFilter == "out" and not (tag == "OUT") then return false end
        if dirFilter == "in" and not (tag == "IN " or tag == "IN") then return false end
    end
    local f = state.filter
    if f ~= "" and not text:lower():find(f, 1, true) then return false end
    return true
end

local function rerender()
    if not ui then return end
    for _, ch in ipairs(ui.scroll:GetChildren()) do
        if ch:IsA("TextLabel") then ch:Destroy() end
    end
    local shown = 0
    local start = math.max(1, #state.lines - MAX_LINES + 1)
    for i = start, #state.lines do
        local entry = state.lines[i]
        if matches(entry.text) then
            ui.addLabel(entry.text, entry.color)
            shown = shown + 1
        end
    end
    ui.title.Text = string.format("spy  out=%d in=%d remotes=%d  [RCtrl hides]",
        state.countOut, state.countIn, state.connected)
end

local function push(text, color)
    state.lines[#state.lines + 1] = { text = text, color = color }
    if #state.lines > TEXT_CAP then table.remove(state.lines, 1) end
    if not ui then return end
    local f = state.filter
    if f == "" or text:lower():find(f, 1, true) then
        local lbl = ui.addLabel(text, color)
        task.defer(function()
            ui.scroll.CanvasPosition = Vector2.new(0,
                math.max(0, ui.scroll.CanvasSize.Y.Offset - ui.scroll.AbsoluteWindowSize.Y))
        end)
    end
end

local function stamp()
    local t = os.clock()
    return string.format("%6.1f", t)
end

-- ---------- outgoing hook ----------

local hookOk, hookErr = pcall(function()
    local oldNamecall
    oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
        local method = getnamecallmethod()
        local watch = method == "FireServer" or method == "InvokeServer"
        if watch and not state.paused then
            local nm = typeof(self) == "Instance" and relPath(self) or tostring(self)
            local packed = table.pack(...)
            local ok, err = pcall(function()
                local a = argsRepr(packed)
                state.countOut = state.countOut + 1
                push(string.format("%s OUT %s:%s(%s)", stamp(), nm, method, a), COL_OUT)
            end)
            if not ok then
                push("(outgoing repr error) " .. tostring(err), COL_SYS)
            end
            if method == "InvokeServer" then
                local ret = oldNamecall(self, ...)
                pcall(function()
                    push(string.format("%s RET %s -> %s", stamp(), nm, repr(ret)), COL_RET)
                end)
                return ret
            end
        end
        return oldNamecall(self, ...)
    end))
end)

if not hookOk then
    push("(hook failed) " .. tostring(hookErr), COL_SYS)
end

-- ---------- incoming listeners ----------

local attached = {}
local stack = {}

local function attachIncoming(ev)
    local ok, conn = pcall(function()
        return ev.OnClientEvent:Connect(function(...)
            if state.paused then return end
            local packed = table.pack(...)
            local good, err = pcall(function()
                local a = argsRepr(packed)
                state.countIn = state.countIn + 1
                push(string.format("%s IN  %s(%s)", stamp(), relPath(ev), a), COL_IN)
            end)
            if not good then
                push("(incoming repr error) " .. tostring(err), COL_SYS)
            end
        end)
    end)
    if ok and conn then
        attached[ev] = conn
        state.connected = state.connected + 1
    end
end

local function scanRemotes()
    local roots = { ReplicatedStorage, workspace, lp }
    local found = 0
    for _, root in ipairs(roots) do
        local ok, descs = pcall(function() return root:GetDescendants() end)
        if ok then
            for _, d in ipairs(descs) do
                if not attached[d] and (d:IsA("RemoteEvent") or d:IsA("UnreliableRemoteEvent")) then
                    attachIncoming(d)
                    found = found + 1
                end
            end
        end
    end
    return found
end

-- BindableEvent .Fire / .Event: hook Fire via __namecall too
table.insert(stack, task.spawn(function()
    pcall(function()
        local before = scanRemotes()
        push(string.format("[sys] incoming listeners attached to %d remote(s)", before), COL_SYS)
    end)
    while true do
        task.wait(2)
        local ok, added = pcall(scanRemotes)
        if ok and added and added > 0 then
            push(string.format("[sys] +%d new remote(s) listened", added), COL_SYS)
        end
    end
end))

-- ---------- buttons / hotkeys ----------

if ui then
    ui.pauseBtn.MouseButton1Click:Connect(function()
        state.paused = not state.paused
        ui.pauseBtn.Text = state.paused and "resume" or "pause"
        ui.pauseBtn.BackgroundColor3 = state.paused and Color3.fromRGB(90, 50, 50) or Color3.fromRGB(40, 52, 70)
    end)

    ui.dirBtn.MouseButton1Click:Connect(function()
        if dirFilter == "all" then
            dirFilter = "out"
            ui.dirBtn.Text = "out"
        elseif dirFilter == "out" then
            dirFilter = "in"
            ui.dirBtn.Text = "in"
        else
            dirFilter = "all"
            ui.dirBtn.Text = "all"
        end
        rerender()
    end)

    ui.filterBox.FocusLost:Connect(function()
        state.filter = ui.filterBox.Text:lower()
        rerender()
    end)

    ui.copyBtn.MouseButton1Click:Connect(function()
        local out = {}
        for _, e in ipairs(state.lines) do out[#out + 1] = e.text end
        pcall(function() setclipboard(table.concat(out, "\n")) end)
        ui.title.Text = "spy  [log copied]"
    end)

    ui.clearBtn.MouseButton1Click:Connect(function()
        state.lines = {}
        rerender()
    end)

    ui.refreshBtn.MouseButton1Click:Connect(function()
        local list = {}
        local roots = { ReplicatedStorage, workspace, lp }
        for _, root in ipairs(roots) do
            local ok, descs = pcall(function() return root:GetDescendants() end)
            if ok then
                for _, d in ipairs(descs) do
                    if d:IsA("RemoteEvent") or d:IsA("RemoteFunction")
                        or d:IsA("UnreliableRemoteEvent") or d:IsA("BindableEvent") then
                        list[#list + 1] = d.ClassName .. " " .. relPath(d)
                    end
                end
            end
        end
        pcall(function() setclipboard(table.concat(list, "\n")) end)
        push(string.format("[sys] dumped %d remote path(s) -> clipboard", #list), COL_SYS)
    end)
end

UserInputService.InputBegan:Connect(function(input, processed)
    if processed or not ui then return end
    if input.KeyCode == Enum.KeyCode.RightControl then
        ui.gui.Enabled = not ui.gui.Enabled
    end
end)

-- ---------- console API ----------

getgenv().spy = {
    lines = state.lines,
    pause = function()
        state.paused = true
        if ui then
            ui.pauseBtn.Text = "resume"
            ui.pauseBtn.BackgroundColor3 = Color3.fromRGB(90, 50, 50)
        end
    end,
    resume = function()
        state.paused = false
        if ui then
            ui.pauseBtn.Text = "pause"
            ui.pauseBtn.BackgroundColor3 = Color3.fromRGB(40, 52, 70)
        end
    end,
    filter = function(s)
        state.filter = tostring(s or ""):lower()
        if ui then ui.filterBox.Text = tostring(s or "") end
        rerender()
    end,
    clear = function()
        for i = #state.lines, 1, -1 do
            state.lines[i] = nil
        end
        rerender()
    end,
    rescan = function() return scanRemotes() end,
    stats = function()
        return { out = state.countOut, inn = state.countIn, remotes = state.connected }
    end,
}

print(string.format("[spy] ready - place=%d game=%d hook=%s", game.PlaceId, game.GameId, tostring(hookOk)))
