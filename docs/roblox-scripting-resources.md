# Roblox Scripting — Research & Tooling Resources

Curated from a GitHub search pass (2026-12-29). Star counts are approximate.
Every entry was checked against the GitHub API; names/URLs are real at time of writing.

> **Safety note for anything not listed here:** repos named "best open-source <X> 2026"
> with 0–1 stars and zero commit history are usually SEO spam or trojan bait
> (`loadstring(game:HttpGet(...))` one-liners). Prefer repos with stars, real commit
> history, and readable source before running them in an executor.

## 1. Remote spies / network capture (the #1 discovery tool)

These hook `RemoteEvent` / `RemoteFunction` calls at runtime and show name, args,
and which script fired them — the fastest way to map a new game.

| Repo | Notes |
|---|---|
| https://github.com/Upbolt/Hydroxide (~490★) | The reference remote spy. Runtime introspection + network capture. Best "full map" of a game's remotes. |
| https://github.com/exxtremestuffs/SimpleSpySource (~70★) | SimpleSpy source; smaller, copies a ready-to-paste call for any logged remote. |
| https://github.com/78n/SimpleSpy (~80★) | SimpleSpy mirror. |
| https://github.com/InfernusScripts/Ketamine (~14★) | Newer remote spy with richer call/argument UI. |
| https://github.com/gogo9211/Roblox-Remote-Spy (~11★) | Minimal alternative. |
| https://github.com/Deccatron/DexSpy (~8★) | Remote spy bolted onto Dex. |
| https://github.com/piomanly/erspy (~8★) | External (out-of-process) remote spy — memory-level, not executor Lua. |
| https://github.com/dogmastr/OpenDex (~26★) | Dex fork with remote spy + script reverse-engineer + MCP hookup. |

Already in the local Xeno workspace: Fluent/Orion/FluentScriptHub/SimpleSpy/Hydroxide-like
folders (`workspace/SimpleSpy`, `workspace/hydroxide`, `workspace/dex`).

## 2. Instance / workspace explorers

| Repo | Notes |
|---|---|
| https://github.com/kuskebabi/Birdy-Roblox-Place-Explorer (~83★) | DEX-like property viewer/editor for client instances. |
| https://github.com/wooxps/dex-explorer (~14★) | Classic Dex Explorer copy. |
| https://github.com/dogmastr/OpenDex (~26★) | Dex + spy (above). |

Use to dump `workspace`, `ReplicatedStorage`, `PlayerGui`, and event arguments —
exactly how the Cave Diving `Ores/HB/Health` paths were found.

## 3. Luau decompilers (recover game source from client bytecode)

| Repo | Notes |
|---|---|
| https://github.com/metaworm/luac-parser-rs (~320★) | Lua/Luau bytecode parser in Rust; part of metaworm decompiler chain. |
| https://github.com/xgladius/luauDec (~100★) | Standalone Luau decompiler. |
| https://github.com/SecondNewtonLaw/Fission (~70★) | Open-source Luau decompiler. |
| https://github.com/sarb2u/luau-bytecode-lens (~69★) | Bytecode analysis suite. |

Also: `rbxlx/UniversalSynSaveInstance` — client-side save/instance copy used to pull
game content (models, scripts) for offline inspection.

## 4. Offsets / memory / internal reversing

For internal cheats and understanding the engine, not for executor Lua.

| Repo | Notes |
|---|---|
| https://github.com/NtReadVirtualMemory/Roblox-Offsets-Website (~210★) | Continuously updated Roblox offsets. |
| https://github.com/whfhhgfh/Internal-Function-Atlas (~70★) | Explained internal functions + memory analysis notes. |
| https://github.com/Offsetmanager/Roblox-Internal-External-Offsets (~60★) | Internal + external offset lists. |
| https://github.com/codexvsberserkerxylo/offsets (~58★) | Latest internal offsets. |
| https://github.com/Lonegwadiwaitor/roblox-offset-dumper (~33★) | Offsets dumper. |

## 5. Decompiled / dumped game source

