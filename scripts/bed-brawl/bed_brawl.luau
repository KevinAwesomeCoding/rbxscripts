--!nocheck
-- Bed Brawl companion: local match HUD and optional player markers.
-- No remotes are fired, hooked, or invoked.
if game.PlaceId ~= 88731063470782 and game.GameId ~= 10775003394 then
    return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local localPlayer = Players.LocalPlayer
if not localPlayer then
    repeat task.wait(0.1) until Players.LocalPlayer
    localPlayer = Players.LocalPlayer
end
local env = type(getgenv) == "function" and getgenv() or _G

if type(env.BedBrawl) == "table" and type(env.BedBrawl.unload) == "function" then
    pcall(env.BedBrawl.unload)
end

local CONFIG_FILE = "bedbrawl_companion.cfg"
local config = { markers = false, visible = true }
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
    pcall(writefile, CONFIG_FILE,
        "markers=" .. tostring(config.markers) .. "\nvisible=" .. tostring(config.visible) .. "\n")
end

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
gui.Name = "BedBrawlCompanion"
gui.ResetOnSpawn = false
gui.DisplayOrder = 1000
gui.Parent = parent

local window = Instance.new("Frame")
window.Name = "Window"
window.Size = UDim2.fromOffset(310, 245)
window.Position = UDim2.new(1, -330, 0, 65)
window.BackgroundColor3 = Color3.fromRGB(22, 27, 37)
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
    item.TextSize = size or 14
    item.TextWrapped = true
    item.Text = text
    item.Parent = window
    return item
end

local title = label("Title", "BED BRAWL  |  COMPANION", 10, 23, 16)
title.Active = true
local status = label("Status", "Reading match state...", 42, 89)
local beds = label("Beds", "", 137, 55)

local toggle = Instance.new("TextButton")
toggle.Name = "Markers"
toggle.Size = UDim2.fromOffset(130, 28)
toggle.Position = UDim2.fromOffset(12, 204)
toggle.BackgroundColor3 = Color3.fromRGB(44, 57, 76)
toggle.TextColor3 = Color3.fromRGB(240, 245, 250)
toggle.Font = Enum.Font.Code
toggle.TextSize = 13
toggle.Parent = window
local hint = label("Hint", "K: show/hide  |  drag title", 209, 22, 12)
hint.Position = UDim2.fromOffset(151, 209)

local connections = {}
local highlights = {}
local running = true
local lastSnapshot = {}
local function connect(signal, fn)
    local connection = signal:Connect(fn)
    connections[#connections + 1] = connection
    return connection
end

local function clearMarkers()
    for player, marker in pairs(highlights) do
        marker:Destroy()
        highlights[player] = nil
    end
end

local function updateMarkers()
    if not config.markers then clearMarkers(); return end
    local ownTeam = localPlayer:GetAttribute("Team")
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= localPlayer then
            local character = player.Character
            local alive = character and character:FindFirstChildOfClass("Humanoid")
            local enemy = ownTeam ~= nil and player:GetAttribute("Team") ~= nil
                and player:GetAttribute("Team") ~= ownTeam
            if enemy and alive and alive.Health > 0 and character.Parent then
                local marker = highlights[player]
                if not marker or marker.Parent ~= character then
                    if marker then marker:Destroy() end
                    marker = Instance.new("Highlight")
                    marker.Name = "BedBrawlLocalMarker"
                    marker.FillColor = Color3.fromRGB(232, 75, 83)
                    marker.OutlineColor = Color3.fromRGB(255, 240, 240)
                    marker.FillTransparency = 0.8
                    marker.DepthMode = Enum.HighlightDepthMode.Occluded
                    marker.Parent = character
                    highlights[player] = marker
                end
            elseif highlights[player] then
                highlights[player]:Destroy()
                highlights[player] = nil
            end
        end
    end
    for player, marker in pairs(highlights) do
        if player.Parent ~= Players then marker:Destroy(); highlights[player] = nil end
    end
end

local function snapshot()
    local character = localPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local matchId = localPlayer:GetAttribute("Match")
    local matches = ReplicatedStorage:FindFirstChild("Matches")
    local match = matches and matchId and matches:FindFirstChild(tostring(matchId))
    local phase = match and match:GetAttribute("Phase") or "none"
    local ownTeam = localPlayer:GetAttribute("Team")
    local nearest, nearestDistance, enemyCount = nil, math.huge, 0
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= localPlayer and ownTeam ~= nil
            and player:GetAttribute("Team") ~= nil
            and player:GetAttribute("Team") ~= ownTeam then
            local theirChar = player.Character
            local theirHumanoid = theirChar and theirChar:FindFirstChildOfClass("Humanoid")
            local theirRoot = theirChar and theirChar:FindFirstChild("HumanoidRootPart")
            if theirHumanoid and theirHumanoid.Health > 0 then
                enemyCount += 1
                if root and theirRoot then
                    local distance = (root.Position - theirRoot.Position).Magnitude
                    if distance < nearestDistance then
                        nearest, nearestDistance = player.Name, distance
                    end
                end
            end
        end
    end
    local bedLines = {}
    local teams = match and match:FindFirstChild("Teams")
    if teams then
        for _, team in ipairs(teams:GetChildren()) do
            local hasBed = team:GetAttribute("Bed")
            bedLines[#bedLines + 1] = team.Name .. ": "
                .. (hasBed == nil and "unknown"
                    or (hasBed == true and "bed intact" or "bed gone"))
        end
        table.sort(bedLines)
    end
    return {
        phase = tostring(phase), team = tostring(ownTeam or "?"),
        hp = humanoid and math.floor(humanoid.Health + 0.5) or 0,
        maxHp = humanoid and math.floor(humanoid.MaxHealth + 0.5) or 0,
        held = character and tostring(character:GetAttribute("HeldItem") or "none") or "none",
        enemyCount = enemyCount,
        nearest = nearest and (nearest .. " (" .. math.floor(nearestDistance + 0.5) .. " studs)") or "none",
        beds = table.concat(bedLines, "  |  "),
    }
end

local function refresh()
    local ok, data = pcall(snapshot)
    if not ok then return end
    lastSnapshot = data
    status.Text = ("Match: %s  |  Team: %s\nHP: %d/%d  |  Held: %s\nEnemies alive: %d\nNearest: %s")
        :format(data.phase, data.team, data.hp, data.maxHp, data.held, data.enemyCount, data.nearest)
    beds.Text = data.beds ~= "" and data.beds or "No team beds available"
    updateMarkers()
end

local function updateToggle()
    toggle.Text = "Markers: " .. (config.markers and "ON" or "OFF")
end
updateToggle()
connect(toggle.MouseButton1Click, function()
    config.markers = not config.markers
    updateToggle()
    if not config.markers then clearMarkers() end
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
    if not processed and input.KeyCode == Enum.KeyCode.K then
        config.visible = not config.visible
        window.Visible = config.visible
        save()
    end
end)
window.Visible = config.visible

task.spawn(function()
    while running do
        refresh()
        task.wait(0.5)
    end
end)

local api = { config = config }
function api.snapshot() return lastSnapshot end
function api.toggleMenu()
    config.visible = not config.visible
    window.Visible = config.visible
    save()
end
function api.unload()
    if not running then return end
    running = false
    for _, connection in ipairs(connections) do connection:Disconnect() end
    clearMarkers()
    gui:Destroy()
    save()
    if env.BedBrawl == api then env.BedBrawl = nil end
end
env.BedBrawl = api
print("[BedBrawl] companion loaded; press K for the HUD")
