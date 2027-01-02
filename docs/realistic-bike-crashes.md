# Realistic Bike Crashes — Money Recon + Stunt Cash Farm

Place 86643068378208 · GameId 10778887318 · currency = `Cash` (LocalPlayer attribute).

## Income sources (from game configs)

| Source | Payout | Notes |
|---|---|---|
| Ride trickle | `0.06/stud`, every 3s, min 6 speed, cap 160 speed | `Config.Stunts.Trickle`; ~7.5/s at 125 speed |
| Stunt combos (banked) | trick base × grade × combo mult | `Stunts` remote, `"bank"` |
| Quests (first-time + map) | 250–1500 each, mastery 5000 | server-tracked, claim gated |
| Weekly / daily board | 1000–2500 each | `QuestBoard` remote |
| Daily login | 1000 → 10000 (day 7) | `Rewards` remote `"daily"` |
| Playtime rewards | up to 20000 | `Config.Playtime.Enabled = false` — off |
| Races | 150–600 prize | `Config.Races.Enabled = false` — off |
| Police escape bounty | bounty-based | `escape` money category |
| Crash | speed-based | `crash` money category |
| Dealer resale | 50% of price | `Config.Dealer.Sell.Share = 0.5` |

Server limits (`Config.Stunts.Server`): `MaxCashPerMinute = 12000`, `MaxPerCombo = 15000`,
`MaxBanksPerSecond = 2`, `MaxItems = 250`, `MaxAge = 90`.

## What the server validates (live probes)

- Claim spam: `Quests:FireServer("claim", id)`, `QuestBoard:FireServer("claim", tab, id)`,
  `Rewards:FireServer("daily")`, `Playtime:FireServer("claim", "all")` — **all rejected**,
  zero cash delta. Server checks completion.
- `Stunts:FireServer("bank", {...})` is validated against sampled rider state:
  - `backflip:bad time` — timestamps must be near `workspace:GetServerTimeNow()`
  - `backflip:no air` — server must see the character off the ground
  - `backflip:not turned` — rotation must match the trick
  - `backflip:duplicate` — same trick can't repeat in one combo
  - body tricks share one slot (only one of cancan/heelclicker/superman/nacnac per combo)
- **The server trusts replicated character physics.** Forcing airtime (BodyVelocity)
  and writing `HumanoidRootPart.CFrame` rotation each RenderStepped satisfies
  `air` + `turned`, and the bank pays out.

## `scripts/realistic-bike-crashes/money_farm.luau`

Loop: lift with `BodyVelocity` → spin HRP one full rotation over 0.85s →
`Stunts:FireServer("bank", {seq, payout=0, items={backflip, whip, bigair, nohander}})`.

- Accepted combo pays ~800–880 per cycle (grade `S`).
- API: `getgenv().RBC_MONEY.status()` / `.set(false)` / `.toggle()` / `.unload()`.
- Small HUD panel top-left (paid, banks, last, cash, per-min).

### Live verification (Xeno v1.4.0)

```
first read after dispatch: banks=11 paid=7484 cash=20273 lastPayout=882
+25s:  banks=59 paid=37501 cash=51790   (~26 banks, ~+14400 cash / 25s)
rejected=1 over 59 banks
```

Registered in `Redirectory.lua` as `rbc_money` for place `86643068378208` / game `10778887318`.

## v3 — self-heal + circuit breaker (bug-hunt session)

The v2 farm died after one bad interaction and never recovered. Root cause and fixes:

- **Lifting the character HRP tore the rider off the bike.** Once `Bailed` is set
  (values seen: `cased`, `impact`, `tipover`, `landing`) the server silently stops
  accepting `Stunts` banks. v3 applies `BodyVelocity` + rotation to the **bike
  model's PrimaryPart (`Root`)** instead — rider stays `Seated`, `Bailed` stays nil.
- **Unbounded climb.** v2 lifted + ~200 studs per cycle; the bike ended up at
  y≈9,400 and stopped responding. v3 caps each hop and pushes the bike back down
  if it gains more than 45 studs over the cycle start.
