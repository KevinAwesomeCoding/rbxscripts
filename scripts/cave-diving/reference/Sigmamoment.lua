
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")


local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local UsePickaxe = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("UsePickaxe")


local activated = {}
local hbParts = {}
local guiParts = {}
local range = 10
local collectedCount = 0
local scriptEnabled = false
local fastMiningEnabled = false
local normalDelay = 0.5
local fastDelay = 0.0001


local indicatorsVisible = true


local screenGui = Instance.new("ScreenGui", playerGui)
screenGui.Name = "HB_GUI"
screenGui.ResetOnSpawn = false

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 300, 0.044, 220)
mainFrame.Position = UDim2.new(0.5, -400, 0.5, -155)
mainFrame.BackgroundColor3 = Color3.fromRGB(40, 20, 0)
mainFrame.BorderColor3 = Color3.fromRGB(100, 60, 20)
mainFrame.BorderSizePixel = 6
mainFrame.Active = true
mainFrame.Draggable = true
mainFrame.Parent = screenGui

local teleportButton = Instance.new("TextButton", mainFrame)
teleportButton.Size = UDim2.new(1, -20, 0, 30)
teleportButton.Position = UDim2.new(0, 10, 0.7, -90)
teleportButton.Text = "🚀 Teleport to Gold"
teleportButton.BackgroundColor3 = Color3.fromRGB(90, 60, 20)
teleportButton.Font = Enum.Font.Arcade
teleportButton.TextSize = 18
teleportButton.TextColor3 = Color3.fromRGB(255, 255, 180)


local teleportButton = Instance.new("TextButton", mainFrame)
teleportButton.Size = UDim2.new(1, -20, 0, 30)
teleportButton.Position = UDim2.new(0, 10, 0.7, -90)
teleportButton.Text = "🚀 Teleport to Gold"
teleportButton.BackgroundColor3 = Color3.fromRGB(90, 60, 20)
teleportButton.Font = Enum.Font.Arcade
teleportButton.TextSize = 18
teleportButton.TextColor3 = Color3.fromRGB(255, 255, 180)


local title = Instance.new("TextLabel", mainFrame)
title.Size = UDim2.new(1, 0, 0, 40)
title.BackgroundTransparency = 1
title.Text = "⛏ Juzzy Mining"
title.Font = Enum.Font.Arcade
title.TextSize = 24
title.TextColor3 = Color3.fromRGB(255, 255, 120)

local statusLabel = Instance.new("TextLabel", mainFrame)
statusLabel.Size = UDim2.new(1, -20, 0, 30)
statusLabel.Position = UDim2.new(0, 10, 0, 50)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = "Status: 🔴 Disabled"
statusLabel.Font = Enum.Font.Arcade
statusLabel.TextSize = 20
statusLabel.TextColor3 = Color3.fromRGB(255, 100, 100)
statusLabel.TextXAlignment = Enum.TextXAlignment.Left

local countLabel = Instance.new("TextLabel", mainFrame)
countLabel.Size = UDim2.new(1, -20, 0, 30)
countLabel.Position = UDim2.new(0, 10, -0.05, 90)
countLabel.BackgroundTransparency = 1
countLabel.Text = "✅ Collected: 0"
countLabel.Font = Enum.Font.Arcade
countLabel.TextSize = 20
countLabel.TextColor3 = Color3.fromRGB(150, 255, 150)
countLabel.TextXAlignment = Enum.TextXAlignment.Left

local toggleButton = Instance.new("TextButton", mainFrame)
toggleButton.Size = UDim2.new(1, -20, 0, 40)
toggleButton.Position = UDim2.new(0, 10, 1, -50)
toggleButton.Text = "▶️ Enable"
toggleButton.BackgroundColor3 = Color3.fromRGB(40, 80, 40)
toggleButton.Font = Enum.Font.Arcade
toggleButton.TextSize = 22
toggleButton.TextColor3 = Color3.fromRGB(255, 255, 255)

local fastButton = Instance.new("TextButton", mainFrame)
fastButton.Size = UDim2.new(1, -20, 0, 30)
fastButton.Position = UDim2.new(0, 10, 1, -90)
fastButton.Text = "⚡ Fast Mining: OFF"
fastButton.BackgroundColor3 = Color3.fromRGB(80, 80, 40)
fastButton.Font = Enum.Font.Arcade
fastButton.TextSize = 18
fastButton.TextColor3 = Color3.fromRGB(255, 255, 200)

local testbutton = Instance.new("TextButton", mainFrame)
testbutton.Size = UDim2.new(1, -20, 0, 30)
testbutton.Position = UDim2.new(0, 10, 0.85, -90)
testbutton.Text = "Hide Indicators" -- Начинаем с индикаторов видимых
testbutton.BackgroundColor3 = Color3.fromRGB(80, 80, 40)
testbutton.Font = Enum.Font.Arcade
testbutton.TextSize = 18
testbutton.TextColor3 = Color3.fromRGB(234, 194, 214)


local function updateStatus(text, color)
	statusLabel.Text = "Status: " .. text
	statusLabel.TextColor3 = color
end

local function updateCount()
	countLabel.Text = "✅ Collected: " .. collectedCount
end

