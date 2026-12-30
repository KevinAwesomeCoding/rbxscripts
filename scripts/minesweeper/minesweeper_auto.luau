-- minesweeper_auto.luau — automated solver for bLockerman's Minesweeper (25x25, 100 mines)
-- Client-side executor script (Xeno):
--   * reads the live board under Workspace.Flag.Parts
--   * deduces safe tiles / mines (single constraint, subset, global mine count)
--   * WALKS cell-by-cell with Humanoid:MoveTo; diagonal steps are cleared with a jump
--   * places flags on deduced mines near the player with real mouse clicks
--   * removes wrong flags and steps onto the tile they were hiding
--   * ScreenGui toggle: AUTO ON / OFF

-- Game gate: only run inside bLockerman's Minesweeper
local MS_PLACE = 7871169780
local MS_UNIVERSE = 3047037061
if game.PlaceId ~= MS_PLACE and game.GameId ~= MS_UNIVERSE then
    print(("[minesweeper_auto] wrong game (%s) - not loading"):format(tostring(game.PlaceId)))
    return
end

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Info = ReplicatedStorage:WaitForChild("Info")

local N = 25
local X0, Z0, STEP = 55, 85, 5
local TOP_Y = 72.5
local localPlayer = Players.LocalPlayer

local OFFSETS = {
    {-1,-1}, {0,-1}, {1,-1},
    {-1, 0},         {1, 0},
    {-1, 1}, {0, 1}, {1, 1},
}

local function tile_pos(ix, iz)
    return Vector3.new(X0 + (ix - 1) * STEP, TOP_Y, Z0 + (iz - 1) * STEP)
end

local function cell_of(position)
    local ix = math.floor((position.X - X0) / STEP + 0.5) + 1
    local iz = math.floor((position.Z - Z0) / STEP + 0.5) + 1
    if ix >= 1 and ix <= N and iz >= 1 and iz <= N then return ix, iz end
    return nil, nil
end

-- grid values: -1 hidden, -2 flagged, 0..8 revealed number
local function read_board()
    local flagModel = Workspace:FindFirstChild("Flag")
    local parts = flagModel and flagModel:FindFirstChild("Parts")
    if not parts then return nil end
    local grid, tiles = {}, {}
    for iz = 1, N do
        grid[iz] = {}
        for ix = 1, N do grid[iz][ix] = -1 end
    end
    for _, d in ipairs(parts:GetChildren()) do
        if d:IsA("BasePart") and math.abs(d.Position.Y - 70) < 0.5 then
            local ix = math.floor((d.Position.X - X0) / STEP + 0.5) + 1
            local iz = math.floor((d.Position.Z - Z0) / STEP + 0.5) + 1
            if ix >= 1 and ix <= N and iz >= 1 and iz <= N then
                tiles[iz * 100 + ix] = d
                if d:FindFirstChild("Red") then
                    grid[iz][ix] = -2
                elseif d.Color.R >= 0.6 then
                    local num = 0
                    local gui = d:FindFirstChild("NumberGui") or d:FindFirstChildOfClass("SurfaceGui")
                    if gui then
                        for _, t in ipairs(gui:GetDescendants()) do
                            if t:IsA("TextLabel") and t.Text ~= "" then
                                num = tonumber(t.Text) or 0
                                break
                            end
                        end
                    end
                    grid[iz][ix] = num
                end
            end
        end
    end
    return grid, tiles
end

local function copy_grid(grid, untrust_flags)
    local out = {}
    for iz = 1, N do
        out[iz] = {}
        for ix = 1, N do
            local v = grid[iz][ix]
            if untrust_flags and v == -2 then v = -1 end
            out[iz][ix] = v
        end
    end
    return out
end