- **Stuck bail states.** `BikeAction:FireServer("spawn", ownedBikeId)` re-mounts the
  rider and clears the `Bailed` attribute. v3 calls it automatically whenever
  `Bailed ~= nil` or the humanoid is not seated.
- **Server silence is permanent for that server session.** After repeated
  `no air` rejections the server stops replying to `Stunts` banks entirely (probed
  with empty items, seq+1, big seq, and a fresh 4-trick bank — all `NOTHING`).
  Only a rejoin/fresh server resets it. v3 counts 3 silent banks and disables
  itself (`silent`, `gaveUp`) instead of hammering the remote.

Live check (Xeno v1.4.0, place 86643068378208, same server session):
```
loaded cash=340753
no reply 1 / 2 / 3 -> server silent — stopping. Rejoin for a fresh server session.
status: enabled=false banks=0 paid=0 silent=3 gaveUp=true respawns=0
```
`respawns=0` confirms the bike-root lift never bailed the rider.

## Bug hunt — what the server validates (live probes, all no-effect)

| Probe | Result |
|---|---|
| `Dealer:FireServer("sell", id)` (owned / unowned / junk) | 0 delta from spawn point — likely proximity/UI gated (dealer `MinDist 8 / MaxDist 18`) |
| `Rewards:FireServer("testskip", "skipday" / "skipto7")` | 0 delta — tester check holds (only 2 tester IDs in `Config.Testers`) |
| `QuestBoard:FireServer("prize", "w"/"d", n)` | 0 delta — board completion checked |
| `Rewards:FireServer("daily")` | rejected, `Rewards` attribute unchanged |
| `Circuit:FireServer("lap", 0.05)` / `MXStadium:FireServer("lap", 0.05)` | 0 delta |
| `Boosters:FireServer("rocket", true, bikeModel)` | no pass bypass, no cash |
| `Shop:FireServer("test", "mx125")` | 0 delta |
| `BikeAction:FireServer("spawn", "oppressor")` (unowned) | bike model stays `BikeId=mx125` — ownership enforced |
| `BikeAction:FireServer("spawn", "mx125")` | **works**: mounts + clears `Bailed` |
| `BikeAction:FireServer("repair")` | no cash delta |
| `Playtime` claims (`Config.Playtime.Enabled = false`) | rejected |

Notes from the online scripts (ReefHub / ComboWick / robloxdatabase listings):
they advertise wheelie cash farms, "private floor above the map", auto-claim
daily/playtime rewards, police-constantly-wanted for the escape bonus, and
teleports. The public loaders are key-gated/obfuscated; the feature list is the
useful part — wheelie combo farming + police escape bounty are the two income
paths we haven't wired yet.

## Anti-AFK

Installed by `money_farm.luau` itself (`LocalPlayer.Idled` hook + 120 s mouse/key
pulse) and also by `Redirectory.lua`'s universal keepalive (anti-AFK +
auto-reconnect). Recorded as a standing rule in `README.md` and `.aider.md`.

## v5 — bottom-of-rotation bank + mid-air bail remount

Two changes on top of the rate-limited physics:

- **Bank fires at the bottom of the first rotation.** `spinBike` now takes an
  `onBottom(t0, tBottom)` callback and fires it the moment the bike reaches the
  half-turn (`(duration / turns) * 0.5`). The server samples the replicated pose
  at fire time; firing after `levelOut` let the pose unwind back to upright
  before the validate window closed. `air = tBottom - t0` in the payload.
- **Mid-air bail → immediate remount.** `spinBike` polls
  `LocalPlayer:GetAttribute("Bailed")` every 0.02 s. If it gets set while aloft
  the spin aborts, both `BodyAngularVelocity` and `BodyVelocity` are destroyed,
  and `liftAndSpin` returns `bailed = true` so `cycle()` calls `ensureMounted()`
  (respawn `BikeAction("spawn", owned)`) instead of finishing the descent with a
  broken rig. `driveVertical` is also guarded by a `Bailed` check before the spin
  starts.

