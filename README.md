# YUNG's Better Nether Fortresses — Horizon port

A **content-only** `.hmod` port of YUNG's Better Nether Fortresses
(1.21.1-NeoForge-3.1.5, mod id `betterfortresses`) to Minecraft Java 26.3 on
Horizon, at pin `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`.

**Class + tier:** `content` / `data` — the mod is worldgen data (one structure,
one structure set, 15 template pools, 169 structure templates, 9 loot tables)
and the port carries it; no native module, no Rust, no hooks.

## What it implements

- `betterfortresses:fortress`, a Nether fortress of a keep, halls, bridges and
  blaze towers, assembled by the pin's YUNG's-API jigsaw (`yungsapi:yung_jigsaw`)
  with its own terrain kernel.
- Its structure set (spacing 30 / separation 20, a 10-chunk exclusion zone around
  vanilla's nether complexes) so it generates in the Nether next to vanilla's
  fortresses.
- 167 of the jar's 169 templates, the nine chest loot tables and the three lang
  files.

## What it does not (see `notes.md`, "Gaps")

- Four Java structure processors: lava pools (`liquid_block_processor`), item
  frames, red sandstone stairs and bridge arches. Pillars, stair pillars and
  the nether wart thinning are carried as the pin's data processors.
- Vanilla fortresses stay (the mod's mixin that turns them off has no data form
  at this pin).
- The mod structure's `spawn_overrides` are carried in the pin's `count` shape
  and the spawner's prepared root carries them. The blaze entry's 2-3 group was
  sampled in the default leg with 0 in the `NO_SPAWNS` leg. The wither entry
  (count 5, clipped to the pin's cluster cap 4) is sampled at both sites with
  the same split signature as magma and read through `wither_differential`:
  `blocked(no-wither-group-at-mod-site)` - the vanilla-fortress control reached a
  verified group of 4 while the mod fortress reached 3 (run 50930115224). The
  magma entry is `blocked(no-magma-group-at-mod-site)`: the in-piece chamber is
  now proven (a test-only `location_check` predicate - the pin's own
  `getStructureWithPieceAt` read - answered 107 of 500 probed cells in a piece in
  run 50930115224), and the carve probes **every y** of each candidate floor's
  three-block air space: only the cells that answered in-piece at that exact y
  are carved, the floor goes under the lowest answered level of each column, and
  the run prints the in-piece cell count per level (see `notes.md`). The vanilla
  control still samples groups of 4 while the mod site peaks at 2.
- YUNG's element `condition`s and `modifiers` are not run.
- The structure's `size` is capped at the pin's bound (20 instead of 46), so the
  fortress is shallower than the mod's.

## Licence

**LGPL-3.0-only**, the same licence as the mod, with the complete corresponding
source in this repository (`content/`, `tools/`, `notes.md`). See `LICENSE`,
`COPYING` and `LICENSE-NOTICE.md`; the notices are also inside the `.hmod`.
Local-only until the maintainer approves publishing.

## Build, check and verify

The package ladder and the in-game legs run on the hosted pipeline
(`test/github-actions-betterfortresses`, `gh-slice.sh`); no local toolchain is
used. The static checks are plain Python:

```sh
python3 tools/verify_content.py        # static fidelity against the jar + the 26.3 tables
python3 tools/apply_patches.py --dry-run  # every hand patch is idempotent
# hosted (Tier G):
bash ports/tools/gh-slice.sh prepare betterfortresses
bash ports/tools/gh-slice.sh dispatch betterfortresses
bash ports/tools/gh-slice.sh mirror betterfortresses <run-id>
```

The harness legs themselves are `tools/e2e.sh` (default), `SELFTEST=1` (must
fail), `NO_RECIPE=1`, `NO_CONTENT=1`, `NO_SPAWNS=1` (no magma, blaze or wither
group without the carried table) and `NO_STAIRS=1`/`NO_WART=1`/`NO_PILLARS=1`
(each must fail). Each leg first runs `tools/test_groups.sh`, the unit fixtures
of the spawn-group signature in `tools/groups.sh`; mobs are purged through
Peaceful (never killed, so a dead cube's split children cannot read as a group),
and the default leg captures two screenshots into `SHOT_DIR` (the mod-site spawn
chamber and the vanilla-fortress control chamber).

Artifact: `betterfortresses.hmod` (port root), version 0.2.4, 408,658 B, SHA-256
`07b7a924ca6b57aecde9cf849366aa377ad6f56c9613e62b46ef4b4434bfaa3f`, 204 entries
(the hosted ladder built it twice byte-identically - raw `b242cdf7…` - and
`gh-slice.sh mirror` deployed it; the notices are inside).
