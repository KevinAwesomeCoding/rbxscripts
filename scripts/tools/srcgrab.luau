--!nocheck
-- srcgrab.luau -- dump every client-reachable script's source to disk
-- Run manually from the executor console (NOT autoexec):
--   loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/scripts/tools/srcgrab.luau"))()
--
-- Walks ReplicatedStorage / ReplicatedFirst / StarterPlayer / StarterGui /
-- StarterPack / Workspace / Lighting, finds every LuaSourceContainer, asks the
-- executor for its bytecode (getscriptbytecode) and tries to decompile it
-- (decompile). Writes one file per script under:
--   rbxscripts_src_<PlaceId>/<path with dots replaced by __>.luau
-- plus an index.txt summary. Falls back to writing a "NO DECOMPILER" stub with
-- bytecode size when the executor has no `decompile`, so you still know what
-- scripts exist and how big they are.
--
-- Console API: getgenv().srcgrab.run() / .report() / .files
-- Zero dependencies.

local ROOTS = {
	"ReplicatedStorage",
	"ReplicatedFirst",
	"StarterPlayer",
	"StarterGui",
	"StarterPack",
	"Workspace",
	"Lighting",
	"ServerStorage",
	"ServerScriptService",
}

local OUT_ROOT = "rbxscripts_src_" .. tostring(game.PlaceId)

local function hasfn(name)
	if type(getgenv) == "function" then
		local ok, env = pcall(getgenv)
		if ok and type(env) == "table" and type(env[name]) == "function" then
			return true
		end
	end
	if type(getfenv) == "function" then
		local ok, env = pcall(getfenv)
		if ok and type(env) == "table" and type(env[name]) == "function" then
			return true
		end
	end
	return type(rawget(_G, name)) == "function"
end

local function safeWrite(path, text)
	if type(writefile) ~= "function" then
		return false, "no writefile"
	end
	local ok, err = pcall(writefile, path, text)
	return ok, err
end

local function safeMakeFolder(path)
	if type(makefolder) == "function" then
		pcall(makefolder, path)
	elseif type(isfolder) == "function" and not isfolder(path) then
		pcall(function()
			mkdir(path)
		end)
	end
end

local function sanitize(name)
	return (name:gsub("[^%w%-%_%.]", "_"))
end

local function relPath(inst)
	local parts = {}
	local cur = inst
	while cur and cur ~= game do
		table.insert(parts, 1, sanitize(cur.Name))
		cur = cur.Parent
	end
	return table.concat(parts, "__")
end

local function scriptKind(inst)
	if inst:IsA("LocalScript") then
		return "LocalScript"
	elseif inst:IsA("ModuleScript") then
		return "ModuleScript"
	elseif inst:IsA("Script") then
		return "Script"
	end
	return "LuaSourceContainer"
end

local function tryDecompile(inst)
	local src, bytecode, boErr

	if hasfn("getscriptbytecode") then
		local ok, res = pcall(getscriptbytecode, inst)
		if ok and type(res) == "string" and #res > 0 then
			bytecode = res
		elseif not ok then
			boErr = tostring(res)
		end
	end

	if not bytecode then
		return nil, nil, boErr or "no bytecode"
	end

	if hasfn("decompile") then
		local ok, res = pcall(decompile, inst)
		if ok and type(res) == "string" and #res > 0 then
			src = res
		end
		if not src then
			ok, res = pcall(decompile, bytecode)
			if ok and type(res) == "string" and #res > 0 then
				src = res
			end
		end
	end

	return src, bytecode, nil
end

local files = {}
local stats = { total = 0, dumped = 0, stubbed = 0, skipped = 0, bytes = 0 }

local function walk(inst, out)
	for _, child in ipairs(inst:GetChildren()) do
		if child:IsA("LuaSourceContainer") then
			table.insert(out, child)
		end
		walk(child, out)
	end
end

