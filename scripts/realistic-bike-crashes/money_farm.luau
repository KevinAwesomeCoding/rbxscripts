--!nocheck
-- Realistic Bike Crashes — Stunt Cash Farm (v8 — watchdog + mover cleanup)
--
-- Live-confirmed payout model (fresh server, place 86643068378208):
--   backflip base 130 x n x combo mult (1 + (n-1), max x10) x 1.5 (Perfect)
--   n=1  -> 195      n=2 -> 780      n=4 -> 3120      n=5 -> 4875 (slow)
--   n=10 -> 15000 (MaxPerCombo cap). n=20 slow also 15000 (cap).
--   Server validates n against sampled rotation (20 Hz):
--     > ~5 rev/s  -> "backflip:not turned" -> $0 (20 rev/s also blows up the bike solver)
--     < ~3.3 rev/s over 6s -> "backflip:no air" -> $0
--     overclaiming n -> silently clamped to measured turns
--   Cash bucket: 12,000/min (200/s) caps sustained income (~720k/hr).
--
-- v6 rig (validated over 30+ live banks, zero bails):
--   lift bike root +30 studs (rate-limited BodyVelocity, <=55 studs/s^2),
--   spin with BodyAngularVelocity about RightVector at 4 rev/s (0.25 s/turn),
--   bank one backflip item n=turns grade=Perfect with the full spin [t0,t1],
--   zero spin, level out, descend softly, wait settled, repeat.

if game.PlaceId ~= 86643068378208 and game.GameId ~= 10778887318 then
	return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	-- Autoexec can run before LocalPlayer exists (early join/rejoin): wait.
	repeat task.wait(0.1) until Players.LocalPlayer
	LocalPlayer = Players.LocalPlayer
end
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Stunts = Remotes:WaitForChild("Stunts")
local BikeAction = Remotes:WaitForChild("BikeAction")

if type(getgenv().RBC_MONEY) == "table" and type(getgenv().RBC_MONEY.unload) == "function" then
	pcall(getgenv().RBC_MONEY.unload)
end

local State = {
	enabled = true,
	turns = 10,
	secondsPerTurn = 0.25, -- 4 rev/s: measured sweet spot (n=10 in 2.5s -> 15,000)
	cashStart = LocalPlayer:GetAttribute("Cash") or 0,
	cashLast = LocalPlayer:GetAttribute("Cash") or 0,
	banks = 0,
	paid = 0,
	rejected = 0,
	lastPayout = 0,
	lastReason = "",
	payouts = 0,
	payoutSum = 0,
	lastBail = "nil",
	bails = 0,
	respawns = 0,
	cycles = 0,
	lastCycleAt = os.clock(),
	silent = 0,
	silentTotal = 0,
	seq = tonumber(getgenv().RBC_SEQ) or 0,
	startedAt = os.clock(),
}

local function log(...)
	print("[RBC-MONEY]", ...)
end

-- ── Anti-AFK ──────────────────────────────────────────────────────────
local AntiAfk = { conns = {}, pulses = 0, running = true }

local function afkPulse()
	AntiAfk.pulses += 1
	if type(mousemoverel) == "function" then
		pcall(mousemoverel, 1, 0)
		pcall(mousemoverel, -1, 0)
	end
	if type(keypress) == "function" and type(keyrelease) == "function" then
		pcall(function()
			keypress(0x20)
			keyrelease(0x20)
		end)
	end
end

local function installAntiAfk()
	pcall(function()
		table.insert(AntiAfk.conns, LocalPlayer.Idled:Connect(function()
			afkPulse()
		end))
	end)
	task.spawn(function()
		while AntiAfk.running do
			task.wait(120)
			if AntiAfk.running then afkPulse() end
		end
	end)
end

installAntiAfk()

-- ── Bail watcher ─────────────────────────────────────────────────────
pcall(function()
	table.insert(AntiAfk.conns, LocalPlayer:GetAttributeChangedSignal("Bailed"):Connect(function()
		local v = LocalPlayer:GetAttribute("Bailed")
		State.lastBail = tostring(v)
		if v ~= nil then
			State.bails += 1
			log("BAILED", tostring(v))
		end
	end))
end)

