# Purgatory OP Assistant (`scripts/purgatory/op.luau`)

Target: in-game place `71184132329621` (universe / GameId `7612376466`).
Registered in `Redirectory.lua` as `purgatory_op` (loads from lobby too when the
universe matches, self-gates to the in-game place).

## Features

- **Invincible / Godmode** — sets `LocalPlayer:SetAttribute("Shield", true)` every
  Heartbeat. Purgatory reports incoming enemy hits from the client: its
  `plrHit` handler checks `LocalPlayer:GetAttribute("Shield")` first and skips
  `ReplicatedStorage.SRE.PlrDamaged:FireServer(damage, enemy, false)` when true.
  Verified live: with Shield off HP dropped 67 → 64 over 3s under guard attacks;
  with Shield on HP stayed 64 for the next 3s. Under the finished script HP sat
  at 100/100 while waves were being cleared.
- **Kill Aura** — every `attackDelay` iterates `workspace.Enemies` children with
  `Attackable == true`, live Humanoid and `HumanoidRootPart`, sorts them by
  `targetPriority`, optionally trims to `maxTargets`, then builds a target array
  where each enemy is repeated `damageMultiplier` times (total entry cap 8192)
  and fires:
  ```lua
  SRE.CombatServer:FireServer(targets, "Melee", {
      rootPos = myRoot.Position,
      dismantle = <useDismantle>,
      backstab = <useBackstab>,
      riposte = <useRiposte>,
      cyclone = <useCyclone>,
      momentumStacks = <LocalPlayer MomentumStacks or 0>,
      closestRoot = <first enemy root when dismantle>,
  })
  ```
  `attackMode`: `slam`, `melee`, `both` (Slam + Melee), or `all` (Slam + Melee
  + Lunge + Cleave). Verified live: 5 single-entry melee fires killed a 50 HP
  Guard (10 base damage each); attacks landed from 22+ studs. No per-fire
  cooldown rejection observed.
- **Auto Upgrades** — hooks `ReplicatedStorage.CRE.UpgradeSelect.OnClientEvent`.
  Event args are `(offers, token, seconds, allowBlock)`, where each offer is
  `{ [1] = upgradeName, [2] = bool, [3] = description, ... }`. The script picks
  the highest-priority offered upgrade and fires
  `SRE.UpgradeSelected:FireServer(name, token)`, then hides
  `MainGui.UpgradeSelect` controls so the overlay does not linger.
- **Auto Retry** — polls `MainGui:GetAttribute("RunEnded")`; when
  `GameEndBtns.RetryBtn.Visible` it fires `SRE.Retry:FireServer()` (or
  `SRE.StartGame` when the Start button is the visible action).

## Panel / config (`PurgatoryOP` ScreenGui)

Toggles (hotkeys): Invincible `G`, Kill Aura `K`, Auto Upgrades `U`,
Auto Retry `R`.

Stepper rows (`-` / `+` buttons, value shown in the middle):

| Row | Values | Notes |
|---|---|---|
| Attack Mode | SLAM / MELEE / BOTH / ALL | `ALL` adds Lunge + Cleave per burst |
| Damage Multi | x1 … x1024 (×2 steps) | duplicate target entries per enemy; API accepts any int 1–4096 |
| Aura Radius | 10, 15, 20, 25, 30, 40, 60, 100, 150, INF | 0 = unlimited |
| Attack Delay | 0.5, 0.25, 0.15, 0.1, 0.08, 0.05, 0.03, 0.02, 0.01 s | API accepts 0.005–2 |
| Max Targets | ALL, 1, 2, 3, 5, 8, 12, 20, 35, 50 | enemies hit per burst |
| Priority | NEAREST / LOWEST / HIGHEST | enemy sort before capping |

Combat flags (individual toggle buttons): Riposte (+3), Cyclone, Backstab,
Dismantle.

Config persists to `purgatory_op.json` through `writefile`/`readfile`
(HttpService JSON) on every change and is re-applied on load.

Runtime API at `getgenv().PURGATORY_OP`:

