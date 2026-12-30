--!nocheck
-- mapper.luau -- whole-game client snapshot to a text file + console query helpers
-- Run manually from the executor console (NOT autoexec):
--   loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/scripts/tools/mapper.luau"))()
--
-- Writes rbxscripts_map_<PlaceId>.txt in the executor workspace (and copies the
-- summary to clipboard): class histogram, every script (LocalScript/ModuleScript/
-- Script) with bytecode byte counts, every remote, every ValueBase with its value,
-- every clickable UI element, every workspace Model / NPC.
--
-- Console API after run:  getgenv().mapper
--   mapper.find("Ore")         -> print paths containing the substring
--   mapper.tree("Workspace.Ores", 2)  -> print child tree of a path
--   mapper.props("Workspace.Ores.HB") -> print readable properties
--   mapper.rebuild()           -> regenerate the file
--   mapper.path                -> path of the written file
-- Zero dependencies. All sections pcall-guarded.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")
local StarterGui = game:GetService("StarterGui")
local StarterPack = game:GetService("StarterPack")
local SoundService = game:GetService("SoundService")
local lp = Players.LocalPlayer

local MAX_SECTION = 400

local function relPath(inst)
    local ok, full = pcall(function() return inst:GetFullName() end)
    if not ok then return "?" end
    return (full:gsub("^game%.", ""))
end

