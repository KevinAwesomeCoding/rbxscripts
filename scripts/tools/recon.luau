--!nocheck
-- recon.luau -- universal game recon + outgoing remote spy
-- Run manually from the executor console (NOT autoexec):
--   loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/scripts/tools/recon.luau"))()
--
-- On load:
--   * prints PlaceId / GameId / PlaceVersion and copies them to clipboard
--   * lists every RemoteEvent/RemoteFunction/UnreliableRemoteEvent/BindableEvent
--     under ReplicatedStorage, Workspace and LocalPlayer (full path)
--   * dumps LocalPlayer ValueBase state (InventorySpace, leaderstats, etc.)
--   * hooks __namecall to log outgoing FireServer / InvokeServer calls live
-- Toggle the panel with RightControl (or LeftControl on mobile via tap on title).
-- Zero dependencies. Never errors out of the script.

local MAX_LINES = 160
local MAX_SPYLOG = 400
local MAX_REPR = 180

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local lp = Players.LocalPlayer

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
            if n > 10 then out[#out + 1] = "..." break end
            out[#out + 1] = tostring(k) .. "=" .. repr(val, depth + 1)
        end
        return "{" .. table.concat(out, ", ") .. "}"
    end
    local ok, s = pcall(tostring, v)
    return ok and s or t
end

-- ---------- report ----------

local function buildReport()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end

    local exec = "unknown"
    if identifyexecutor then
        local ok, name = pcall(identifyexecutor)
        if ok then exec = tostring(name) end
    end
    add(string.format("place=%d  game=%d  version=%d  exec=%s  job=%s",
        game.PlaceId, game.GameId, game.PlaceVersion, exec, tostring(game.JobId)))

    add("")
    add("== Remotes ==")
    local seen, count = {}, 0
    local roots = { ReplicatedStorage, workspace, lp }
    for _, root in ipairs(roots) do
        local ok, descs = pcall(function() return root:GetDescendants() end)
        if ok then
            for _, d in ipairs(descs) do
                if not seen[d] and (d:IsA("RemoteEvent") or d:IsA("RemoteFunction")
                    or d:IsA("UnreliableRemoteEvent") or d:IsA("BindableEvent")) then
                    seen[d] = true
                    count = count + 1
                    add(string.format("%-20s %s", d.ClassName, d:GetFullName()))
                end
            end
        end
    end
    if count == 0 then add("(none found)") end

    add("")
    add("== LocalPlayer state ==")
    for _, c in ipairs(lp:GetChildren()) do
        if c:IsA("ValueBase") then
            local ok, v = pcall(function() return c.Value end)
            add(string.format("%s = %s", c.Name, ok and repr(v) or "?"))
        elseif c:IsA("Folder") or c:IsA("Configuration") or c:IsA("Model") then
            local kids, n = {}, 0
            for _, k in ipairs(c:GetChildren()) do
                if k:IsA("ValueBase") then
                    n = n + 1
                    if n > 14 then kids[#kids + 1] = "..." break end
                    local ok, v = pcall(function() return k.Value end)
                    kids[#kids + 1] = k.Name .. "=" .. (ok and repr(v) or "?")
                end
            end
            add(string.format("%s [%s]: %s", c.Name, c.ClassName, table.concat(kids, ", ")))
        end
    end

    return table.concat(lines, "\n")
end

local reportText = buildReport()
print("[recon]\n" .. reportText)
pcall(function() setclipboard(reportText) end)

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

    local old = parent:FindFirstChild("recon_panel")
    if old then old:Destroy() end

    local gui = Instance.new("ScreenGui")
    gui.Name = "recon_panel"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999
    gui.Parent = parent

    local frame = Instance.new("Frame")
    frame.Name = "Window"
    frame.Size = UDim2.new(0, 600, 0, 420)
    frame.Position = UDim2.fromOffset(20, 60)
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
    title.Text = string.format("recon  place=%d  game=%d  [RCtrl hides]", game.PlaceId, game.GameId)
    title.Parent = frame

    local scroll = Instance.new("ScrollingFrame")
    scroll.Name = "Log"
    scroll.Position = UDim2.fromOffset(8, 38)
    scroll.Size = UDim2.new(1, -16, 1, -78)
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

    local lineCount = 0
    local function addLine(text, color)
        lineCount = lineCount + 1
        local lbl = Instance.new("TextLabel")
        lbl.LayoutOrder = lineCount
        lbl.Size = UDim2.new(1, -8, 0, 0)
        lbl.AutomaticSize = Enum.AutomaticSize.Y
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.Code
        lbl.TextSize = 13
        lbl.TextWrapped = true
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.TextColor3 = color or Color3.fromRGB(210, 220, 230)
        lbl.Text = text
        lbl.Parent = scroll
        if lineCount > MAX_LINES then
            local first
            for _, ch in ipairs(scroll:GetChildren()) do
                if ch:IsA("TextLabel") and (not first or ch.LayoutOrder < first.LayoutOrder) then
                    first = ch
                end
            end
            if first then first:Destroy() end
        end
        task.defer(function()
            scroll.CanvasPosition = Vector2.new(0, math.max(0, scroll.CanvasSize.Y.Offset - scroll.AbsoluteWindowSize.Y))
        end)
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

    local copyReport = makeButton("Copy report", 0)
    copyReport.MouseButton1Click:Connect(function()
        pcall(function() setclipboard(reportText) end)
        title.Text = "recon  place=" .. game.PlaceId .. "  game=" .. game.GameId .. "  [report copied]"
    end)

    local copyLog = makeButton("Copy spy log", 1)
    local clearBtn = makeButton("Clear lines", 2)

    return { gui = gui, addLine = addLine, copyLog = copyLog, clearBtn = clearBtn, title = title }
end

local ui = makeGui()
local spyLog = {}

local function addLine(text, color)
    if ui then ui.addLine(text, color) end
end

for _, line in ipairs(string.split(reportText, "\n")) do
    addLine(line)
end

-- ---------- spy ----------

local function onSpy(line)
    spyLog[#spyLog + 1] = line
    if #spyLog > MAX_SPYLOG then table.remove(spyLog, 1) end
    addLine(line, Color3.fromRGB(255, 210, 120))
    print("[recon spy] " .. line)
end

local spyOk = pcall(function()
    local oldNamecall
    oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
        local method = getnamecallmethod()
        if method == "FireServer" or method == "InvokeServer" then
            local args = table.pack(...)
            local ok, err = pcall(function()
                local parts = {}
                for i = 1, math.min(args.n, 8) do
                    parts[i] = repr(args[i])
                end
                if args.n > 8 then parts[#parts + 1] = "..." end
                local line = string.format("%s.%s:%s(%s)",
                    self.ClassName, self.Name, method, table.concat(parts, ", "))
                onSpy(line)
            end)
            if not ok then onSpy("(spy repr error) " .. tostring(err)) end
        end
        return oldNamecall(self, ...)
    end))
end)

addLine(spyOk and "spy installed - outgoing FireServer / InvokeServer will log here"
    or "spy install FAILED - report still written", Color3.fromRGB(140, 255, 160))

if ui then
    ui.copyLog.MouseButton1Click:Connect(function()
        pcall(function() setclipboard(table.concat(spyLog, "\n")) end)
        ui.title.Text = string.format("recon  place=%d  game=%d  [spy log copied]", game.PlaceId, game.GameId)
    end)
    ui.clearBtn.MouseButton1Click:Connect(function()
        for _, ch in ipairs(ui.gui:FindFirstChild("Window"):FindFirstChild("Log"):GetChildren()) do
            if ch:IsA("TextLabel") then ch:Destroy() end
        end
    end)
end

UserInputService.InputBegan:Connect(function(input, processed)
    if processed or not ui then return end
    if input.KeyCode == Enum.KeyCode.RightControl then
        ui.gui.Enabled = not ui.gui.Enabled
    end
end)

if setclipboard then
    pcall(function() setclipboard(reportText) end)
end

print(string.format("[recon] ready - place=%d game=%d payload=%s",
    game.PlaceId, game.GameId,
    tostring(ReplicatedStorage:FindFirstChild("Remotes") ~= nil)))