-- ── Bank reply watcher ───────────────────────────────────────────────
local Banked = false
local LastReply = nil
local LastPaid = 0

local bankConn = Stunts.OnClientEvent:Connect(function(action, payload)
	if action ~= "banked" or type(payload) ~= "table" then return end
	Banked = true
	local payout = tonumber(payload.payout) or 0
	LastPaid = payout
	State.banks += 1
	State.paid += payout
	State.lastPayout = payout
	if payout > 0 then
		State.payouts += 1
		State.payoutSum += payout
	end
	State.rejected = #(payload.rejected or {})
	if State.rejected > 0 then
		local words = {}
		for i, r in ipairs(payload.rejected or {}) do
			if i > 4 then break end
			table.insert(words, tostring(r.id) .. ":" .. tostring(r.why))
		end
		State.lastReason = table.concat(words, ",")
	else
		State.lastReason = ""
	end
	LastReply = string.format("paid=%d nrej=%d [%s]", payout, State.rejected, State.lastReason)
end)

-- ── Rig helpers ──────────────────────────────────────────────────────
local function currentBike()
	local bikes = workspace:FindFirstChild("Bikes")
	if not bikes then return nil end
	for _, b in ipairs(bikes:GetChildren()) do
		if b:GetAttribute("OwnerUserId") == LocalPlayer.UserId then
			local root = b.PrimaryPart or b:FindFirstChild("Root", true)
			if root then return b, root end
		end
	end
	return nil
end

local function seatState()
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local seated = hum ~= nil and hum.SeatPart ~= nil
	return seated, LocalPlayer:GetAttribute("Bailed") ~= nil
end

local function ensureMounted()
	local bike = currentBike()
	local seated, bailed = seatState()
	if bike and seated and not bailed then return true end
	local id = LocalPlayer:GetAttribute("LastBike") or LocalPlayer:GetAttribute("BikeChoice") or "mx125"
	if LocalPlayer:GetAttribute("Own_" .. tostring(id)) ~= true then
		id = "mx125"
	end
	State.respawns += 1
	log("remount", tostring(id), "seated=" .. tostring(seated), "bailed=" .. tostring(bailed))
	pcall(function() BikeAction:FireServer("spawn", id) end)
	task.wait(1.8)
	bike = currentBike()
	seated, bailed = seatState()
	return bike ~= nil and seated and not bailed
end

local function nextSeq()
	State.seq += 1
	getgenv().RBC_SEQ = State.seq
	return State.seq
end

local function cleanupMovers(root)
	if not root then return end
	for _, c in ipairs(root:GetChildren()) do
		if c:IsA("BodyMover") and (c.Name == "RBCLift" or c.Name == "RBCSpin") then
			pcall(function() c:Destroy() end)
		end
	end
end

local function waitSettled(root, timeout)
	timeout = timeout or 2.5
	local deadline = os.clock() + timeout
	while os.clock() < deadline do
		local v = root.AssemblyLinearVelocity
		if math.abs(v.Y) < 2 and math.abs(v.X) < 2 and math.abs(v.Z) < 2 then
			return true
		end
		task.wait(0.05)
	end
	return false
end

-- Rate-limited vertical drive (<= 55 studs/s^2 keeps the crash judge calm).
local function driveVertical(root, bv, targetY, maxUp, maxDown, timeout)
	timeout = timeout or 8
	local deadline = os.clock() + timeout
	local curVy = 0
	local lastT = os.clock()
	local maxAccel = 55
	while os.clock() < deadline do
		local now = os.clock()
		local dt = math.min(now - lastT, 0.1)
		lastT = now
		local err = targetY - root.Position.Y
		if math.abs(err) < 0.5 and math.abs(bv.Velocity.Y) < 1.2 then
			bv.Velocity = Vector3.zero
			return true
		end
		local want = math.clamp(err * 2.6, -(maxDown or 10), maxUp or 30)
		curVy += math.clamp(want - curVy, -maxAccel * dt, maxAccel * dt)
		bv.Velocity = Vector3.new(0, curVy, 0)
		task.wait(0.02)
	end
	bv.Velocity = Vector3.zero
	return false
end