-- Indicator
local function createIndicator(part)
	if guiParts[part] then return end
	local gui = Instance.new("BillboardGui", part)
	gui.Adornee = part
	gui.Size = UDim2.new(0, 40, 0, 40)
	gui.AlwaysOnTop = true
	gui.StudsOffset = Vector3.new(0, 3, 0)

	local label = Instance.new("TextLabel", gui)
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.Text = "🪓"
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 220, 0)
	label.Font = Enum.Font.Arcade

	guiParts[part] = gui

	local tween = TweenService:Create(gui, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		StudsOffset = Vector3.new(0, 3.5, 0)
	})
	tween:Play()
end

local function removeIndicator(part)
	if guiParts[part] then
		guiParts[part]:Destroy()
		guiParts[part] = nil
	end
end

local function getHRP()
	local char = player.Character or player.CharacterAdded:Wait()
	return char:WaitForChild("HumanoidRootPart")
end

local hrp = getHRP()
player.CharacterAdded:Connect(function(char)
	hrp = char:WaitForChild("HumanoidRootPart")
end)


local function addHB(part)
	if not table.find(hbParts, part) then
		table.insert(hbParts, part)
	end
end

for _, part in ipairs(Workspace:GetDescendants()) do
	if part:IsA("BasePart") and part.Name == "HB" then
		addHB(part)
	end
end

Workspace.DescendantAdded:Connect(function(desc)
	if desc:IsA("BasePart") and desc.Name == "HB" then
		addHB(desc)

		if indicatorsVisible then
			createIndicator(desc)
		end
	end
end)


RunService.RenderStepped:Connect(function()
	if not scriptEnabled then return end
	if not hrp or not hrp.Parent then
		hrp = getHRP()
	end

	local near = false
	for _, part in ipairs(hbParts) do
		if part and part.Parent then
			local dist = (hrp.Position - part.Position).Magnitude
			if dist <= range then
				near = true
				if indicatorsVisible then
					createIndicator(part)
				else
					removeIndicator(part)
				end

				if not activated[part] then
					updateStatus("⛏ Mining...", Color3.fromRGB(255, 200, 0))
					activated[part] = true
					UsePickaxe:InvokeServer(part.CFrame)
					collectedCount = collectedCount + 1
					updateCount()

					task.delay(fastMiningEnabled and fastDelay or normalDelay, function()
						activated[part] = nil
					end)
				end
			else
				removeIndicator(part)
			end
		end
	end

	if not near then
		updateStatus("🟢 Ready", Color3.fromRGB(120, 255, 120))
	end
end)

toggleButton.MouseButton1Click:Connect(function()
	scriptEnabled = not scriptEnabled
	if scriptEnabled then
		updateStatus("🟢 Ready", Color3.fromRGB(120, 255, 120))
		toggleButton.Text = "⏹️ Disable"
		toggleButton.BackgroundColor3 = Color3.fromRGB(120, 40, 40)
	else
		updateStatus("🔴 Disabled", Color3.fromRGB(255, 100, 100))
		toggleButton.Text = "▶️ Enable"
		toggleButton.BackgroundColor3 = Color3.fromRGB(40, 80, 40)
	end
end)

fastButton.MouseButton1Click:Connect(function()
	fastMiningEnabled = not fastMiningEnabled
	if fastMiningEnabled then
		fastButton.Text = "⚡ Fast Mining: ON"
		fastButton.BackgroundColor3 = Color3.fromRGB(150, 150, 60)
	else
		fastButton.Text = "⚡ Fast Mining: OFF"
		fastButton.BackgroundColor3 = Color3.fromRGB(80, 80, 40)
	end
end)

testbutton.MouseButton1Click:Connect(function()
	indicatorsVisible = not indicatorsVisible

	if indicatorsVisible then
		for _, part in ipairs(hbParts) do
			createIndicator(part)
		end
		testbutton.Text = "Hide Indicators"
	else
		for _, part in ipairs(hbParts) do
			removeIndicator(part)
		end
		testbutton.Text = "Show Indicators"
	end
end)

teleportButton.MouseButton1Click:Connect(function()
	local oresFolder = Workspace:FindFirstChild("Ores")
	if oresFolder then
		local goldModels = {}
		for _, child in ipairs(oresFolder:GetChildren()) do
			if child:IsA("Model") and child.Name == "Gold" and child:FindFirstChild("HB") then
				table.insert(goldModels, child)
			end
		end

		if #goldModels > 0 then
			local randomGold = goldModels[math.random(1, #goldModels)]
			local char = player.Character or player.CharacterAdded:Wait()
			local hrp = char:FindFirstChild("HumanoidRootPart")
			if hrp then
				local targetCFrame = randomGold.PrimaryPart.CFrame + Vector3.new(0, 5, 0)

				
				local tweenInfo = TweenInfo.new(
					5, 
					Enum.EasingStyle.Quad,
					Enum.EasingDirection.Out
				)

				local goal = {CFrame = targetCFrame}
				local tween = TweenService:Create(hrp, tweenInfo, goal)
				tween:Play()
			end
		else
			warn("No valid Gold models with PrimaryPart found in Ores.")
		end
	else
		warn("Ores folder not found in Workspace.")
	end
end)



