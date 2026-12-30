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