Repo / Xeno autoexec / workspace cache all at md5
`8b4408d5c69e0853b3bb598c01e8e856`.

> Live verification for v5 is pending — the MCP bridge is up (`MCP Server
> Running`, one established socket, `RobloxPlayerBeta.exe` pid 27960 running)
> but no tool channel to it from this session. Re-run the farm with the client
> attached to confirm the bottom-bank payout and the bail-remount path.

## Flip theory test — CONFIRMED LIVE (fresh server `4267f158`, Xeno v1.4.0)

Question: do multiple flips and fast flips register more flips = more money?

Method: bike-root rig (rate-limited BodyVelocity lift +30, BodyAngularVelocity spin,
level out, soft descent), one `Stunts:FireServer("bank", ...)` per trial with a single
`backflip` item, `grade="Perfect"`, `payout=0`, seq incrementing 1..17.
Formula check: backflip base 130 × n × combo mult (1 + (n-1), capped ×10) × 1.5 Perfect.

| Trial | Claim n | Actual spin | Duration | Server reply |
|---|---|---|---|---|
| T1 | 1 | 1 turn | 0.80s | paid **195** |
| T2 | 2 | 2 turns | 1.20s | paid **780** |
| T3 | 2 | 2 turns | 0.50s | paid **780** |
| T4 | 4 | 4 turns | 0.80s | paid **3120** |
| S1 | 5 | 5 turns | 2.00s | paid **4875** |
| S2 | 5 | 5 turns | 0.70s (fast) | paid **3120** (= n=4 only) |
| S3 | 6 | **1 turn** | 0.80s | paid **195** (= n=1) |
| S4 | 4 | **1 turn** | 0.80s | paid **195** (= n=1) |
| S5 ×5 | 1 | 1 turn | 0.35s | 195 each, 5 separate banks |
| S6 | 10 | 10 turns | 2.50s | paid **15000** (per-combo cap) |
| S6 repeat 64s later | 10 | 10 turns | 2.50s | paid **13602** (bucket-limited < 15000) |

Findings:
- **Multiple flips in ONE combo = huge money.** Every registered flip scales the
  base value ×n AND adds +1 combo multiplier (max ×10). n=1 = $195, n=2 = $780,
  n=4 = $3,120, n=5 = $4,875, n=10 = $15,000 (per-combo cap).
- **Speed does NOT add flips.** Server measures actual rotation over `[t0,t1]` and
  silently uses the measured count (no `not turned` reject for overclaim — claim 6
  with 1 spin paid n=1). Spinning too fast loses turns: 5 turns in 0.7s registered
  as 4 ($3,120 vs $4,875 slow). ~2–4 rev/s is safe (10 turns/2.5s registered 10).
- **Claiming extra turns does nothing.** Payload n is clamped to measured rotation.
- **Separate rapid flips pay far less** than one multi-flip combo: 5 separate n=1
  banks = 5 × $195 = $975 vs one n=10 bank = $15,000.
- **Total income capped by the cash bucket** (12,000/min = 200/s): second n=10
  bank 64s after the first paid 13,602 instead of 15,000. Max sustained ≈ 720k/hr.

Bottom line for the theory: multiple flips per combo = yes, big multiplier; *doing
them really fast* = no, it only loses registered flips; per-combo cap 15k and bucket
12k/min mean max $/min is the bucket regardless.

### Follow-up: 20-spin fast test (same session)

| Trial | Claim n | Spin | Duration | Speed | Server reply |
|---|---|---|---|---|---|
| F1 | 20 | 20 turns | 1.0s | 20 rev/s | **paid 0**, `backflip:not turned` (bike solver blew up, 775 studs/s) |
| F2 | 20 | 20 turns | 2.0s | 10 rev/s | **paid 0**, `backflip:not turned` |
| F3 | 20 | 20 turns | 4.0s | 5 rev/s | **paid 15000**, 0 rejects (per-combo cap) |

