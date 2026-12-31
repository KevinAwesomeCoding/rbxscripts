# Purgatory — Third-Party Script Research (inspiration only)

Researched 2026-12-31 against the live target for this repo:

| Identity | Value |
|---|---|
| Lobby place | `111510466699934` (`[4TH BOSS] PURGATORY` / `PURGATORY`) |
| In-game place | `71184132329621` (`PURGATORY [In-Game]`) |
| Universe / GameId | `7612376466` |

Scope: find scripts written for **this** game, confirm their identity against the
place IDs above, and extract reusable patterns. Nothing here is copied into our
own scripts. The live build's remotes (`ReplicatedStorage.SRE` / `SRF`, see
`docs/purgatory-live-recon.md`) do not match the remote folder used by the
accessible scripts below (`ReplicatedStorage.OnServerEvents`), so every remote
shape here is a **lead to validate with a read-only spy first**, not a fact.

## Sources checked

| Source | Result |
|---|---|
| ScriptBlox API (`/api/script/search?q=purgatory`) | 9 results, **5 tagged `gameId: 111510466699934`** (plus one `gameId: 0` "Purgatory beta" that turned out to be Discord ad text, and unrelated games) |
| rscripts.net (`/game/purgatory`) | **4 scripts**, all pages embed `placeId: 111510466699934` |
| ScriptRB (`/script/purgatory-3544`) | 1 script, features `Kill Aura, Godmode, Destroy Barries`, listed 2025-12-05 (same loader as one rscripts entry) |
| ArceusX (`/purgatory-script/`) | Article only; no Purgatory script/loader URL in the page (extracted URLs were for other games) |
| rbxscript.com Purgatory post | Cloudflare 403; not retrieved |
| robscript.com Purgatory page | Extracted loaders were dead (404/503) or a generic RobScript hub loader with no Purgatory identity |
| YouTube results ("PURGATORY SCRIPT \| Killaura") | Not transcribed; no verified loader URLs |

## Scripts found (identity confirmed)

| Title | Where | Date | Loader / raw target | Status |
|---|---|---|---|---|
| Auto Attack OP script | ScriptBlox `4TH-BOSS-PURGATORY-Auto-Attack-OP-script-242962` | 2026-07-13 | `pastebin.com/raw/bqKfJ4gi` | **Retrieved** (Rayfield GUI, code below) |
| Custom multiple | ScriptBlox `PURGATORY-Custom-multiple-94783` | 2026-01-29 | inline source in raw | **Retrieved** (calls `OnServerEvents.ChangeMods` N×2 times) |
| Aura of killing | ScriptBlox `PURGATORY-Aura-of-killing-93932` | 2026-01-27 | `raw.githubusercontent.com/NMCJSSB2/purgatory/.../杀戮光环` | **Retrieved** (GitHub repo with 7 scripts) |
| 3RD BOSS Kill Aura, Inf health and more | ScriptBlox `PURGATORY-3RD-BOSS-Kill-Aura-Inf-health-and-more-55388` | 2026-01-06 | `protected-roblox-scripts.onrender.com/279ab5d3...` | **Dead** — author description says "script no longer worked website down"; host now returns "Service Suspended" |
| Purgatory BETA Keyless GodMode Killaura Any Upgrade | ScriptBlox `PURGATORY-BETA-Keyless-GodMode-Killaura-Any-Upgrade-52268` | 2025-09-09 | `raw.githubusercontent.com/Pancakq/Public-Scripts/.../Purgatory` | **Dead** — repo/file 404 |
| Auto Parry for pc | rscripts `auto-parry-for-pc-SHOF` | 2026-01-10 | `That1L35/Scripts/.../Purg-Parry.lua` → `protected-roblox-scripts.onrender.com/92c1ebab...` | Loader retrieved; **payload host suspended** |
| Devourer Hub \| Kill Aura, Godmode, Destroy Barries | rscripts `devourer-hub-or-kill-aura-godmode-destroy-barries-dvOH` (also ScriptRB) | 2025-12-04 | `devourer-one.vercel.app/loader.lua` | Loader retrieved: **gates on `PlaceId == 71184132329621`**, then `api.junkie-development.de/.../06245a01.../download`; payload behind Cloudflare "Checking your browser" (headless + headed Chrome both blocked) |
| Keyless Killaura get all badges | rscripts `keyless-killaura-get-all-badges-FYgh` | 2026-01-04 | `That1L35/Scripts/main/Loader` → GameList → `That1L35/Scripts/main/Purgatory.lua` | Loader retrieved: gates both Purgatory place IDs via `GameList`; `Purgatory.lua` points to the suspended `protected-roblox-scripts.onrender.com/279ab5d3...` |
| Kill aura, Godmode and more! (Pig Hub) | rscripts `kill-aura-godmode-and-more-m97N` | 2026-02-21 | `pighubthebest.vercel.app/loader.lua` | Loader retrieved (78 KB, heavily obfuscated — **not** deobfuscated or executed) |

## Reusable patterns from the accessible source

### 1. Combat remote shape (legacy `OnServerEvents.CombatServer`)

From the Pastebin Auto Attack script (Slams every `workspace.Enemies` child):

```lua
local args = {
    { enemy },                              -- target (wrapped in a table for Slam)
    "Slam",
    { rootPos = enemyRoot.Position, riposte = false, cyclone = false },
}
ReplicatedStorage.OnServerEvents.CombatServer:FireServer(unpack(args))
```

From NMCJSSB2 `杀戮光环` / `杀意` / `反弹` / `链接` (Melee on enemy `HumanoidRootPart`):

