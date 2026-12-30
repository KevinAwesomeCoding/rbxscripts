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