local function levelOut(root, bav)
	local deadline = os.clock() + 2.0
	while os.clock() < deadline do
		local up = root.CFrame.UpVector
		local cross = up:Cross(Vector3.new(0, 1, 0))
		local angle = math.asin(math.clamp(cross.Magnitude, 0, 1))
		if angle < 0.035 then break end
		local axis = cross.Magnitude > 1e-4 and cross.Unit or Vector3.zero
		bav.AngularVelocity = axis * math.min(angle * 2.2, 3.0)
		task.wait(0.04)
	end
	bav.AngularVelocity = Vector3.zero
	task.wait(0.15)
end

local function fireBank(t0, t1, turns)
	Banked = false
	LastReply = nil
	LastPaid = 0
	local item = {
		id = "backflip",
		n = turns,
		hold = 0,
		air = t1 - t0,
		dist = 60,
		grade = "Perfect",
		close = false,
		gap = false,
		pipe = false,
		t0 = t0,
		t1 = t1,
	}
	Stunts:FireServer("bank", { seq = nextSeq(), payout = 0, items = { item } })
end

local function cycle()
	local bike, root = currentBike()
	if not bike or not root then
		return ensureMounted()
	end
	local seated, bailed = seatState()
	if bailed or not seated then
		return ensureMounted()
	end
	if not waitSettled(root, 2.5) then
		return false
	end

	State.cycles += 1
	State.lastCycleAt = os.clock()
	cleanupMovers(root)
	local turns = math.clamp(math.floor(State.turns or 10), 1, 10)
	local duration = turns * (State.secondsPerTurn or 0.25)

	local baseY = root.Position.Y
	local bv = Instance.new("BodyVelocity")
	bv.Name = "RBCLift"
	bv.MaxForce = Vector3.new(1e6, 1e6, 1e6)
	bv.Velocity = Vector3.zero
	bv.Parent = root
	driveVertical(root, bv, baseY + 30, 28, 14, 6)

	if LocalPlayer:GetAttribute("Bailed") ~= nil then
		cleanupMovers(root)
		return ensureMounted()
	end

	local bav = Instance.new("BodyAngularVelocity")
	bav.Name = "RBCSpin"
	bav.MaxTorque = Vector3.new(1e7, 1e7, 1e7)
	local t0 = workspace:GetServerTimeNow()
	bav.AngularVelocity = root.CFrame.RightVector * ((math.pi * 2 * turns) / duration)
	bav.Parent = root
	task.wait(duration)
	bav.AngularVelocity = Vector3.zero
	local t1 = workspace:GetServerTimeNow()
	levelOut(root, bav)
	bav:Destroy()

	driveVertical(root, bv, baseY + 0.2, 14, 8, 8)
	bv.Velocity = Vector3.zero
	task.wait(0.25)
	bv:Destroy()
	cleanupMovers(root)
	State.lastCycleAt = os.clock()
	waitSettled(root, 1.5)

	if LocalPlayer:GetAttribute("Bailed") ~= nil then
		log("bailed during cycle — remounting")
		ensureMounted()
		return false
	end

	fireBank(t0, t1, turns)
	local deadline = os.clock() + 3.0
	while not Banked and os.clock() < deadline do
		task.wait(0.05)
	end
	if Banked then
		State.silent = 0
		log(string.format("bank #%d n=%d paid=%d cash=%d %s", State.banks, turns, LastPaid,
			LocalPlayer:GetAttribute("Cash") or 0, LastReply or ""))
	else
		State.silent += 1
		State.silentTotal += 1
		log("no reply", State.silent)
		task.wait(2.0)
	end
	return true
end

local running = true
local loopThread = task.spawn(function()
	while running do
		if State.enabled then
			local ok, err = pcall(cycle)
			if not ok then
				log("cycle error", tostring(err))
				local _, root = currentBike()
				cleanupMovers(root)
				task.wait(0.5)
			end
		else
			task.wait(0.2)
		end
		local cash = LocalPlayer:GetAttribute("Cash") or 0
		if cash ~= State.cashLast then
			State.cashLast = cash
		end
	end
end)