```lua
local args = {
    npc.HumanoidRootPart,
    "Melee",
    { dismantle = true, riposte = true, backstab = true },
}
ReplicatedStorage.OnServerEvents.CombatServer:FireServer(unpack(args))
```

Takeaways for us (to verify, not to fire blindly):
- `CombatServer` takes `(target, attackType, modifiersTable)`.
- Observed attack types: `"Melee"`, `"Slam"`.
- Observed modifier keys: `dismantle`, `riposte`, `backstab`, `rootPos`, `cyclone`.
- `rootPos` is a `Vector3` in the Slam call; `Melee` passes a `HumanoidRootPart` instance directly.
- Live game has `SRE.CombatServer` (not `OnServerEvents`), and `workspace.Enemies` is present but
  `ReplicatedStorage.Enemies` is split into `Tier1`, `Tier2`, `Boss`. Enemy iteration must be
  re-checked live rather than copying `workspace.Enemies:GetChildren()`.

### 2. `PlrDamaged` was used as a heal/sustain channel (exploit — do not reuse)

NMCJSSB2 `凝血` and `坚韧` call `OnServerEvents.PlrDamaged:FireServer(-damage/2)` and
`PlrDamaged:FireServer(-1)` every 5 s. This is a negative-value heal exploit on the
player-damage remote. We do **not** reproduce it: our Purgatory work stays read-only and
owner-safe. It is useful only as a warning that `SRE.PlrDamaged` accepts a number argument.

### 3. `ChangeMods` used as a lobby/modifier spam remote (legacy)

NMCJSSB2 `Custom multiple` calls `ReplicatedStorage.OnServerEvents.ChangeMods:FireServer(tostring(i))`
`count*2` times. Live lobby inventory (from earlier recon) has `ChangeMode`, not `ChangeMods`;
treat as outdated.

### 4. Lobby-side feature list worth exploring owner-safely

The rscripts description for "Keyless Killaura get all badges" names lobby features:
- Get all Badges
- Custom badge title
- Equip effect, swords and animation
- In-game: Kill Aura, Inf health, Get upgrade, more

The code behind it is dead, but the feature list is a strong hint about what the lobby
offers. Live `SRE` contains `InGameBadgeByClient`, `UpgradeSelected`, `UpgradeBlocked`, and the
lobby has `Lobby*` remotes — good candidates for read-only observation and for an
owner-safe companion feature if/when validated.

`Destroy Barries` (Devourer Hub / ScriptRB) lines up with the live `workspace.ClientBarriers`
folder; likely a client-side hide/destroy of barrier parts. Pure visual manipulation, but
not implemented until validated.

### 5. Gating convention

Both place-gated loaders use the same pattern we already enforce:
`if game.PlaceId == 71184132329621 then ...` (Devourer) or a `GameList[game.PlaceId]` map
covering both `111510466699934` (lobby) and `71184132329621` (in-game) (That1L35). Our
scripts additionally gate on `GameId == 7612376466`, so they fire in both places.

### 6. What is notably absent

None of the retrieved scripts include anti-AFK / idle keepalive. Our
`scripts/purgatory/anti_afk.luau` remains original and is registered in `Redirectory.lua`.

## Access notes / dead ends

- `protected-roblox-scripts.onrender.com` is suspended (both `279ab5d3...` and `92c1ebab...`
  hashes). Several ScriptBlox/rscripts/That1L35 entries all funnel into it, so they are all
  dead at the source.
- `api.junkie-development.de` (the live Purgatory payload for `devourer-one.vercel.app`)
  returns a Cloudflare managed challenge to non-browser clients and to Playwright
  (headless and headed). Not bypassed.
- The Pig Hub loader is 78 KB of obfuscated Lua with no cleartext place ID or URL; not run.
- ScriptBlox search matched one unrelated free script and one "Purgatory beta" that was
  only Discord invite text; both ignored.
- Web search result pages for rbxscript.com are Cloudflare-blocked; only its search snippet
  ("Infinite Kill Aura, Range Kill Aura, Auto Heal", 2025-09-20) is recorded.

## Recommended next validation (read-only)

1. When the Roblox MCP client is attached again, check whether
   `ReplicatedStorage.OnServerEvents` still exists alongside `SRE`/`SRF`. If not, the
   legacy scripts are confirmed outdated.
2. Watch `SRE.CombatServer` and `SRE.ParryServer` firing during normal manual play (no
   auto-fire) to capture the current argument shape and compare with the legacy
   `(target, "Melee"/"Slam", modifiers)` shape.
3. Check `SRE.PlrDamaged` argument direction from normal incoming damage before treating
   it as a read-only signal.
4. Explore lobby badge/equip remotes (`InGameBadgeByClient`, `Lobby*`) for an owner-safe
   companion feature (badge/banner preview, loadout info) that does not fire combat remotes.

## Local evidence paths (temp, not committed)

- `C:\Users\Kevin\AppData\Local\Temp\opencode\purgatory-research\scriptblox_api.json`
- `...\sb_raw\*.lua` (five ScriptBlox Purgatory raw scripts + beta ad text)
- `...\nmcjssb2_repo\` (git clone of `NMCJSSB2/purgatory`, commit `75cd06f`, 2025-12-19)
- `...\more\that1l35_gamelist.lua`, `...\more\that1l35_purgatory.lua`, `...\more\that1l35_purg_parry.lua`, `...\more\that1l35_loader.lua`
- `...\more\pighub_loader.lua` (obfuscated, not executed)
- `...\devourer_loader.lua`, `...\junkie_purgatory_0624.lua` (Cloudflare challenge HTML)
- `...\rscripts_pages\*.html` (four rscripts Purgatory pages with `placeId: 111510466699934`)
- `...\scriptrb.html` (ScriptRB page, loader + feature text)
