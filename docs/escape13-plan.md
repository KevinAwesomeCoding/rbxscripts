# 13 Days to Escape — Recon & Hack Plan

## Identity

| Field | Value |
|---|---|
| Game | 13 Days to Escape [GAME] (RoDark Studios) |
| GameId | 10769941703 |
| PlaceId (match) | 109877974698369 |
| Lobby PlaceId | 134117451433332 |
| PlaceVersion at recon | 2818 |
| Executor | Xeno v1.4.0 (getgenv, websocket, decompile, hookfunction, getscriptbytecode, setthreadidentity) |

Maps (`Shared.PrisonMaps`): `cell-block-b` (Vesper, diff 1), `sona` (Ceniza, 2), `marrow` (3),
`boreal` (4), `blackstone` (5), `pelagic` (6), `area51` (7).

Recon state: `PrisonMapId=cell-block-b`, `ServerType=ReservedServer`, class `Prisoner`,
`PrisonCash=145`, `Suspicion=16.1`, `RunNightsSurvived=0`, `AssignedCellNumber=13`.
`MatchConfig.SpawnPath = PrisonIsland.CellBlockB.Cell13.Cell13Spawn`.

Raw first-pass dump: `escape13_recon.txt` (workspace `escape13/`), decompiled client modules in
`escape13/decompiled/`, shared configs in `escape13/cfg/` + `escape13/sharedsrc/`.

## Escape flow — Vesper (`cell-block-b`)

`Client.Objectives.Steps` labels + `VesperGuides`:

1. Buy a screwdriver from OJ (shop prompt / OJTrades).
2. Unscrew the toilet (`Cell13.Toilet`; sets `workspace.EscapeToiletUnscrewed`).
3. Move the toilet (`workspace.EscapeToiletMoved`).
4. Get a digging tool from OJ (Spoon/Trowel/Drill tool `OJReward` attribute).
5. Dig your way out — `workspace.PrisonEscapeTunnel` (`Ready`, `RemovedCubicStuds`,
   `EntranceMin`/`EntranceMax` attrs) then leave via the escape boat (`EscapeBoarding`).

Stage logic (`Steps.stage` for cell-block-b):
`EscapeToiletMoved` → has dig tool ? 5 : 4; `EscapeToiletUnscrewed` → 3; have screwdriver
(`OJReward=="Screwdriver"`) or `ObjectiveScrewdriverBought` → 2; else 1.

## Remote surface (ReplicatedStorage)

All remotes are plain children of `ReplicatedStorage`. Key ones:

| Remote | Shape / client use | Notes |
|---|---|---|
| `PrisonUtensilUse` | `FireServer(LookVector, swingCounter, cameraPosition)` | Dig/melee/barrier use. Server validates via `DigAim.cast` + `DigChannel.canTarget`. **Auto-dig target.** |
| `PrisonUtensilEffect` | server→client feedback | — |
| `PrisonEconomy` | client listens; fires for shop/peel/chop/dice/recreation | `EconomyConfig.Remote`. Job payouts, shop, recreation games. |
| `PrisonPunch` | `FireServer(LookVector)` | Melee punch, `PunchConfig.Cooldown`. |
| `PrisonPunchHit` | feedback | — |
| `PrisonHits` (`PrisonHitOrders`) | `FireServer(contractId)` | Accept a hit contract. Payouts: prisoner 35, guard 70, shot caller 50. |
| `PrisonHitOrders` | server→client orders | `PrisonHits.Remote`. |
| `DailyQuestRemotes.Request` | `InvokeServer("Snapshot")`, `InvokeServer("Claim", questId)` | Claims 3/5/7 tokens. Server checks progress. |
| `DailyQuestRemotes.Update` | server→client | — |
| `PrisonMealEat` | `FireServer()` | `Meals` module. |
| `PrisonBedExit` | `FireServer()` | `BedExit` module. |
| `PrisonHealingKit` | heal kit use | — |
| `PrisonRevive` | revive flow | — |
| `PrisonResetCharacter` | reset character | `Death.Reset` fires `Character`. |
| `PrisonReturnToLobby` | return to lobby | — |
| `PrisonSpectate` / `PrisonSpectateFeed` | spectate | — |
| `GuardExecutionUse` / `GuardExecutionSkip` | `FireServer(GuardExecutionAt)` | Guard execution skip path. |
| `GuardEquipmentUse` | `FireServer(LookVector)` | Only when holding `GuardEquipment=="Uniform"`. |
| `PrisonClassEquipment` | `FireServer()`, `FireServer(targetPos, origin, direction)` | Saboteur remote; `ClassEquipmentRules.ready`. |
| `PrisonDynamite` / `PrisonDynamiteEffects` | explosive use / fx | — |
| `PrisonRevolver` / `PrisonRevolverEffects` | revolver use / fx | — |
| `PrisonSmg` / `GuardSmgShots` | smg use / shots | — |
| `PrisonUtensilEffect` | utensil fx | — |
| `PrisonWakeLifecycle` / `Wake.skip` | `FireServer("seen"/"skip", token)` | intro/wake skip with token. |
| `PrisonRunEnding` | ending flow | `RunEndingConfig` endings (Escape, Suspicion, AllDead…). |
| `PrisonTeamReplay` | team replay | — |
| `PrisonSmokeGrenade`, `PrisonBodyDrop`, `PrisonBookPickup`, `PrisonBookRead`, `PrisonBasketballThrow`, `PrisonBenchPressExit`, `PrisonMorningLifecycle`, `PrisonClassEquipmentFeedback`, `PrisonCrawl`, `PrisonRaidEffect`, `FlashlightCarry`, `SantaPresents`, `OJIntroduction`, `IntroLifecycle`, `AdminAnnouncement`, `AdminZoneBoxes`, `KingpinOrderHit`, `PrisonMastery`, `PrisonWatch`, `PrisonWatchTelemetry`, `PrisonSecurityReview`, `PrisonBloodImpact`, `GemPurchaseConfirmed`, `CmdrClient.CmdrEvent/CmdrFunction` | misc | Cmdr is the admin command client. |