local function run()
	table.clear(files)
	stats = { total = 0, dumped = 0, stubbed = 0, skipped = 0, bytes = 0 }

	safeMakeFolder(OUT_ROOT)
	local decompiler = hasfn("decompile") and "yes" or "no"
	local grabber = hasfn("getscriptbytecode") and "yes" or "no"

	local index = {
		"# srcgrab report",
		"PlaceId: " .. tostring(game.PlaceId),
		"GameId: " .. tostring(game.GameId),
		"decompile available: " .. decompiler,
		"getscriptbytecode available: " .. grabber,
		"",
	}

	local instances = {}
	for _, rootName in ipairs(ROOTS) do
		local root = game:FindFirstChild(rootName)
		if root then
			walk(root, instances)
		end
	end

	for _, inst in ipairs(instances) do
		stats.total = stats.total + 1
		local ok, src, bytecode, err = pcall(tryDecompile, inst)
		if not ok then
			stats.skipped = stats.skipped + 1
			table.insert(index, string.format("SKIP  %s [%s] err=%s", inst:GetFullName(), scriptKind(inst), tostring(src):sub(1, 120)))
		else
			local normalPath = OUT_ROOT .. "/" .. relPath(inst) .. ".luau"
			if src then
				local wok, werr = safeWrite(normalPath, src)
				stats.bytes = stats.bytes + #src
				if wok then
					stats.dumped = stats.dumped + 1
					table.insert(files, { inst = inst, path = normalPath, source = src })
					table.insert(index, string.format("OK    %s [%s] %d bytes -> %s", inst:GetFullName(), scriptKind(inst), #src, normalPath))
				else
					stats.skipped = stats.skipped + 1
					table.insert(index, string.format("FAIL  %s [%s] write error: %s", inst:GetFullName(), scriptKind(inst), tostring(werr)))
				end
			elseif bytecode then
				local stub = "-- srcgrab: no decompiler available in this executor\n"
					.. "-- script: " .. inst:GetFullName() .. "\n"
					.. "-- kind: " .. scriptKind(inst) .. "\n"
					.. "-- bytecode bytes: " .. tostring(#bytecode) .. "\n"
					.. "-- Raw bytecode saved alongside as .luac\n"
				local base = OUT_ROOT .. "/" .. relPath(inst)
				local wok = safeWrite(base .. ".luau", stub)
				local bok = safeWrite(base .. ".luac", bytecode)
				if wok then
					stats.stubbed = stats.stubbed + 1
					table.insert(index, string.format("STUB  %s [%s] %d bytecode bytes%s", inst:GetFullName(), scriptKind(inst), #bytecode, bok and " (+.luac)" or ""))
				else
					stats.skipped = stats.skipped + 1
					table.insert(index, string.format("FAIL  %s [%s] stub write failed", inst:GetFullName(), scriptKind(inst)))
				end
			else
				stats.skipped = stats.skipped + 1
				table.insert(index, string.format("NONE  %s [%s] %s", inst:GetFullName(), scriptKind(inst), tostring(err)))
			end
		end
	end

	table.insert(index, "")
	table.insert(index, string.format("total=%d dumped=%d stubbed=%d skipped=%d source_bytes=%d", stats.total, stats.dumped, stats.stubbed, stats.skipped, stats.bytes))
	local report = table.concat(index, "\n")
	safeWrite(OUT_ROOT .. "/index.txt", report)

	if type(setclipboard) == "function" then
		pcall(setclipboard, report)
	end

	if type(print) == "function" then
		print(string.format("[srcgrab] total=%d dumped=%d stubbed=%d skipped=%d -> %s/index.txt (report copied to clipboard)", stats.total, stats.dumped, stats.stubbed, stats.skipped, OUT_ROOT))
	end

	return report
end

local api = {
	run = run,
	report = function()
		if type(readfile) == "function" then
			local ok, data = pcall(readfile, OUT_ROOT .. "/index.txt")
			if ok then
				return data
			end
		end
		return "run srcgrab first"
	end,
	files = files,
	stats = stats,
	root = OUT_ROOT,
}

getgenv().srcgrab = api

local report = run()
return report
