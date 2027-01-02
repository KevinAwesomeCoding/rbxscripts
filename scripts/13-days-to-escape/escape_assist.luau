--!nocheck
-- 13 Days to Escape (Vesper / cell-block-b) companion.
-- ESP markers, objective HUD, optional auto-prompt and auto-dig.
-- Self-gated to PlaceId 109877974698369 / GameId 10769941703.
if game.PlaceId ~= 109877974698369 and game.GameId ~= 10769941703 then
    return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local localPlayer = Players.LocalPlayer
if not localPlayer then
    repeat task.wait(0.1) until Players.LocalPlayer
    localPlayer = Players.LocalPlayer
end
local env = type(getgenv) == "function" and getgenv() or _G

if type(env.Escape13Assist) == "table" and type(env.Escape13Assist.unload) == "function" then
    pcall(env.Escape13Assist.unload)
end

local CONFIG_FILE = "escape13_assist.cfg"
local config = { esp = true, autoPrompt = false, autoDig = false, visible = true }
if type(isfile) == "function" and type(readfile) == "function" then
    pcall(function()
        if isfile(CONFIG_FILE) then
            for line in readfile(CONFIG_FILE):gmatch("[^\r\n]+") do
                local key, value = line:match("^(%w+)=(%w+)$")
                if config[key] ~= nil then config[key] = value == "true" end
            end
        end
    end)
end

local function save()
    if type(writefile) ~= "function" then return end
    pcall(writefile, CONFIG_FILE, string.format(
        "esp=%s\nautoPrompt=%s\nautoDig=%s\nvisible=%s\n",
        tostring(config.esp), tostring(config.autoPrompt),
        tostring(config.autoDig), tostring(config.visible)))
end

-- =====================================================================
-- shared data
-- =====================================================================

local Shared = ReplicatedStorage:FindFirstChild("Shared")
local function safeRequire(name)
    if not Shared then return nil end
    local module = Shared:FindFirstChild(name)
    if not module or not module:IsA("LuaSourceContainer") then return nil end
    local ok, result = pcall(require, module)
    if ok then return result end
    return nil
end

local UtensilConfig = safeRequire("UtensilConfig")
local DigToolDurability = safeRequire("DigToolDurability")
local DigAim = safeRequire("DigAim")
local DigChannel = safeRequire("DigChannel")
local UtensilRules = safeRequire("UtensilRules")

local OBJECTIVE_LABELS = {
    "Buy a screwdriver from OJ",
    "Unscrew the toilet",
    "Move the toilet",
    "Get a digging tool from OJ",
    "Dig your way out",
}

-- =====================================================================
-- GUI
-- =====================================================================

local parent
if type(gethui) == "function" then
    local ok, result = pcall(gethui)
    if ok then parent = result end
end
parent = parent or localPlayer:FindFirstChildOfClass("PlayerGui")
if not parent then
    local ok, result = pcall(function() return localPlayer:WaitForChild("PlayerGui", 5) end)
    if ok then parent = result end
end
if not parent then return end

local gui = Instance.new("ScreenGui")
gui.Name = "Escape13Assist"
gui.ResetOnSpawn = false
gui.DisplayOrder = 1000
gui.Parent = parent

local window = Instance.new("Frame")
window.Name = "Window"
window.Size = UDim2.fromOffset(330, 250)
window.Position = UDim2.new(1, -350, 0, 65)
window.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
window.BorderSizePixel = 0
window.Parent = gui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = window

local function label(name, text, y, height, size)
    local item = Instance.new("TextLabel")
    item.Name = name
    item.Position = UDim2.fromOffset(12, y)
    item.Size = UDim2.new(1, -24, 0, height)
    item.BackgroundTransparency = 1
    item.TextColor3 = Color3.fromRGB(226, 234, 244)
    item.TextXAlignment = Enum.TextXAlignment.Left
    item.TextYAlignment = Enum.TextYAlignment.Top
    item.Font = Enum.Font.Code
    item.TextSize = size or 13
    item.TextWrapped = true
    item.Text = text
    item.Parent = window
    return item
end

local title = label("Title", "13 DAYS TO ESCAPE  |  ASSIST", 10, 22, 15)
title.Active = true
local status = label("Status", "Reading state...", 38, 122, 13)

