# rbxscripts

Universal per-game script loader for Xeno / Auto Excite / generic Luau executors.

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
- `docs/cave-diving-experience.md` — Cave Diving Experience (mining) game internals:
  remote names, world structure, proximity-ring trick, source-script bugs, and the
  planned `cave_diving_solver.luau` blueprint. Status: not implemented yet.

## Install

1. Copy `Redirectory.lua` to `C:\Users\<you>\AppData\Local\Xeno\autoexec\Redirectory.lua`.
2. Do **not** also dump the per-game scripts into autoexec — the loader already
   runs the right one from the repo, and duplicates double-execute.
3. Launch any supported game. Console prints `[Redirectory] <name> loaded`.

Every per-game script also self-gates on `PlaceId`/`GameId` as a second layer
of defense, so running one directly in the wrong game exits immediately.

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
