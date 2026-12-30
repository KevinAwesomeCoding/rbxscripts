# Cave Diving Experience — Game Reference

Reference notes captured from two community scripts (`OP_Menu.txt`, `Sigmamoment.txt`)
for the Roblox mining game whose menu title reads **"Cave Diving Experience"**
(the HB script titles itself "Juzzy Mining"). Source copies live in
`scripts/cave-diving/reference/` for the next build session.

> Status: **not implemented yet**. `cave_diving_solver.luau` still needs to be
> written, gated, and registered in `Redirectory.lua` (see bottom of this file).

## 1. Unknowns to capture first

| Field | How to get it |
|---|---|
| `PlaceId` / `GameId` | Run `print(game.PlaceId, game.GameId)` in the game once, then fill the registry entry below. |
| Remote rate limits | If `UsePickaxe` spamming gets throttled/kicked, raise the delay in the auto-mine loop. |
| `UsePickaxe` arg | Both sources pass a CFrame (`CFrame.new(tpPos)` / `part.CFrame`). Confirm whether it must be the ore's CFrame or the player's. |
| `Health` type | Sources read `ore.Health.Value` as a NumberValue under each ore model. Confirm. |
| `HB` parts | `Workspace:GetDescendants()` BaseParts named `"HB"` are the hitboxes used for distance checks. |

## 2. World structure

```
Workspace
├── Ores                     -- folder; one Model per ore type, children named "HB" (BasePart) and "Health" (NumberValue)
│   ├── Coal, Copper, Iron, Gold, Emerald, Diamond, Obsidian, Titanium
├── Map
│   ├── SpawnLocation
│   └── (Lava / Acid parts by name)
└── Lobby
    ├── Shop.Ring            -- invisible part used for "sell all" proximity
    ├── Furnace.Ring         -- invisible part used for furnace proximity
    └── Blacksmith.Ring      -- invisible part used for blacksmith proximity
```

Player (`game.Players.LocalPlayer`):
- `player.Inventory` — folder/container; children are carried ore items (name = ore type).
- `player.InventorySpace` — `NumberValue`; inventory is full when `#Inventory:GetChildren() >= InventorySpace.Value`.
- `player.FurnaceInput` — items currently loaded in furnace input.
- `player.FurnaceOutput` — smelted items ready to collect.
- `player.PlayerGui` — UI parent.

## 3. Remotes (`ReplicatedStorage.Remotes`)

| Remote | Type | Payload | Meaning |
|---|---|---|---|
| `UsePickaxe` | RemoteFunction | `CFrame` (ore HB position) | Mine hit. Invoked repeatedly while `ore.Health.Value > 0`. |
| `MerchantEvent` | RemoteEvent | `"sellall"` | Sell entire inventory at the shop. |
| `FurnaceEvent` | RemoteEvent | `"AddInput", itemName` | Move inventory item into furnace input. |
| `FurnaceEvent` | RemoteEvent | `"TakeInput", itemName` | Pull an item back out of furnace input. |
| `FurnaceEvent` | RemoteEvent | `"TakeOutput", itemName` | Collect a smelted item from furnace output. |
| `BlacksmithEvent` | RemoteEvent | `"Add", itemName` | Send an inventory item to the blacksmith. |

All remotes are invoked from `ReplicatedStorage:WaitForChild("Remotes")`.

## 4. Proximity-ring trick (important)

The server validates shop/furnace/blacksmith interactions by checking the player's
distance to an invisible `Ring` part. Both scripts temporarily move the ring onto
the player, fire the remote, then restore the original CFrame:

```lua
local ring = workspace.Lobby.Shop.Ring
local original = ring.CFrame          -- captured BEFORE moving
ring.CFrame = hrp.CFrame
task.wait(0.25)
ring.CFrame = hrp.CFrame
ReplicatedStorage.Remotes.MerchantEvent:FireServer("sellall")
task.wait(0.1)
ring.CFrame = original
```

Captured original CFrames (do not hardcode if the real part is reachable — read it live):

- `Lobby.Shop.Ring` — `CFrame.new(180.510101, 1453.99109, -423.26886, -5.60283661e-05, -0.187057137, 0.982349038, 1, -5.60283661e-05, 4.6312809e-05, 4.6312809e-05, 0.982349038, 0.187057137)`
- `Lobby.Furnace.Ring` — `CFrame.new(194.868103, 1454.40857, -395.215332, 2.27689743e-05, -0.898814559, 0.438329101, 1, 2.27689743e-05, -5.2601099e-06, -5.2601099e-06, 0.438329101, 0.898814559)`
- `Lobby.Blacksmith.Ring` — `CFrame.new(171.470917, 1454.31104, -396.009857, -2.67028809e-05, 0.890980005, 0.454042435, 1, 2.67028809e-05, 6.42240047e-06, -6.42240047e-06, 0.454042435, -0.890980005)`

## 5. Movement: swim-tween mining

`OP_Menu.txt` mines by flying the `HumanoidRootPart` to the ore:

- `workspace.Gravity = 0`
- Disable all `Enum.HumanoidStateType` states except `None`
- `Humanoid:ChangeState(Enum.HumanoidStateType.Swimming)`
- Heartbeat loop zeroes `Velocity` unless moving/space held
- `TweenService:Create(hrp, TweenInfo.new(distance / speed), {CFrame = CFrame.new(pos)}):Play()` with `speed = 28`
- On finish/cancel: `workspace.Gravity = 196.2`, re-enable states, disconnect connections

`Sigmamoment.txt` instead scans every `HB` part once per `RenderStepped`, and when within
`range = 10` calls `UsePickaxe:InvokeServer(part.CFrame)` with a 0.5 s (0.0001 s in "fast")
per-part cooldown. Simpler, safer, no gravity changes — probable default for the rewrite.

### "Load All Ores" teleport positions (OP_Menu)

Used by the original "Load All Ores" button (blind teleport loop, 0.5 s apart):

```
376.386353, 1199.27051, -456.640656
250.277298, 1281.98511, -251.93428
-285.722595, 1081.29053, -265.10849
135.463562, 318.585876, -2005.62842
130.545364, 1187.12964, -237.771591
-10.7173929, 1360.35132, -356.866058
16.7992783, 452.262238, -776.66626
-168.5, 935.137268, -222.732422
```

## 6. Known bugs in the source scripts — fix in the rewrite

- **`removeLava` / `removeAcid` in `OP_Menu`**: `Map` is undefined (nil), so
  `if lava.Name ~= "Lava" and lava.Parent ~= Map then continue end` evaluates true for
  every descendant whose name is not `"Lava"` and calls `:Destroy()` on the entire
  workspace. **Do not run those two buttons as-is.** Correct check is
  `if lava.Name == "Lava" or lava.Name == "Acid" then ... end` (client-side only;
  server still has the real hazard).
- `OP_Menu` defines global functions (`startSwim`, `stopSwim`, `mineOre`,
  `fillFurnace`, …) — pollutes the shared env; keep everything local.
- `OP_Menu` `startSwim` can leak the `Heartbeat` connection if `stopSwim` runs
  while tweening; hard-cancel the tween and disconnect inside `tweenToOre`.
- `Sigmamoment` creates `teleportButton` twice (dead duplicate).
- `Sigmamoment` `activated` cooldown holds destroyed `HB` parts forever; prune.
- Neither script has a game gate (required for this repo — add early-exit on `PlaceId`/`GameId`).
- `OP_Menu` `furnaceFill`/`blacksmithAdd` fire one remote per inventory child with no
  throttle — add small waits to avoid flooding.
- `OP_Menu` `autoMineEnabled` loop calls `mineOneOre` for the *first* chosen ore type only;
  no priority, no sell-when-full coupling.

## 7. Planned `cave_diving_solver.luau` blueprint

1. **Gate** first executable lines:
   ```lua
   if game.PlaceId ~= PLACE_ID and game.GameId ~= GAME_ID then
       print("[cave_diving_solver] wrong game - not loading")
       return
   end
   ```
2. **UI** (draggable, minimize, close; no emojis):
   - Auto Mine toggle + ore priority multi-select (8 ores)
   - Range slider (default 10, up to ~200 for teleport-mine mode)
   - Mining throttle slider (default 0.05–0.5 s)
   - Auto Sell toggle (sell when `#Inventory >= InventorySpace`)
   - Auto Smelt toggle (fill furnace → wait → collect `FurnaceOutput`)
   - Auto Blacksmith toggle (send inventory to blacksmith)
   - Teleport buttons: Spawn / Merchant / Furnace / Blacksmith
   - Stats: ores mined, coins earned (hook `MerchantEvent` or read stats if present)
3. **Mining loop**: gather live `Ores` models (with `HB` + `Health > 0`), nearest-first by
   `HB.Position`; either walk (within range) or tween/teleport-mine like OP_Menu.
   Invoke `UsePickaxe:InvokeServer(ore.HB.CFrame)` at throttle rate, stop when
   `Health <= 0`; never mine while selling/smelting if that breaks ring trick — test.
4. **Sell**: `Shop.Ring` relocate → `MerchantEvent:FireServer("sellall")` → restore.
5. **Smelt**: `Furnace.Ring` relocate → `"AddInput"` per inventory child → wait →
   `"TakeOutput"` per `FurnaceOutput` child → restore. Optionally `"TakeInput"` first
   to clear stale input.
6. **Blacksmith**: `Blacksmith.Ring` relocate → `"Add"` per inventory child → restore.
7. **Safety**: pcall every character/remote access; handle `CharacterAdded` re-resolve
   HRP; restore `workspace.Gravity = 196.2` on toggle-off and on death.
8. **Config persistence** (optional): `cave_diving_cfg.json` in executor workspace.

## 8. Redirectory registry entry (fill IDs)

```lua
{
    name = "cave_diving_solver",
    places = { PLACE_ID },
    games = { GAME_ID },
    files = { "scripts/cave-diving/cave_diving_solver.luau" },
},
```

## 9. Files

- `scripts/cave-diving/reference/OP_Menu.lua` — original menu/mining source (unchanged)
- `scripts/cave-diving/reference/Sigmamoment.lua` — original HB/auto-mine source (unchanged)
- `scripts/cave-diving/cave_diving_solver.luau` — **TODO** (next session)