- `status()` — one-line snapshot.
- `set(key, value)` — validated setter for every toggle/row key, e.g.
  `OP.set("damageMultiplier", 512)`, `OP.set("killRadius", 45)`,
  `OP.set("attackDelay", 0.02)`, `OP.set("attackMode", "all")`,
  `OP.set("targetPriority", "lowest")`.
- `toggle(key)` — flip any boolean toggle (same path the panel buttons call).
- `stepRow(key, dir)` — same path the `-`/`+` buttons call.
- `unload()` — disconnect loops, destroy panel, clear global.
- `logFile` — optional path for retry logging.

## Damage scaling research (live, 2026-12-31)

Client decompile (`ActionsClient.sendCombatServer`): the real call always
wraps targets as an array of enemy `Model`s before `CombatServer:FireServer`.
Server-side behavior measured by direct probes:

| Probe | Result |
|---|---|
| single `Model` instance as target | `delta=0` — server ignores non-array targets |
| `{model}` table | lands base hit (`delta=20` at `Dmg=14`, `18` on another enemy) |
| duplicate entries ×2 / ×4 / ×8 | linear: 30 / 60 / 160 on 150–225 HP targets |
| duplicate ×256 / ×1024 / ×2048 / ×4096 / ×10000 | all landed, all lethal — no server-side cap found |
| `momentumStacks` spoof (10 / 100 / 1000) | no extra damage (18 same as base) |
| `technique1=true`, `backstab=true`, `dismantle=true`, `cyclone=true` | no extra damage beyond base (20 same) |
| `riposte=true` | +3 per entry (20 → 23) |
| `Slam`, `Lunge`, `Cleave` with duplicate tables | all apply damage per entry |
| 20 rapid fires at 0.01 s, 5 fires with no wait | all landed, no rate rejection seen |

Conclusion: the duplicate-entry multiplier is the damage lever and the server
does not cap it; per-entry base damage comes from the server-owned `Dmg`
attribute. Larger multipliers are accepted at the protocol level; the script
keeps a practical UI ceiling (×1024, API 4096) and an 8192 total-entry cap per
burst to limit traffic.

## Live verification (2026-12-31, Xeno v1.4.0)

- `PlaceId 71184132329621`, `GameId 7612376466`.
- Remote dump confirmed `SRE.CombatServer`, `SRE.PlrDamaged`, `SRE.Retry`,
  `SRE.StartGame`, `SRE.UpgradeSelected`, `SRE.UpgradeBlocked`; `CRE.UpgradeSelect`.
- Config pass: stepper/handler path (`stepRow`, `toggle`) verified live —
  mult x16 → x32 → x16, radius INF → 150, delay 0.1, mode MELEE, maxTargets 1,
  priority LOWEST, flag button color + `ON` label flipped with `useBackstab`.
- Stress pass: `mode=all`, `mult=x256`, `delay=0.02` for 4 s → 50 attacks
  fired (+36 while enemies were alive), 4 kills, +411 TotalDmg, HP 100/100,
  Shield true, no errors.
- Persistence pass: `purgatory_op.json` written on change; script reload came
  back with `mode=slam mult=x16 delay=0.050` loaded from disk instead of the
  in-file defaults (x8, 0.08).

## Auto Farm (coins / Points loop)

Runs in both Purgatory places (GameId `7612376466`) — the script now loads in the
lobby too instead of self-gating to the in-game place only.

- **`autofarm` toggle (`F`)** — lobby: auto-starts a run with
  `SRE.TpGame:FireServer(mode, {hell, corruption})`; in-game: implies killaura,
  auto-upgrade and auto-retry so the run clears itself and restarts on
  `RunEnded`. Persists through teleports via `purgatory_op.json`.