-- Watchdog: if a cycle stalls (no cycle progress for 25s), strip movers and remount.
local watchdog = task.spawn(function()
	while running do
		task.wait(2)
		if State.enabled and os.clock() - (State.lastCycleAt or os.clock()) > 25 then
			local _, root = currentBike()
			log("watchdog: stalled cycle — cleaning movers")
			cleanupMovers(root)
			State.lastCycleAt = os.clock()
			pcall(ensureMounted)
		end
	end
end)

local function bucketInfo()
	-- StuntFullAt = server timestamp when the cash bucket refills to 15000
	-- (bucket refills at MaxCashPerMinute/60 = 200/sec, 75s empty->full).
	local fullAt = LocalPlayer:GetAttribute("StuntFullAt")
	local now = workspace:GetServerTimeNow()
	if type(fullAt) ~= "number" then
		return nil, nil, nil
	end
	local readyIn = math.max(0, fullAt - now)
	local pct = math.clamp(1 - readyIn / 75, 0, 1)
	return readyIn, pct, fullAt
end

local function status()
	local readyIn, pct = bucketInfo()
	return {
		enabled = State.enabled,
		bucketPct = pct and math.floor(pct * 100) or nil,
		bucketReadyIn = readyIn and math.floor(readyIn * 10) / 10 or nil,
		avgPayout = State.payouts > 0 and math.floor(State.payoutSum / State.payouts) or 0,
		turns = State.turns,
		banks = State.banks,
		paid = State.paid,
		lastPayout = State.lastPayout,
		rejected = State.rejected,
		lastReason = State.lastReason,
		cash = State.cashLast,
		earned = (State.cashLast - State.cashStart),
		silent = State.silent,
		silentTotal = State.silentTotal,
		cycles = State.cycles,
		bails = State.bails,
		lastBail = State.lastBail,
		respawns = State.respawns,
		seq = State.seq,
		perMin = State.banks > 0 and math.floor(State.paid / math.max((os.clock() - State.startedAt) / 60, 0.01)) or 0,
		afkPulses = AntiAfk.pulses,
	}
end

local api = {}
function api.status() return status() end
function api.set(on)
	State.enabled = on and true or false
	if on then State.silent = 0 end
end
function api.toggle() State.enabled = not State.enabled end
function api.setTurns(n) State.turns = math.clamp(math.floor(tonumber(n) or 10), 1, 10) end
function api.remount() return ensureMounted() end
function api.unload()
	running = false
	AntiAfk.running = false
	pcall(task.cancel, loopThread)
	pcall(task.cancel, watchdog)
	local _, root = currentBike()
	cleanupMovers(root)
	if bankConn then bankConn:Disconnect() end
	for _, c in ipairs(AntiAfk.conns) do pcall(function() c:Disconnect() end) end
	if getgenv().RBC_MONEY == api then
		getgenv().RBC_MONEY = nil
	end
	log("unloaded")
end

getgenv().RBC_MONEY = api

-- tiny panel
do
	local gui = Instance.new("ScreenGui")
	gui.Name = "RBCMoney"
	gui.ResetOnSpawn = false
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromOffset(280, 128)
	frame.Position = UDim2.new(0, 16, 0, 16)
	frame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
	frame.BorderSizePixel = 0
	frame.Parent = gui
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.fromRGB(120, 255, 150)
	label.Font = Enum.Font.Code
	label.TextSize = 14
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = frame
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	task.spawn(function()
		while running do
			local s = status()
			label.Text = string.format(
				"BIKE FARM v8 %s  n=%d\npaid %d  banks %d  last %d  avg %d\ncash %d  %d/min  silent %d  cycles %d\nbucket %s%%  refill ETA %ss\nanti-afk %d  remounts %d  bails %d",
				s.enabled and "ON" or "OFF", s.turns, s.paid, s.banks, s.lastPayout, s.avgPayout,
				s.cash, s.perMin, s.silent, s.cycles,
				s.bucketPct and tostring(s.bucketPct) or "?",
				s.bucketReadyIn and tostring(s.bucketReadyIn) or "?",
				s.afkPulses, s.respawns, s.bails
			)
			task.wait(0.5)
		end
		gui:Destroy()
	end)
end

log("loaded v8 (refill-aware, watchdog)", "turns=" .. tostring(State.turns), "cash=" .. tostring(State.cashLast), "seq=" .. tostring(State.seq))
return api
