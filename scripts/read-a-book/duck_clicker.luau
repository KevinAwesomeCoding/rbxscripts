-- duck_clicker.luau — collects every remaining HiddenDuck in "Read a Book"
-- Client-side executor script (Xeno). Teleports the character within click range
-- of each unfound duck, then fires the same Net "Duck" action the ClickDetector uses.

-- Game gate: only run inside "Read a Book"
local BOOK_PLACE = 133170104821581
if game.PlaceId ~= BOOK_PLACE then
    print(("[duck_clicker] wrong game (%s) - not loading"):format(tostring(game.PlaceId)))
    return
end

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local localPlayer = Players.LocalPlayer
local character = localPlayer.Character or localPlayer.CharacterAdded:Wait()
local rootPart = character:WaitForChild("HumanoidRootPart")
local net = ReplicatedStorage:WaitForChild("ReadingPlatform"):WaitForChild("Net")
local call = net:WaitForChild("Call")

local collected, failed = 0, 0

for _, duck in ipairs(CollectionService:GetTagged("HiddenDuck")) do
    if (duck.LocalTransparencyModifier or 0) <= 0.5 then
        local id = duck:GetAttribute("DuckId")
        local position = duck.Position

        -- move within MaxActivationDistance so the server accepts the duck action
        rootPart.CFrame = CFrame.new(position.X, position.Y + 3, position.Z + 6)
        task.wait(0.45)

        local ok, response = pcall(function()
            return call:InvokeServer("Duck", { id = id })
        end)

        if ok and type(response) == "table" and response.ok then
            collected += 1
            print(("[duck_clicker] duck %d collected (%s/%s)"):format(id, tostring(response.count), tostring(response.total)))
        else
            failed += 1
            warn(("[duck_clicker] duck %d failed: %s"):format(id, tostring(response)))
        end

        task.wait(0.35)
    end
end

print(("[duck_clicker] done — collected %d, failed %d"):format(collected, failed))