- **`autoClaim` toggle (`C`)** — in the lobby every ~20 s:
  - `SRF.LobbyQuestsServer:InvokeServer()` reads the quest board; any quest with
    `Progress >= goal` and `Claimed ~= true` is claimed with
    `InvokeServer("Claim", id, day)` (each pays 3000 Points).
  - `SRF.LobbyRewardsServer:InvokeServer()` reads daily rewards; unclaimed
    login (`InvokeServer("LogIn", LoginIndex, day)`) and any elapsed playtime
    tier (`InvokeServer("Playtime", index, day)`, 500-5000 Points) are claimed.
  - Quest goals and reward tiers mirror `QuestConfig` / `DailyRewardConfig`.
- **Farm Mode row** — CLASSIC / GAUNTLET (sent as `TpGame` mode arg).
- **Hell Mod / Corruption Mod flags** — passed as `hell` / `corruption` in the
  `TpGame` modifiers table (Solo UI shows x1.5 multiplier per modifier).
- **Stats** — `farmPoints` tracks positive `Points` attribute deltas in the
  lobby; `farmRuns` counts started runs; `farmClaims` counts claim passes. All
  three persist in `purgatory_op.json`.
- **Coins / balance display** — `state.balance` holds the live `Points`
  attribute (read whenever the attribute exists, i.e. in the lobby) and is
  persisted to `purgatory_op.json` so the in-game panel shows the last known
  balance. Panel status line starts with `Coins <comma-formatted>`, and
  `status()` reports `coins=<n>`. Live read 2026-12-31: `Points=1206056`,
  panel `Coins 1,206,056 (+13000) Claims 2`.

### Write-flush handling

Xeno's `writefile` is buffered — host-visible flush measured at ~5.8 s after the
call. Losing the file write to a teleport would reset `autofarm`. The lobby
loop therefore uses a two-phase start: it saves `autofarm`/`farmRuns`, waits
7 s (arming), then fires `TpGame` 8 s later. Claims are saved as they happen,
more than 10 s before the earliest possible teleport.

### Auto farm live verification (2026-12-31)

- `SRE.TpGame:FireServer("Classic", {hell=false, corruption=false})` fired from
  the lobby teleported to the in-game place in < 6 s (no UI clicks needed).
- Lobby load with `autofarm=true`: claim pass ran, `Points` attribute moved
  145456 → 154456 → 163456 (+18000, `farmPoints=18000`, `farmClaims=1`).
- Two-phase start: `farmRuns` went 0 → 1, saved to disk, teleport created a new
  job (`430391a0`), and the next server loaded with
  `autofarm=true ... farmRuns=1` and immediately resumed (attacks 4, upgrades 1
  within seconds, HP 100/100).
- Panel in-game showed `autofarm=ON autoClaim=ON farmHell=OFF
  farmCorruption=OFF cfg_farmMode=CLASSIC` and status
  `HP 100/100 Kills 11 Dmg 12 | Atks 11 Ups 2 | Farm Runs 1`.

## Loader fix included

`Redirectory.lua` validates HTTP responses (`usable_body` in `http_get`):
rejects 404/HTML bodies and non-2xx `request` results before writing the cache,
so an unpushed script falls back to the existing cache instead of caching a
`404: Not Found` page as Lua source.

## Auto Buy (lobby shop)

Prepared 2027-01-01. **Default OFF** — `autobuy = false` in `state` and in the
saved `purgatory_op.json`; nothing purchases until you flip it (`B` hotkey, the
`Auto Buy  [B]` panel button, or `PURGATORY_OP.set("autobuy", true)`).

