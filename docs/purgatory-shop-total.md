# Purgatory — Cost to Buy Everything (live recon, 2027-01-01)

Source of truth: `ReplicatedStorage.SharedModules.Tables.LobbyEconomyConfig.Prices`,
`LobbyPointPacks`, `LobbyProducts`, `Mastery`, `UpgradesAndContracts`, and live UI
`OwnedAmount` labels in the lobby (`PlaceId 111510466699934`, Xeno v1.4.0).

Balance checked live: `Points = 2,245,056` (attribute read in lobby).

## Flat Points prices (LobbyEconomyConfig.Prices)

| Category | Price each |
|---|---|
| Sword | 12,500 |
| Effect | 25,000 |
| Emote | 20,000 |
| Animation | 75,000 |
| Contract | 40,000 |

## What's left to buy (live ownership)

| Category | Owned | Total | Left | Cost left |
|---|---|---|---|---|
| Swords (Weapons) | 2 | 100 | 98 | 1,225,000 |
| Effects | 0 | 49 | 49 | 1,225,000 |
| Animations | 1 | 10 | 9 | 675,000 |
| Emotes | 0 | 54 | 54 | 1,080,000 |
| Contracts | 1 (Greatsword) | 13 | 12 | 480,000 |
| Soul Mastery nodes | 0 | all ranks | 13 ranks | 480,000 |
| **Total** | | | | **5,165,000** |

Full from-scratch total (nothing owned): **5,305,000** Points.

### Soul Mastery breakdown (480,000 total)

- Preparation (Starter Upgrade) — 6 ranks: 5,000 + 10,000 + 15,000 + 20,000 + 30,000 + 40,000 = 120,000
- Expansion (+1 Upgrade choice) — 30,000
- Exclusion (Block one upgrade) — 30,000
- Recovery (+1 HP/wave) — 5 ranks: 2k+7k+12k+17k+22k = 60,000
- Fortune (+2.5% Points) — 60,000
- Resilience (+10 max HP) — 60,000
- Strength (+1 damage) — 60,000
- Swiftness (+0.25 speed) — 60,000

### Contracts (40,000 each, 13 total)

Glass Cannon, Vampire, Speedster, Turtle, Lag, Recoil, Giant, Dwarf,
Spearhead, Insanity, Greatsword (owned), Dagger, Black Flash.
Additional gating: contracts unlock after defeating bosses in a chosen order,
so the 12 remaining may not all be purchasable the moment you have the points.

## Gap to close

`5,165,000 − 2,245,056 = 2,919,944` Points short right now.

At x2 multiplier (Hell + Corruption, Gauntlet/Classic auto-farm), that's
roughly 1.46M base-score worth of runs; with `autofarm` + `autoClaim` running
plus daily/playtime rewards (up to 18,000/day in claims) it's a grind either way.

## Robux side (cash shop — not purchasable with Points)

Supporters:

- VIP — 399 RBX (2x points, VIP tag, custom hit/kill SFX)
- Patron — 5,000 RBX (includes 3,000,000 Points, product 3719495801)
- LegacyVip gamepass exists in `LobbyProducts` (1433491778) — legacy/owned-only

Points packs (`LobbyPointPacks`, 9 packs — one of each = **7,747 RBX**):

| Points | Price |
|---|---|
| 2,500 | 19 RBX |
| 5,000 | 35 RBX |
| 10,000 | 59 RBX |
| 50,000 | 199 RBX |
| 100,000 | 349 RBX |
| 200,000 | 599 RBX |
| 500,000 | 1,199 RBX |
| 1,000,000 | 1,999 RBX |
| 2,000,000 | 3,299 RBX |

Merch (`Shop → Merch`, 120 RBX total for all 6):

| Item | Price |
|---|---|
| Giant Thumbs Up | 5 RBX |
| Angry Giant | 5 RBX |
| Arch Gojo | 5 RBX |
| Smart People | 5 RBX |
| Sandwich | 5 RBX |
| Floating Archmage | 95 RBX |

All-Robux total (VIP + Patron + one of every pack + every merch item):
**13,266 RBX**. (Excluding the LegacyVip gamepass.)

## Notes

- Effects count is 49, not 50: `Empty` is the default/free slot and excluded from the shop grid.
- Animations are 10 total; 1 already owned.
- Weapon/Effect/Emote/Animation purchase remotes: `SRE.UpdSwordsServer`,
  `SRE.UpdEffectsServer`, `SRE.BuyEmoteServer`, `SRE.UpdAnimsServer`;
  Soul Mastery: `SRE.UpgradeNodesServer`; Contracts: `SRE.ContractsServer`.
- `SRE.Upd*` / `UpgradeNodesServer` are the only thing standing between the
  panel's balance readout and a self-buy loop if we ever want one.
