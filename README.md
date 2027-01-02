# rbxscripts

Universal per-game script loader for Xeno / Auto Excite / generic Luau executors.

## Standing rules (every script, no exceptions)

1. **Always install anti-AFK.** Every script that runs in a game installs its own
   anti-AFK immediately on load — `LocalPlayer.Idled` hook **plus** a timed input
   pulse fallback (120 s). Never rely on the user staying at the keyboard; a farm
   that gets idle-kicked is a dead farm. `Redirectory.lua`'s universal keepalive
   also runs, but per-script anti-AFK is the belt-and-braces requirement.
2. **Always auto-reconnect.** The shared keepalive in `Redirectory.lua` detects
   Roblox's connection-error UI and heartbeat gaps, then rejoins the same
   PlaceId + JobId (`TeleportToPlaceInstance`, falling back to `Teleport`), with a
   retry loop and a `queue_on_teleport` bootstrap that reloads `Redirectory.lua`
   so every game script comes back after the rejoin.
3. **Anti-AFK goes into the MD too.** Any new game script documents its
   anti-AFK + reconnect behavior in `docs/<game>.md` and its script header.

## Layout

```
rbxscripts/
├── Redirectory.lua                     <- THE one autoexec script (place/GameId router)
└── scripts/
    ├── trivia/
    │   ├── trivia_solver.luau          (menu 5946155382 + stage 103489531869549)
    │   └── trivia_auto.luau            (legacy helper, disabled by default)
    ├── minesweeper/
    │   └── minesweeper_auto.luau       (place 7871169780 / universe 3047037061)
    ├── read-a-book/
    │   └── duck_clicker.luau           (place 133170104821581)
    ├── park-a-car/
    │   └── Park a Car Script.lua       (place 113720203996283)
    ├── lucky-block/
    │   └── Kick a Lucky Block Equip Best Pet.lua (place 89469502395769)
    └── lookdown/
        └── lookdown.lua                (GameId 10148749921)
    └── purgatory/
        ├── anti_afk.luau               (lobby 111510466699934 / universe 7612376466)
        └── op.luau                     (in-game 71184132329621: invincible, kill aura, auto farm)
    └── 13-days-to-escape/
        ├── anti_afk.luau               (place 109877974698369 / universe 10769941703)
        └── escape_assist.luau          (ESP + objective HUD + auto-prompt + auto-dig)
    └── cave-diving/
        ├── reference/OP_Menu.lua       (source reference, not auto-loaded)
        ├── reference/Sigmamoment.lua   (source reference, not auto-loaded)
        └── (cave_diving_solver.luau — TODO)
    └── tools/
        ├── recon.luau                  (manual: IDs, remotes, state, outgoing spy)
        ├── spy.luau                    (manual: two-way spy - OUT/invoke-return/IN)
        ├── mapper.luau                 (manual: full game snapshot -> text file + find)
        └── template.luau               (starter for a new per-game script)
```

## Manual tools (not auto-loaded)

- `scripts/tools/recon.luau` — run in the executor console in any game:
  ```lua
  loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/scripts/tools/recon.luau"))()
  ```
  Prints + copies PlaceId/GameId, lists every remote path, dumps LocalPlayer values,
  then live-logs outgoing FireServer/InvokeServer calls in a draggable panel.
  Use it to capture the IDs for a new game's registry entry.
- `scripts/tools/spy.luau` — two-way remote spy:
  ```lua
  loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/scripts/tools/spy.luau"))()
  ```
  Amber = outgoing FireServer/InvokeServer, green = invoke return, cyan = incoming
  server calls (auto-attaches listeners to every RemoteEvent, rescans every 2 s).
  Filter box, direction toggle, pause, click-to-copy, `RCtrl` hides it.
  API: `getgenv().spy.pause/resume/filter/clear/rescan/stats`.
- `scripts/tools/mapper.luau` — full client snapshot to `rbxscripts_map_<PlaceId>.txt`:
  class histogram, every script + bytecode size, remotes, ValueBase values,
  clickable GUI, workspace models. Query live via `getgenv().mapper.find/tree/props`.
- `scripts/tools/template.luau` — starter for a new per-game script: self-gate,
  safe invoke/fire, ring trick, value watcher, toggle UI, lifecycle + console API.
  Copy to `scripts/<game>/<name>.luau` and fill in.

## Docs

- `docs/roblox-scripting-resources.md` — curated GitHub repos (remote spies, decompilers,
offsets, explorers) + vulnerability checklist for writing OP scripts.
- `docs/escape13-plan.md` — 13 Days to Escape (Vesper / cell-block-b) recon: remotes,
dig mechanics, escape steps, and the assist/auto-dig script notes.
- `docs/purgatory-op.md` — Purgatory OP assistant: invincibility method, kill aura,
auto-upgrade and auto-retry remote shapes, auto-farm loop, and the lobby
auto-buy shop (swords/effects/emotes/anims/contracts/mastery).
- `docs/cave-diving-experience.md` — Cave Diving Experience (mining) game internals:
  remote names, world structure, proximity-ring trick, source-script bugs, and the
  planned `cave_diving_solver.luau` blueprint. Status: not implemented yet.

## Install

1. Copy `Redirectory.lua` to `C:\Users\<you>\AppData\Local\Xeno\autoexec\Redirectory.lua`.
2. Do **not** also dump the per-game scripts into autoexec — the loader already
   runs the right one from the repo, and duplicates double-execute.