Server rotation sampling (20 Hz) can't track >~5 rev/s — at 10+ rev/s the item is
rejected as `not turned` and pays nothing. 20 turns at 5 rev/s registers and still
pays only 15,000 (MaxPerCombo), same as n=10. Sweet spot = ~4-5 rev/s for n=10.

### Follow-up: slow 20-spin test

| Trial | Spin | Duration | Speed | Server reply |
|---|---|---|---|---|
| S20b | 20 turns | 5.0s | 4 rev/s | **paid 15000**, 0 rejects (cap) |
| (F3 earlier) | 20 turns | 4.0s | 5 rev/s | **paid 15000**, 0 rejects (cap) |
| S20 | 20 turns | 6.0s | 3.3 rev/s | **paid 0**, `backflip:no air` (too long an air window / bike settled) |

Slow 20 spins works and still pays only the 15,000 per-combo cap — identical to
10 spins. Below ~3 rev/s the long air window can fail `no air`; 4–5 rev/s is the
sweet spot and n=10 (2.0–2.5s) reaches the same 15,000 cap for half the time.

## v6 — optimal 10-flip combo auto-farm (live)

`scripts/realistic-bike-crashes/money_farm.luau` rebuilt around the tested sweet spot:
one slow 10-turn backflip per cycle at **4 rev/s** (2.5 s spin, `grade=Perfect`),
fired with the full spin window `[t0,t1]`, after a rate-limited +30 lift and soft
descent (same rig that produced zero bails over 30+ test banks).

