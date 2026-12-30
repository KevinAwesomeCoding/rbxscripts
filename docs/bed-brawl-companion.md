# Bed Brawl companion

The keyless, self-contained `scripts/bed-brawl/bed_brawl.luau` runs only for
PlaceId `88731063470782` or GameId `10775003394`. `Redirectory.lua` loads it
automatically in that game after publication to the repository's `main`
branch. No other autoexec file is needed.

It displays local match phase, team, health, held item, nearby player summary,
and replicated bed state. Press **K** to hide or show the HUD, drag the title
to move it, and use **Markers** for optional local-only, occluded player
highlights. Settings persist when executor file APIs are available.
`getgenv().BedBrawl.unload()` removes the UI and connections.

The script reads replicated state and does not fire, invoke, or hook server
remotes. It has not been live-tested in the current session; its GUI and
game-state paths should be checked in Bed Brawl before relying on it.