## Dig mechanics (from `Shared.UtensilConfig`, `DigAim`, `DigChannel`, `Utensils`)

- `PrisonUtensilUse:FireServer(dir, swing# , camPos)`; client-side cooldown applied before fire.
- Tools: `OJReward` = Spoon (cd 0.45, dur 240, cost 5), Trowel (0.36, 600, 5),
  Drill (0.1, 900, 1), Hammer (0.85, 32, 1, barrier), Sledgehammer, Knife (0.7), Bat (0.85).
- `DigRange = 9`, `DigMaxVoxels = 2`, `DigScoopRadius = 4.5`, resolution 4 studs.
- Valid dig target = raycast hit on `workspace.Terrain` where
  `DigChannel.canTarget(hit.Position, hit.Normal, hit.Material)` is true and
  `workspace.PrisonEscapeTunnel:GetAttribute("Ready")` is true.
- Tunnel channel for Vesper: X 52..188, Z 20..32, floor Y -8 cells, open descent near X>=164.
- `DigAim.cast(player, lookVector, cameraPos, ignoreWater)` is the shared aim raycast.

## Hack backlog (priority order)

1. **Anti-AFK** — `scripts/13-days-to-escape/anti_afk.luau` (built).
   Client-side keepalive only, no remotes touched.
2. **Escape Assist companion** — `scripts/13-days-to-escape/escape_assist.luau` (built).
   - ESP: guards/ambient NPCs (`CollectionService` tag `PrisonAmbientNPC`, `Role` attr),
     security cameras (`PrisonIsland.SecurityCameras`), other players, Cell13 toilet/DigCover,
     `PrisonEscapeTunnel` (Ready / RemovedCubicStuds).
   - Objective HUD: replicates `Steps.stage` for `cell-block-b` + cash / suspicion / nights / pos.
   - Auto-Prompt (toggle, default OFF): triggers whitelisted `ProximityPrompt`s in range via
     `fireproximityprompt` when available, else `VirtualInputManager` E hold.
   - Auto-Dig (toggle, default OFF): auto-equips a dig tool, searches aim directions with
     `DigAim.cast` + `DigChannel.canTarget`, fires `PrisonUtensilUse` on tool cooldown.
     Needs the tunnel to be `Ready` (toilet moved) and the dig tool in Backpack.
3. **Auto-Escape chain** (next): sequence buy screwdriver → unscrew toilet → move toilet →
   get spoon → auto-dig tunnel → walk out / board boat. Needs live test of each prompt.
4. **Remote audit** (next): verify server validation on `PrisonHits` accept, `DailyQuest Claim`,
   `PrisonEconomy` jobs, `GuardEquipmentUse`, `GuardExecutionSkip`.
5. **Economy / quest automation** (later): recreation game automation (Dice/Roll/CorkRace/
   HotPotato/Shuffle/Cairn), yard job litter, library reading, laundry, peeling station.

## Runtime API

Set from executor console when `escape_assist.luau` is loaded:

```lua
getgenv().Escape13Assist.toggle("esp")         -- flip ESP
getgenv().Escape13Assist.toggle("autoPrompt")  -- flip prompt automation
getgenv().Escape13Assist.toggle("autoDig")     -- flip auto-dig
getgenv().Escape13Assist.refresh()             -- force HUD + marker refresh
getgenv().Escape13Assist.unload()              -- clean teardown
getgenv().Escape13KeepAlive.state              -- anti-AFK status
```

Panel: key `J` hides/shows, drag the title bar, toggles persist to `escape13_assist.cfg`.