- `State.turns = 10`, `secondsPerTurn = 0.25`. API `setTurns(1..10)`.
- seq continues from `getgenv().RBC_SEQ` (per-session, +1 per bank; matches the
  client's own sequential counter; avoids the silent server ignore seen with huge seeds).
- Auto-remount on `Bailed`/unseated, anti-AFK built in, HUD panel + `getgenv().RBC_MONEY` API.
- Redirectory: `rbc_money` no longer `default_disabled` (auto-runs on join).

Live verification (Xeno v1.4.0, job `4267f158`, seq seeded 22):
```
loaded v6 turns=10 cash=422094 seq=22
bank #1 n=10 paid=15000 (bucket full)   cash 437094
bank #2 n=10 paid=2099  (~10.5s later)  cash 439193
...
status: banks=5 paid=21402 bails=0 respawns=0 silent=0 seq=26 turns=10
```
Steady payout ≈ 2,100/bank per ~10.5s cycle = bucket limit 200/s = **12,000/min**
(~720k/hr); first bank after a bucket-fill window pays the full 15,000 cap.

## Money research — refill system, 5-star wanted, true ceiling

Source: live reads (Xeno v1.4.0, job `4267f158`) + decompiled client (`Scoring.cashOffer`,
`MoneyFeed`, `WantedHud`) + `Config.Stunts`, `Config.Police` on disk.

### The refill system (why $12,000/min is the hard ceiling)
`Config.Stunts.Server.MaxCashPerMinute = 12000` → the stunt cash bucket refills at
`12000/60 = 200/sec`. `MaxPerCombo = 15000` (bucket capacity, full from empty in 75 s).
`Scoring.cashOffer` formula: `offer = clamp(MaxPerCombo - max(0, fullAt - now) * 200, 0, 15000)`.
Player attribute `StuntFullAt` = server timestamp when the bucket hits 15,000 again.
Each accepted bank drains the bucket by its payout: observed `StuntFullAt` advance = `paid / 200`
exactly (paid 2187 → +10.935 s; paid 2137 → +10.685 s; paid 2013 → +10.065 s).
So any bank pays only what has refilled since the last one. Sustained max = **200/s = 12,000/min = 720,000/hr**,
no matter the cycle timing. A bank fired right after the bucket sat full 75 s pays the full **$15,000**
(per-combo cap) — same average rate, just front-loaded.
Live v7 telemetry confirmed: `bucketPct=12 readyIn=65.3`, steady banks `paid=2013..2220` every
~10.5-11 s ≈ 200/s.

### 5-star wanted: what it actually changes
`Config.Police` (live):
- Stars = `LocalPlayer:GetAttribute("Heat")` 0-5.
- `Rewards.CashMult = {1=1.1, 2=1.2, 3=1.3, 4=1.4, 5=1.5}` — HUD "Wanted Bonus x1.1..x1.5"
  (decompiled `WantedHud` reads this table; a banked Near Miss screenshot in the wiki shows `Wanted Bonus x1.1`).
- `Bounty.PerSec = {4, 8, 13, 19, 26}` → bounty grows while wanted, `Max = 25000`.
- `Bounty.StarBonus = {0, 150, 300, 500, 800}`, `RepairCut 20..60%`.
- `Chase.EvadeTime = {10,12,14,17,20}` s, `Chase.Units = 1..5` cars, `KeepUp.Max = 170..220`,
  `Tactics` block/ram at 4-5 stars, heli after 8 s.
- `Rewards.EscapeBase=120, EscapePerSec=4, EscapeMax=9000` (escape payout = 120 + 4/s, capped 9000,
  then wanted/2X/VIP multipliers). In real gameplay the wiki records escapes paying **$71 at 1 star, $141 at 5 stars**.
- `Rewards.CashMultSkip = {escape=true, crash=true, fine=true}`.

**Can we force 5 stars?** No. `Police` remote only exposes `("request", level)` (the P-key level picker),
and live `FireServer("request", 5)` changed nothing (`Heat/Bounty/Pursuit/Evade` stayed nil) because
`Config.Police.PlayerRequest = false` on this server. `request` is the only wanted-related client fire;
heat is only built server-side from the Watch system (speeding > 80+10 for 1 s, reports reaching 8 points,
seen by police). A 95 stud/s client-side ride for 14 s did not raise Heat either.

**Is 5-star worth chasing for money?** No for farming:
- Even if `CashMult 1.5×` applies to stunt payouts server-side, the bucket drain is measured in paid
  cash (`StuntFullAt` advance = paid/200), so a 1.5× would at best raise the trickle within the same
  12k/min ceiling unless the server exempts the multiplier from the bucket (unverifiable without Heat).
- The unique 5-star income is the escape payout — observed $141 at 5 stars, capped `EscapeMax 9000`
  but realistically 2-3 orders of magnitude under the stunt bucket. Not worth the crash/arrest risk
  (cops ram, heli, foot arrests) that stops the 200/s trickle.
- Buying the **2X Cash pass (299 RBX)** / **VIP (+20%, 399 RBX)** is the only real multiplier on the
  whole 12k/min stream if the pass multiplies payouts after the bucket (pass description: doubles every
  dollar from tricks, combos, riding and police escapes).

### Most efficient farm (v7)
`money_farm.luau` v7 = same tested 10-flip / 4 rev/s / Perfect / `n=10` cycle (no wasted time, banks
back-to-back at the exact 200/s bucket rate) plus refill telemetry in the panel + `status()`:
`bucketPct`, `bucketReadyIn`, `avgPayout`. Nothing can beat 200/s on the stunt path — the only way up
is a pass (2X/VIP) or an income source outside the bucket (small: ride trickle 0.06/stud capped 160
speed every 3 s ≈ 7.5/s, near misses, quests, daily).
Note: bucket continues refilling while off the farm, so re-entering after 75 s idle opens with a full
$15,000 bank.

## v8 — stuck-spin fix (watchdog + mover cleanup)

- Symptom: bike hovered at y≈33 spinning forever; cycles froze at 75 with duplicate `RBCLift` (x2) + `RBCSpin` movers leaked on the root.
- Cause: a cycle aborted/errored mid-flight leaving BodyMovers attached; next cycle stacked more movers on the root.
- Fix: `cleanupMovers()` strips `RBCLift`/`RBCSpin` at cycle start, on bail, on cycle error, and on unload; 2 HP watchdog thread detects no-cycle-progress > 25s and remounts. Also cleans movers if a cycle throws.
- Verified live: v8 banks normally (~2.1k avg, 10-flip), single mover on root, no leaks.