3. Launch any supported game. Console prints `[Redirectory] <name> loaded`.

### All-in-one bundle (every game, zero network)

`rbxscripts_bundle.lua` is the whole stash in ONE paste — the loader plus every
registered game script embedded as Lua string literals (built by
`tools/build_bundle.py`). Load it with one line in any executor:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/rbxscripts_bundle.lua"))()
```

Or paste the whole file into the console. It picks the right script per
`PlaceId`/`GameId` (`[Redirectory] <name> loaded (bundle)`), needs no cache,
and the teleport bootstrap re-fetches the bundle itself. Rebuild after editing
any script:

```bash
python tools/build_bundle.py
```

Every per-game script also self-gates on `PlaceId`/`GameId` as a second layer
of defense, so running one directly in the wrong game exits immediately.

### Universal keepalive (automatic)

The moment `Redirectory.lua` runs (before and regardless of any game-script
match), it installs a shared keepalive:

- **Anti-AFK:** hooks `LocalPlayer.Idled` (retrying until `LocalPlayer` exists
  — autoexec can run before the player object is ready on a join/rejoin), and on
  its own wall-clock timer (every 60 s, independent of the game loop) injects
  real input via `game:GetService("VirtualUser")`: `CaptureController()` +
  `ClickButton2`, plus a ±1 px `mousemoverel` nudge and a brief
  `keypress`/`keyrelease` tap. VirtualUser events are indistinguishable from a
  human press, so the idle detector resets even if the game ignores synthetic
  keys.
- **Auto-reconnect:** polls the CoreGui disconnect UI every 2 s and runs a real
  heartbeat watchdog in a separate thread (no Heartbeat for 30 s while the game
  is loaded = stalled -> rejoin). Detection is text-based on visible labels
  (connection error/lost, disconnected, server shutting down) and visible
  Reconnect/Rejoin buttons — it never matches the generic `ErrorPrompt` frame
  name, because Roblox reuses that frame for benign prompts like
  "Teleport Failed (Error Code: 773)" which caused false reconnect loops. On a
  hit it first fires Roblox's own **Reconnect** button via `getconnections`,
  then falls back to `TeleportToPlaceInstance(PlaceId, JobId)` and rotates to
  `Teleport(PlaceId)` (new server) if the same-server attempt fails.
- **Retry loop + backoff:** only teleports initiated by the keepalive are
  retried (`TeleportInitFailed` from game-driven lobby/server transitions is
  ignored); attempts back off 8 s -> 16 s -> 32 s -> 60 s.
- **Survives any teleport:** `queue_on_teleport` is queued at install time (not
  only during a reconnect), and the queued bootstrap refetches the loader from
  GitHub with a cache fallback (`rbxscripts_cache/rbxscripts_bundle.lua` or
  `rbxscripts_cache/Redirectory.lua`) so scripts come back even with the
  network down.
- **Scripts wait for `LocalPlayer`:** every auto-loaded game script waits for
  `Players.LocalPlayer` before indexing it, so an early autoexec/rejoin reload
  no longer crashes with `attempt to index nil with 'GetAttribute'`.
- **Caveat:** if the executor itself fails to inject on a join, no in-game
  script can run — re-inject (or let `mcp-loader.lua` reconnect) to restore the
  keepalive.

`Keepalive.status()` reports `pulseSource=virtualuser|mouse|key|none` so you
can see which pulse path is actually landing.

Inspect or control it from the console:

```lua
getgenv().RedirectoryKeepalive.status()   -- active, pulses, reconnect attempts
getgenv().RedirectoryKeepalive.rejoin()   -- force a rejoin
print(getgenv().Redirectory.keepaliveStatus())
```

## Runtime API

Set from the executor console or another script:

```lua
getgenv().RedirectoryConfig.disabled.trivia_auto = false   -- enable a default-off script
getgenv().RedirectoryConfig.disabled.minesweeper_auto = true -- skip a script
getgenv().RedirectoryConfig.force = { "duck_clicker" }     -- force-load by name
getgenv().Redirectory.reload("trivia_solver")              -- re-fetch and re-run
getgenv().Redirectory.loadFor(5946155382)                  -- load for a specific id
getgenv().Redirectory.list()                               -- print registry state
getgenv().Redirectory.cacheClear()                         -- wipe local cache
getgenv().Redirectory.keepaliveStatus()                    -- keepalive status string
getgenv().Redirectory.rejoin("manual")                      -- force reconnect
```

Scripts are fetched from `raw.githubusercontent.com/.../main/...` and cached
under the executor workspace `rbxscripts_cache/`; the cache is used if GitHub
is unreachable.

## Adding a new script

1. Drop the script at `scripts/<game>/<name>.luau`.
2. Start it with a self-gate:
   ```lua
   if game.PlaceId ~= YOUR_PLACE_ID then
       print("[name] wrong game - not loading")
       return
   end
   ```
3. Add a registry entry in `Redirectory.lua`:
   ```lua
   {
       name = "my_script",
       places = { YOUR_PLACE_ID },
       games = {},
       files = { "scripts/<game>/my_script.luau" },
   },
   ```
4. Commit + push. Autoexec picks it up on next launch; existing installs can
   call `getgenv().Redirectory.reload("my_script")` without restarting.