local function repr(v, depth)
    depth = depth or 0
    local t = typeof(v)
    if t == "string" then
        if #v > 120 then return string.format("%q", v:sub(1, 120) .. "...") end
        return string.format("%q", v)
    elseif t == "Instance" then
        return v.ClassName .. "(" .. relPath(v) .. ")"
    elseif t == "table" then
        if depth >= 1 then return "{...}" end
        local out, n = {}, 0
        for k, val in pairs(v) do
            n = n + 1
            if n > 8 then out[#out + 1] = "..." break end
            out[#out + 1] = tostring(k) .. "=" .. repr(val, depth + 1)
        end
        return "{" .. table.concat(out, ", ") .. "}"
    end
    local ok, s = pcall(tostring, v)
    return ok and s or t
end

local ROOTS = {
    workspace, ReplicatedStorage, Lighting, StarterGui, StarterPack, SoundService,
    lp,
}

local function collect()
    local seen = {}
    local out = {}
    for _, root in ipairs(ROOTS) do
        local ok, descs = pcall(function() return root:GetDescendants() end)
        if ok then
            for _, d in ipairs(descs) do
                if not seen[d] then
                    seen[d] = true
                    out[#out + 1] = d
                end
            end
        end
    end
    local pgOk, pg = pcall(function() return lp:FindFirstChild("PlayerGui") end)
    if pgOk and pg then
        local ok, descs = pcall(function() return pg:GetDescendants() end)
        if ok then
            for _, d in ipairs(descs) do
                if not seen[d] then
                    seen[d] = true
                    out[#out + 1] = d
                end
            end
        end
    end
    return out
end

local function getBytecodeLen(inst)
    if typeof(getscriptbytecode) ~= "function" then return nil end
    local ok, bc = pcall(getscriptbytecode, inst)
    if ok and type(bc) == "string" then return #bc end
    return nil
end

local function build()
    local all = collect()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end

    local exec = "unknown"
    if identifyexecutor then
        local ok, name = pcall(identifyexecutor)
        if ok then exec = tostring(name) end
    end
    add(string.format("place=%d  game=%d  version=%d  exec=%s  job=%s  instances=%d",
        game.PlaceId, game.GameId, game.PlaceVersion, exec, tostring(game.JobId), #all))
    add("")

    -- class histogram
    local hist, counts = {}, {}
    for _, d in ipairs(all) do
        local cn = d.ClassName
        if not hist[cn] then
            hist[cn] = 1
            counts[#counts + 1] = cn
        else
            hist[cn] = hist[cn] + 1
        end
    end
    table.sort(counts, function(a, b) return hist[a] > hist[b] end)
    add("== Class histogram ==")
    for i = 1, math.min(#counts, 40) do
        add(string.format("%-28s %d", counts[i], hist[counts[i]]))
    end
    add("")

    add("== Scripts ==")
    local sc = 0
    for _, d in ipairs(all) do
        if d:IsA("LuaSourceContainer") then
            sc = sc + 1
            if sc <= MAX_SECTION then
                local bc = getBytecodeLen(d)
                add(string.format("%-14s %8s  %s", d.ClassName,
                    bc and (tostring(bc) .. "B") or "?", relPath(d)))
            end
        end
    end
    if sc > MAX_SECTION then add(string.format("... %d more scripts", sc - MAX_SECTION)) end
    if sc == 0 then add("(none)") end
    add("")

    add("== Remotes ==")
    local rc = 0
    for _, d in ipairs(all) do
        if d:IsA("RemoteEvent") or d:IsA("RemoteFunction")
            or d:IsA("UnreliableRemoteEvent") or d:IsA("BindableEvent")
            or d:IsA("BindableFunction") then
            rc = rc + 1
            if rc <= MAX_SECTION then
                add(string.format("%-22s %s", d.ClassName, relPath(d)))
            end
        end
    end
    if rc > MAX_SECTION then add(string.format("... %d more remotes", rc - MAX_SECTION)) end
    if rc == 0 then add("(none)") end
    add("")

    add("== ValueBase ==")
    local vc = 0
    for _, d in ipairs(all) do
        if d:IsA("ValueBase") then
            vc = vc + 1
            if vc <= MAX_SECTION then
                local ok, v = pcall(function() return d.Value end)
                add(string.format("%s = %s", relPath(d), ok and repr(v) or "?"))
            end
        end
    end
    if vc > MAX_SECTION then add(string.format("... %d more values", vc - MAX_SECTION)) end
    if vc == 0 then add("(none)") end
    add("")

    add("== Clickables (TextButton/ImageButton/TextBox) ==")
    local cc = 0
    for _, d in ipairs(all) do
        if d:IsA("GuiButton") or d:IsA("TextBox") then
            cc = cc + 1
            if cc <= MAX_SECTION then
                local t = ""
                if d:IsA("TextButton") or d:IsA("TextBox") then
                    local ok, txt = pcall(function() return d.Text end)
                    if ok then t = " text=" .. repr(txt) end
                end
                add(string.format("%s[%s]%s", d.ClassName, relPath(d), t))
            end
        end
    end
    if cc > MAX_SECTION then add(string.format("... %d more gui", cc - MAX_SECTION)) end
    if cc == 0 then add("(none)") end
    add("")

    add("== Workspace models ==")
    local mc = 0
    for _, d in ipairs(all) do
        if d:IsA("Model") or d:IsA("Folder") then
            local ok, parent = pcall(function() return d.Parent end)
            if ok and (parent == workspace or (parent and parent:IsA("Model"))) then
                mc = mc + 1
                if mc <= MAX_SECTION then
                    add(string.format("%-8s %s", d.ClassName, relPath(d)))
                end
            end
        end
    end
    if mc > MAX_SECTION then add(string.format("... %d more models", mc - MAX_SECTION)) end
    if mc == 0 then add("(none)") end

    return table.concat(lines, "\n"), all
end

local latest = {}

local function rebuild()
    local text, all = build()
    latest = all
    local fname = "rbxscripts_map_" .. tostring(game.PlaceId) .. ".txt"
    local saved = "not saved"
    if writefile then
        local ok = pcall(function() writefile(fname, text) end)
        saved = ok and fname or "write failed"
    end
    if setclipboard then
        pcall(function() setclipboard(text:sub(1, 200000)) end)
    end
    print("[mapper] " .. saved .. "  (" .. #text .. " bytes) - summary copied to clipboard")
    print("[mapper] place=" .. game.PlaceId .. " game=" .. game.GameId .. " instances=" .. #all)
    return text
end

local function find(sub)
    sub = tostring(sub):lower()
    local hits = 0
    for _, d in ipairs(latest) do
        local p = relPath(d)
        if p:lower():find(sub, 1, true) then
            hits = hits + 1
            print(string.format("[mapper] %-16s %s", d.ClassName, p))
            if hits >= 80 then print("[mapper] ... more hits truncated") break end
        end
    end
    if hits == 0 then print("[mapper] no match for " .. sub) end
    return hits
end

local function resolve(path)
    local cur = game
    for part in string.gmatch(path, "[^%.]+") do
        cur = cur:FindFirstChild(part)
        if not cur then return nil end
    end
    return cur
end

local function tree(path, depth)
    depth = depth or 2
    local inst = resolve(path)
    if not inst then print("[mapper] bad path: " .. tostring(path)) return end
    local function walk(node, d, indent)
        print(string.format("%s%s [%s]", indent, node.Name, node.ClassName))
        if d <= 0 then return end
        for _, c in ipairs(node:GetChildren()) do
            walk(c, d - 1, indent .. "  ")
        end
    end
    walk(inst, depth, "")
end

local PROPS = {
    "ClassName", "Size", "Position", "CFrame", "Value", "Text", "Color", "Value",
    "Health", "MaxHealth", "Health", "Transparency", "Name", "Parent", "Texture",
    "Image", "Visible", "Enabled", "Amount", "Count", "Level", "Speed", "Coins",
    "Money", "Cash", "Enabled", "CanCollide", "Anchored", "WalkSpeed", "JumpPower",
}

local function props(path)
    local inst = resolve(path)
    if not inst then print("[mapper] bad path: " .. tostring(path)) return end
    print(string.format("[mapper] %s [%s]", relPath(inst), inst.ClassName))
    local done = {}
    for _, p in ipairs(PROPS) do
        if not done[p] then
            done[p] = true
            local ok, v = pcall(function() return inst[p] end)
            if ok and v ~= nil then
                local ok2, s = pcall(repr, v)
                print(string.format("  %-14s = %s", p, ok2 and s or "?"))
            end
        end
    end
    local kids = inst:GetChildren()
    if #kids > 0 then
        print(string.format("  children (%d):", #kids))
        for i = 1, math.min(#kids, 40) do
            print(string.format("    %-24s [%s]", kids[i].Name, kids[i].ClassName))
        end
    end
end

rebuild()

getgenv().mapper = {
    find = find,
    tree = tree,
    props = props,
    rebuild = rebuild,
    path = "rbxscripts_map_" .. tostring(game.PlaceId) .. ".txt",
}
