# Purgatory — Live Recon (attached client, 2026-12-31)

Lobby place `111510466699934` (PlaceVersion 388) → in-game place `71184132329621`.
Universe / GameId `7612376466`. Creator group `35620079`.

## How the menu actually works (verified live)

The UI is driven by real pointer input. Synthetic input through the executor
(`mousemoveabs`/`mouse1click`/`mousemoveabs`+`mouse1down`, `keypress`,
`VirtualUser:ClickButton1/Button1Down`, `firesignal`) is inert on Xeno v1.4.0 —
`UserInputService.InputBegan` never sees those events.

What did work was OS-level pointer input on the attached Roblox window:

1. Bring window foreground and maximize (virtual desktop 1920x1080, client 1920x1009).
2. Roblox GUI coordinates → screen coordinates: add the window chrome offset.
   Observed: `screen = guiAbsolutePosition + (0, 81)` (23px title bar + 58px Roblox topbar inset).
3. A real cursor *move event* before the click is required; a click with no
   preceding mouse movement is dropped. Pattern used:
   `SetCursorPos(x-6, y-5)` → `SetCursorPos(x, y)` → `mouse_event(MOVE, 1, 0)` → `SetCursorPos(x, y)` → `mouse_event(LBUTTONDOWN)` → `mouse_event(LBUTTONUP)`.
4. Focus is required (`SetForegroundWindow` alone can fail; attach input queues then `BringWindowToTop` + `SetForegroundWindow` + `SetActiveWindow`).

## Verified click path

| Step | GUI element | GUI abs center | Screen point | Result |
|---|---|---|---|---|
| 1 | `MainGui.Menu.Btns.Navigation.Play` | 960, 879 | 960, 960 | `Menu.Pages.Play` opens (`Modes` visible) |
| 2 | `Menu.Pages.Play.Modes.Solo` (ImageButton) | 655, 369 | 655, 450 | `Menu.Frames.Solo` visible; Play page `Modes` closes |
| 3 | `Menu.Frames.Solo.StartBtn` | 1061, 696 | 1061, 777 | real teleport → place `71184132329621` (`PURGATORY [In-Game]`) |

So Play → Solo → Start **does work** in the current build. The earlier no-op
results were an artifact of dead input injection plus a disconnected modal
(idle 20 min) that was covering the screen.

## Solo frame layout (`MainGui.Menu.Frames.Solo`)

- Mode buttons: `ClassicBtn` (960,188), `GauntletBtn` (960,288), `SandboxBtn` (960,388)
- Modifiers: `CorruptionBtn` (724,564), `HellBtn` (1196,564)
- Actions: `Back` (859,696), `StartBtn` (1061,696)
- Mode selection is reflected only in `ModeBtn.ModeName.Text` / `CurrentMultiplier.Text`; no attributes.

## Disconnected modal (Roblox core UI)

- Found in `getrenv().game:GetService("CoreGui").RobloxPromptGui` →
  `promptOverlay/ErrorFrame/.../ReconnectButton` (ImageButton, 175x36, abs center 1052.5, 533.5).
- Firing its `Activated`/`MouseButton1Click` connections does nothing; the real
  pointer click at screen ≈ (1052..1095, 575..590) did reconnect.
- `CoreGui` is reachable from the executor via `getrenv().game:GetService("CoreGui")`;
  `decompile()` + `getscriptbytecode()` work on CoreScripts.

## In-match state (place 71184132329621, job 5f0265ad-...)

`LocalPlayer` attributes (run stats):

```
ActionsDisabled=false Animation=Default CanBlock=false CheckPerformance=false
CritChance=0 CritMult=0 DashCd=0.6 DashLength=0.1 DashStr=85
Dmg=10 FortunePercent=0 HealPerWave=1 Hit=8 Kills=0 Knockback=10
LungeCd=2 LungeDmg=0 LungeRange=19 LungeWindup=0.185
MeleeDmg=0 MeleeRange=15 MeleeSpeed=0.5 MeleeWindup=0
ParryAmount=0 SlamCd=2 SlamDmg=0 SlamRange=17 SlamWindup=0.215
StarterSlots=0 TotalDmg=0 TotalHeal=0 UpgradeChoices=5 Vip=false
```

`ReplicatedStorage`:

- `SRE` (RemoteEvents, 21): `InGameBadgeByClient, BobCounteredServer, ClientLoadedChar, CombatServer, DodgeServer, DragMobileServer, EmoteFxRelay, ParryServer, PlrDamaged, PlrFxRelay, Retry, ReturnLobby, StartGame, TutorialServer, InGameUpdateSetting, UpgradeBlocked, UpgradeSelected, WarCry, TutorialProgress, RunVoteServer, FavoriteAccepted`
- `SRF` (RemoteFunctions): `GetMobsInfo, ResetServer, GetEnemiesInfo, InGameSandboxRequest`
- `CRE` / `CRF`: client-bound events/functions (BossAwakenClient, BossIntro, BossOutro, …)

`workspace` (17 top-level): `PlrSpawns, Enemies, Cams, ArchiveTpSpots, EnemyBoundaries, ArchmageTpSpots, DebugDraw, Terrain, MapAttack, FxTest, ServerFloor, PlayableFloorBasis, IceFloor, FinalReach, <LocalPlayer character>, ClientBarriers`.

`ReplicatedStorage.Enemies`: `Tier1, Tier2, Boss` folders.

## Anti-AFK

`scripts/purgatory/anti_afk.luau` gates on `PlaceId == 111510466699934 or GameId == 7612376466`,
so it also runs in the in-game place. Executed via the MCP `execute` tool in
both places; `getgenv().KEEPALIVE` reports `running=true, unload=function`.

## Notes for the next pass

- Autoexec does not re-run on teleport; the keepalive must be re-executed (or
  hooked to a `PlayerGui`/`Workspace` change) when entering the in-game place.
- Xeno `VirtualUser:ClickButton1/Button1Down` are no-ops for real input.
- `getconnections(...).Function` on CoreGui buttons is not equivalent to a click.
- Keyboard via `keybd_event`/`SendInput` was not observed by `UserInputService.InputBegan`.