local function toggleButton(name, text, x)
    local btn = Instance.new("TextButton")
    btn.Name = name
    btn.Size = UDim2.fromOffset(96, 28)
    btn.Position = UDim2.fromOffset(x, 168)
    btn.BackgroundColor3 = Color3.fromRGB(44, 57, 76)
    btn.TextColor3 = Color3.fromRGB(240, 245, 250)
    btn.Font = Enum.Font.Code
    btn.TextSize = 12
    btn.Text = text
    btn.Parent = window
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 5)
    c.Parent = btn
    return btn
end

local espButton = toggleButton("Esp", "ESP: ON", 12)
local promptButton = toggleButton("AutoPrompt", "PROMPT: OFF", 114)
local digButton = toggleButton("AutoDig", "DIG: OFF", 216)
local hint = label("Hint", "J: show/hide  |  drag title  |  toggles save", 206, 20, 12)

local connections = {}
local running = true
local function connect(signal, fn)
    local connection = signal:Connect(fn)
    connections[#connections + 1] = connection
    return connection
end

-- =====================================================================
-- ESP markers
-- =====================================================================

local markers = {}

local function destroyMarker(key)
    local marker = markers[key]
    if not marker then return end
    if marker.billboard then marker.billboard:Destroy() end
    if marker.highlight then marker.highlight:Destroy() end
    markers[key] = nil
end

local function clearMarkers()
    for key in pairs(markers) do destroyMarker(key) end
end

local function makeMarker(key, part, color, text, withHighlight)
    if not part or not part:IsA("BasePart") then return nil end
    local marker = markers[key]
    if marker and marker.part == part and marker.billboard and marker.billboard.Parent then
        marker.textLabel.Text = text
        marker.textLabel.TextColor3 = color
        marker.color = color
        return marker
    end
    if marker then destroyMarker(key) end
    local billboard = Instance.new("BillboardGui")
    billboard.Name = "Escape13Marker"
    billboard.Adornee = part
    billboard.AlwaysOnTop = true
    billboard.Size = UDim2.fromOffset(150, 22)
    billboard.StudsOffset = Vector3.new(0, 2.2, 0)
    billboard.MaxDistance = 400
    local textLabel = Instance.new("TextLabel")
    textLabel.Size = UDim2.fromScale(1, 1)
    textLabel.BackgroundTransparency = 1
    textLabel.Font = Enum.Font.Code
    textLabel.TextSize = 13
    textLabel.TextStrokeTransparency = 0.2
    textLabel.TextColor3 = color
    textLabel.Text = text
    textLabel.Parent = billboard
    billboard.Parent = parent

    local highlight = nil
    if withHighlight then
        highlight = Instance.new("Highlight")
        highlight.Name = "Escape13Highlight"
        highlight.Adornee = part
        highlight.FillColor = color
        highlight.OutlineColor = color
        highlight.FillTransparency = 0.82
        highlight.OutlineTransparency = 0.05
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.Parent = parent
    end

    marker = { part = part, billboard = billboard, textLabel = textLabel, highlight = highlight, color = color }
    markers[key] = marker
    return marker
end

local function updateEsp()
    if not config.esp then clearMarkers(); return end
    local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")

    -- ambient prison NPCs (guards, prisoners, staff)
    local activeNpc = {}
    for _, npc in ipairs(CollectionService:GetTagged("PrisonAmbientNPC")) do
        local role = npc:GetAttribute("Role")
        local part = npc:FindFirstChild("HumanoidRootPart") or npc:FindFirstChild("Head") or npc:FindFirstChildWhichIsA("BasePart")
        if part then
            local key = "npc_" .. npc:GetFullName()
            activeNpc[key] = true
            local color = role == "Guard" and Color3.fromRGB(255, 92, 92)
                or (role == "Prisoner" and Color3.fromRGB(255, 200, 120) or Color3.fromRGB(190, 200, 215))
            local text = (role and tostring(role) or "NPC")
                            local marker = makeMarker(key, part, color, text, true)
            if marker then
                local dist = root and math.floor((root.Position - part.Position).Magnitude + 0.5) or 0
                marker.textLabel.Text = text .. "  " .. dist .. "m"
            end
        end
    end
    for key in pairs(markers) do
        if key:sub(1, 4) == "npc_" and not activeNpc[key] then destroyMarker(key) end
    end

    -- security cameras
    local prisonIsland = workspace:FindFirstChild("PrisonIsland")
    local cameras = prisonIsland and prisonIsland:FindFirstChild("SecurityCameras")
    if cameras then
        local activeCam = {}
        for _, cam in ipairs(cameras:GetChildren()) do
            local part = cam:FindFirstChildWhichIsA("BasePart", true)
            if part then
                local key = "cam_" .. cam.Name
                activeCam[key] = true
                makeMarker(key, part, Color3.fromRGB(90, 220, 255), "CAM " .. cam.Name .. "", true)
            end
        end
        for key in pairs(markers) do
            if key:sub(1, 4) == "cam_" and not activeCam[key] then destroyMarker(key) end
        end
    end

    -- objective points: Cell13 toilet / DigCover
    local blockB = prisonIsland and prisonIsland:FindFirstChild("CellBlockB")
    local cell13 = blockB and blockB:FindFirstChild("Cell13")
    if cell13 then
        local toilet = cell13:FindFirstChild("Toilet")
        if toilet then
            local part = toilet:IsA("BasePart") and toilet or toilet:FindFirstChildWhichIsA("BasePart", true)
            makeMarker("obj_toilet", part, Color3.fromRGB(255, 226, 110),
                "TOILET" .. (toilet:GetAttribute("PanelOpen") and " OPEN" or ""), false)
        end
        local cover = cell13:FindFirstChild("DigCover")
        if cover then
            local part = cover:IsA("BasePart") and cover or cover:FindFirstChildWhichIsA("BasePart", true)
            makeMarker("obj_digcover", part, Color3.fromRGB(255, 150, 70),
                "DIG HERE" .. (cover:GetAttribute("DigExposed") and " READY" or ""), false)
        end
    end

    -- escape tunnel
    local tunnel = workspace:FindFirstChild("PrisonEscapeTunnel")
    if tunnel then
        local part = tunnel:FindFirstChildWhichIsA("BasePart", true)
        if part then
            local removed = tunnel:GetAttribute("RemovedCubicStuds")
            local ready = tunnel:GetAttribute("Ready")
            makeMarker("obj_tunnel", part, Color3.fromRGB(240, 120, 255),
                string.format("TUNNEL ready=%s dug=%s", tostring(ready), tostring(removed)), false)
        end
    end

    -- other players
    local activePlayer = {}
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= localPlayer and player.Character then
            local part = player.Character:FindFirstChild("HumanoidRootPart")
            if part then
                local key = "player_" .. player.Name
                activePlayer[key] = true
                makeMarker(key, part, Color3.fromRGB(120, 255, 150), player.Name, false)
            end
        end
    end
    for key in pairs(markers) do
        if key:sub(1, 7) == "player_" and not activePlayer[key] then destroyMarker(key) end
    end
end

-- =====================================================================
-- player / objective state
-- =====================================================================

local function toolsList()
    local out = {}
    local backpack = localPlayer:FindFirstChildOfClass("Backpack")
    local character = localPlayer.Character
    if backpack then
        for _, c in ipairs(backpack:GetChildren()) do
            if c:IsA("Tool") then out[#out + 1] = c end
        end
    end
    if character then
        for _, c in ipairs(character:GetChildren()) do
            if c:IsA("Tool") then out[#out + 1] = c end
        end
    end
    return out
end

local function findTool(predicate)
    for _, tool in ipairs(toolsList()) do
        if predicate(tool) then return tool end
    end
    return nil
end

local function toolReward(tool)
    local reward = tool:GetAttribute("OJReward")
    if reward then return reward end
    if tool:GetAttribute("GuardEquipment") == "Keycard" then return "Keycard" end
    return nil
end

local function hasUsableDigTool()
    return findTool(function(tool)
        local reward = toolReward(tool)
        if not reward or not UtensilConfig or not UtensilConfig.isDigTool(reward) then return false end
        if not DigToolDurability then return true end
        local durability = DigToolDurability.read(tool, reward)
        return durability == nil or durability > 0
    end) ~= nil
end

local function currentStage()
    local map = workspace:GetAttribute("PrisonMapId")
    if map ~= "cell-block-b" then return nil, map end
    local hasDig = hasUsableDigTool()
    if workspace:GetAttribute("EscapeToiletMoved") then
        return hasDig and 5 or 4
    end
    if workspace:GetAttribute("EscapeToiletUnscrewed") then
        return 3
    end
    local hasScrewdriver = findTool(function(tool)
        return toolReward(tool) == "Screwdriver"
    end) ~= nil
    if hasScrewdriver or localPlayer:GetAttribute("ObjectiveScrewdriverBought") then
        return 2
    end
    return 1
end

-- =====================================================================
-- auto prompt
-- =====================================================================

local prompts = {}
do
    local ok = pcall(function()
        for _, d in ipairs(workspace:GetDescendants()) do
            if d:IsA("ProximityPrompt") then prompts[d] = true end
        end
    end)
    if ok then
        connect(workspace.DescendantAdded, function(d)
            if d:IsA("ProximityPrompt") then prompts[d] = true end
        end)
        connect(workspace.DescendantRemoving, function(d)
            if d:IsA("ProximityPrompt") then prompts[d] = nil end
        end)
    end
end

local ALLOW_WORDS = {
    "toilet", "screw", "unscrew", "move", "buy", "trade", "oj", "dig", "escape",
    "boat", "board", "leave", "open", "take", "get", "steal", "meal", "eat",
    "sleep", "bed", "heal", "revive", "pick", "vent", "grate", "use", "search",
    "loot", "vault", "code", "laundry", "library", "kitchen", "work",
}

local promptCooldowns = {}
local lastPromptText = ""

local function promptMatches(prompt)
    local parts = {}
    local ok1, a = pcall(function() return prompt.ActionText end)
    local ok2, o = pcall(function() return prompt.ObjectText end)
    local ok3, n = pcall(function() return prompt.Parent and prompt.Parent.Name or "" end)
    if ok1 then parts[#parts + 1] = tostring(a) end
    if ok2 then parts[#parts + 1] = tostring(o) end
    if ok3 then parts[#parts + 1] = tostring(n) end
    local full = table.concat(parts, " "):lower()
    if full:find("admin") then return false end
    for _, word in ipairs(ALLOW_WORDS) do
        if full:find(word, 1, true) then return true end
    end
    return false
end

local function firePrompt(prompt)
    local parentPart = prompt.Parent
    if not parentPart or not parentPart:IsA("BasePart") then
        parentPart = parentPart and parentPart:FindFirstChildWhichIsA("BasePart", true)
    end
    if not parentPart then return false end
    if type(fireproximityprompt) == "function" then
        local ok = pcall(fireproximityprompt, prompt)
        if ok then return true end
    end
    local vim = env.VirtualInputManager or VirtualInputManager
    if vim then
        local hold = tonumber(prompt.HoldDuration) or 0
        pcall(function()
            vim:SendKeyEvent(true, Enum.KeyCode.E, false, game)
            task.wait(math.max(hold, 0.05) + 0.05)
            vim:SendKeyEvent(false, Enum.KeyCode.E, false, game)
        end)
        return true
    end
    return false
end

local function runPrompts()
    if not config.autoPrompt then return end
    local character = localPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local now = os.clock()
    for prompt in pairs(prompts) do
        if prompt.Parent and prompt.Enabled ~= false then
            local parentPart = prompt.Parent
            if parentPart:IsA("BasePart") then
                local last = promptCooldowns[prompt] or 0
                if now - last > 0.6 and promptMatches(prompt) then
                    local dist = (root.Position - parentPart.Position).Magnitude
                    local maxDist = math.max(tonumber(prompt.MaxActivationDistance) or 10, 10)
                    if dist <= maxDist + 2 then
                        promptCooldowns[prompt] = now
                        local ok = firePrompt(prompt)
                        if ok then
                            lastPromptText = tostring(prompt.ActionText or "?") .. " @ " .. parentPart.Name
                        end
                        break
                    end
                end
            end
        end
    end
end

-- =====================================================================
-- auto dig (PrisonUtensilUse remote)
-- =====================================================================

local digState = {
    used = false,
    counter = 0,
    nextAt = 0,
    damageNote = "",
}

local function equippedTool()
    local character = localPlayer.Character
    if not character then return nil end
    return character:FindFirstChildOfClass("Tool")
end

local function equipDigTool()
    local equipped = equippedTool()
    if equipped then
        local reward = toolReward(equipped)
        if reward and UtensilConfig and UtensilConfig.isDigTool(reward) then
            return equipped, reward
        end
    end
    local candidate = findTool(function(tool)
        local reward = toolReward(tool)
        if not reward or not UtensilConfig or not UtensilConfig.isDigTool(reward) then return false end
        if not DigToolDurability then return true end
        local durability = DigToolDurability.read(tool, reward)
        return durability == nil or durability > 0
    end)
    if not candidate then return nil end
    pcall(function()
        candidate.Parent = localPlayer.Character
    end)
    return candidate, toolReward(candidate)
end

local function findDigDirection()
    local camera = workspace.CurrentCamera
    if not camera or not DigAim or not DigChannel then return nil end
    local camPos = camera.CFrame.Position
    local look = camera.CFrame.LookVector
    local function check(dir)
        local hit = DigAim.cast(localPlayer, dir, camPos, false)
        if hit and hit.Instance == workspace.Terrain
            and DigChannel.canTarget(hit.Position, hit.Normal, hit.Material) then
            return true
        end
        return false
    end
    if check(look) then return look end
    -- fan search around the look direction
    for _, pitch in ipairs({ -15, -30, -45, -60, -75, -90, 10, 25, 40 }) do
        for _, yaw in ipairs({ 0, -15, 15, -30, 30, -45, 45, -60, 60, -75, 75 }) do
            local cframe = CFrame.new(Vector3.zero, look)
                * CFrame.Angles(math.rad(pitch), math.rad(yaw), 0)
            local dir = cframe.LookVector
            if check(dir) then return dir end
        end
    end
    return nil
end

local function runAutoDig()
    if not config.autoDig then return end
    if not UtensilConfig or not DigAim or not DigChannel then return end
    local phase = localPlayer:GetAttribute("EntryPhase")
    if phase ~= "GameReady" or localPlayer:GetAttribute("RunEnded") then return end
    local now = os.clock()
    if now < digState.nextAt then return end

    local tool, reward = equipDigTool()
    if not tool or not reward then
        digState.damageNote = "no dig tool equipped"
        digState.nextAt = now + 0.5
        return
    end
    if DigToolDurability then
        local durability = DigToolDurability.read(tool, reward)
        if durability == 0 then
            digState.damageNote = "dig tool broken"
            digState.nextAt = now + 0.5
            return
        end
    end
    local dir = findDigDirection()
    if not dir then
        digState.damageNote = "no dig surface in reach"
        digState.nextAt = now + 0.25
        return
    end
    local remote = ReplicatedStorage:FindFirstChild(UtensilConfig.RemoteName or "PrisonUtensilUse")
    if not remote then
        digState.damageNote = "remote missing"
        return
    end
    local camera = workspace.CurrentCamera
    local camPos = camera and camera.CFrame.Position or Vector3.zero
    digState.counter += 1
    local swing = digState.counter
    local cooldown = 0.45
    if type(UtensilConfig.cooldown) == "function" then
        local ok, value = pcall(UtensilConfig.cooldown, reward)
        if ok and type(value) == "number" then cooldown = value end
    end
    local ok = pcall(function()
        remote:FireServer(dir, swing, camPos)
    end)
    digState.used = ok
    digState.damageNote = ok and ("digging " .. reward .. " #" .. swing) or "fire failed"
    digState.nextAt = os.clock() + cooldown + 0.03
end

-- =====================================================================
-- status + buttons
-- =====================================================================

local lastStatus = ""

local function refresh()
    local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
    local cash = localPlayer:GetAttribute("PrisonCash")
    local suspicion = localPlayer:GetAttribute("Suspicion")
    local nights = localPlayer:GetAttribute("RunNightsSurvived")
    local stage, map = currentStage()
    local mapId = map or workspace:GetAttribute("PrisonMapId")
    local lines = {}
    lines[#lines + 1] = string.format("Map: %s  |  Cash: %s  |  Susp: %s",
        tostring(mapId), tostring(cash or "?"),
        type(suspicion) == "number" and string.format("%.1f%%", suspicion) or tostring(suspicion))
    lines[#lines + 1] = string.format("Nights survived: %s  |  Class: %s",
        tostring(nights or "?"), tostring(localPlayer:GetAttribute("ActiveClass") or "?"))
    if stage then
        lines[#lines + 1] = string.format("Objective %d/%d: %s", stage, #OBJECTIVE_LABELS,
            OBJECTIVE_LABELS[stage] or "?")
    else
        lines[#lines + 1] = string.format("Objective (map %s): see locked-door notes", tostring(mapId))
    end
    local tunnel = workspace:FindFirstChild("PrisonEscapeTunnel")
    if tunnel then
        lines[#lines + 1] = string.format("Tunnel ready=%s dug=%s",
            tostring(tunnel:GetAttribute("Ready")), tostring(tunnel:GetAttribute("RemovedCubicStuds")))
    end
    lines[#lines + 1] = string.format("Dig: %s", digState.damageNote ~= "" and digState.damageNote or "idle")
    if config.autoPrompt and lastPromptText ~= "" then
        lines[#lines + 1] = "Prompt: " .. lastPromptText
    end
    if root then
        lines[#lines + 1] = string.format("Pos: %.0f, %.0f, %.0f",
            root.Position.X, root.Position.Y, root.Position.Z)
    end
    local text = table.concat(lines, "\n")
    if text ~= lastStatus then
        lastStatus = text
        status.Text = text
    end
end

local function updateToButtons()
    espButton.Text = "ESP: " .. (config.esp and "ON" or "OFF")
    promptButton.Text = "PROMPT: " .. (config.autoPrompt and "ON" or "OFF")
    digButton.Text = "DIG: " .. (config.autoDig and "ON" or "OFF")
    local function tint(btn, on)
        btn.BackgroundColor3 = on and Color3.fromRGB(40, 90, 60) or Color3.fromRGB(44, 57, 76)
    end
    tint(espButton, config.esp)
    tint(promptButton, config.autoPrompt)
    tint(digButton, config.autoDig)
end
updateToButtons()

connect(espButton.MouseButton1Click, function()
    config.esp = not config.esp
    updateToButtons()
    if not config.esp then clearMarkers() end
    save()
end)
connect(promptButton.MouseButton1Click, function()
    config.autoPrompt = not config.autoPrompt
    lastPromptText = ""
    updateToButtons()
    save()
end)
connect(digButton.MouseButton1Click, function()
    config.autoDig = not config.autoDig
    if not config.autoDig then digState.damageNote = "idle" end
    updateToButtons()
    save()
end)

local dragging, dragStart, initialPosition = false, nil, nil
connect(title.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging, dragStart, initialPosition = true, input.Position, window.Position
    end
end)
connect(UserInputService.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
end)
connect(UserInputService.InputChanged, function(input)
    if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
        local delta = input.Position - dragStart
        window.Position = UDim2.new(initialPosition.X.Scale, initialPosition.X.Offset + delta.X,
            initialPosition.Y.Scale, initialPosition.Y.Offset + delta.Y)
    end
end)
connect(UserInputService.InputBegan, function(input, processed)
    if not processed and input.KeyCode == Enum.KeyCode.J then
        config.visible = not config.visible
        window.Visible = config.visible
        save()
    end
end)
window.Visible = config.visible

-- =====================================================================
-- main loops
-- =====================================================================

task.spawn(function()
    while running do
        local ok = pcall(function()
            refresh()
            updateEsp()
            runPrompts()
            runAutoDig()
        end)
        if not ok then
            -- keep the loop alive; individual blocks pcall themselves
        end
        task.wait(0.2)
    end
end)

local api = { config = config, digState = digState }
function api.refresh() pcall(refresh); pcall(updateEsp) end
function api.toggle(key)
    if config[key] == nil then return nil end
    config[key] = not config[key]
    if key == "esp" and not config.esp then clearMarkers() end
    updateToButtons()
    save()
    return config[key]
end
function api.unload()
    if not running then return end
    running = false
    for _, connection in ipairs(connections) do pcall(function() connection:Disconnect() end) end
    clearMarkers()
    for prompt in pairs(prompts) do prompts[prompt] = nil end
    gui:Destroy()
    save()
    if env.Escape13Assist == api then env.Escape13Assist = nil end
end
env.Escape13Assist = api
print("[Escape13] assist loaded; press J for the panel")