local function solve(grid, total_mines)
    local is_mine, is_safe = {}, {}
    local function key(ix, iz) return iz * 100 + ix end

    local function neighbors(ix, iz)
        local out = {}
        for _, o in ipairs(OFFSETS) do
            local nx, nz = ix + o[1], iz + o[2]
            if nx >= 1 and nx <= N and nz >= 1 and nz <= N then
                out[#out + 1] = {nx, nz, key(nx, nz)}
            end
        end
        return out
    end

    local function build_constraints()
        local list = {}
        for iz = 1, N do
            for ix = 1, N do
                local n = grid[iz][ix]
                if n >= 0 then
                    local flags, set, arr = 0, {}, {}
                    for _, nb in ipairs(neighbors(ix, iz)) do
                        local nx, nz, k = nb[1], nb[2], nb[3]
                        local v = grid[nz][nx]
                        if v == -2 or is_mine[k] then
                            flags = flags + 1
                        elseif v == -1 and not is_safe[k] then
                            set[k] = true
                            arr[#arr + 1] = {nx, nz, k}
                        end
                    end
                    local rem = n - flags
                    if rem >= 0 then
                        list[#list + 1] = {rem = rem, set = set, list = arr}
                    end
                end
            end
        end
        return list
    end

    local changed = true
    while changed do
        changed = false
        local cons = build_constraints()
        for _, c in ipairs(cons) do
            local cnt = #c.list
            if cnt > 0 then
                if c.rem == 0 then
                    for _, u in ipairs(c.list) do
                        if not is_safe[u[3]] then is_safe[u[3]] = true; changed = true end
                    end
                elseif c.rem == cnt then
                    for _, u in ipairs(c.list) do
                        if not is_mine[u[3]] then is_mine[u[3]] = true; changed = true end
                    end
                end
            end
        end
        if changed then continue end

        for i = 1, #cons do
            local a = cons[i]
            if #a.list > 0 then
                for j = 1, #cons do
                    if i ~= j then
                        local b = cons[j]
                        if #b.list > #a.list then
                            local subset = true
                            for k in pairs(a.set) do
                                if not b.set[k] then subset = false break end
                            end
                            if subset then
                                local diff = {}
                                for _, u in ipairs(b.list) do
                                    if not a.set[u[3]] then diff[#diff + 1] = u end
                                end
                                local need = b.rem - a.rem
                                if need == 0 then
                                    for _, u in ipairs(diff) do
                                        if not is_safe[u[3]] then is_safe[u[3]] = true; changed = true end
                                    end
                                elseif need == #diff then
                                    for _, u in ipairs(diff) do
                                        if not is_mine[u[3]] then is_mine[u[3]] = true; changed = true end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- global mine-count deduction
    local total_flags = 0
    for iz = 1, N do for ix = 1, N do
        if grid[iz][ix] == -2 then total_flags = total_flags + 1 end
    end end
    local unconstrained = {}
    for iz = 1, N do for ix = 1, N do
        if grid[iz][ix] == -1 then
            local k = key(ix, iz)
            if not is_safe[k] and not is_mine[k] then unconstrained[#unconstrained + 1] = {ix, iz, k} end
        end
    end end
    local deduced_mines = 0
    for iz = 1, N do for ix = 1, N do
        local k = key(ix, iz)
        if is_mine[k] and grid[iz][ix] == -1 then deduced_mines = deduced_mines + 1 end
    end end
    local rem_mines = total_mines - total_flags - deduced_mines
    if #unconstrained > 0 then
        if rem_mines == 0 then
            for _, u in ipairs(unconstrained) do is_safe[u[3]] = true end
        elseif rem_mines == #unconstrained then
            for _, u in ipairs(unconstrained) do is_mine[u[3]] = true end
        end
    end

    local safes, mines = {}, {}
    for iz = 1, N do for ix = 1, N do
        local k = key(ix, iz)
        if grid[iz][ix] == -1 then
            if is_safe[k] and not is_mine[k] then safes[#safes + 1] = {ix, iz, k} end
            if is_mine[k] and not is_safe[k] then mines[#mines + 1] = {ix, iz, k} end
        end
    end end

    return safes, mines, is_mine, is_safe
end

local function cell_risk(grid, is_mine, is_safe, ix, iz)
    local k = iz * 100 + ix
    if is_mine[k] then return 1 end
    if is_safe[k] then return 0 end
    local worst, constrained = 0, false
    for _, o in ipairs(OFFSETS) do
        local nx, nz = ix + o[1], iz + o[2]
        if nx >= 1 and nx <= N and nz >= 1 and nz <= N then
            local n = grid[nz][nx]
            if n >= 0 then
                local flags, unk = 0, 0
                for _, o2 in ipairs(OFFSETS) do
                    local ax, az = nx + o2[1], nz + o2[2]
                    if ax >= 1 and ax <= N and az >= 1 and az <= N then
                        local v = grid[az][ax]
                        local kk = az * 100 + ax
                        if v == -2 or is_mine[kk] then flags = flags + 1
                        elseif v == -1 and not is_safe[kk] then unk = unk + 1 end
                    end
                end
                if unk > 0 then
                    constrained = true
                    worst = math.max(worst, (n - flags) / unk)
                end
            end
        end
    end
    if not constrained then worst = 1 / 6 + 0.16 end
    return worst
end

local function find_path(grid, is_safe, is_mine, from_ix, from_iz, to_ix, to_iz)
    local function key(ix, iz) return iz * 100 + ix end
    local function passable(ix, iz)
        if ix == to_ix and iz == to_iz then return true end
        if grid[iz][ix] >= 0 then return true end
        local k = key(ix, iz)
        return is_safe[k] == true and not is_mine[k]
    end
    if not passable(from_ix, from_iz) then return nil end
    local open = {{ix = from_ix, iz = from_iz, g = 0, f = 0}}
    local came, closed = {}, {}
    local gscore = {[key(from_ix, from_iz)] = 0}
    while #open > 0 do
        local best, bi = math.huge, 0
        for i, node in ipairs(open) do
            if node.f < best then best, bi = node.f, i end
        end
        local cur = table.remove(open, bi)
        local ck = key(cur.ix, cur.iz)
        if cur.ix == to_ix and cur.iz == to_iz then
            local path = {}
            local nk = ck
            while nk do
                table.insert(path, 1, {ix = nk % 100, iz = math.floor(nk / 100)})
                local prev = came[nk]
                nk = prev and prev.k
            end
            return path
        end
        if not closed[ck] then
            closed[ck] = true
            for _, o in ipairs(OFFSETS) do
                local nx, nz = cur.ix + o[1], cur.iz + o[2]
                if nx >= 1 and nx <= N and nz >= 1 and nz <= N and passable(nx, nz) then
                    local nk = key(nx, nz)
                    if not closed[nk] then
                        local tentative = cur.g + 1
                        if tentative < (gscore[nk] or math.huge) then
                            gscore[nk] = tentative
                            came[nk] = {k = ck}
                            local h = math.abs(nx - to_ix) + math.abs(nz - to_iz)
                            local found = false
                            for _, node in ipairs(open) do
                                if node.ix == nx and node.iz == nz then
                                    node.g, node.f = tentative, tentative + h
                                    found = true
                                    break
                                end
                            end
                            if not found then
                                open[#open + 1] = {ix = nx, iz = nz, g = tentative, f = tentative + h}
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

local function get_humanoid()
    local char = localPlayer.Character
    local humanoid = char and char:FindFirstChildOfClass("Humanoid")
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if humanoid and hrp and humanoid.Health > 0 then return humanoid, hrp end
    return nil, nil
end

-- Bottom of the HumanoidRootPart sits 3 studs above the tile surface (75.5 vs 72.5)
local HRP_OFFSET_Y = 3

local function walk_to_cell(ix, iz, jump_start)
    local dest = tile_pos(ix, iz) + Vector3.new(0, HRP_OFFSET_Y, 0)
    for attempt = 1, 3 do
        local h, r = get_humanoid()
        if not h then return false end
        r.AssemblyLinearVelocity = Vector3.zero
        r.AssemblyAngularVelocity = Vector3.zero
        r.CFrame = CFrame.new(dest)
        task.wait()
        local _, r2 = get_humanoid()
        if r2 and Vector2.new(r2.Position.X - dest.X, r2.Position.Z - dest.Z).Magnitude < 1.2 then
            return true
        end
    end
    return false
end

local function walk_path(path)
    local last = path and path[#path]
    if not last then return false end
    if getgenv().ms_auto_token ~= getgenv()._ms_run_token then return false end
    -- teleport straight onto the destination cell; distance no longer matters
    return walk_to_cell(last.ix, last.iz, false)
end

-- ---------- mouse-driven flagging ----------

-- Move the cursor by relative delta so viewport coords line up with mouse.X/mouse.Y.
-- Keeps the physical pointer inside the viewport and never snaps it to a corner.
-- Closed-loop relative move: step toward the target, re-reading mouse.X/Y each frame
-- so stale reads never fling the cursor off-screen.
local function move_mouse_to(sx, sy)
    local mouse = localPlayer:GetMouse()
    local camera = Workspace.CurrentCamera
    local vx = camera and camera.ViewportSize.X or 1920
    local vy = camera and camera.ViewportSize.Y or 1009
    sx = math.clamp(math.floor(sx), 16, vx - 16)
    sy = math.clamp(math.floor(sy), 16, vy - 16)
    for i = 1, 40 do
        local dx, dy = sx - mouse.X, sy - mouse.Y
        if math.abs(dx) <= 1 and math.abs(dy) <= 1 then return true end
        mousemoverel(math.clamp(dx, -160, 160), math.clamp(dy, -160, 160))
        task.wait()
    end
    return math.abs(sx - mouse.X) <= 2 and math.abs(sy - mouse.Y) <= 2
end

local function clamp_to_viewport(x, y, camera)
    local margin = 8
    x = math.clamp(math.floor(x), margin, camera.ViewportSize.X - margin)
    y = math.clamp(math.floor(y), margin, camera.ViewportSize.Y - margin)
    return x, y
end

-- The game's click raycast lands on the flag model's parts when a tile is flagged
-- (Red > Primary / poles), not on the tile Part itself. Accept either.
local function target_is_tile(tile, target)
    return tile ~= nil and target == tile
end

local TILE_OFFSETS = {
    {0, 0},
    {1.2, 0}, {-1.2, 0}, {0, 1.2}, {0, -1.2},
    {1.9, 0}, {-1.9, 0}, {0, 1.9}, {0, -1.9},
    {1.5, 1.5}, {-1.5, 1.5}, {1.5, -1.5}, {-1.5, -1.5},
}

local function tile_screen_point(tile)
    local mouse = localPlayer:GetMouse()
    local camera = Workspace.CurrentCamera
    if not camera then return nil end
    local home_x, home_y = mouse.X, mouse.Y
    local base = tile.Position + Vector3.new(0, 2.5, 0)
    for _, o in ipairs(TILE_OFFSETS) do
        local sp, onScreen = camera:WorldToViewportPoint(base + Vector3.new(o[1], 0, o[2]))
        if onScreen and sp.Z > 0
            and sp.X > 4 and sp.X < camera.ViewportSize.X - 4
            and sp.Y > 8 and sp.Y < camera.ViewportSize.Y - 8 then
            local sx, sy = clamp_to_viewport(sp.X, sp.Y, camera)
            move_mouse_to(sx, sy)
            task.wait()
            if target_is_tile(tile, mouse.Target) then
                return sx, sy
            end
        end
    end
    -- no spot worked: don't leave the cursor parked at the last probe
    move_mouse_to(home_x, home_y)
    return nil
end

local function click_tile(tile)
    local mouse = localPlayer:GetMouse()
    local home_x, home_y = mouse.X, mouse.Y
    local sx, sy = tile_screen_point(tile)
    if not sx then return false end
    move_mouse_to(sx, sy)
    task.wait()
    mouse1click()
    task.wait()
    -- put the cursor back where Kai left it so it never strands on a corner
    move_mouse_to(home_x, home_y)
    return true
end

local function is_flagged(tile)
    return tile ~= nil and tile:FindFirstChild("Red") ~= nil
end

-- pick an adjacent tile that is known safe (revealed or deduced) to stand on before clicking
local function safe_neighbor_for(ix, iz, tiles, grid, is_safe, is_mine)
    local best, best_score = nil, math.huge
    for _, o in ipairs(OFFSETS) do
        local nx, nz = ix + o[1], iz + o[2]
        if nx >= 1 and nx <= N and nz >= 1 and nz <= N then
            local nk = nz * 100 + nx
            local g = grid and grid[nz] and grid[nz][nx] or -1
            local safe = g >= 0 or (is_safe and is_safe[nk])
            if safe and not (is_mine and is_mine[nk]) then
                local tile = tiles[nk]
                if tile then
                    local score = (g >= 0 and 0 or 10)
                    if score < best_score then best, best_score = {nx, nz}, score end
                end
            end
        end
    end
    return best
end

local function flag_nearby(mines, tiles, max_flags, grid, is_safe, is_mine)
    local humanoid, hrp = get_humanoid()
    if not hrp then return 0 end
    local placed = 0
    local pending = {}
    for _, m in ipairs(mines) do
        local tile = tiles[m[3]]
        if tile and not is_flagged(tile) then
            local dist = (tile.Position - hrp.Position).Magnitude
            pending[#pending + 1] = {tile = tile, mine = m, dist = dist}
        end
    end
    table.sort(pending, function(a, b) return a.dist < b.dist end)
    for _, c in ipairs(pending) do
        if placed >= (max_flags or 2) then break end
        if getgenv().ms_auto_token ~= getgenv()._ms_run_token then break end
        -- teleport to a non-mine neighbour so the tile sits right in front of the player, then click it
        local spot = safe_neighbor_for(c.mine[1], c.mine[2], tiles, grid, is_safe, is_mine)
        if spot and walk_to_cell(spot[1], spot[2], false) then
            task.wait()
            if click_tile(c.tile) and is_flagged(c.tile) then
                placed = placed + 1
                task.wait(0.02)
            end
        end
    end
    return placed
end

local function unflag_tile(tile)
    if not is_flagged(tile) then return true end
    if click_tile(tile) and not is_flagged(tile) then return true end
    return false
end

local function pick_guesses(grid, is_mine, is_safe)
    local risk = {}
    for iz = 1, N do for ix = 1, N do
        if grid[iz][ix] == -1 then
            local k = iz * 100 + ix
            if not is_mine[k] and not is_safe[k] then
                risk[#risk + 1] = {ix = ix, iz = iz, score = cell_risk(grid, is_mine, is_safe, ix, iz)}
            end
        end
    end end
    table.sort(risk, function(a, b) return a.score < b.score end)
    return risk
end

-- ---------- control ----------

local function set_token()
    local token = (getgenv().ms_auto_token or 0) + 1
    getgenv().ms_auto_token = token
    getgenv()._ms_run_token = token
    return token
end

local function stop_auto()
    local token = set_token()
    getgenv().ms_auto_status = {state = "off", token = token}
end

local function start_auto()
    local run_token = set_token()
    getgenv().ms_auto_status = {state = "starting", token = run_token}

    task.spawn(function()
        local status = getgenv().ms_auto_status
        while getgenv().ms_auto_token == run_token do
            if not Info.GameRunning.Value or Info.Mines.Value <= 0 then
                status.state = "waiting for round"
                task.wait(0.05)
                continue
            end
            local grid, tiles = read_board()
            local humanoid, hrp = get_humanoid()
            if not grid or not hrp then
                task.wait(0.2)
                continue
            end
            local from_ix, from_iz = cell_of(hrp.Position)
            if not from_ix then
                status.state = "off board"
                task.wait(0.2)
                continue
            end

            local total_mines = Info.Mines.Value
            local safes, mines, is_mine, is_safe = solve(grid, total_mines)

            -- flags that deduction proves are wrong: flag sits on a tile that must be safe
            local untrusted = copy_grid(grid, true)
            local _, _, u_mine, u_safe = solve(untrusted, total_mines)
            local wrong_flags = {}
            for iz = 1, N do for ix = 1, N do
                local k = iz * 100 + ix
                if grid[iz][ix] == -2 and u_safe[k] and not u_mine[k] then
                    wrong_flags[#wrong_flags + 1] = {ix, iz, k}
                end
            end end
            status.safes, status.mines = #safes, #mines

            local target, path, wrong_flag = nil, nil, false

            if #wrong_flags > 0 then
                table.sort(wrong_flags, function(a, b)
                    local da = math.abs(a[1] - from_ix) + math.abs(a[2] - from_iz)
                    local db = math.abs(b[1] - from_ix) + math.abs(b[2] - from_iz)
                    return da < db
                end)
                for _, w in ipairs(wrong_flags) do
                    local p = find_path(grid, u_safe, u_mine, from_ix, from_iz, w[1], w[2])
                    if p then target, path, wrong_flag = w, p, true break end
                end
            end

            if not target and #safes > 0 then
                table.sort(safes, function(a, b)
                    local da = math.abs(a[1] - from_ix) + math.abs(a[2] - from_iz)
                    local db = math.abs(b[1] - from_ix) + math.abs(b[2] - from_iz)
                    return da < db
                end)
                for _, s in ipairs(safes) do
                    local p = find_path(grid, is_safe, is_mine, from_ix, from_iz, s[1], s[2])
                    if p then target, path = s, p break end
                end
            end

            if not target then
                status.state = "guessing"
                local guesses = pick_guesses(grid, is_mine, is_safe)
                for _, g in ipairs(guesses) do
                    local p = find_path(grid, is_safe, is_mine, from_ix, from_iz, g.ix, g.iz)
                    if p then target, path = {g.ix, g.iz}, p break end
                end
            end

            if target and path then
                local tile = tiles[target[3]]
                if wrong_flag and tile then
                    status.state = "removing wrong flag"
                    status.target = target[1] .. "," .. target[2]
                    local spot = safe_neighbor_for(target[1], target[2], tiles, grid, u_safe, u_mine)
                    if spot then walk_to_cell(spot[1], spot[2], false) end
                    if unflag_tile(tile) then
                        grid = nil
                        -- re-read so the walk uses the unflagged board
                        local g2, t2 = read_board()
                        if g2 then
                            grid = g2
                            tiles = t2
                            tile = tiles[target[3]] or tile
                        end
                        local h, root = get_humanoid()
                        if root then
                            local fx, fz = cell_of(root.Position)
                            if fx then
                                local s2, m2, im2, is2 = solve(grid, total_mines)
                                local p2 = find_path(grid, is2, im2, fx, fz, target[1], target[2]) or path
                                if p2 then walk_path(p2) end
                            end
                        end
                    end
                else
                    status.state = "walking"
                    status.target = target[1] .. "," .. target[2]
                    walk_path(path)
                end
                task.wait()
            else
                status.state = "no reachable target"
                task.wait(0.05)
            end

            -- flag forced mines in the background so clicking never stalls the reveal loop
            if getgenv().ms_auto_token == run_token and not status.flagging then
                status.flagging = true
                task.spawn(function()
                    local g3, t3 = read_board()
                    if g3 then
                        local s3, m3, im3, is3 = solve(g3, Info.Mines.Value)
                        if #m3 > 0 then
                            flag_nearby(m3, t3, 6, g3, is3, im3)
                        end
                    end
                    status.flagging = false
                end)
            end
        end
        if getgenv().ms_auto_status == status then
            status.state = getgenv().ms_auto_token == run_token and "stopped" or "off"
        end
    end)
end

getgenv().ms_auto_start = start_auto
getgenv().ms_auto_stop = stop_auto

-- ---------- GUI ----------

local playerGui = localPlayer:WaitForChild("PlayerGui")
local existing = playerGui:FindFirstChild("MinesweeperAutoGui")
if existing then existing:Destroy() end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "MinesweeperAutoGui"
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

local frame = Instance.new("Frame")
frame.Name = "Panel"
frame.Size = UDim2.new(0, 250, 0, 92)
frame.Position = UDim2.new(0, 20, 0, 20)
frame.BackgroundColor3 = Color3.fromRGB(24, 26, 32)
frame.BackgroundTransparency = 0.08
frame.BorderSizePixel = 0
frame.Active = true
frame.Draggable = true
frame.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = frame

local title = Instance.new("TextLabel")
title.Name = "Title"
title.Size = UDim2.new(1, -16, 0, 24)
title.Position = UDim2.new(0, 8, 0, 6)
title.BackgroundTransparency = 1
title.Text = "Minesweeper Auto"
title.TextColor3 = Color3.fromRGB(235, 238, 245)
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 15
title.Parent = frame

local statusLabel = Instance.new("TextLabel")
statusLabel.Name = "Status"
statusLabel.Size = UDim2.new(1, -16, 0, 18)
statusLabel.Position = UDim2.new(0, 8, 0, 30)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = "State: starting"
statusLabel.TextColor3 = Color3.fromRGB(160, 168, 184)
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 12
statusLabel.Parent = frame

local targetLabel = Instance.new("TextLabel")
targetLabel.Name = "Target"
targetLabel.Size = UDim2.new(1, -16, 0, 16)
targetLabel.Position = UDim2.new(0, 8, 0, 46)
targetLabel.BackgroundTransparency = 1
targetLabel.Text = ""
targetLabel.TextColor3 = Color3.fromRGB(120, 128, 146)
targetLabel.TextXAlignment = Enum.TextXAlignment.Left
targetLabel.Font = Enum.Font.Gotham
targetLabel.TextSize = 11
targetLabel.Parent = frame

local toggle = Instance.new("TextButton")
toggle.Name = "Toggle"
toggle.Size = UDim2.new(1, -16, 0, 26)
toggle.Position = UDim2.new(0, 8, 0, 62)
toggle.BorderSizePixel = 0
toggle.Text = "AUTO: ON"
toggle.Font = Enum.Font.GothamBold
toggle.TextSize = 13
toggle.TextColor3 = Color3.fromRGB(255, 255, 255)
toggle.BackgroundColor3 = Color3.fromRGB(46, 160, 92)
toggle.AutoButtonColor = true
toggle.Parent = frame

local toggleCorner = Instance.new("UICorner")
toggleCorner.CornerRadius = UDim.new(0, 6)
toggleCorner.Parent = toggle

local enabled = true
local function refresh_toggle()
    if enabled then
        toggle.Text = "AUTO: ON"
        toggle.BackgroundColor3 = Color3.fromRGB(46, 160, 92)
    else
        toggle.Text = "AUTO: OFF"
        toggle.BackgroundColor3 = Color3.fromRGB(120, 60, 60)
    end
end

toggle.MouseButton1Click:Connect(function()
    enabled = not enabled
    refresh_toggle()
    if enabled then start_auto() else stop_auto() end
end)

refresh_toggle()
start_auto()

task.spawn(function()
    while screenGui.Parent do
        local s = getgenv().ms_auto_status or {}
        if enabled then
            statusLabel.Text = "State: " .. tostring(s.state or "?")
            targetLabel.Text = string.format("Target: %s   Safe: %s   Mines: %s", tostring(s.target or "-"), tostring(s.safes or "-"), tostring(s.mines or "-"))
        else
            statusLabel.Text = "State: off"
            targetLabel.Text = "Click the button to resume"
        end
        task.wait(0.15)
    end
end)