| Repo | Notes |
|---|---|
| https://github.com/greenbinthemiifan/roblox-source | Decompiled Roblox mobile binaries (outdated but readable). |
| https://github.com/HENRYMARTIN5/IndexFramework | Decompiled/deobfuscated Index Engine (obfuscator/hub). |

## 6. Vulnerability angles — where "OP" scripts come from

A checklist to apply after running a remote spy + Dex on any new game:

1. **Client-authoritative input.** Server accepts CFrame, amounts, item names, IDs, or
   targets from the client without re-checking → forge them.
   (Cave Diving: `UsePickaxe:InvokeServer(oreHB.CFrame)` is called for a position; sending
   any ore's CFrame does the hit without walking there.)
2. **Proximity/check objects the client can move.** Server distances you to an invisible
   `Ring`/`Part` → move that part onto you for the call, restore after.
   (Cave Diving Shop/Furnace/Blacksmith rings.)
3. **Trusted "all" actions.** `sellall`, `Add` per inventory item, `TakeOutput` without
   ownership validation → fire directly in the right order.
4. **No server-side cooldown.** `FireServer`/`InvokeServer` loops at 0.001 s; client-side
   `Health` check is advisory → spam until server stops replying.
5. **Client-side hazards / deletion.** Lava/acid/kill-brick touch checks often live in
   the client script → destroying or moving them locally disables the damage.
6. **Replicated state leaks.** Values synced to the client (`question` text, answer
   boxes, timers, board layout) are readable before the UI shows them.
7. **Unvalidated string args.** `FurnaceEvent:FireServer("AddInput", child.Name)` style
   strings — try item names you don't own, or other action verbs.
8. **Missing rate limit on RemoteFunctions.** `InvokeServer` waits for the server return;
   a hung return can stall the client thread — wrap in `task.spawn` + pcall.
9. **`game.PlaceId`/`GameId` guards.** Every script in this repo self-gates first so it
   never runs in the wrong game.

## 7. Repo conventions (rbxscripts)

- Every script self-gates on `PlaceId`/`GameId` before any `WaitForChild`/remote access.
- Per-game scripts live at `scripts/<game>/<name>.luau`.
- `Redirectory.lua` fetches the right script from `raw.githubusercontent.com` at launch.
- Docs live in `docs/<game>.md`; reference dumps live in `scripts/<game>/reference/`.

## 8. Second search pass (2026-12-30)

### Script collections / dumps
- https://github.com/retpirato/Roblox-Scripts (~610★) — largest single grab-bag of
  community scripts seen. Quality varies per file; scan before running.
- https://github.com/v60x/Roblox-Require-Scripts (~82★) — collection of server
  require() scripts / backdoor require vectors. Useful for understanding how
  require-based persistence works in games.
- https://github.com/Anaminus/roblox-library (~74★) — legit Roblox module/script
  snippets (Anaminus is a long-standing Roblox community member).

### Deobfuscators / devirtualizers
- https://github.com/caomod2077/Deobfuscator-Luraph-V15 (~230★) — standalone Luraph
  v15 deobfuscator/devirtualizer.
  CAUTION: 230★ with little history. Read the source before running; deobfuscator
  repos are a known lure for infostealers.
- https://github.com/hutaoshusband/Prometheus-WeAre-Devs-Dumper (~56★) — Python
  trace-based deobfuscator for WeAreDevs-obfuscated scripts.
- https://github.com/jte/lua-decompiler (~10★) — Lua 5.1-5.5 / LuaJIT / Luau bytecode
  decompiler + deobfuscator in one.
- https://github.com/broskieking/MULTI-DEOBFUSCATOR (~6★) — CLI over 13 Lua/Luau
  deobfuscation engines.

### UI libraries (for a clean panel instead of raw prints)
- https://github.com/ActualMasterOogway/Fluent-Renewed (~38★) — maintained Fluent fork.
- https://github.com/jensonhirst/rayfield-docs (~9★) — Rayfield API reference; Rayfield
  source ships in the executor workspace.
- Already local: Fluent, Orion, FluentScriptHub, WindUI-ish folders in Xeno workspace.

### ESP / drawing
- https://github.com/GhostDuckyy/ESP-Library (~26★) — drawing-based ESP library.
- https://github.com/tulontop/esp-lib.lua (~8★) — minimal drawing ESP helpers.
- https://github.com/dementiaenjoyer/Better-Drawing (~3★) — drawing library wrapper
  for ESP boxes/lines/tracers.

### External cheat development (C++ / internal-memory side)
- https://github.com/roblox-cheatbook/roblox-cheatbook (~8★) — comprehensive reference
  and guide to external Roblox tooling. Good read for the architecture.
- https://github.com/kaisahur/ford-external (~9★) — external cheat base in C++,
  DirectComposition overlay.
- https://github.com/dayoungthugger/roblox-external-base (~3★) — lightweight external base.
- https://github.com/yeenrux/Roblox-POC-Mac-External (~7★) — macOS arm64 external POC.

### Avoid / likely bait
- Repos named `xeno-free-hack`, `*-cheat-2026`, `keyless executor` with 0-1★ and no
  commit history: almost always trojan bait or ad-farm, never tools. Never paste their
  `loadstring(game:HttpGet(...))` into an executor without reading it.

## 9. In-repo recon tool

`scripts/tools/recon.luau` — run manually once per new game:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/scripts/tools/recon.luau"))()
```

Prints + copies to clipboard: `PlaceId`, `GameId`, `PlaceVersion`, executor name,
every RemoteEvent/RemoteFunction/UnreliableRemoteEvent/BindableEvent path under
ReplicatedStorage/Workspace/LocalPlayer, and LocalPlayer ValueBase state
(leaderstats, InventorySpace, etc.). Then hooks `__namecall` and logs every outgoing
`FireServer` / `InvokeServer` with argument reprs live in a draggable panel
(RightControl toggles it). Use it to get the IDs to fill into `Redirectory.lua`
and to map remotes before writing a solver.

Note: outgoing only. For incoming server→client calls and script call-site tracing,
run Hydroxide or SimpleSpy alongside (hooks both directions + debug.info).

## 10. Third search pass (2026-12-30) — local dev tooling + UI + engine-level

### Local dev tooling (write scripts faster, with types/formatting/linting)
These are the real Roblox-ecosystem dev tools, not exploit things, and they make
writing/refactoring Luau far less error-prone:
- https://github.com/JohnnyMorganz/luau-lsp (~610★) — Luau language server for VS Code:
  autocomplete, type diagnostics, go-to-definition. Catches typos before the executor does.
- https://github.com/JohnnyMorganz/StyLua (~2400★) — Luau/Lua formatter.
- https://github.com/Kampfkarren/selene (~880★) — fast Lua linter.
- https://github.com/rojo-rbx/rojo (~2050★) — sync local files into Roblox Studio.
- https://github.com/rojo-rbx/rokit (~580★) — toolchain manager installing the above.
- https://github.com/UpliftGames/wally (~550★) — package manager for Roblox projects.

For rbxscripts specifically: StyLua + Selene on `scripts/` catches syntax slips
(StyLua fails on bad syntax) before pushing to `main`.

### UI libraries (continued)
- https://github.com/Footagesus/WindUI (~415★) — open-source UI library built for
  script hubs; the strongest of the UI-lib finds.

### Aimbot / combat frameworks
- https://github.com/ttwizz/Open-Aimbot (~48★) — universal aim-assist framework.
- https://github.com/Zackanimates08/Open-Aimbot (~16★) — fork/mirror.

### Engine-level / Hyperion
- https://github.com/meltedcubes/sebastian (~31★) — PE decryptor aimed at
  Roblox/Hyperion-protected binaries. Engine-level research, read the code first.

### Spam pattern (near-identical repos, do not trust)
`*-2026`, `quantum-roblox-core`, `Blank-Hub-Drifter`, `Quantum-Forbidden`,
`meow-ware`, `Bloxwave-Flux-Client` etc. — 60-70★ clusters, generic descriptions,
"Best Open-Source ... 2026". These are coordinated SEO/trojan-bait repos. The
description text is AI-generated and the payload is not a script hub.

## 11. In-repo starter template

`scripts/tools/template.luau` — copy to `scripts/<game>/<name>.luau`, set
`PLACE_ID`/`GAME_ID`, fill the `TODO`, register in `Redirectory.lua`. Ships:
self-gate, `log`, `invoke` (watchdog so a hung RemoteFunction never freezes the
script), `fire` (cooldown), `withRing` (proximity-ring trick), `getValue`/`watch`
(ValueBase helpers), `start`/`stop` lifecycle with connection cleanup, a minimal
toggle button, and a `getgenv()[NAME]` console API.

## 12. Fourth search pass (2026-12-30) — decompilers, saveinstance forks, Hyperion research

### Remote spies (additions to section 1)
- https://github.com/Deccatron/DexSpy (~8★) — remote spy that runs on top of Dex,
  works on any executor. Good when you want explorer + spy in one panel.
- https://github.com/gogo9211/Roblox-Remote-Spy (~11★) — no-description minimal
  spy; source is small enough to read in one sitting.

### Luau decompilers / bytecode tooling
- https://github.com/PumbaaDev/luau-decompiler (~21★) — Rust, fully offline Luau
  bytecode decompiler + disassembler + obfuscator; claims semantic round-trip
  verification (decompile → recompile → decompile matches). Modern pick.
- https://github.com/1suite/Hydronium (~11★) — optimization-focused Luau IR for
  obfuscation and lifting. Useful library if you want to build your own pass.
- https://github.com/sfr-development/Lua-Obfuscator-Clyde-Protection (~56★) —
  VM-based obfuscator. Use to test your own scripts' resilience, not for hiding
  anything from a game you're attacking (client scripts are always dumpable).

### SaveInstance forks (client-side copy of a game for offline reading)
- https://github.com/RiseBlox/UltimateSaveInstance (~12★) — USI, saves the game
  as it looks to the client.
- https://github.com/astralsc/UniversalSynSaveInstance (~8★) — re-upload of
  UniversalSynSaveInstance; can write Roblox format files.
- https://github.com/andrewexec/USSI-Redux (~2★) — USSI revival.
- https://github.com/enowdev/enowxdumper (~8★) — asset dumper (meshes/textures).
- https://github.com/jestermaxdelta/Roblox-Game-Dumper (~2★) — tree, props,
  remotes, assets, decompiled scripts + Studio rebuild script.
- https://github.com/Code-Leafy/Roblox-MCP (~19★) — "attach your AI to the live
  Roblox game" server, built-in saveinstance. Read the source before running —
  it proxies your executor to a local MCP endpoint.

### Gameplay / utility libraries
- https://github.com/Exunys/Config-Library (~7★) — save/load configs with types
  Color3, Vector3, CFrame, EnumItems — good for persisting solver settings.
- https://github.com/mixercodes/sightline-esp (~1★) — pixel-exact ESP library
  (boxes, health, skeletons, chams).
- https://github.com/liam0999/Drawing2 (~6★) — cleaned-up wrapper that mimics
  the Drawing library in pure GUI instances.

### Hyperion / executor internals research
- https://github.com/ujjal-saha/velocity-reverse-eng (~5★) — static + RAM-unpacked
  write-up of Velocity Lite: Hyperion bypasses, PoolParty v7 injection, internal
  executor architecture, X25519/AES-GCM auth, verified Roblox offsets. Read, don't
  run; it's documentation of someone else's internal cheat.
- https://github.com/mocasus/morvo (~3★) — Android ARM64 executor from scratch
  (Luau VM manipulation, Hyperion bypass) — architecture reference.
- https://github.com/meltedcubes/sebastian (~31★) — PE decryptor for
  Hyperion-protected binaries (from pass 3).

### Bait additions
- `CylinderStorkDivider/arceus-x-executor` (~82★) — description literally says
  "Page updated 30 December 2026", generic keyless-executor prose. Same SEO
  cluster as the pass-3 spam. One-line `loadstring` bait.
- `demoos415/lua-script-bridge` (~70★) — "AI-Powered Roblox Luau Code Execution
  Server 2026". Sounds useful, smells like the same cluster. Skip.

## 13. In-repo bidirectional spy + mapper

`scripts/tools/spy.luau` — the incoming-side gap recon.luau leaves:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/scripts/tools/spy.luau"))()
```

- **OUT** (amber): `__namecall` hook → `FireServer` / `InvokeServer` with repr args.
- **RET** (green): return value of every `InvokeServer`.
- **IN** (cyan): attaches `OnClientEvent` listeners to every `RemoteEvent` /
  `UnreliableRemoteEvent` under ReplicatedStorage, Workspace and LocalPlayer,
  logs the args the SERVER sends. Rescans every 2 s so remotes created later by
  the game are picked up automatically. (Args only — no source stack; for call
  sites use Hydroxide/SimpleSpy.)
- Panel: filter TextBox, pause/resume, direction cycle `all → out → in`,
  copy-log, clear, dump remotes to clipboard, click any line to copy it.
  `RightControl` hides it.
- Console API: `getgenv().spy.pause() / .resume() / .filter("text") / .clear() /
  .rescan() / .stats()`.

`scripts/tools/mapper.luau` — whole-client snapshot to a text file:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/scripts/tools/mapper.luau"))()
```

- Writes `rbxscripts_map_<PlaceId>.txt` via `writefile`: class histogram, every
  script (`LuaSourceContainer`) with bytecode byte count from `getscriptbytecode`,
  every remote, every ValueBase with its value, every clickable GUI element under
  PlayerGui, every workspace Model/Folder.
- Console API: `getgenv().mapper.find("Ore")`, `.tree("Workspace.Ores", 2)`,
  `.props("Workspace.Ores.HB")`, `.rebuild()`.
- Typical flow on a new game: `recon.luau` (IDs + remotes) → `mapper.luau`
  (find the objects) → `spy.luau` (watch both directions live) → copy
  `template.luau` → solver.

## 14. Fifth search pass (2026-12-30) — UI, MCP bridges, profilers, FFlags, obfuscator ecosystem

### UI libraries (verified star counts)
- `SirMallard/Iris` (~378★) — immediate-mode GUI library (debug/visualisation panels,
  strong for tool windows, not for gamer hubs).
- `centau/vide` (~381★) — reactive Luau UI (signals-based, clean tree rendering).
- `tazasa/nyx-ui` (~99★) — single-file Luau UI library, drop-in `loadstring`-friendly.
- `GhostDuckyy/UI-Libraries` (~231★) — bundling/collection of hub UI libs.
- `Roblox/roact` (~626★) — official React-style view library (Studio-side and client).
- `Linoria` forks are scattered (all <3★ after the original was deleted) — grab from a
  known hub repo if you need it; WindUI (`Footagesus/WindUI`, ~416★) stays the pick.

### Executor MCP / AI-in-the-loop bridges (this is how automated probing works)
- `dissering/roblox-executor-mcp` (~84★) — MCP server for interacting with live
  Roblox clients (this is the pattern our own MCP loader uses).
- `0neShot101/rbxdev-ls` (~20★) — Luau language server + VS Code extension, strict
  type checking and completions against the real API dump.
- `PROROBLOX43/roblox-devkit-ai` (~55★) — Claude Code toolkit for Roblox dev:
  skills, agents, safety hook, local MCP server (Studio + Blender workflows).
- Forks/clones worth knowing exist: `Muhammad-Tanvirul-Islam-Shayeem/Roblox-MCP` (~16★),
  `ltseverydayyou/roblox-mcp-bridge` (~7★), `PolarisHub/executor-mcp-roblox` (~6★),
  `fiangg20/superbase` (~4★), `bzzimmy/macsploit-mcp` (~1★).

### Decompiler ecosystem adds
- `shrimp-nz/medal` (~84★) — the base several forks build on.
- `Kiet1308/Tovek` (~54★) — readability/performance fork of medal, actively pushed.
- `focatdev/Koralys` (~49★) — Luau 5.x/6.x decompiler + disassembler.
- `officialmelon/BetterDecompiler` (~46★) — AI-assisted decompile via executor
  `decompile` function.
- `boydev-1444/lunaux-decompiler` (~20★) — another Luau decompiler.
- `sarb2u/luau-bytecode-lens` (~69★) — flagged: same "Best Open-Source 2026" bait
  phrasing as the spam cluster, despite the useful-sounding description.

### Obfuscators / deobfuscators (test your own scripts against these)
- `prometheus-lua/Prometheus` (~561★) — Lua/Luau obfuscator in pure Lua.
- `prostone4/Prometheus-Rust` (~14★) — Rust port.
- `Herrtt/ironbrew3` (~15★) — IronBrew3 Luau obfuscator.
- `ShufflePerson/De4Lua` (~30★) — universal Lua deobfuscator.
- `indirectatech/olssa` (~16★) — obfuscated Luau script security auditor.
- `uddudh/luaguard-unpack` (~1★) — extract bytecode from Lua-Guard protected scripts
  (read source before running; tiny repo).

### Visuals / combat / misc (legit repos)
- `Exunys/AirHub-V2` (~85★) — universal targeting, ESP, crosshair GUI (replacement
  for the 2023 AirHub).
- `Exunys/Exunys-ESP` (~21★) — universal ESP module (drawing-API based).
- `ahmicy/simplepath` (~75★) — the go-to pathfinding module (A*/waypoints, agents).
- `slattist/nvrmaintain` (~18★) — FastFlags reference/notes, documents how client
  feature flags alter behavior (useful when a game relies on client-side flags).
- `roblox-aurora/ModRemote` (~18★) — clean client/server remote module (legit
  Roblox dev, good reference for how remotes *should* be structured when hunting
  for the ones that aren't).
- `Kenji-Shore/Roblox-Client-Server-Time-Sync-Module` (~18★) — time-sync reference.
- `ElixNoir/Roblox-Replicator` (0★) — client/server cross-network object references.

### Profiling / Studio tooling
- `Layfate/Optic` (~3★) — Studio profiler: CPU capture, memory baselines, diagnostics.
- `JustChooseAndrew/tracy-luau` (~2★) — Tracy profiler integration for Luau.
- `V4IN-GLORY/Gizmo` (~2★) — Studio MCP: Luau execution, UI checks, playtests,
  profiling.

### Reverse-engineering write-ups
- `Soloristv/Real-reversed` (0★) — static RE of the "Real" executor: vault crypto,
  packed-payload unpacking. Read-only curiosity, not a tool.
- `858625527/Unpack-Roblox-Shader` (0★) — unpack `.pack` files from Roblox's
  shaders directory.

### Bait clusters observed this pass (do not run)
- "Executor 2026 / keyless / anti-ban / sUNC 98% / HWID lock" — dozens of repos at
  exactly 31–32★ with identical description templates (`kwame-one/Krnl-executor`,
  `EQXai/Quasar-win`, `adrianlogane/Saber-v2`, `kevin-omini/Hydrogen-v3`,
  `akrichikov/Trigon-pc`, `AgenceGlanum/Pulse-v2`, `crangarita/Cipher-v3`,
  `AgenceGlanum/Codex-v3`, `prasanthalagesan/Oxygen`, `franemab/Aura-win`).
- "Free 2026 keyless" script-runner SEO pages: `windeconomicsouk/solara-executor`
  (~110★), `aayushraj5480-svg/quantum-roblox-core` (~70★),
  `winnerslugforge/fluxus-executor` (~82★), `diskengineerquest/aroid-executor` (~82★),
  `Circlesolyield/volatility-executor` (~82★),
  `Perspectivemubrace/trigon-executor-key` (~82★),
  `Nightsolinverter/roblox-hub-script` (~94★).
- "Hot-reload / profile executor" clones at 282★ / 74★ / 73★ with copy-paste
  descriptions: `lblackstarl/roblox-executor`, `NeutronDustPillage/Lunar-Roblox-Executor`,
  `NeutronDustPillage/Valex-Executor-Windows`, `CycloneSmith/lunar-roblox`.
- "Script hub + ESP + auto-farm" 49★ clones: `MematiReis/codex-executor-luau`,
  `herimperialgracepro/redz-hub-roblox-vetamar`, `abraham3052011-debug/piggy-script`,
  `Saimoninnit/jujutsu-infinite-script-hub`, etc.
- Per-game auto-farm pages: `iharsh01/anime-adventures-helper` (~163★),
  `Nandini-1999/grow-a-garden-script-roblox-tadaven` (~108★),
  `areabookkeeperview/grow-a-garden-auto-farm` (~94★),
  `DiameterGiraffe/anime-vanguard-auto-farm` (~94★), `razy2056-cpu/roblox-power-hub-prime`
  (~72★) — all "keyless … 2026" templates, all pushed within days.
  Rule of thumb reinforced: stars don't rescue a repo whose description is a
  keyword-stuffed sentence and whose commits are a single drop.

## 15. Sixth search pass (2026-12-30) — API dumps, local runtimes, dev-tooling chain

### API dumps / datamining (know the engine surface before writing a line)
- `MSayib/roblox-dev-skill` (~201★) — agent skill covering strict Luau, Roblox
  security and API conventions; drops into Claude Code / Codex as a skill file.
- `arivera1970/Roblox-Studio-Archive-Index` (~71★) — datamined archive index:
  API dumps, client tracker, FastFlags, plugin/luapackage metadata. Great for
  checking whether a property/flag exists before relying on it.
- `MaximumADHD/Roblox-API-Dump-Tool` (~59★) — view + diff the latest API dump files.
- `Dekkonot/rbx-api-dump` (~20★) — module for working with the API dump.
- `cxmeel/dump-parser` (~8★) — parses dump JSON (used by tooling above).

### Local runtimes / offline testing (test scripts without joining a game)
- `Xyraniz/Lumora` (~13★) — Luau runtime outside Studio, Roblox-shaped APIs +
  executor-compatible functions. Useful smoke-test harness before spawning Roblox.
- `pesde-pkg/pesde` (~143★) — Luau package manager (Roblox + Lune + standalone).
- `Anaminus/rbxmk` (~140★) — process Roblox files (rbxl/rbxl/xi) from the CLI.
- `lest-luau/lest` (~15★) — Luau testing toolchain (spec runner + assertions).
- `metamethods/typed` (~14★) — runtime type validation library for Luau.
- `gaymeowing/luauberries` (~37★) — grab-bag of Lune/Luau/Roblox libraries.
- `kumori-kuno/kAPI` (~2★) — minimal vanilla executor environment (for testing).
- `zriptic/roclicks-skills` (~41★) — Claude Code skills + meshlab toolkit for
  Roblox asset work (UI/VFX/stud builds via Lune).

### Combat / hitbox
- `RectangularObject/UniversalHBE` (~20★) — universal hitbox extender (the
  reference implementation the other 0★ copies clone).
- `2233qazwsx0/rspy` (~1★) — remote observer/tamper programmable API for executors.

### Executor RE write-ups
- `whatever3321/nexomia-leaked` (~7★) — static RE of Nexomia executor build 0.5.0:
  module decryption, Luau API map, injection notes.
- `ujjal-saha/velocity-reverse-eng` (~5★) — already listed pass 4; still the
  deepest Hyperion write-up found.

### Bait additions this pass
- More "executor 2026" single-drop repos (`sSirHurt/SirHurt-Ex-2026` 0★,
  `prizecrewma/Roblox-Executor---Roblox-Script-Executor-2026` 7★,
  `virrylesstx/Xeno-Executor` 1★ — note: impersonates the Xeno name, do not run).
- `susheelk7688-pixel/luau-pkg-forge` (~70★) and `tanantha444-collab/lune-egg-chase-deterministic-net`
  (~68★) — same keyword template as the pass-5 bait, unrelated to Luau tooling.

## 16. In-repo source grabber

`scripts/tools/srcgrab.luau` — decompile every client-reachable script to disk:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/scripts/tools/srcgrab.luau"))()
```

- Walks `ReplicatedStorage`, `ReplicatedFirst`, `StarterPlayer`, `StarterGui`,
  `StarterPack`, `Workspace`, `Lighting`, `ServerStorage`, `ServerScriptService`.
- For each `LuaSourceContainer`: `getscriptbytecode` then `decompile` (both
  `pcall`ed). Writes `rbxscripts_src_<PlaceId>/<path>.luau` + `index.txt`.
- No `decompile` in the executor? Falls back to a stub `.luau` + raw `.luac`
  per script so you still get the full script inventory and bytecode sizes.
- Report is copied to clipboard; console API `getgenv().srcgrab.run() / .report() / .files`.
- Run it right after `recon.luau` + `mapper.luau`: you get the game's client
  source to read alongside the live remote spy log.

## 17. Seventh search pass (2026-12-30) — curated lists, external cheats, GUI conversion

### Curated lists (the best index-of-indexes)
- `awesome-roblox/awesome-roblox` (~115★) — curated list of Roblox OSS (libraries,
  frameworks, plugins, tools). Read this before any search of your own.
- `dev-district/awesome-roblox-skills` (~97★) — directory of AI agent skills for
  Roblox dev (Studio, Luau, UI, VFX, Blender, animation).
- `gamedev-skills/awesome-gamedev-agent-skills` (~19.4k★) — 82 game-dev skills
  covering Roblox among Godot/Unity/Unreal; big umbrella list.
- `Coyenn/awesome-roblox-ts` (~47★) — roblox-ts package index.
- `YetAnotherClown/awesome-react-lua` (~31★) — React-Lua ecosystem.

### External (C++) cheat ecosystem
- `ff0l/Roblox-external` (~26★) — Windows overlay: silent aim, ESP, explorer,
  auto-updating offsets.
- `ff0l/roblox-external-guide` (~4★) — practical guide to building externals:
  architecture, offsets, LIVE channel, ESP, overlay. The guide is the valuable half.
- `nordlol/nord-external` (~12★) — universal external ESP, GLFW overlay.
- `kaisahur/ford-external` (~9★) — DirectComposition overlay, low-latency.
- `MmAllocateIndependentPages/roblox-external` (~4★) — GDI overlay base,
  auto-updating offsets.
- `dayoungthugger/roblox-external-base` (~3★) — DirectComposition overlay base.
- The pass-2 internal/offset repos (Roblox-Offsets-Website, Internal-Function-Atlas,
  offset-dumper) pair with any of these for offset sourcing.

### Executor source (historical, for RE study not use)
- `rakion99/IceMeme` (~57★) — C# exploit with Lua C API + simple UI (2021).
- `source-provider/cherry` (~16★) — "98% UNC" exploit source (2023).
- `source-provider/objective` (~6★), `source-provider/argon` (~6★) — same era.
- `MailmaskMe/RobloxExploitLibrary` (~1★) — helper lib for writing an executor.

### GUI / tooling quality-of-life
- `uniquadev/GuiToLuaConverter` (~28★) — Studio GUI to Luau code converter.
- `displaynameroblox/local-manager-library` (~1★) — executor-side file ops,
  HTTP downloads, HTML-to-GUI helpers.
- `Pa1ntex/Classic-Gui-SecretScript` (~13★) — 2022 classic GUI hub (reference).

### Bait / impersonation flags
- `horntanageradmire/xeno-free-hack` (~28★) — impersonates Xeno and is a
  "Xeno Cheat 2026 / External" single-drop page. Not the real executor, do not run.
- More per-game preset repos (`MeadowlarkLead/rivals-script` ~12★).

## 18. Saturation note

Seven passes have covered: remote spies, explorers, decompilers, obfuscators,
saveinstance, offsets/internal, external C++ bases, UI libs, pathfinding, UI
conversion, profiling, local runtimes, API dumps, FFlags, curated awesome lists.
After this point GitHub search returns overwhelmingly (a) copies of the same
bait clusters already documented, or (b) 0–2★ single-drop repos whose entire
value is duplicated by a higher-star repo in sections 1–17. New tooling effort
should go into using the tools in `scripts/tools/` on actual games
(recon → mapper → srcgrab → spy → template), not more repo hunting.
