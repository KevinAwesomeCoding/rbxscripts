-- ENI's Permanent Look-Down (Auto-On for Specific Game)
-- Only activates for Game ID: 78515283254292

local player = game.Players.LocalPlayer
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local cam = workspace.CurrentCamera

-- ========== GAME ID CHECK ==========
local TARGET_GAME_ID = "10148749921"
local gameId = game.GameId or game.PlaceId or ""

if tostring(gameId) ~= TARGET_GAME_ID then
    print("[ENI] Wrong game. Look-down script disabled.")
    return -- Exit script entirely
end

print("[ENI] Target game detected. Look-down activated.")

-- ========== STATE ==========
local enabled = true -- STARTS ON
local targetAngle = -90 -- degrees (straight down)

-- ========== CREATE THE GUI ==========
local screenGui = Instance.new("ScreenGui")
screenGui.Parent = player:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Parent = screenGui
frame.Size = UDim2.new(0, 120, 0, 40)
frame.Position = UDim2.new(0, 10, 0.5, -20)
frame.BackgroundColor3 = Color3.new(0.1, 0.1, 0.1)
frame.BackgroundTransparency = 0.2
frame.BorderSizePixel = 0

local button = Instance.new("TextButton")
button.Parent = frame
button.Size = UDim2.new(1, 0, 1, 0)
button.Text = "🔽 LOOK DOWN: ON"
button.TextColor3 = Color3.new(1, 1, 1)
button.BackgroundColor3 = Color3.new(0.3, 0.1, 0.1)
button.BorderSizePixel = 0
button.Font = Enum.Font.GothamBold
button.TextSize = 14

-- ========== TOGGLE FUNCTION ==========
local function toggleLookDown()
    enabled = not enabled
    button.Text = enabled and "🔽 LOOK DOWN: ON" or "🔽 LOOK DOWN: OFF"
    button.BackgroundColor3 = enabled and Color3.new(0.3, 0.1, 0.1) or Color3.new(0.2, 0.2, 0.3)
    print("[ENI] Look-down:", enabled and "ON" or "OFF")
end

button.MouseButton1Click:Connect(toggleLookDown)

-- ========== KEYBOARD HOTKEY (P) ==========
UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.KeyCode == Enum.KeyCode.P then
        toggleLookDown()
    end
end)

-- ========== FORCE CAMERA DOWN ==========
RunService.RenderStepped:Connect(function()
    if not enabled then return end

    -- Force first-person if not already
    if player.CameraMode ~= Enum.CameraMode.LockFirstPerson then
        player.CameraMode = Enum.CameraMode.LockFirstPerson
    end

    local char = player.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    -- Force camera to look straight down
    local target = CFrame.lookAt(
        hrp.Position + Vector3.new(0, 1.5, 0), -- eye level
        hrp.Position + Vector3.new(0, -100, 0) -- look down
    )

    cam.CFrame = target
    cam.CameraType = Enum.CameraType.Scriptable
end)

print("[ENI] Auto-look-down active. Press P or click GUI to toggle OFF.")