Runs in the lobby place only (shop remotes don't exist in-game). Loop wakes
every `buyDelay` seconds (row, 0.5 / 0.35 / 0.25 / 0.15 / 0.1, default 0.25),
picks the **cheapest unowned item it can afford**, fires one purchase, waits for
the `Points` attribute to drop, then repeats. Per-category toggles under the
`AUTO BUY` panel section (`buySwords`, `buyEffects`, `buyEmotes`, `buyAnims`,
`buyContracts`, `buyMastery` — all ON by default, only matter when `autobuy` is
on).

### Remote signatures (all verified live against the lobby client)

| Category | Remote | Call | Price |
|---|---|---|---|
| Swords | `SRE.UpdSwordsServer` | `FireServer("Buy", swordName)` | 12,500 |
| Effects | `SRE.UpdEffectsServer` | `FireServer("Buy", effectName)` | 25,000 |
| Animations | `SRE.UpdAnimsServer` | `FireServer("Buy", animName)` | 75,000 |
| Emotes | `SRE.BuyEmoteServer` | `FireServer(emoteName)` | 20,000 |
| Contracts | `SRE.ContractsServer` | `FireServer("Buy", camelName)` | 40,000 |
| Mastery | `SRE.UpgradeNodesServer` | `FireServer("BuyMastery", key, state.active, state.revision or 0)` | 2k–40k per rank |

`camelName` = contract frame name with the first letter lowercased
(`GlassCannon` → `glassCannon`, `BlackFlash` → `blackFlash`).

### Where ownership is read from

- **Swords / Effects / Animations / Emotes** — the lobby shop grids
  (`MainGui.Menu.Frames.Cosmetics.Frames.*` and `MainGui.Menu.Frames.Emotes`):
  each item frame (`Btn` child, name ≠ `Template`) is owned when its `Shade`
  frame is gone. `EndPad` and `Template` are skipped.
- **Contracts** — `MainGui.Menu.Frames.Contracts.MainFolder.Contracts`: buttons
  named `Empty` are skipped; owned buttons carry the `Owned` attribute.
- **Mastery** — the `UpgradeNodes` player attribute (JSON). The script requires
  `SharedModules.Tables.Mastery` at runtime and uses its own `rank` / `price`
  functions, so the price ladder always matches the client
  (`Preparation` rank = `state.nodes`).

### Failure handling

If a purchase doesn't move `Points` within 1.5 s the item gets a strike; two
strikes and it is skipped for 60 s (covers gated contracts, sold-out slots or a
server rejection) while the loop keeps buying everything else.

### Panel + API

- `Auto Buy  [B]` toggle row (next to Invincible / Kill Aura / …).
- `AUTO BUY` section with Swords / Effects / Emotes / Anims / Contracts /
  Mastery toggles.
- `Buy Delay` config row (stepper).
- Lobby status: `Owned 48/259  Spent 380,500  Bought 37` and
  `AutoBuy OFF  Last -`.
- `status()` adds `autobuy=`, `buyDelay=`, `buyCats=S:… E:… M:… A:… C:… K:…`,
  `buyCount=`, `buySpent=`, `owned=owned/total`, `lastBuy=`.
- `buyCount` / `buySpent` persist in `purgatory_op.json`.

### Auto buy live verification (2027-01-01, Xeno v1.4.0, lobby)

Manual one-per-category probes first (all correct):

```
sword  "Abyss"      Points 2,245,056 -> 2,232,556   Swords Owned 2/100 -> 3/100
mastery "Fortune"   Points 2,232,556 -> 2,230,556   mastery {"Fortune":1}, revision 0 -> 1
emote  "Shrug"      Points 2,230,556 -> 2,210,556   Emotes Owned 0/54 -> 1/54
contract "vampire"  Points 2,210,556 -> 2,170,556   Contracts Owned 1/13 -> 2/13
effect "Inferno"    Points 2,170,556 -> 2,145,556   Effects Owned 0/49 -> 1/49
anim   "Samurai"    Points 2,145,556 -> 2,070,556   Anims Owned 1/10 -> 2/10
```

Auto-buy loop, enabled for a few seconds then turned back off:

```
on  -> 5 s -> buyCount=18 buySpent=143,000  points 2,070,556 -> 1,927,556
off -> buyCount=39 buySpent=405,500 owned=50/259 last=Darksteel
2 s on/off burst: +2 swords, Points 1,677,556 -> 1,652,556 (-25,000), counted
exactly after the toggle-off (pending purchase resolves while disabled)
saved file: "autobuy":false, "buyCount":39, "buySpent":405500
panel: 308x686, lowest widget bottom 610, status label at 622 (no overlap)
```

Balance after the session: `Points = 1,652,556`, shop `Owned 50/259`,
`Spent 405,500` — auto buy left OFF.
