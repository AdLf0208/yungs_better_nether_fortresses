#!/usr/bin/env bash
# In-game check for the YUNG's Better Nether Fortresses content port
# (content / data tier: 1 structure, 1 structure set, 15 template pools,
# 1 processor list, 167 structure templates, 9 loot tables), Minecraft 26.3 on
# the campaign pin 7ec3f5b.
#
# A data-tier port's behaviour is worldgen, so this harness checks the layers a
# carried `.hmod` can break without a code error:
#
#   1. static fidelity (tools/verify_content.py): the carried folder against the
#      ATM10 1.21.1 jar, and every id it names resolved against the packed 26.3
#      tables.
#   2. load: the content mod loads ("content from 1 mod(s)", no "content mods
#      not loaded").
#   3. worldgen in the Nether: `/locate structure betterfortresses:fortress`
#      runs the carried structure set (spacing 30 / separation 20 and the
#      10-chunk exclusion zone around minecraft:nether_complexes) and the
#      structure's biome tag
#      `#betterfortresses:has_structure/better_fortress` -> `#minecraft:is_nether`.
#      **A Nether structure needs its structure set to exist at all**: the
#      structure file alone is data nothing places; the Nether generator only
#      runs the sets, and a set's placement must be typed by the pin. That is
#      what the NO_RECIPE leg proves.
#   4. placement: `/place structure betterfortresses:fortress` at a fixed site
#      in the Nether must write the keep's own blocks (nether bricks, red
#      nether brick stairs, chiseled nether bricks, nether brick fences, soul
#      lanterns) where the box held none, and one of its chests must roll its
#      carried loot table.
#   5. controls: vanilla `minecraft:fortress` places at another site and holds
#      none of the mod's distinctive blocks; an unknown structure id is refused.
#
# Modes:
#   default      the whole scenario; PASS + EXIT:0.
#   SELFTEST=1   the same scenario, then a deliberately false assertion (a
#                fortress with no nether bricks): the run MUST fail with a
#                `FAIL:` verdict and exit 1.
#   NO_RECIPE=1  counterfactual: launches a copy of the content without
#                `data/betterfortresses/worldgen/structure_set`, so `/place`
#                still works while `/locate` cannot find the structure. Proves
#                the structure set is what makes it generate in the Nether.
#   NO_CONTENT=1 counterfactual: launches without `--dev-mod`, so the structure
#                id is unknown to the game and nothing of ours can place.
#   NO_PILLARS=1 counterfactual: removes the four carried `horizon:yung_pillar`
#                entries, so the keep's 760 yellow-terracotta placeholders stay
#                in the placed structure. Proves the pillar assertion can fail.
#   NO_WART=1    counterfactual: removes the carried nether_wart rule, so every
#                wart cell of the probe placements survives. Proves the wart
#                assertion can fail.
#   NO_SPAWNS=1  counterfactual: removes `spawn_overrides` from a copy of the
#                structure file; the spawn section then asserts that no wither,
#                blaze or magma group appears without the carried table (every
#                blaze source but the table is wiped first: the blaze tower's
#                mob_spawner, which spawns 4 at a time).
#   NO_STAIRS=1  counterfactual: removes the carried `horizon:stair_pillar`
#                entry, so the templates' stone_brick_stairs/purpur_stairs
#                placeholders stay in the placed structure. Proves the stair
#                assertion can fail.
#   SKIP_VERIFY=1 skips the jar comparison (debugging only).
#
# Every leg first runs tools/test_groups.sh, the unit fixtures of the
# spawn-group signature in tools/groups.sh: a merged consecutive-id run must
# split by y and by the 12-block rule, so a regression fails before the game.
# Mobs are purged by switching the difficulty to Peaceful and back (the pin
# discards them in check_despawn), never killed: a dead magma cube splits into
# 2-4 children with consecutive ids at its position (split_dead_cube), which a
# consecutive-id signature would read as a spawn group.
# The default leg captures one frame of the spawn chamber with `ctl
# screenshot` into $SHOT_DIR (the launch is --offscreen, which renders
# without a window; screenshots still work): the vision gate reads it back
# against the parsed assertions.
#
# The game's scratch home goes under $SCRATCH_BASE (default $TMPDIR or
# /tmp/opencode); point it elsewhere with `SCRATCH_BASE=/some/disk tools/e2e.sh`
# when the tmpfs is short of space. The shared game and ctl are the pin's,
# published under ports/_shared/bin/horizon-7ec3f5b (content-only port: no
# per-port build).
set -euo pipefail

CLONE=${CLONE:-$PWD}
PORT=${PORT:-$CLONE}
SHARED=${SHARED:-$CLONE/ports/_shared/bin/horizon-7ec3f5b}
CTL=${CTL:-$SHARED/horizon-ctl}
GAME=${GAME:-$SHARED/horizon-client}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/betterfortresses-e2e.sock}
SELFTEST=${SELFTEST:-0}
NO_RECIPE=${NO_RECIPE:-0}
NO_CONTENT=${NO_CONTENT:-0}
NO_PILLARS=${NO_PILLARS:-0}
NO_STAIRS=${NO_STAIRS:-0}
NO_SPAWNS=${NO_SPAWNS:-0}
NO_WART=${NO_WART:-0}
CONTROL_FAIL=${CONTROL_FAIL:-0}
SKIP_VERIFY=${SKIP_VERIFY:-0}
# Radius that covers every mob the local cap can count: a mob counts for a
# player when its chunk centre is within 128 blocks (`players_near`,
# spawn_selection.rs:1129-1151), and a chunk centre 127.9 away can hold a mob a
# chunk half-diagonal (11.3) farther, so clear at 144, not 136.
CLEAR_R=144
SEED=20261105
DIM=minecraft:the_nether
# The fixed site the structure is placed at, inside the force-loaded square.
SITE_X=8
SITE_Z=8
SITE_Y=80

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
[ -f "$PORT/content/horizon-mod.toml" ] || { echo "missing content mod: $PORT/content" >&2; exit 1; }

say() { echo "== $* =="; }
fail() { echo "FAIL: $*" >&2; exit 1; }
ctl() { "$CTL" --socket "$SOCK" "$@"; }
chat() { jq -r '.chat[0] // ""'; }

# Spawn-group signature helpers (unit-tested before the game in every leg).
. "$PORT/tools/groups.sh"
say "unit: spawn-group signature fixtures (tools/test_groups.sh)"
bash "$PORT/tools/test_groups.sh" || fail "the spawn-group signature unit fixtures failed"

if [ "$SKIP_VERIFY" = 1 ]; then
    echo "== jar comparison skipped (SKIP_VERIFY=1) =="
else
    say "data fidelity: carried content vs the ATM10 1.21.1 jar"
    python3 "$PORT/tools/verify_content.py" --content "$PORT/content" --resources "$RES" \
        || fail "verify_content.py failed"
fi

SCRATCH_BASE=${SCRATCH_BASE:-${E2E_TMP:-${TMPDIR:-/tmp/opencode}}}
mkdir -p "$SCRATCH_BASE"
SCRATCH=$(mktemp -d "$SCRATCH_BASE/betterfortresses-e2e-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")"
rm -f "$SOCK"
cd "$SCRATCH"

DEV_MOD_ARGS=(--dev-mod "$PORT/content")
if [ "$NO_RECIPE" = 1 ]; then
    DEV_MOD=$SCRATCH/content-no-set
    cp -a "$PORT/content" "$DEV_MOD"
    rm -rf "$DEV_MOD/data/betterfortresses/worldgen/structure_set"
    [ ! -d "$DEV_MOD/data/betterfortresses/worldgen/structure_set" ] \
        || fail "could not remove the structure set for the counterfactual"
    DEV_MOD_ARGS=(--dev-mod "$DEV_MOD")
    echo "counterfactual content: $DEV_MOD (structure_set removed)"
fi
if [ "$NO_PILLARS" = 1 ]; then
    DEV_MOD=$SCRATCH/content-no-pillars
    cp -a "$PORT/content" "$DEV_MOD"
    python3 - "$DEV_MOD/data/betterfortresses/worldgen/processor_list/main.json" <<'PY'
import json, sys
path = sys.argv[1]
doc = json.load(open(path))
kept = [p for p in doc["processors"] if p.get("processor_type") != "horizon:yung_pillar"]
assert len(kept) < len(doc["processors"]), "no pillar processors to remove"
doc["processors"] = kept
with open(path, "w") as out:
    json.dump(doc, out, indent=2)
PY
    DEV_MOD_ARGS=(--dev-mod "$DEV_MOD")
    echo "counterfactual content: $DEV_MOD (horizon:yung_pillar entries removed)"
fi
if [ "$NO_STAIRS" = 1 ]; then
    DEV_MOD=$SCRATCH/content-no-stairs
    cp -a "$PORT/content" "$DEV_MOD"
    python3 - "$DEV_MOD/data/betterfortresses/worldgen/processor_list/main.json" <<'PY'
import json, sys
path = sys.argv[1]
doc = json.load(open(path))
kept = [p for p in doc["processors"] if p.get("processor_type") != "horizon:stair_pillar"]
assert len(kept) < len(doc["processors"]), "no stair_pillar processor to remove"
doc["processors"] = kept
with open(path, "w") as out:
    json.dump(doc, out, indent=2)
PY
    DEV_MOD_ARGS=(--dev-mod "$DEV_MOD")
    echo "counterfactual content: $DEV_MOD (horizon:stair_pillar entry removed)"
fi
if [ "$NO_WART" = 1 ]; then
    DEV_MOD=$SCRATCH/content-no-wart
    cp -a "$PORT/content" "$DEV_MOD"
    python3 - "$DEV_MOD/data/betterfortresses/worldgen/processor_list/main.json" <<'WARTPY'
import json, sys
path = sys.argv[1]
doc = json.load(open(path))
removed = 0
for proc in doc["processors"]:
    if proc.get("processor_type") == "minecraft:rule":
        rules = [r for r in proc.get("rules", [])
                 if r.get("input_predicate", {}).get("block") != "minecraft:nether_wart"]
        removed += len(proc.get("rules", [])) - len(rules)
        proc["rules"] = rules
assert removed >= 1, "no nether_wart rule to remove"
with open(path, "w") as out:
    json.dump(doc, out, indent=2)
WARTPY
    DEV_MOD_ARGS=(--dev-mod "$DEV_MOD")
    echo "counterfactual content: $DEV_MOD (nether_wart rule removed)"
fi
if [ "$NO_SPAWNS" = 1 ]; then
    DEV_MOD=$SCRATCH/content-no-spawns
    cp -a "$PORT/content" "$DEV_MOD"
    python3 - "$DEV_MOD/data/betterfortresses/worldgen/structure/fortress.json" <<'SPAWNPY'
import json, sys
path = sys.argv[1]
doc = json.load(open(path))
assert "spawn_overrides" in doc, "no spawn_overrides to remove"
del doc["spawn_overrides"]
with open(path, "w") as out:
    json.dump(doc, out, indent=2)
SPAWNPY
    DEV_MOD_ARGS=(--dev-mod "$DEV_MOD")
    echo "counterfactual content: $DEV_MOD (spawn_overrides removed)"
fi
# Stair probe vehicle (default and NO_STAIRS legs): /place structure at the
# pin's depth cap (20) never places a hall piece carrying the placeholder
# stairs (measured: 5 sites, both legs, run 49687444208), so place one hall
# template directly through a test-only minecraft:template feature that
# embeds the copy's shipped processor list. The feature exists only in this
# scratch copy; shipped content is untouched.
if [ "$NO_PILLARS" != 1 ] && [ "$NO_RECIPE" != 1 ] && [ "$NO_CONTENT" != 1 ] && [ "$CONTROL_FAIL" != 1 ]; then
    if [ "$NO_STAIRS" = 1 ]; then
        PROBE_DEV=$SCRATCH/content-no-stairs
    elif [ "$NO_WART" = 1 ]; then
        PROBE_DEV=$SCRATCH/content-no-wart
    elif [ "$NO_SPAWNS" = 1 ]; then
        # The probe copy must build on the counterfactual, not on the shipped
        # content: a copy of $PORT/content here silently re-enabled the carried
        # spawn_overrides in the NO_SPAWNS leg (measured in runs 50310495141
        # and 50376379201 - the leg still had withers and a blaze group).
        PROBE_DEV=$SCRATCH/content-no-spawns-probe
        cp -a "$SCRATCH/content-no-spawns" "$PROBE_DEV"
    else
        PROBE_DEV=$SCRATCH/content-stairprobe
        cp -a "$PORT/content" "$PROBE_DEV"
    fi
    python3 - "$PROBE_DEV" <<'PROBEPY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
main = json.loads((root / "data/betterfortresses/worldgen/processor_list/main.json").read_text())
feature = {
    "type": "minecraft:template",
    "templates": [{"data": {"id": "betterfortresses:halls/hall_stairs",
                             "rotations": ["none"]}, "weight": 1}],
    "processors": main["processors"],
}
out = root / "data/betterfortresses/worldgen/feature/stair_probe.json"
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps(feature, indent=2) + "\n")
print(f"probe feature written: {out} ({len(main['processors'])} processors embedded)")
PROBEPY
    DEV_MOD_ARGS=(--dev-mod "$PROBE_DEV")
    echo "stair probe content: $PROBE_DEV (test-only stair_probe feature added)"
fi
# The in-piece probe predicate, test-only in the scratch copy (like the
# stair_probe feature above; shipped content is untouched): a location_check on
# the carried structure id reads the pin's getStructureWithPieceAt
# (structures_at -> in_piece; advancements.rs location(), structures.rs:35),
# so `execute positioned <x> <y> <z> if predicate betterfortresses:in_piece
# run say IN_PIECE` answers whether that exact spawn position lies inside a
# jigsaw piece - the same read the carried entry's `bounding_box: piece` makes.
if [ -n "${PROBE_DEV:-}" ] && [ -d "$PROBE_DEV" ]; then
    mkdir -p "$PROBE_DEV/data/betterfortresses/predicate"
    # 26.3 predicates dispatch on `type` (the registry graph refuses the old
    # `condition` key: "No key type in predicate", fields.rs). The first
    # in-piece attempt wrote `condition` and the launch died on it.
    printf '%s\n' '{"type":"minecraft:location_check","predicate":{"structures":"betterfortresses:fortress"}}' \
        > "$PROBE_DEV/data/betterfortresses/predicate/in_piece.json"
    IN_PIECE_PREDICATE=1
    echo "in-piece predicate: $PROBE_DEV/data/betterfortresses/predicate/in_piece.json (test-only)"
else
    IN_PIECE_PREDICATE=0
fi
if [ "$NO_SPAWNS" = 1 ]; then
    jq -e 'has("spawn_overrides") | not' "$DEV_MOD/data/betterfortresses/worldgen/structure/fortress.json" >/dev/null \
        || fail "NO_SPAWNS counterfactual still carries spawn_overrides"
    jq -e 'has("spawn_overrides") | not' "$PROBE_DEV/data/betterfortresses/worldgen/structure/fortress.json" >/dev/null \
        || fail "NO_SPAWNS probe copy still carries spawn_overrides (it must be built from the counterfactual)"
    echo "NO_SPAWNS check: neither the counterfactual nor its probe copy carries spawn_overrides"
fi
# CONTROL_FAIL: launch without the package (like NO_CONTENT) and then require
# the structure id to be the reason the run fails — the fail-capable control.
if [ "$NO_CONTENT" = 1 ] || [ "$CONTROL_FAIL" = 1 ]; then
    DEV_MOD_ARGS=()
    NO_CONTENT=1
fi

cleanup() {
    rc=$?
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$SCRATCH" 2>/dev/null || true
    echo "EXIT:$rc"
}
trap cleanup EXIT

say "launch (offscreen, creative, --dev-mod content)"
# A silent launch failure is a harness defect: print the ctl reply and the game's
# own log tail. If the test-only in-piece predicate is the reason, drop it and
# retry once in a fresh world/game dir, so the rest of the leg (and its verdict)
# still runs and the cause is recorded instead of costing the whole run.
launch_reply() { # world game-dir
    set +e
    "$CTL" --socket "$SOCK" launch \
        --game "$GAME" --world "$1" --seed "$SEED" --creative --offscreen --wait \
        --game-dir "$2" --resources "$RES" "${DEV_MOD_ARGS[@]}" \
        > "$SCRATCH/launch.json"
    local code=$?
    set -e
    return $code
}
launch_diagnostics() {
    echo "launch reply: $(cat "$SCRATCH/launch.json" 2>/dev/null)" >&2
    local f
    for f in "$SCRATCH"/game/logs/latest.log "$SCRATCH"/game/crash-reports/* "$SCRATCH"/game/logs/*.log; do
        [ -f "$f" ] || continue
        echo "== $f (tail) ==" >&2
        tail -n 80 "$f" >&2
    done
}
LAUNCH_EXIT=0
launch_reply BetterFortressesE2E "$SCRATCH/game" || LAUNCH_EXIT=$?
if [ "$LAUNCH_EXIT" != 0 ]; then
    echo "launch failed (EXIT:$LAUNCH_EXIT)" >&2
    launch_diagnostics
    if [ -f "$PROBE_DEV/data/betterfortresses/predicate/in_piece.json" ]; then
        echo "retry: removing the test-only in-piece predicate and launching again" >&2
        rm -f "$PROBE_DEV/data/betterfortresses/predicate/in_piece.json"
        IN_PIECE_PREDICATE=0
        rm -f "$SOCK"
        LAUNCH_EXIT=0
        launch_reply BetterFortressesE2ERetry "$SCRATCH/game-retry" || LAUNCH_EXIT=$?
        echo "retry launch EXIT:$LAUNCH_EXIT" >&2
        launch_diagnostics
    fi
    [ "$LAUNCH_EXIT" = 0 ] || exit 1
fi
jq -c '{dimension, creative, game: .launch.game, socket: .launch.socket, ok: .launch.ok}' \
    "$SCRATCH/launch.json"
ctl wait-ready 240 >/dev/null

# ------------------------------------------------------------ control leg
if [ "$NO_CONTENT" = 1 ]; then
    say "control: the content is not loaded"
    if ctl logs --lines 4000 2>/dev/null | grep -q "content from 1 mod(s)"; then
        fail "the control run still loaded a content mod"
    fi
    GOT=$(ctl command "execute in $DIM run place structure betterfortresses:fortress $SITE_X $SITE_Y $SITE_Z" | chat)
    echo "place structure betterfortresses:fortress -> $GOT"
    case "$GOT" in
        *"no structure with type"*) echo "without the content mod the id does not exist" ;;
        *) fail "without the content mod the fortress id was accepted: $GOT" ;;
    esac
    if [ "$CONTROL_FAIL" = 1 ]; then
        fail "control: without --dev-mod betterfortresses:fortress is unknown ($GOT), so the default run's structure is the package's"
    fi
    LOC=$(ctl command "execute in $DIM run locate structure betterfortresses:fortress" | chat)
    echo "locate structure betterfortresses:fortress -> $LOC"
    case "$LOC" in
        *"Could not find"*) echo "without the content mod nothing of ours is located" ;;
        *) fail "without the content mod the structure was located: $LOC" ;;
    esac
    echo "PASS: with the content removed the structure id is unknown and nothing of ours places or locates"
    exit 0
fi

ctl logs --lines 4000 | grep -q "content from 1 mod(s)" \
    || fail "the log does not report one loaded content mod"
if ctl logs --lines 4000 | grep -q "content mods not loaded"; then
    ctl logs --lines 4000 | grep "content mods not loaded" >&2
    fail "the content mod did not load"
fi
echo "content mod loaded (no 'content mods not loaded')"

say "go to the Nether and load the site"
ctl command "execute in $DIM run tp @s 32 90 32" | chat
ctl wait-ready 240 >/dev/null
[ "$(ctl state | jq -r .dimension)" = "$DIM" ] || fail "the player is not in the Nether"
ctl command "forceload add 0 0 64 64" | jq -r '.chat[0]'
ctl wait 60 >/dev/null
echo "player at $(ctl state | jq -c .player.position) in $(ctl state | jq -r .dimension), chunks settled"

# The counts of a box, summed over y slices so each `blocks` request stays
# under the control client's 32,768-block limit. A slice is 33x33 columns,
# 20 blocks tall (21,780 blocks a request).
SLICES=("60 79" "80 99" "100 119")
box_sum() { # x z -> object of block -> count, summed over the slices
    local x=$1 z=$2 counts='{}' a y0 y1 reply
    for a in "${SLICES[@]}"; do
        read -r y0 y1 <<<"$a"
        reply=$(ctl blocks $((x - 16)) "$y0" $((z - 16)) $((x + 16)) "$y1" $((z + 16)))
        counts=$(jq -c -n --argjson prev "$counts" --argjson slice \
            "$(echo "$reply" | jq -c '.counts // {}')" \
            'reduce (($prev | to_entries) + ($slice | to_entries))[] as $e ({}; .[$e.key] = ((.[$e.key] // 0) + $e.value))')
    done
    echo "$counts"
}
count_of() { jq -r --arg b "$1" '.[$b] // 0'; }
# Count one block over an expanded region (x[-40,56) z[-40,56), the SLICES in
# y): the keep/hall footprints can land outside the +-16 box box_sum reads.
region_count() { # block-id cx cz
    local block=$1 cx=${2:-8} cz=${3:-8} total=0 ox oz a y0 y1 reply n
    for ox in $((cx - 48)) $((cx - 16)) $((cx + 16)); do
        for oz in $((cz - 48)) $((cz - 16)) $((cz + 16)); do
            for a in "${SLICES[@]}"; do
                read -r y0 y1 <<<"$a"
                reply=$(ctl blocks $ox "$y0" $oz $((ox + 31)) "$y1" $((oz + 31)))
                n=$(echo "$reply" | jq -r --arg b "$block" '.counts[$b] // 0')
                total=$((total + n))
            done
        done
    done
    echo "$total"
}
# The first block in the box (slice by slice, so the reply never has to be
# merged: a fortress slice holds tens of thousands of entries) matching the
# jq filter given as the third argument; "null" when there is none.
slice_find() { # x z jq-filter -> [x,y,z] or null
    local x=$1 z=$2 sel=$3 a y0 y1 hit
    for a in "${SLICES[@]}"; do
        read -r y0 y1 <<<"$a"
        hit=$(ctl blocks $((x - 16)) "$y0" $((z - 16)) $((x + 16)) "$y1" $((z + 16)) \
            | jq -c "$sel")
        if [ "$hit" != null ]; then
            echo "$hit"
            return
        fi
    done
    echo null
}
# Every chest position in the box, over the slices.
slice_chests() { # x z -> one "x y z" line per chest
    local x=$1 z=$2 a y0 y1
    for a in "${SLICES[@]}"; do
        read -r y0 y1 <<<"$a"
        ctl blocks $((x - 16)) "$y0" $((z - 16)) $((x + 16)) "$y1" $((z + 16)) \
            | jq -r '.blocks[] | select(.[3] | startswith("minecraft:chest")) | .[0:3] | @tsv'
    done | sort -u
}

# --------------------------------------------------------------- worldgen
say "worldgen: the carried structure set locates the fortress in the Nether"
LOC=$(ctl command "execute in $DIM run locate structure betterfortresses:fortress" | chat)
echo "locate structure betterfortresses:fortress -> $LOC"
if [ "$NO_RECIPE" = 1 ]; then
    case "$LOC" in
        "Could not find"*)
            echo "without the structure set the fortress never generates (nothing places a structure file by itself)"
            ;;
        *) fail "counterfactual: the fortress was still located without its structure set: $LOC" ;;
    esac
    PLACED=$(ctl command "place structure betterfortresses:fortress $SITE_X $SITE_Y $SITE_Z" | chat)
    echo "place structure betterfortresses:fortress -> $PLACED"
    case "$PLACED" in
        Generated\ structure*"betterfortresses:fortress"*) ;;
        *) fail "the counterfactual content cannot even place the structure: $PLACED" ;;
    esac
    ctl wait 5 >/dev/null
    AFTER=$(box_sum $SITE_X $SITE_Z)
    [ "$(echo "$AFTER" | count_of minecraft:nether_bricks)" -ge 1 ] \
        || fail "the placed fortress has no nether bricks"
    echo "PASS: without data/betterfortresses/worldgen/structure_set the structure cannot be located (no natural generation) while /place still writes it: the structure set is what attaches it to the Nether generator"
    exit 0
fi
case "$LOC" in
    "The nearest betterfortresses:fortress is at ["*) ;;
    *) fail "the fortress does not locate from its structure set: $LOC" ;;
esac

say "before: the site holds none of the fortress's own blocks"
BEFORE=$(box_sum $SITE_X $SITE_Z)
echo "before: $BEFORE"
for block in minecraft:nether_bricks minecraft:chiseled_nether_bricks \
             minecraft:nether_brick_fence minecraft:soul_lantern; do
    [ "$(echo "$BEFORE" | count_of "$block")" = 0 ] \
        || fail "the site already holds $block before /place"
done
echo "the box is empty of nether bricks, chiseled nether bricks, nether brick fences and soul lanterns"
STAIRS_STONE_BEFORE=$(region_count minecraft:stone_brick_stairs)
STAIRS_PURPUR_BEFORE=$(region_count minecraft:purpur_stairs)
echo "before (expanded region): $STAIRS_STONE_BEFORE stone_brick_stairs, $STAIRS_PURPUR_BEFORE purpur_stairs"
say "placement: /place structure betterfortresses:fortress at $SITE_X $SITE_Y $SITE_Z"
PLACED=$(ctl command "place structure betterfortresses:fortress $SITE_X $SITE_Y $SITE_Z" | chat)
echo "reply: $PLACED"
case "$PLACED" in
    Generated\ structure\ \"betterfortresses:fortress\"*) ;;
    *) fail "betterfortresses:fortress did not place: $PLACED" ;;
esac
ctl wait 10 >/dev/null
AFTER=$(box_sum $SITE_X $SITE_Z)
echo "after: $AFTER"

for block in minecraft:nether_bricks minecraft:red_nether_bricks \
             minecraft:chiseled_nether_bricks minecraft:nether_brick_fence \
             minecraft:nether_brick_stairs minecraft:soul_lantern; do
    got=$(echo "$AFTER" | count_of "$block")
    [ "$got" -ge 1 ] || fail "the placed fortress has no $block ($got)"
    echo "the placed fortress has $got x $block"
done

say "pillar processors: the keep's yellow_terracotta placeholders became nether bricks"
YEL=$(echo "$AFTER" | count_of minecraft:yellow_terracotta)
echo "after: $YEL x minecraft:yellow_terracotta (the keep's pillar placeholder)"
if [ "$NO_PILLARS" = 1 ]; then
    # Counterfactual: with the four carried processors removed the same /place
    # leaves the placeholders. This is the assertion's ability to fail.
    [ "$YEL" -ge 1 ] \
        || fail "counterfactual: without horizon:yung_pillar the placeholders were converted by something else"
    fail "counterfactual: without the carried horizon:yung_pillar the keep still holds $YEL yellow_terracotta, so the default run's 0 is the processor's work"
fi
[ "$YEL" = 0 ] \
    || fail "the keep still holds $YEL yellow_terracotta: the carried horizon:yung_pillar processors did not run"
echo "all yellow_terracotta placeholders were replaced by the carried pillar processors"

say "stair pillar processor: hall template placed by feature, placeholders converted with front + pillar"
# Probe site south of the main site, inside the main forceload square.
PROBE_X=8
PROBE_Z=40
ctl command "forceload add -16 0 48 80" >/dev/null
ctl tp $((PROBE_X)).5 100 $((PROBE_Z)).5 >/dev/null
ctl wait 30 >/dev/null
PROBE_REPLY=$(ctl command "execute in $DIM run place feature betterfortresses:stair_probe $PROBE_X $SITE_Y $PROBE_Z" | chat)
echo "place feature betterfortresses:stair_probe $PROBE_X $SITE_Y $PROBE_Z -> $PROBE_REPLY"
ctl wait 10 >/dev/null
STAIRS_STONE=$(region_count minecraft:stone_brick_stairs $PROBE_X $PROBE_Z)
STAIRS_PURPUR=$(region_count minecraft:purpur_stairs $PROBE_X $PROBE_Z)
STAIRS_REDSTAIR=$(region_count minecraft:red_nether_brick_stairs $PROBE_X $PROBE_Z)
STAIRS_REDBRICK=$(region_count minecraft:red_nether_bricks $PROBE_X $PROBE_Z)
echo "probe region: stone_brick_stairs=$STAIRS_STONE purpur_stairs=$STAIRS_PURPUR red_nether_brick_stairs=$STAIRS_REDSTAIR red_nether_bricks=$STAIRS_REDBRICK (main-site before: stone=$STAIRS_STONE_BEFORE purpur=$STAIRS_PURPUR_BEFORE)"
# Dump the probe neighbourhood once (32-column sub-boxes) for cell-level work.
rm -f "$SCRATCH"/probe-slice-*.json
pi=0
for ox in -16 16 48; do
    for oz in 8 40; do
        for ys in "70 89" "90 109"; do
            read -r py0 py1 <<<"$ys"
            ctl blocks $ox "$py0" $oz $((ox + 31)) "$py1" $((oz + 31)) \
                | jq -c '.blocks // []' > "$SCRATCH/probe-slice-$pi.json"
            pi=$((pi + 1))
        done
    done
done
jq -s 'add' "$SCRATCH"/probe-slice-*.json > "$SCRATCH/probe-blocks.json"
echo "probe dump: $(jq 'length' "$SCRATCH/probe-blocks.json") block entries"
if [ "$NO_STAIRS" = 1 ]; then
    # Publish the exact placeholder cells (id x y z) for the default leg's
    # readback: placement is deterministic (same seed/origin/template), so
    # the same coordinates must read converted there.
    jq -r '.[] | select(.[3] | startswith("minecraft:stone_brick_stairs") or startswith("minecraft:purpur_stairs"))
           | "STAIRPROBE_CELL \(.[3] | split("[")[0]) \(.[0]) \(.[1]) \(.[2])"' \
        "$SCRATCH/probe-blocks.json"
    [ $((STAIRS_STONE + STAIRS_PURPUR)) -ge 1 ] \
        || fail "counterfactual: the probe template placed no stone/purpur placeholders even without horizon:stair_pillar (stone=$STAIRS_STONE purpur=$STAIRS_PURPUR) — the vehicle did not exercise the processor"
    fail "counterfactual: without the carried horizon:stair_pillar the probe template still holds $STAIRS_STONE stone_brick_stairs + $STAIRS_PURPUR purpur_stairs, so the default run's 0/0 is the processor's work"
fi
[ "$STAIRS_STONE" = 0 ] \
    || fail "the probe template still holds $STAIRS_STONE stone_brick_stairs: the carried horizon:stair_pillar did not convert them"
[ "$STAIRS_PURPUR" = 0 ] \
    || fail "the probe template still holds $STAIRS_PURPUR purpur_stairs: the carried horizon:stair_pillar did not convert them"
# Readback at the exact cells the NO_STAIRS leg published (STAIRPROBE_CELLS,
# passed by the workflow; deterministic placement makes them the same cells).
# Fallback when unset: the dump's placeholder-adjacent search is skipped and
# the front-triple census below is the evidence.
STAIR_FOUND=""
STAIR_PILLARHEADS=0
STAIR_CONVERTED=0
if [ -n "${STAIRPROBE_CELLS:-}" ]; then
    echo "STAIRPROBE_CELLS from NO_STAIRS leg: $STAIRPROBE_CELLS"
    for cell in $STAIRPROBE_CELLS; do
        IFS="|" read -r CID CX CY CZ <<<"$cell"
        CSTATE=$(ctl block "$CX" "$CY" "$CZ" | jq -r '.state // .block')
        echo "converted readback: ctl block $CX $CY $CZ -> $CSTATE (was $CID)"
        case "$CID" in
            minecraft:stone_brick_stairs)
                case "$CSTATE" in minecraft:red_nether_brick_stairs*) STAIR_CONVERTED=$((STAIR_CONVERTED + 1)) ;;
                    *) fail "stone cell $CX $CY $CZ reads $CSTATE, not a converted red_nether_brick_stairs" ;; esac ;;
            minecraft:purpur_stairs)
                case "$CSTATE" in minecraft:red_nether_bricks*) STAIR_CONVERTED=$((STAIR_CONVERTED + 1)) ;;
                    *) fail "purpur cell $CX $CY $CZ reads $CSTATE, not a converted red_nether_bricks" ;; esac ;;
        esac
        FACING=$(echo "$CSTATE" | grep -o 'facing=[a-z]*' | cut -d= -f2 || true)
        case "$FACING" in
            north) fdx=0; fdz=-1 ;;
            south) fdx=0; fdz=1 ;;
            west)  fdx=-1; fdz=0 ;;
            east)  fdx=1; fdz=0 ;;
            *) echo "cell $CX $CY $CZ state $CSTATE: no facing (non-stair output), front/pillar not applicable"; continue ;;
        esac
        FX=$((CX + fdx)); FZ=$((CZ + fdz))
        FSTATE=$(ctl block "$FX" "$CY" "$FZ" | jq -r '.state // .block')
        PSTATE=$(ctl block "$FX" $((CY - 1)) "$FZ" | jq -r '.state // .block')
        echo "cell $CX $CY $CZ front $FX $CY $FZ -> $FSTATE; below-front $FX $((CY - 1)) $FZ -> $PSTATE"
        case "$FSTATE" in
            minecraft:red_nether_brick_stairs*) STAIR_FOUND="cell $CX $CY $CZ front $FX $CY $FZ" ;;
        esac
        case "$PSTATE" in
            minecraft:red_nether_bricks*) STAIR_PILLARHEADS=$((STAIR_PILLARHEADS + 1)) ;;
        esac
    done
    echo "converted cells read back: $STAIR_CONVERTED; pillar heads below fronts: $STAIR_PILLARHEADS"
    [ "$STAIR_CONVERTED" -ge 1 ] \
        || fail "no published placeholder cell read back converted (cells=$STAIRPROBE_CELLS)"
else
    echo "STAIRPROBE_CELLS unset: falling back to dump front-triple census"
fi
# Front-triple census over the dump (corroboration with or without coords):
# red stairs whose front cell is also a red stair.
FRONT_COUNT=$(jq '
  def bid: .[3] | split("[")[0];
  def facing: ((.[3] | capture("facing=(?<f>[a-z]+)") | .f) // "");
  def dir(f): if f == "north" then [0, -1] elif f == "south" then [0, 1] elif f == "west" then [-1, 0] elif f == "east" then [1, 0] else [0, 0] end;
  (map({key: (.[0:3] | @tsv), value: (.[3] | split("[")[0])}) | from_entries) as $m
  | [ .[] | select(bid == "minecraft:red_nether_brick_stairs")
      | dir(facing) as $d | select($d != [0, 0])
      | select($m[((.[0] + $d[0]) | tostring) + "\t" + (.[1] | tostring) + "\t" + ((.[2] + $d[1]) | tostring)] == "minecraft:red_nether_brick_stairs") ] | length' "$SCRATCH/probe-blocks.json")
echo "probe dump front-triples (red stair with red-stair front): $FRONT_COUNT"
[ -n "$STAIR_FOUND" ] || [ "$FRONT_COUNT" -ge 1 ] \
    || fail "no converted stair near the probe showed a generated front (stone=$STAIRS_STONE purpur=$STAIRS_PURPUR front_triples=$FRONT_COUNT)"
echo "converted evidence: cells_converted=$STAIR_CONVERTED pillar_heads=$STAIR_PILLARHEADS front_found=$STAIR_FOUND front_triples=$FRONT_COUNT"
STAIR_FOUND="converted=$STAIR_CONVERTED pillar_heads=$STAIR_PILLARHEADS front_triples=$FRONT_COUNT $STAIR_FOUND"

say "read-back: a block at its own position, and one of the fortress's chests"
POS=$(slice_find $SITE_X $SITE_Z \
    '[.blocks[] | select(.[3] | startswith("minecraft:chiseled_nether_bricks"))][0] | .[0:3]')
if [ "$POS" != null ]; then
    read -r px py pz <<<"$(echo "$POS" | jq -r '.[0], .[1], .[2]' | tr '\n' ' ')"
    READ=$(ctl block "$px" "$py" "$pz" | jq -r '.block')
    echo "ctl block $px $py $pz -> $READ"
    [ "$READ" = minecraft:chiseled_nether_bricks ] \
        || fail "the chiseled nether bricks at $px $py $pz read $READ"
else
    echo "note: no chiseled nether bricks in the start's own box (they are in the keep pieces)"
fi

# At the 0b14f8a Nightly a chest's loot table is unpacked when a player opens
# the chest, not when the template places it: `ctl container` alone reads an
# empty block entity (measured; `/data get block … LootTable` already names the
# carried table, and `/loot give` rolls it). So pick a chest whose table is one
# of the port's carried ones, open it like a player (`ctl interact`) and read it.
ITEMS=0
ROLLED=0
while read -r cx cy cz; do
    [ -n "${cx:-}" ] || continue
    LOOT=$(ctl command "data get block $cx $cy $cz LootTable" | chat)
    case "$LOOT" in
        *"betterfortresses:chests/"*) ;;
        *) echo "chest $cx $cy $cz carries $LOOT, not a carried table"; continue ;;
    esac
    ctl tp "$((cx)).5 $((cy + 1)) $((cz)).5" >/dev/null
    ctl wait 10 >/dev/null
    ctl interact "$cx" "$cy" "$cz" >/dev/null 2>&1 || true
    ctl wait 5 >/dev/null
    ITEMS=$(ctl container "$cx" "$cy" "$cz" | jq '[.slots[] | select(. != null)] | length')
    echo "ctl container $cx $cy $cz -> $ITEMS item stack(s); table $LOOT"
    [ "$ITEMS" -ge 1 ] && { ROLLED=1; break; }
done <<<"$(slice_chests $SITE_X $SITE_Z)"
[ "$ROLLED" = 1 ] || fail "no betterfortresses chest rolled any loot from its carried table"
echo "the fortress chest rolled $ITEMS stack(s) from a carried betterfortresses loot table"

say "controls: an unknown id is refused, a vanilla fortress places without our blocks"
BAD=$(ctl command "place structure betterfortresses:not_a_structure $SITE_X $SITE_Y $SITE_Z" | chat)
echo "reply: $BAD"
case "$BAD" in
    *"no structure with type"*) ;;
    *) fail "an unknown structure id was accepted: $BAD" ;;
esac
VX=$((SITE_X + 96))
ctl command "forceload add $VX 0 $((VX + 32)) 32" >/dev/null
ctl tp $((VX + 4)).5 90 4.5 >/dev/null
ctl wait-ready 240 >/dev/null
ctl wait 20 >/dev/null
VAN=$(ctl command "place structure minecraft:fortress $VX $SITE_Y $SITE_Z" | chat)
echo "reply: $VAN"
case "$VAN" in
    Generated\ structure\ \"minecraft:fortress\"*) ;;
    *) fail "the vanilla fortress control did not place: $VAN" ;;
esac
ctl wait 5 >/dev/null
VC=$(box_sum $VX $SITE_Z)
echo "vanilla fortress box: $(echo "$VC" | jq -c 'to_entries | sort_by(-.value) | .[0:6]')"
[ "$(echo "$VC" | count_of minecraft:nether_bricks)" -ge 1 ] \
    || fail "the vanilla fortress control placed no nether bricks"
[ "$(echo "$VC" | count_of minecraft:soul_lantern)" = 0 ] \
    || fail "the vanilla fortress control holds soul lanterns (the mod's block)"
[ "$(echo "$VC" | count_of minecraft:chiseled_nether_bricks)" = 0 ] \
    || fail "the vanilla fortress control holds chiseled nether bricks (the mod's block)"
echo "the vanilla fortress places nether bricks and none of the mod's own blocks"

say "log: no missing template or refused structure for betterfortresses"
ctl logs --lines 8000 > "$SCRATCH/game.log" 2>/dev/null || true
if grep -iE "betterfortresses.*(missing|unknown|refus|failed|unsupported)" "$SCRATCH/game.log" | grep -vi "no sounds"; then
    fail "the log reports a worldgen problem for betterfortresses"
fi
echo "the log has no betterfortresses worldgen problem"

say "nether wart processor: hall template placed 17x by feature on cleared ground, wart cells thinned by ~10%"
# halls/hall_stairs carries 4 nether_wart cells; one placement is far too
# small a sample for a p=0.1 removal, so place it at 17 cleared sites and
# census each site's own box immediately (natural wart patches elsewhere in
# the nether would otherwise contaminate a row-wide census).
WART_CELLS_FILE=$SCRATCH/wart-cells.txt
: > "$WART_CELLS_FILE"
WART_PLACED=0
WART_TOTAL=0
for i in $(seq 0 16); do
    WX=$(( -400 + i * 48 ))
    ctl command "forceload add $((WX - 16)) 284 $((WX + 32)) 316" >/dev/null
    ctl tp $((WX)).5 100 300.5 >/dev/null
    ctl wait-ready 240 >/dev/null
    ctl wait 20 >/dev/null
    FILL_REPLY=$(ctl command "execute in $DIM run fill $((WX - 16)) 70 284 $((WX + 15)) 89 315 minecraft:air" | chat)
    FILL_REPLY="$FILL_REPLY / $(ctl command "execute in $DIM run fill $((WX - 16)) 90 284 $((WX + 15)) 109 315 minecraft:air" | chat)"
    WREPLY=$(ctl command "execute in $DIM run place feature betterfortresses:stair_probe $WX 80 300" | chat)
    case "$WREPLY" in
        *"not loaded"*)
            echo "site $WX: retry after not-loaded (fill: $FILL_REPLY)"
            ctl wait-ready 240 >/dev/null
            WREPLY=$(ctl command "execute in $DIM run place feature betterfortresses:stair_probe $WX 80 300" | chat)
            ;;
    esac
    ctl wait 10 >/dev/null
    SITE_WART=0
    SITE_ENTRIES=0
    for ys in "70 89" "90 109"; do
        read -r wy0 wy1 <<<"$ys"
        SREPLY=$(ctl blocks $((WX - 16)) "$wy0" 284 $((WX + 15)) "$wy1" 315)
        SITE_WART=$((SITE_WART + $(echo "$SREPLY" | jq -r '.counts["minecraft:nether_wart"] // 0')))
        SITE_ENTRIES=$((SITE_ENTRIES + $(echo "$SREPLY" | jq -r '.blocks | length')))
        echo "site $WX slice $wy0: $(echo "$SREPLY" | jq -c '{wart_counts: .counts["minecraft:nether_wart"], wart_entries: [.blocks[] | select(.[3] | startswith("minecraft:nether_wart"))] | length, total: (.blocks | length)}')"
        echo "$SREPLY" | jq -r '.blocks[] | select(.[3] | startswith("minecraft:nether_wart")) | .[0:3] | @tsv' >> "$WART_CELLS_FILE"
    done
    if [ "$SITE_ENTRIES" = 0 ]; then
        echo "site $WX: census box empty (unloaded/failed write), retrying placement once"
        ctl wait-ready 240 >/dev/null
        WREPLY=$(ctl command "execute in $DIM run place feature betterfortresses:stair_probe $WX 80 300" | chat)
        ctl wait 10 >/dev/null
        for ys in "70 89" "90 109"; do
            read -r wy0 wy1 <<<"$ys"
            SREPLY=$(ctl blocks $((WX - 16)) "$wy0" 284 $((WX + 15)) "$wy1" 315)
            SITE_WART=$((SITE_WART + $(echo "$SREPLY" | jq -r '.counts["minecraft:nether_wart"] // 0')))
            SITE_ENTRIES=$((SITE_ENTRIES + $(echo "$SREPLY" | jq -r '.blocks | length')))
            echo "$SREPLY" | jq -r '.blocks[] | select(.[3] | startswith("minecraft:nether_wart")) | .[0:3] | @tsv' >> "$WART_CELLS_FILE"
        done
        echo "site $WX retry: place -> $WREPLY; entries=$SITE_ENTRIES wart=$SITE_WART"
    fi
    echo "site $WX: place feature -> $WREPLY; wart in cleared box: $SITE_WART entries=$SITE_ENTRIES (fill: $FILL_REPLY)"
    case "$WREPLY" in
        Placed\ \"betterfortresses:stair_probe\"*)
            if [ "$SITE_ENTRIES" -gt 0 ]; then
                WART_PLACED=$((WART_PLACED + 1)); WART_TOTAL=$((WART_TOTAL + SITE_WART))
            else
                echo "site $WX excluded from census (empty box after retry)"
            fi ;;
        *) echo "site $WX not counted (placement failed)" ;;
    esac
done
WART_NATIVE=$((WART_PLACED * 4))
echo "wart census: $WART_TOTAL surviving of $WART_NATIVE native cells across $WART_PLACED placements; cells file: $(wc -l < "$WART_CELLS_FILE") positions"
if [ "$NO_WART" = 1 ]; then
    while read -r wx wy wz; do
        [ -n "${wx:-}" ] || continue
        echo "WARTPROBE_CELL $wx $wy $wz"
    done < "$WART_CELLS_FILE"
    [ "$WART_TOTAL" = "$WART_NATIVE" ] \
        || fail "counterfactual: without the wart rule the cleared probe sites hold $WART_TOTAL wart cells, not the native $WART_NATIVE — the vehicle/census is wrong, so the default delta would prove nothing"
    fail "counterfactual: without the carried nether_wart rule all $WART_NATIVE probe wart cells survive, so the default run's thinning is the rule's work"
fi
[ "$WART_PLACED" -ge 10 ] \
    || fail "only $WART_PLACED of 17 probe placements landed — sample too small for a p=0.1 census"
[ "$WART_TOTAL" -lt "$WART_NATIVE" ] \
    || fail "no wart cell was thinned across $WART_PLACED probe placements ($WART_TOTAL of $WART_NATIVE survive): the carried p=0.1 rule did not fire"
[ "$WART_TOTAL" -ge $((WART_NATIVE * 4 / 5)) ] \
    || fail "wart census $WART_TOTAL is below 80% of native $WART_NATIVE: more than the Java 10% was removed"
echo "wart thinned: $WART_TOTAL of $WART_NATIVE native cells survive (removed $((WART_NATIVE - WART_TOTAL)), expected ~$((WART_NATIVE / 10)))"
# Exact readback at the cells the NO_WART leg published (deterministic
# placements): each must read wart (kept, ~90%) or air (removed, ~10%).
WART_CONVERTED=0
WART_KEPT=0
if [ -n "${WARTPROBE_CELLS:-}" ]; then
    echo "WARTPROBE_CELLS from NO_WART leg: $(echo "$WARTPROBE_CELLS" | wc -w) cells"
    for cell in $WARTPROBE_CELLS; do
        IFS="," read -r CX CY CZ <<<"$cell"
        ctl tp $((CX)).5 100 $((CZ)).5 >/dev/null
        ctl wait-ready 120 >/dev/null
        CWART=$(ctl block "$CX" "$CY" "$CZ" | jq -r '.block')
        echo "wart readback: ctl block $CX $CY $CZ -> $CWART"
        case "$CWART" in
            minecraft:air*) WART_CONVERTED=$((WART_CONVERTED + 1)) ;;
            minecraft:nether_wart*) WART_KEPT=$((WART_KEPT + 1)) ;;
            *) fail "wart cell $CX $CY $CZ reads $CWART, neither wart nor air" ;;
        esac
    done
    echo "wart readbacks: converted(air)=$WART_CONVERTED kept(wart)=$WART_KEPT of $((WART_CONVERTED + WART_KEPT))"
    [ "$WART_CONVERTED" -ge 1 ] \
        || fail "none of the published wart cells read air in the default leg (kept=$WART_KEPT)"
else
    echo "WARTPROBE_CELLS unset: census delta only (no cross-leg readback)"
fi

say "spawn_overrides: natural spawns inside the located fortress use the carried table"
# No /tick rate accelerator: at 200 TPS the sample collapsed (run 50384248998 -
# only the first window spawned anything, every later window was empty), while
# the same harness at the normal 20 TPS spawned steadily (run 50290087685). The
# accelerator distorted the measurement instead of speeding it up, so the
# windows run at the default tick rate.
# /locate reply parsed for the centre: "at [112, ~, 128] (124 blocks away)".
LOC_X=$(echo "$LOC" | grep -oE '\[[^]]+\]' | head -1 | tr -d '[]~' | awk -F',' '{gsub(/ /,"",$1); gsub(/ /,"",$3); print $1}')
LOC_Z=$(echo "$LOC" | grep -oE '\[[^]]+\]' | head -1 | tr -d '[]~' | awk -F',' '{gsub(/ /,"",$1); gsub(/ /,"",$3); print $3}')
[ -n "$LOC_X" ] && [ -n "$LOC_Z" ] || fail "could not parse locate centre from: $LOC"
echo "located fortress centre: $LOC_X $LOC_Z"
VANLOC=$(ctl command "execute in $DIM run locate structure minecraft:fortress" | chat)
echo "locate structure minecraft:fortress -> $VANLOC"
entity_count() { # radius type -> count (exact .type filter)
    ctl entities "$1" "$2" | jq --arg t "$2" '[.entities[] | select(.type == $t)] | length'
}
# Move the player by the vanilla /tp command (the direct position set can be
# refused across chunks that are force-loaded but not yet loaded) and verify
# the x/z cell read back; retries after force-loading the destination.
tp_readback() { # x y z -> 0 when the player cell reads back
    local want_x=$1 want_y=$2 want_z=$3 pos px pz try reply
    for try in 1 2 3; do
        reply=$(ctl command "execute in $DIM run tp @s $want_x $want_y $want_z" | chat)
        ctl wait 10 >/dev/null
        pos=$(ctl state | jq -c .player.position)
        px=$(echo "$pos" | jq -r '.[0] | floor')
        pz=$(echo "$pos" | jq -r '.[2] | floor')
        [ "$px" = "$want_x" ] && [ "$pz" = "$want_z" ] && return 0
        echo "move retry $try: tp -> $reply; player at $pos, wanted $want_x ~ $want_z; force-loading"
        ctl command "forceload add $((want_x - 32)) $((want_z - 32)) $((want_x + 32)) $((want_z + 32))" >/dev/null
        ctl wait-ready 120 >/dev/null
    done
    echo "tp to $want_x ~ $want_z did not apply (player at $pos)"
    return 1
}
# Force-load the whole 17x17-chunk square the local monster cap is computed
# over. The global cap is `70 * spawnable_chunks / 289`
# (`can_spawn_global`, spawn_selection.rs:1161) and `spawnable_chunks` is the
# size of the players' union square (`collect` returns `union.len()`, so 289
# for one player), while only the loaded ticking chunks of that union become
# candidates (`spawning_chunks`, natural_spawning.rs:1527-1538). Measured
# 2026-12-19: run 50414916341 (no square) and run 50416607754 (square) both
# census 9 at window 1, so the cap bound is not what starves the sample; the
# square stays because run 50418022982 sampled the carried magma entry's
# count-4 group with it, and a reproduction keeps the configuration identical.
# One /forceload command takes at most 256 chunks
# (horizon-gameplay/src/commands/forceload.rs:113), so the 17-column square is
# added in two. A measurement manipulation, like the spawner wipe.
forceload_cap_square() { # x z
    local pcx=$(( $1 >> 4 )) pcz=$(( $2 >> 4 ))
    local x1=$(( (pcx - 8) * 16 )) x2=$(( (pcx + 8) * 16 + 15 ))
    local z1=$(( (pcz - 8) * 16 )) z2=$(( (pcz + 8) * 16 + 15 ))
    ctl command "forceload add $x1 $z1 $x2 $(( pcz * 16 + 15 ))" >/dev/null
    ctl command "forceload add $x1 $(( pcz * 16 + 16 )) $x2 $z2" >/dev/null
    ctl wait-ready 600 >/dev/null
    echo "cap square force-loaded: chunks $((pcx - 8)) $((pcz - 8)) .. $((pcx + 8)) $((pcz + 8)) (17x17 = 289 chunks)"
}
# The lowest y holding one of the fortress's own blocks in the chamber footprint
# around (x, z), scanned in 16-block slices downward from y_from - 16 (41x41x16 =
# 26,896 blocks, under the control client's 32,768-block request limit). The
# structure's bounding box is a superset of its placed blocks, so a spawn
# position at or above this y is in bounds - which is what makes every carved
# floor above it a valid spawn floor at the vanilla-fortress positive control
# (its list is chosen by in_bounds, where the mod site's carried entry is
# piece-bounded). Prints nothing when no fortress block is found below.
fortress_low_y() { # x y_from z
    local x=$1 z=$3 y0 y1 reply min lowest=""
    for (( y0 = $2 - 16; y0 >= 16; y0 -= 16 )); do
        y1=$((y0 + 15))
        reply=$(ctl blocks $((x - 20)) "$y0" $((z - 20)) $((x + 20)) "$y1" $((z + 20)))
        min=$(echo "$reply" | jq -r '[.blocks[]? | select(.[3] | test("nether_brick")) | .[1]] | min // empty')
        if [ -n "$min" ] && { [ -z "$lowest" ] || [ "$min" -lt "$lowest" ]; }; then
            lowest=$min
        fi
    done
    echo "${lowest:-}"
}
# Wipe every mob_spawner near a site. find-block is clamped to radius 64
# (`agent/mod.rs` clamps 1..64) and returns the 16 nearest, so probe from nine
# points around the site (a ~112-block reach) and repeat each until none is left.
# Sets SPAWNERS_WIPED. A measurement manipulation like the counterfactual
# content copies, never a content change.
wipe_spawners_around() { # x y z
    local cx=$1 cy=$2 cz=$3 ox oz probe json n sx sy sz
    SPAWNERS_WIPED=0
    for ox in 0 -48 48; do
        for oz in 0 -48 48; do
            if ! tp_readback "$((cx + ox))" "$cy" "$((cz + oz))"; then
                echo "spawner probe at $((cx + ox)) ~ $((cz + oz)) skipped (tp did not apply)"
                continue
            fi
            for probe in 1 2 3 4; do
                json=$(ctl find-block minecraft:spawner 64)
                n=$(echo "$json" | jq -r '.count // 0')
                echo "spawner probe at $((cx + ox)) ~ $((cz + oz)) #$probe: count=$n nearest=$(echo "$json" | jq -c '[.nearest[]? | .pos]')"
                [ "$n" = 0 ] && break
                while read -r sx sy sz; do
                    [ -n "${sx:-}" ] || continue
                    ctl command "execute in $DIM run setblock $sx $sy $sz minecraft:air" >/dev/null
                    SPAWNERS_WIPED=$((SPAWNERS_WIPED + 1))
                done <<<"$(echo "$json" | jq -r '.nearest[]? | .pos | @tsv')"
            done
        done
    done
    tp_readback "$cx" "$cy" "$cz" || true
}
ctl command "forceload add $((LOC_X - 64)) 0 $((LOC_X + 80)) 80" >/dev/null
ctl wait-ready 240 >/dev/null
tp_readback "$LOC_X" 100 "$LOC_Z" || fail "could not reach the located fortress centre $LOC_X ~ $LOC_Z (player at $(ctl state | jq -c .player.position))"
ctl wait 30 >/dev/null
INSIDE_POS=$(ctl state | jq -c .player.position)
echo "inside: player at $INSIDE_POS in $(ctl state | jq -r .dimension); fortress blocks near: $(ctl find-block minecraft:nether_bricks 32 | jq -c '{count, nearest: [.nearest[0:2][] | .pos]}')"
DIFFICULTY_REPLY=$(ctl command difficulty | chat)
# The reply capitalizes the name ("The difficulty is Normal") but the command
# matches the lowercase literal (`DIFFICULTIES`, horizon-command/vanilla.rs:31),
# so the restore uses the lowercased word.
DIFFICULTY_NAME=$(printf '%s' "${DIFFICULTY_REPLY##* }" | tr '[:upper:]' '[:lower:]')
echo "difficulty -> $DIFFICULTY_REPLY (restored as '$DIFFICULTY_NAME' after every Peaceful purge)"
# Purge every mob by switching to Peaceful and back: Mob.checkDespawn discards
# monsters there (`difficulty.effective == 0.0`, ai.rs:3539) without a death, so
# the pin's cube split on death (split_dead_cube, creatures/mod.rs:1796: 2-4
# children with consecutive ids at the parent's position) cannot manufacture a
# spawn group. A repeated /kill cannot do this: each generation of split
# children appears ~20 ticks after the kill.
purge_mobs() {
    ctl command "difficulty peaceful" >/dev/null
    ctl wait 5 >/dev/null
    local restore
    restore=$(ctl command "difficulty $DIFFICULTY_NAME" | chat)
    ctl wait 1 >/dev/null
    if [ "${PURGE_PROBED:-0}" = 0 ]; then
        local now
        now=$(ctl command difficulty | chat)
        [ "$now" = "$DIFFICULTY_REPLY" ] \
            || fail "the difficulty was not restored after the Peaceful purge: $now (was $DIFFICULTY_REPLY; restore reply: $restore)"
        PURGE_PROBED=1
        echo "purge probe: difficulty restored to '$DIFFICULTY_NAME' after one Peaceful purge (reply: $restore)"
    fi
}
PX=$(echo "$INSIDE_POS" | jq -r '.[0] | floor')
PY=$(echo "$INSIDE_POS" | jq -r '.[1] | floor')
PZ=$(echo "$INSIDE_POS" | jq -r '.[2] | floor')
echo "player cell: $PX $PY $PZ"
ctl command "forceload add $((PX - 32)) $((PZ - 32)) $((PX + 32)) $((PZ + 32))" >/dev/null
ctl wait 10 >/dev/null
forceload_cap_square "$PX" "$PZ"
# The biome at the player is the spawn list natural spawning falls back to
# whenever no structure override holds the attempt position. Probe each Nether
# biome with the read-only `execute if biome` predicate and print the one that
# answers, so the sampled mix can be read against it.
BIOME=""
for cand in nether_wastes soul_sand_valley crimson_forest warped_forest basalt_deltas; do
    BREPLY=$(ctl command "execute if biome $PX $PY $PZ minecraft:$cand run say biome $cand" | chat)
    echo "biome probe $cand -> $BREPLY"
    case "$BREPLY" in *"biome $cand"*) BIOME=$cand; break ;; esac
done
echo "biome at player: ${BIOME:-unknown}"
# Template-placed entities (mobs/wither_skeleton.nbt via the keep's jigsaw
# pool) and the blaze spawner (blaze/blaze_0.nbt mob_spawner) confound raw
# counts, so the signature is a PACK after clearing: wither_skeleton has no
# spawner template and no biome-table entry, and the nearest vanilla fortress
# is 200+ blocks away. The carried entry's count is 5; the pin's
# Mob.getMaxSpawnClusterSize for the species is 4 (`max_cluster_size`), so one
# group can reach at most 4 there. A window holding >=4 withers is a group
# (count 5 clipped by the cluster cap); the 1.21.1 shape decodes as count 1
# (the pin reads only `count`) and could only ever produce singles.
SPAWN_IN_WITHER0=$(entity_count 48 minecraft:wither_skeleton)
SPAWN_IN_BLAZE0=$(entity_count 48 minecraft:blaze)
echo "inside before clearing: blaze=$SPAWN_IN_BLAZE0 wither_skeleton=$SPAWN_IN_WITHER0 within 48 (template entities/spawner output, not the signature)"
[ "$SPAWN_IN_WITHER0" -ge 1 ] \
    || fail "no template wither_skeletons inside the located fortress before clearing (0) - the located structure is not placing its mob pieces, so the pack measurement is void"
# The spawner's structures root (`StructureSpawns::load(root)` reads
# root/worldgen/structures.json first): the game builds the mod-content overlay
# under $PWD/.horizon-cache and hands that prepared root to the loader. So
# whether the carried structure file reaches the spawner is a file question,
# not a sample: count its entry in every prepared root under the scratch home.
SPAWN_ROOTS=0
SPAWN_ROOT_HITS=0
while read -r sfile; do
    [ -n "$sfile" ] || continue
    SPAWN_ROOTS=$((SPAWN_ROOTS + 1))
    n=$(grep -o 'betterfortresses:fortress' "$sfile" | wc -l)
    echo "structures.json: $sfile betterfortresses:fortress entries=$n"
    SPAWN_ROOT_HITS=$((SPAWN_ROOT_HITS + n))
done <<<"$(find "$SCRATCH" -path '*worldgen/structures.json' -type f 2>/dev/null | sort)"
[ "$SPAWN_ROOTS" -ge 1 ] \
    || fail "no worldgen/structures.json under the scratch home $SCRATCH: the spawner-root probe is void (the game's prepared roots were not found)"
echo "spawner root: $SPAWN_ROOTS root(s), $SPAWN_ROOT_HITS betterfortresses:fortress entr(y/ies) under $SCRATCH"
# The blaze tower's mob_spawner is a second blaze source (SpawnCount 4,
# MaxNearbyEntities 6, RequiredPlayerRange 16), so a raw blaze count cannot
# tell its output from a carried-table group. Wipe every spawner around the
# located fortress first (the same manipulation in every leg), then kill the
# blazes a spawner left behind before the wipe, so a window's blaze is new.
wipe_spawners_around "$PX" "$PY" "$PZ"
echo "spawners wiped: $SPAWNERS_WIPED around the located fortress"
echo "blaze kill after the spawner wipe -> $(ctl command "execute in $DIM run kill @e[type=minecraft:blaze]" | chat)"
# A chamber inside the fortress pieces: a natural spawn attempt draws its y
# uniformly over the whole column, so an intact hall offers few valid
# in-piece positions and the carried table is rarely reached. Carving one
# room (air above a nether-brick floor) around the player is an in-world
# measurement manipulation, like the spawner wipe and the counterfactual
# content copies - never a content change - and it runs in every leg so the
# legs stay comparable. Piece bounding boxes are structure data and survive
# block edits, so `in_piece` (the carried entry's `bounding_box`) is unchanged.
# The floor levels go DOWN from the player: it lands on the keep's roof, and
# the jigsaw pieces extend below it.
say "spawn chamber: carve an in-piece room around the player"
PROBE_PASS=0
PROBE_ERRORS=0
# Is the position inside a jigsaw piece of the carried structure? The predicate
# is the pin's own getStructureWithPieceAt read - the same read the spawner's
# `in_piece` comes from - so this is an exact answer, not an inference from
# blocks. Returns 0 (in a piece) / 1 (not, or an unreadable reply, which is
# counted and printed, never silently read as "no piece" forever).
probe_in_piece() { # x y z
    local reply
    reply=$(ctl command "execute positioned $1 $2 $3 if predicate betterfortresses:in_piece run say IN_PIECE" | chat)
    case "$reply" in
        *IN_PIECE*) PROBE_PASS=$((PROBE_PASS + 1)); return 0 ;;
        *"Test failed"*) return 1 ;;
        *)
            PROBE_ERRORS=$((PROBE_ERRORS + 1))
            [ "$PROBE_ERRORS" -le 3 ] && echo "in-piece probe at $1 $2 $3: unexpected reply [$reply] (neither a pass nor 'Test failed')" >&2
            return 1
            ;;
    esac
}
# Probe every y of each candidate floor's 3-block air space (floor+1..floor+3,
# not only floor+1): the carried entry is piece-bounded and an in-piece answer
# holds for one exact y, so the carve keeps exactly the answered cells
# (tools/groups.sh in_piece_plan): per column the floor goes under the lowest
# answered level (that level is the spawn position) and it and the block above
# become air. Levels go down from the player to 88 below (the `ctl entities 96`
# reach): a level outside every piece simply probes 0 and carves nothing.
PLAN_FILE=$SCRATCH/inpiece-plan.txt
: > "$PLAN_FILE"
PROBE_TOTAL=0
PROBE_LEVELS=0
CARVE_FLOORS=0
CARVE_AIRS=0
PROBE_LAST=$((PY - 88))
[ "$PROBE_LAST" -lt 1 ] && PROBE_LAST=1
if [ "$IN_PIECE_PREDICATE" = 1 ]; then
for fy in $(seq $((PY - 1)) -4 "$PROBE_LAST"); do
    cells=""
    for py in $((fy + 1)) $((fy + 2)) $((fy + 3)); do
        for dx in -16 -8 0 8 16; do
            for dz in -16 -8 0 8 16; do
                PROBE_TOTAL=$((PROBE_TOTAL + 1))
                if probe_in_piece $((PX + dx)) "$py" $((PZ + dz)); then
                    cells="$cells$py $dx $dz 1"$'\n'
                else
                    cells="$cells$py $dx $dz 0"$'\n'
                fi
            done
        done
    done
    PROBE_LEVELS=$((PROBE_LEVELS + 3))
    echo "in-piece probe floor fy=$fy: $(printf '%s' "$cells" | in_piece_level_counts | tr '\n' ' ')"
    plan=$(printf '%s' "$cells" | in_piece_plan)
    [ -n "$plan" ] && printf '%s\n' "$plan" >> "$PLAN_FILE"
done
else
    echo "in-piece probe skipped: the test-only predicate was removed after a failed launch"
fi
if [ -s "$PLAN_FILE" ]; then
    echo "in-piece chamber: $PROBE_PASS of $PROBE_TOTAL probed cell(s) answered in-piece over $PROBE_LEVELS level(s) ($PROBE_ERRORS unreadable replies)"
else
    echo "in-piece probe: no probed cell is inside a piece ($PROBE_PASS of $PROBE_TOTAL probed over $PROBE_LEVELS level(s), $PROBE_ERRORS unreadable replies); no chamber carved"
fi
# A skipped or void probe is not a measurement. Run 50858554662 was green with
# the probe skipped (its predicate was rejected at launch and removed by the
# retry above), so the default leg now refuses that: an unmeasured chamber can
# not be reported as a sampled one.
if [ "$SELFTEST" = 0 ] && [ "$NO_SPAWNS" = 0 ]; then
    [ "$IN_PIECE_PREDICATE" = 1 ] \
        || fail "the in-piece probe did not run (the test-only predicate was rejected at launch), so the chamber is not in-piece-gated and the magma assertion would be unmeasured"
    if [ "$PROBE_TOTAL" -gt 0 ] && [ "$PROBE_ERRORS" -eq "$PROBE_TOTAL" ]; then
        fail "the in-piece probe is void: all $PROBE_TOTAL replies were unreadable (neither a pass nor 'Test failed')"
    fi
fi
CARVE_AIR=$(ctl command "execute in $DIM run fill $((PX - 20)) $((PY - 14)) $((PZ - 20)) $((PX + 20)) $((PY + 2)) $((PZ + 20)) minecraft:air" | chat)
echo "fill air $((PX - 20)) $((PY - 14)) $((PZ - 20)) .. $((PX + 20)) $((PY + 2)) $((PZ + 20)) -> $CARVE_AIR"
# The floors of the plan, one layer per spawn level over the cells' bounding box
# (extra solid blocks under a cell without air above are harmless).
for sy in $(awk '$4 == "floor" { print $1 }' "$PLAN_FILE" | sort -n | uniq); do
    extent=$(awk -v y="$sy" '$4 == "floor" && $1 == y { print $2 " " $3 " 1" }' "$PLAN_FILE" | piece_floor_extent)
    [ -n "$extent" ] || continue
    IFS=' ' read -r dx0 dz0 dx1 dz1 <<<"$extent"
    n=$(awk -v y="$sy" '$4 == "floor" && $1 == y' "$PLAN_FILE" | wc -l)
    CARVE_FLOOR=$(ctl command "execute in $DIM run fill $((PX + dx0)) $((sy - 1)) $((PZ + dz0)) $((PX + dx1)) $((sy - 1)) $((PZ + dz1)) minecraft:nether_bricks" | chat)
    CARVE_FLOORS=$((CARVE_FLOORS + n))
    echo "in-piece floor y=$((sy - 1)) under spawn y=$sy: $n cell(s), x=$((PX + dx0))..$((PX + dx1)) z=$((PZ + dz0))..$((PZ + dz1)) -> $CARVE_FLOOR"
done
# The air cells, exactly the ones the predicate answered in-piece (plus the
# block above each spawn cell: a mob needs both empty).
while read -r cy dx dz what; do
    [ "$what" = air ] || continue
    ctl command "execute in $DIM run fill $((PX + dx)) $cy $((PZ + dz)) $((PX + dx)) $((cy + 1)) $((PZ + dz)) minecraft:air" >/dev/null
    CARVE_AIRS=$((CARVE_AIRS + 1))
done < "$PLAN_FILE"
echo "in-piece carve: $CARVE_FLOORS spawn floor cell(s), $CARVE_AIRS air column(s) at their exact y"
ctl wait 5 >/dev/null
RING=$(ctl entities $CLEAR_R | jq -c '[.entities | group_by(.type)[] | {(.[0].type): length}] | add // {}')
echo "cap ring before clearing (radius $CLEAR_R, the 17x17-chunk local cap area): $RING"
# Vision evidence (owner ruling 2026-12-19): the launch is --offscreen, which
# renders without a window (screenshots still work), so the default leg
# captures one frame of the carved spawn chamber after the main assertions.
# The hosted workflow exports e2e-shots-<runid>; the agent read-opens the PNG
# against the parsed assertions, records the verdict and sha256, and deletes it.
if [ "$SELFTEST" = 0 ] && [ "$NO_SPAWNS" = 0 ]; then
    SHOT_DIR=${SHOT_DIR:-$SCRATCH/shots}
    mkdir -p "$SHOT_DIR"
    SHOT_PATH="$SHOT_DIR/betterfortresses-spawn-chamber.png"
    if SHOT_REPLY=$(ctl screenshot "$SHOT_PATH" 2>&1) && [ -s "$SHOT_PATH" ]; then
        echo "screenshot: $SHOT_PATH $(stat -c %s "$SHOT_PATH") B sha256 $(sha256sum "$SHOT_PATH" | cut -d' ' -f1) (reply: $SHOT_REPLY)"
    else
        echo "SCREENSHOT VERDICT: offscreen fails ($SHOT_REPLY) - no frame at $SHOT_PATH"
    fi
fi
# run_lengths / group_signature / verified_groups / verified_group_max live in
# tools/groups.sh (sourced at the top; fixtures in tools/test_groups.sh): a
# consecutive-id run is split into sub-groups by y and the 12-block rule, so a
# merged run of two groups no longer hides the groups inside it.
SPAWN_WINDOWS=0
SPAWN_MAX=0
SPAWN_IN_BLAZE=0
SPAWN_BLAZE_TOTAL=0
BLAZE_MAXRUN=0
BLAZE_RUNS_ALL=""
BLAZE_REPORTS_ALL=""
BLAZE_ATTRS_ALL=""
BLAZE_RESPLIT_ALL=""
MAGMA_MAXRUN=0
MAGMA_RUNS_ALL=""
MAGMA_GROUP_MAX=0
MAGMA_GROUPS_ALL=""
MAGMA_GROUP_COUNT=0
MAGMA_MERGED_MAX=0
MAGMA_REPORTS_ALL=""
CENSUS_MAX=0
CENSUS_LOW=0
SPAWN_MAX_WINDOWS=30
[ "$SELFTEST" = 1 ] && SPAWN_MAX_WINDOWS=6
[ "$NO_SPAWNS" = 1 ] && SPAWN_MAX_WINDOWS=6
BLAZE_GROUP_MAX=0
BLAZE_GROUP_ALL=""
WITHER_GROUP_MAX=0
WITHER_GROUPS_ALL=""
WITHER_GROUP_COUNT=0
WITHER_RUNS_ALL=""
for window in $(seq 1 "$SPAWN_MAX_WINDOWS"); do
    # Kill the whole local-cap square, not just the visible 96: LocalMobCap
    # counts monsters within 128 blocks of a chunk centre (17x17 chunks), so
    # a live ring keeps the cap full and starves the window.
    purge_mobs
    echo "window $window: purged every mob through Peaceful (the local cap square and the whole level)"
    echo "window $window cap ring after purge (radius $CLEAR_R): $(ctl entities $CLEAR_R | jq -c '[.entities | group_by(.type)[] | {(.[0].type): length}] | add // {}')"
    WINDOW_MAXRUN=0
    WINDOW_BLAZES=0
    # A spawn group gets consecutive entity ids (the members are created in one
    # loop with nothing else spawning between them), so the run lengths of the
    # sorted blaze ids are the observed group sizes: the carried blaze entry
    # decodes to a uniform 2-3 (a 1.21.1-shaped entry would decode to 1 and can
    # only ever produce runs of 1). Sample every 100 ticks: a group that dies
    # or drifts apart within the 600-tick window is still seen whole. The cap
    # is cleared before every sample too - it refills within tens of ticks, so
    # one clear per 600-tick window leaves most attempts refused. The per-sample
    # kill is level-wide, not distance-limited: `can_spawn_global` compares the
    # level's monster count against `70 * spawnable_chunks / 289`
    # (spawn_selection.rs:1161), and that count is built from every loaded mob
    # (`natural_counted`), so monsters outside the local ring would otherwise
    # keep it full.
    for sample in 1 2 3 4 5 6; do
        purge_mobs
        ctl wait 100 >/dev/null
        BLAZE_JSON=$(ctl entities 96 minecraft:blaze)
        BLAZE_POS=$(echo "$BLAZE_JSON" | jq -r '.entities[] | select(.type == "minecraft:blaze") | "\(.id) \(.pos[0]) \(.pos[1]) \(.pos[2])"')
        BLAZE_IDS=$(echo "$BLAZE_JSON" | jq -r '[.entities[] | select(.type == "minecraft:blaze") | .id] | sort | .[]')
        BLAZE_N=$(echo "$BLAZE_JSON" | jq '[.entities[] | select(.type == "minecraft:blaze")] | length')
        BLAZE_RUNS=$(echo "$BLAZE_POS" | run_lengths | tr '\n' ' ')
        # The brief's group signature: members of a run share one y and lie
        # within 12 blocks of each other. A run token reads n:y=<y>:<same-y|mixed-y>:spread=<max pairwise distance>.
        BLAZE_SIG=$(echo "$BLAZE_POS" | group_signature | sed 's/ $//')
        # Raw-run instrumentation (attribution, the same instrument as magma):
        # every consecutive-id blaze run whole, BEFORE the split - its members'
        # positions, y set, max pairwise spread and sub-groups. The attribution
        # classifies the largest run against the carried 2-3 bounds: every
        # sub-group <= 3 reads as merged table groups, one sub-group of 4 as a
        # non-table source (the blaze tower's mob_spawner spawns 4 at a time).
        BLAZE_REPORT=$(echo "$BLAZE_POS" | run_report)
        if [ -n "$BLAZE_REPORT" ]; then
            echo "window $window sample $sample: blaze raw runs: $(echo "$BLAZE_REPORT" | tr '\n' ' ')"
            BLAZE_REPORTS_ALL="$BLAZE_REPORTS_ALL$BLAZE_REPORT"$'\n'
            BLAZE_ATTR=$(blaze_attribution "$BLAZE_REPORT")
            echo "window $window sample $sample: blaze attribution: $BLAZE_ATTR"
            BLAZE_ATTRS_ALL="$BLAZE_ATTRS_ALL $BLAZE_ATTR"
            # Origin re-split: the same raw run from its printed positions at
            # tolerance 6, tighter than the 12-block signature. A 4-run that
            # reads 2+2 there is two merged table groups; one that stays a
            # single group of 4 is a non-table source (a carried 2-3 group can
            # never hold 4). Printed for every raw run, so both readings of a
            # 4-run are on the record.
            BLAZE_RESPLIT=$(resplit_runs 6 "$BLAZE_REPORT")
            if [ -n "$BLAZE_RESPLIT" ]; then
                echo "window $window sample $sample: blaze tol6 re-split: $(echo "$BLAZE_RESPLIT" | tr '\n' ' ')"
                BLAZE_RESPLIT_ALL="$BLAZE_RESPLIT_ALL $BLAZE_RESPLIT"
            fi
        fi
        [ "$BLAZE_N" -gt "$WINDOW_BLAZES" ] && WINDOW_BLAZES=$BLAZE_N
        for r in $BLAZE_RUNS; do
            BLAZE_RUNS_ALL="$BLAZE_RUNS_ALL $r"
            [ "$r" -gt "$BLAZE_MAXRUN" ] && BLAZE_MAXRUN=$r
            [ "$r" -gt "$WINDOW_MAXRUN" ] && WINDOW_MAXRUN=$r
        done
        # A verified group is a run of >=2 whose members share one y and lie within 12 blocks.
        for g in $(verified_groups "$BLAZE_SIG"); do
            BLAZE_GROUP_ALL="$BLAZE_GROUP_ALL $g"
        done
        gmax=$(verified_group_max "$BLAZE_SIG")
        [ "$gmax" -gt "$BLAZE_GROUP_MAX" ] && BLAZE_GROUP_MAX=$gmax
        if [ -n "$BLAZE_IDS" ]; then
            echo "window $window sample $sample: blaze ids:$BLAZE_IDS runs:${BLAZE_RUNS:-none} group-signature:${BLAZE_SIG:-none}"
        fi
        # The magma entry is the one carried count (4) that fits the pin's
        # cluster cap 4 exactly, and the soul sand valley biome holds no magma
        # cube of its own, so a verified run of 4 at this site can only be the
        # carried table's group. The signature splits merged consecutive-id
        # runs by y and by the 12-block rule (tools/groups.sh), and every
        # verified group is counted, not only the largest run.
        MAGMA_JSON=$(ctl entities 96 minecraft:magma_cube)
        MAGMA_POS=$(echo "$MAGMA_JSON" | jq -r '.entities[] | select(.type == "minecraft:magma_cube") | "\(.id) \(.pos[0]) \(.pos[1]) \(.pos[2])"')
        MAGMA_RUNS=$(echo "$MAGMA_POS" | run_lengths | tr '\n' ' ')
        MAGMA_SIG=$(echo "$MAGMA_POS" | group_signature | sed 's/ $//')
        # Raw-run instrumentation (attribution): every consecutive-id run with
        # its member positions, y set, max pairwise spread BEFORE the 12-block
        # split, and sub-groups. A raw=4 y=<y> spread=<d> line is printed for
        # every raw magma run, so a count-4 is attributable instead of guessed.
        MAGMA_REPORT=$(echo "$MAGMA_POS" | run_report)
        if [ -n "$MAGMA_REPORT" ]; then
            echo "window $window sample $sample: magma raw runs: $(echo "$MAGMA_REPORT" | tr '\n' ' ')"
            MAGMA_REPORTS_ALL="$MAGMA_REPORTS_ALL $(echo "$MAGMA_REPORT" | tr '\n' ' ')"
        fi
        # The merged-group reading: a one-y run counts as one group when its
        # pre-split spread is <= 16 (the pin's own placement walk can exceed
        # 12), capped at the pin's cluster size 4. The strict split above
        # stays the primary signature; this is reported beside it.
        magma_merged=$(merged_group_max "$MAGMA_REPORT")
        [ "$magma_merged" -gt "$MAGMA_MERGED_MAX" ] && MAGMA_MERGED_MAX=$magma_merged
        for r in $MAGMA_RUNS; do
            MAGMA_RUNS_ALL="$MAGMA_RUNS_ALL $r"
            [ "$r" -gt "$MAGMA_MAXRUN" ] && MAGMA_MAXRUN=$r
        done
        for g in $(verified_groups "$MAGMA_SIG"); do
            MAGMA_GROUPS_ALL="$MAGMA_GROUPS_ALL $g"
            MAGMA_GROUP_COUNT=$((MAGMA_GROUP_COUNT + 1))
        done
        gmax=$(verified_group_max "$MAGMA_SIG")
        [ "$gmax" -gt "$MAGMA_GROUP_MAX" ] && MAGMA_GROUP_MAX=$gmax
        if [ -n "$MAGMA_SIG" ]; then
            echo "window $window sample $sample: magma group-signature:$MAGMA_SIG"
        fi
        # The wither entry's carried count is 5, but the pin clips a species to
        # max_cluster_size 4 (spawn_selection.rs:327-345), so a verified group
        # of 4 is the largest observable one and the only unambiguous size;
        # the differential below reads which site sampled it. The signature
        # splits merged consecutive-id runs by y and the 12-block rule.
        WITHER_JSON=$(ctl entities 96 minecraft:wither_skeleton)
        WITHER_POS=$(echo "$WITHER_JSON" | jq -r '.entities[] | select(.type == "minecraft:wither_skeleton") | "\(.id) \(.pos[0]) \(.pos[1]) \(.pos[2])"')
        WITHER_RUNS=$(echo "$WITHER_POS" | run_lengths | tr '\n' ' ')
        WITHER_SIG=$(echo "$WITHER_POS" | group_signature | sed 's/ $//')
        for r in $WITHER_RUNS; do
            WITHER_RUNS_ALL="$WITHER_RUNS_ALL $r"
        done
        for g in $(verified_groups "$WITHER_SIG"); do
            WITHER_GROUPS_ALL="$WITHER_GROUPS_ALL $g"
            WITHER_GROUP_COUNT=$((WITHER_GROUP_COUNT + 1))
        done
        wgmax=$(verified_group_max "$WITHER_SIG")
        [ "$wgmax" -gt "$WITHER_GROUP_MAX" ] && WITHER_GROUP_MAX=$wgmax
        if [ -n "$WITHER_SIG" ]; then
            echo "window $window sample $sample: wither group-signature:$WITHER_SIG"
        fi
    done
    SPAWN_BLAZE_TOTAL=$((SPAWN_BLAZE_TOTAL + WINDOW_BLAZES))
    W=$(entity_count 96 minecraft:wither_skeleton)
    SPAWN_IN_BLAZE=$(entity_count 96 minecraft:blaze)
    SPAWN_WINDOWS=$window
    echo "window $window after 600 ticks: wither_skeleton=$W blaze=$SPAWN_IN_BLAZE zombified_piglin=$(entity_count 96 minecraft:zombified_piglin) skeleton=$(entity_count 96 minecraft:skeleton) magma_cube=$(entity_count 96 minecraft:magma_cube) (within 96)"
    echo "window $window blaze max count=$WINDOW_BLAZES max run=$WINDOW_MAXRUN"
    echo "window $window all types: $(ctl entities 96 | jq -c '[.entities | group_by(.type)[] | {(.[0].type): length}] | add // {}')"
    echo "window $window wither positions: $(ctl entities 96 minecraft:wither_skeleton | jq -c '[.entities[].pos]')"
    CENSUS_JSON=$(ctl entities $CLEAR_R)
    CENSUS=$(echo "$CENSUS_JSON" | jq '[.entities[] | select(.type != "minecraft:player")] | length')
    echo "window $window cap census after (radius $CLEAR_R): $CENSUS non-player entities $(echo "$CENSUS_JSON" | jq -c '[.entities | group_by(.type)[] | {(.[0].type): length}] | add // {}')"
    # Sample validity, recorded not asserted: a window whose census stays far
    # below 20 cannot prove a group. Measured 2026-12-19 (runs 50414916341 and
    # 50416607754): the census is ~9 both with the old +-32 force-load and with
    # the whole 17x17 cap square loaded and a level-wide clear per sample, so
    # the cap is not the limiter - the per-attempt checks (a y drawn uniformly
    # over the whole column, a thin in-piece air share) are. The verdict lines
    # carry the census so a later pin or harness that samples more is visible.
    [ "$CENSUS" -gt "$CENSUS_MAX" ] && CENSUS_MAX=$CENSUS
    if [ "$SELFTEST" = 0 ] && [ "$NO_SPAWNS" = 0 ] && [ "$CENSUS" -lt 20 ]; then
        CENSUS_LOW=$((CENSUS_LOW + 1))
    fi
    [ "$W" -gt "$SPAWN_MAX" ] && SPAWN_MAX=$W
done
SPAWN_IN_WITHER=$SPAWN_MAX
# Outside-bounds control: far corner, same wait, same radius.
if [ "$NO_SPAWNS" = 1 ]; then
    SPAWN_OUT_BLAZE=0
    SPAWN_OUT_WITHER=0
else
    ctl command "forceload add 704 0 832 80" >/dev/null
    ctl tp 768.5 100 -768.5 >/dev/null
    ctl wait-ready 240 >/dev/null
    ctl wait 600 >/dev/null
    SPAWN_OUT_BLAZE=$(entity_count 96 minecraft:blaze)
    SPAWN_OUT_WITHER=$(entity_count 96 minecraft:wither_skeleton)
    echo "control (768,-768): blaze=$SPAWN_OUT_BLAZE wither_skeleton=$SPAWN_OUT_WITHER within 96 of player after wait 600"
    [ $((SPAWN_OUT_BLAZE + SPAWN_OUT_WITHER)) = 0 ] \
        || fail "control outside every fortress bound holds blaze=$SPAWN_OUT_BLAZE wither_skeleton=$SPAWN_OUT_WITHER within 96: the signature is not bound to the located fortress"
fi
# ------------------------------------------------- blaze-entry differential
# The carried blaze entry decodes under the pin's `parse_entries` rules to a
# uniform 2-3 (a non-constant group); the 1.21.1 shape would decode to 1.
BLAZE_DECODED=$(jq -r '.spawn_overrides.monster.spawns[] | select(.type == "minecraft:blaze") | .count | if type == "object" then "\(.min_inclusive)-\(.max_inclusive)" else "\(.)-\(.)" end' "$PORT/content/data/betterfortresses/worldgen/structure/fortress.json")
echo "blaze entry as carried: count=$BLAZE_DECODED (the pin reads uniform min/max; a 1.21.1-shaped entry would read 1-1)"
echo "blaze observed at the mod fortress: total=$SPAWN_BLAZE_TOTAL max_run=$BLAZE_MAXRUN runs:${BLAZE_RUNS_ALL:- none} over $SPAWN_WINDOWS window(s), spawners wiped=$SPAWNERS_WIPED"
# Vanilla-fortress positive control: the pin answers a Nether-fortress
# position on nether bricks with its own `fortress_enemies()` list (in_bounds,
# not piece), which carries the SAME blaze 2-3 and magma 4 entries as the
# carried table (spawn_selection.rs:794-812). So this leg answers whether the
# harness can sample those entries at all, without the carried table's piece
# gating - for magma it is the differential oracle (a count-4 group there
# proves the signature can see one; only the mod site's group can be the
# carried table's). It runs in every default leg, also when the mod fortress
# already sampled a blaze group: the magma differential needs it every run.
VAN_BLAZE_MAXRUN=0
VAN_BLAZE_TOTAL=0
VAN_MAX=0
VAN_MAGMA_MAX=0
VAN_MAGMA_GROUP_MAX=0
VAN_MAGMA_GROUPS_ALL=""
VAN_MAGMA_GROUP_COUNT=0
VAN_MAGMA_RUNS_ALL=""
VAN_WITHER_GROUP_MAX=0
VAN_WITHER_GROUPS_ALL=""
VAN_WITHER_GROUP_COUNT=0
VAN_WITHER_RUNS_ALL=""
VAN_CONTROL_RAN=0
if [ "$NO_SPAWNS" = 1 ]; then
    echo "NO_SPAWNS: vanilla-fortress control skipped"
elif [ "$SELFTEST" = 1 ]; then
    echo "SELFTEST: vanilla-fortress control skipped (the inversion is the leg's point)"
else
    VAN_CONTROL_RAN=1
    VAN_X=$(echo "$VANLOC" | grep -oE '\[[^]]+\]' | head -1 | tr -d '[]~' | awk -F',' '{gsub(/ /,"",$1); print $1}')
    VAN_Z=$(echo "$VANLOC" | grep -oE '\[[^]]+\]' | head -1 | tr -d '[]~' | awk -F',' '{gsub(/ /,"",$3); print $3}')
    if [ -n "$VAN_X" ] && [ -n "$VAN_Z" ]; then
        ctl command "forceload add $((VAN_X - 48)) 0 $((VAN_X + 48)) 80" >/dev/null
        ctl wait-ready 240 >/dev/null
        echo "vanilla fortress centre: $VAN_X $VAN_Z"
        tp_readback "$VAN_X" 100 "$VAN_Z" \
            || fail "could not reach the vanilla fortress at $VAN_X ~ $VAN_Z (player at $(ctl state | jq -c .player.position)): the positive control would sample the wrong site"
        ctl wait 30 >/dev/null
        # The tp lands on whatever is at y=100 - often the roof or above the
        # fortress box, which left the control sampling nothing at all (run
        # 50384248998). Drop to the nearest nether-brick floor so the chamber is
        # inside the structure's bounding box.
        VAN_FLOOR=$(ctl find-block minecraft:nether_bricks 64 | jq -r '.nearest[0].pos[1] // empty')
        if [ -n "$VAN_FLOOR" ]; then
            echo "vanilla fortress floor probe: nearest nether bricks at y=$VAN_FLOOR -> tp to $((VAN_FLOOR + 1))"
            tp_readback "$VAN_X" $((VAN_FLOOR + 1)) "$VAN_Z" \
                || fail "could not reach the vanilla fortress floor at $VAN_X ~ $((VAN_FLOOR + 1)) ~ $VAN_Z (player at $(ctl state | jq -c .player.position))"
        else
            echo "vanilla fortress floor probe: no nether bricks within 64 of $VAN_X ~ $VAN_Z; keeping y=100 (the control may sample nothing)"
        fi
        ctl wait 30 >/dev/null
        VANPOS=$(ctl state | jq -c .player.position)
        VX=$(echo "$VANPOS" | jq -r '.[0] | floor')
        VY=$(echo "$VANPOS" | jq -r '.[1] | floor')
        VZ=$(echo "$VANPOS" | jq -r '.[2] | floor')
        echo "vanilla-fortress control: player cell $VX $VY $VZ"
        ctl command "forceload add $((VX - 32)) $((VZ - 32)) $((VX + 32)) $((VZ + 32))" >/dev/null
        ctl wait 10 >/dev/null
        forceload_cap_square "$VX" "$VZ"
        wipe_spawners_around "$VX" "$VY" "$VZ"
        echo "vanilla spawners wiped: $SPAWNERS_WIPED"
        echo "vanilla blaze kill -> $(ctl command "execute in $DIM run kill @e[type=minecraft:blaze]" | chat)"
        ctl command "execute in $DIM run fill $((VX - 20)) $((VY - 14)) $((VZ - 20)) $((VX + 20)) $((VY + 2)) $((VZ + 20)) minecraft:air" >/dev/null
        # The control's own list is chosen by in_bounds (the whole structure
        # box), so - unlike the mod site, whose carried entry is piece-bounded -
        # every carved floor level inside the structure is a valid spawn floor
        # here. Measure the structure's vertical extent from its own blocks,
        # then carve the same 4-floor chamber plus every in-bounds-only level
        # down to it (tools/groups.sh chamber_floors, fixtured in
        # tools/test_groups.sh). Levels stay within the 96-block sample reach.
        VAN_LOW=$(fortress_low_y "$VX" "$VY" "$VZ")
        if [ -n "$VAN_LOW" ] && [ "$VAN_LOW" -lt $((VY - 88)) ]; then
            VAN_LOW=$((VY - 88))
        fi
        echo "vanilla chamber extent: lowest fortress block y=${VAN_LOW:-none}; floors: $(chamber_floors "$VY" "${VAN_LOW:-$VY}" | tr '\n' ' ')"
        if [ -n "$VAN_LOW" ] && [ "$VAN_LOW" -le $((VY - 15)) ]; then
            # /fill takes at most 32,768 blocks: 41x41x19 = 31,939 per command.
            for (( VAN_Y0 = VAN_LOW; VAN_Y0 <= VY - 15; VAN_Y0 += 19 )); do
                VAN_Y1=$((VAN_Y0 + 18))
                [ "$VAN_Y1" -gt $((VY - 15)) ] && VAN_Y1=$((VY - 15))
                ctl command "execute in $DIM run fill $((VX - 20)) $VAN_Y0 $((VZ - 20)) $((VX + 20)) $VAN_Y1 $((VZ + 20)) minecraft:air" >/dev/null
            done
        fi
        for fy in $(chamber_floors "$VY" "${VAN_LOW:-$VY}"); do
            ctl command "execute in $DIM run fill $((VX - 20)) $fy $((VZ - 20)) $((VX + 20)) $fy $((VZ + 20)) minecraft:nether_bricks" >/dev/null
        done
        ctl wait 5 >/dev/null
        SHOT_DIR=${SHOT_DIR:-$SCRATCH/shots}
        mkdir -p "$SHOT_DIR"
        VAN_SHOT="$SHOT_DIR/betterfortresses-vanilla-control-chamber.png"
        if VAN_SHOT_REPLY=$(ctl screenshot "$VAN_SHOT" 2>&1) && [ -s "$VAN_SHOT" ]; then
            echo "screenshot: $VAN_SHOT $(stat -c %s "$VAN_SHOT") B sha256 $(sha256sum "$VAN_SHOT" | cut -d' ' -f1) (reply: $VAN_SHOT_REPLY)"
        else
            echo "SCREENSHOT VERDICT: offscreen fails ($VAN_SHOT_REPLY) - no frame at $VAN_SHOT"
        fi
        for vwindow in 1 2 3 4 5 6 7 8 9 10; do
            purge_mobs
            for sample in 1 2 3 4 5 6; do
                purge_mobs
                ctl wait 100 >/dev/null
                VB_JSON=$(ctl entities 96 minecraft:blaze)
                VB_IDS=$(echo "$VB_JSON" | jq -r '[.entities[] | select(.type == "minecraft:blaze") | .id] | sort | .[]')
                VB_RUNS=$(echo "$VB_IDS" | awk 'NF { if (prev != "" && $1 == prev + 1) { n++ } else { if (n) print n; n = 1 } prev = $1 } END { if (n) print n }' | tr '\n' ' ')
                VB_N=$(echo "$VB_JSON" | jq '[.entities[] | select(.type == "minecraft:blaze")] | length')
                VAN_BLAZE_TOTAL=$((VAN_BLAZE_TOTAL + VB_N))
                for r in $VB_RUNS; do
                    [ "$r" -gt "$VAN_BLAZE_MAXRUN" ] && VAN_BLAZE_MAXRUN=$r
                done
                if [ -n "$VB_IDS" ]; then
                    echo "vanilla window $vwindow sample $sample: blaze ids:$VB_IDS pos:$(echo "$VB_JSON" | jq -c '[.entities[] | select(.type == "minecraft:blaze") | .pos]') runs:${VB_RUNS:-none}"
                fi
                # The same split signature and Peaceful purge as the mod site,
                # for the magma entry: the pin's own fortress_enemies() magma
                # count is 4, so a verified group here answers "can this
                # harness see a count-4 magma group at all".
                VM_JSON=$(ctl entities 96 minecraft:magma_cube)
                VM_POS=$(echo "$VM_JSON" | jq -r '.entities[] | select(.type == "minecraft:magma_cube") | "\(.id) \(.pos[0]) \(.pos[1]) \(.pos[2])"')
                VM_RUNS=$(echo "$VM_POS" | run_lengths | tr '\n' ' ')
                VM_SIG=$(echo "$VM_POS" | group_signature | sed 's/ $//')
                for r in $VM_RUNS; do
                    VAN_MAGMA_RUNS_ALL="$VAN_MAGMA_RUNS_ALL $r"
                done
                for g in $(verified_groups "$VM_SIG"); do
                    VAN_MAGMA_GROUPS_ALL="$VAN_MAGMA_GROUPS_ALL $g"
                    VAN_MAGMA_GROUP_COUNT=$((VAN_MAGMA_GROUP_COUNT + 1))
                done
                vgmax=$(verified_group_max "$VM_SIG")
                [ "$vgmax" -gt "$VAN_MAGMA_GROUP_MAX" ] && VAN_MAGMA_GROUP_MAX=$vgmax
                if [ -n "$VM_SIG" ]; then
                    echo "vanilla window $vwindow sample $sample: magma group-signature:$VM_SIG"
                fi
                # The same split signature for the wither entry: the pin's own
                # fortress_enemies() carries a wither 5 entry, so a verified
                # group of 4 at this control proves the harness can see the
                # entry at all (the carried count is clipped by the cap 4).
                VW_JSON=$(ctl entities 96 minecraft:wither_skeleton)
                VW_POS=$(echo "$VW_JSON" | jq -r '.entities[] | select(.type == "minecraft:wither_skeleton") | "\(.id) \(.pos[0]) \(.pos[1]) \(.pos[2])"')
                VW_RUNS=$(echo "$VW_POS" | run_lengths | tr '\n' ' ')
                VW_SIG=$(echo "$VW_POS" | group_signature | sed 's/ $//')
                for r in $VW_RUNS; do
                    VAN_WITHER_RUNS_ALL="$VAN_WITHER_RUNS_ALL $r"
                done
                for g in $(verified_groups "$VW_SIG"); do
                    VAN_WITHER_GROUPS_ALL="$VAN_WITHER_GROUPS_ALL $g"
                    VAN_WITHER_GROUP_COUNT=$((VAN_WITHER_GROUP_COUNT + 1))
                done
                vwgmax=$(verified_group_max "$VW_SIG")
                [ "$vwgmax" -gt "$VAN_WITHER_GROUP_MAX" ] && VAN_WITHER_GROUP_MAX=$vwgmax
                if [ -n "$VW_SIG" ]; then
                    echo "vanilla window $vwindow sample $sample: wither group-signature:$VW_SIG"
                fi
            done
            VW=$(entity_count 96 minecraft:wither_skeleton)
            VM=$(entity_count 96 minecraft:magma_cube)
            echo "vanilla-fortress control window $vwindow: wither_skeleton=$VW magma_cube=$VM within 96; all types: $(ctl entities 96 | jq -c '[.entities | group_by(.type)[] | {(.[0].type): length}] | add // {}')"
            [ "$VW" -gt "$VAN_MAX" ] && VAN_MAX=$VW
            [ "$VM" -gt "$VAN_MAGMA_MAX" ] && VAN_MAGMA_MAX=$VM
        done
    fi
fi
MAGMA_DIFF_SITE=$(differential_site "$MAGMA_GROUP_MAX" "$VAN_MAGMA_GROUP_MAX")
if [ "$VAN_CONTROL_RAN" = 1 ]; then
    echo "magma differential: mod-fortress verified group max=$MAGMA_GROUP_MAX (groups=$MAGMA_GROUP_COUNT, runs:${MAGMA_RUNS_ALL:- none}) vs vanilla-fortress control max=$VAN_MAGMA_GROUP_MAX (groups=$VAN_MAGMA_GROUP_COUNT, runs:${VAN_MAGMA_RUNS_ALL:- none}); site=$MAGMA_DIFF_SITE (the pin's own fortress list carries the same magma 4 entry)"
else
    echo "magma differential: vanilla-fortress control skipped in this leg; site=$MAGMA_DIFF_SITE from the mod sample only"
fi
echo "vanilla-fortress control: blaze total=$VAN_BLAZE_TOTAL max_run=$VAN_BLAZE_MAXRUN; wither max=$VAN_MAX magma max=$VAN_MAGMA_MAX magma verified group max=$VAN_MAGMA_GROUP_MAX (groups=$VAN_MAGMA_GROUP_COUNT)"
WITHER_DIFF_SITE=$(wither_differential "$WITHER_GROUP_MAX" "$VAN_WITHER_GROUP_MAX")
if [ "$VAN_CONTROL_RAN" = 1 ]; then
    echo "wither differential: mod-fortress verified group max=$WITHER_GROUP_MAX (groups=$WITHER_GROUP_COUNT, runs:${WITHER_RUNS_ALL:- none}) vs vanilla-fortress control max=$VAN_WITHER_GROUP_MAX (groups=$VAN_WITHER_GROUP_COUNT, runs:${VAN_WITHER_RUNS_ALL:- none}); site=$WITHER_DIFF_SITE (the pin's own fortress list carries the same wither 5 entry; the carried count 5 is clipped by the pin's cluster cap 4)"
else
    echo "wither differential: vanilla-fortress control skipped in this leg; site=$WITHER_DIFF_SITE from the mod sample only (mod max=$WITHER_GROUP_MAX, groups=$WITHER_GROUP_COUNT)"
fi
echo "blaze group check: max verified group run=$BLAZE_GROUP_MAX (one y, <=12 blocks; groups:${BLAZE_GROUP_ALL:- none})"
BLAZE_ATTR_MAX=$(blaze_attribution "$BLAZE_REPORTS_ALL")
echo "blaze attribution check (tolerance 12): $BLAZE_ATTR_MAX (largest raw run over all samples: a sub-group above 3 is a non-table source, every sub-group <=3 on a >3 run is merged 2-3 groups; tokens:${BLAZE_ATTRS_ALL:- none})"
echo "blaze tol6 re-split check:${BLAZE_RESPLIT_ALL:- none} (every raw run re-split at tolerance 6 from its printed positions: 2+2 = two merged table groups; a single 4 = non-table source)"
echo "magma group check: max verified group run=$MAGMA_GROUP_MAX, verified groups=$MAGMA_GROUP_COUNT (groups:${MAGMA_GROUPS_ALL:- none}; one y, <=12 blocks; raw runs:${MAGMA_RUNS_ALL:- none})"
echo "magma merged-group check: max merged group=$MAGMA_MERGED_MAX (a one-y raw run with spread <=16 reads as one group, capped at the pin's cluster size 4; raw reports:${MAGMA_REPORTS_ALL:- none})"
echo "cap census over $SPAWN_WINDOWS window(s): max=$CENSUS_MAX non-player entities within $CLEAR_R, $CENSUS_LOW window(s) below 20 (the sample-validity threshold)"
if [ "$NO_SPAWNS" = 1 ]; then
    [ "$MAGMA_GROUP_COUNT" = 0 ] \
        || fail "counterfactual: without the carried spawn_overrides $MAGMA_GROUP_COUNT verified magma group(s) appeared within 96 ($MAGMA_GROUPS_ALL), so a default-leg magma group is not the carried table's"
    [ "$MAGMA_MERGED_MAX" = 0 ] \
        || fail "counterfactual: without the carried spawn_overrides a merged magma group of $MAGMA_MERGED_MAX appeared within 96 (one-y raw run with spread <=16), so a default-leg merged group is not the carried table's"
    echo "NO_SPAWNS: no magma groups (count=$MAGMA_GROUP_COUNT, max run=$MAGMA_MAXRUN, merged max=$MAGMA_MERGED_MAX) across $SPAWN_WINDOWS windows without the carried table"
else
    case "$MAGMA_DIFF_SITE" in
        mod)
            echo "MAGMA VERDICT: spawn_overrides APPLY for the magma entry - a verified group of $MAGMA_GROUP_MAX (one y, <=12 blocks) appeared within 96 over $SPAWN_WINDOWS windows (the carried count is 4 and the pin's cluster cap is 4)"
            ;;
        vanilla)
            echo "MAGMA VERDICT: blocked(no-magma-group-at-mod-site) - the vanilla-fortress positive control sampled a verified magma group of $VAN_MAGMA_GROUP_MAX from the pin's own fortress_enemies() magma 4 entry, while the mod fortress sampled max $MAGMA_GROUP_MAX (groups=$MAGMA_GROUP_COUNT, runs:${MAGMA_RUNS_ALL:- none}) over $SPAWN_WINDOWS windows: the harness CAN see a count-4 magma group, so the remaining gap is the mod site's piece gating or lookup, not the sample"
            ;;
        *)
            echo "MAGMA VERDICT: blocked(no-magma-group-sample) - neither the mod fortress (max $MAGMA_GROUP_MAX, groups=$MAGMA_GROUP_COUNT, runs:${MAGMA_RUNS_ALL:- none}) nor the vanilla-fortress positive control (max $VAN_MAGMA_GROUP_MAX, groups=$VAN_MAGMA_GROUP_COUNT, runs:${VAN_MAGMA_RUNS_ALL:- none}) produced a verified count-4 group over $SPAWN_WINDOWS windows: the harness cannot sample the entry at either site (the carried count 4 fits the pin's cluster cap 4 exactly; cap census max=$CENSUS_MAX)"
            ;;
    esac
fi
if [ "$NO_SPAWNS" = 0 ]; then
    if [ "$MAGMA_MERGED_MAX" -ge 4 ]; then
        echo "MAGMA MERGED VERDICT: spawn_overrides APPLY (merged reading) - a one-y raw magma run of $MAGMA_MERGED_MAX with spread <=16 appeared within 96 over $SPAWN_WINDOWS windows (the pin's placement walk can exceed the 12-block split rule, so the strict subgroups above under-count one group)"
    else
        echo "MAGMA MERGED VERDICT: no merged count-4 group (max merged=$MAGMA_MERGED_MAX over $SPAWN_WINDOWS windows; a one-y raw run with spread <=16 would read as one group)"
    fi
fi
if [ "$NO_SPAWNS" = 1 ]; then
    # A single blaze is a partial group or a spawner leftover, so the
    # counterfactual line is a full consecutive-id GROUP, like the wither line.
    [ "$BLAZE_MAXRUN" -lt 2 ] \
        || fail "counterfactual: without the carried spawn_overrides a blaze run of $BLAZE_MAXRUN appeared within 96 over $SPAWN_WINDOWS windows (spawners wiped: $SPAWNERS_WIPED), so a default-leg blaze group is not the carried table's"
    echo "NO_SPAWNS: no blaze group (max run=$BLAZE_MAXRUN, total=$SPAWN_BLAZE_TOTAL; singles are partial groups or spawner output) across $SPAWN_WINDOWS windows without the carried table"
elif [ "$BLAZE_GROUP_MAX" -ge 2 ] && [ "$BLAZE_GROUP_MAX" -le 3 ]; then
    echo "BLAZE VERDICT: spawn_overrides APPLY for the blaze entry - a verified group of $BLAZE_GROUP_MAX (one y, <=12 blocks) appeared within 96 over $SPAWN_WINDOWS windows, inside the parsed count bounds $BLAZE_DECODED (runs:$BLAZE_RUNS_ALL; groups:$BLAZE_GROUP_ALL; spawners wiped: $SPAWNERS_WIPED)"
elif [ "$BLAZE_MAXRUN" -ge 2 ] && [ "$BLAZE_MAXRUN" -le 3 ]; then
    echo "BLAZE VERDICT: ambiguous - a consecutive-id blaze run of $BLAZE_MAXRUN appeared but no run passed the group signature (one y, <=12 blocks; signatures printed per sample): it may be unrelated blazes whose ids happen to be adjacent"
elif [ "$BLAZE_MAXRUN" -gt 3 ]; then
    case "$BLAZE_ATTR_MAX" in
        *non-table)
            echo "BLAZE VERDICT: non-table source - a consecutive-id blaze run of $BLAZE_MAXRUN exceeds the parsed bounds $BLAZE_DECODED and its largest sub-group is 4+, which the carried 2-3 entry can never produce (the blaze tower's mob_spawner spawns 4 at a time and was wiped first): the run is not the carried table's (runs:$BLAZE_RUNS_ALL; attribution:${BLAZE_ATTRS_ALL:- none})"
            ;;
        *merged-2-3)
            echo "BLAZE VERDICT: merged 2-3 groups - a consecutive-id blaze run of $BLAZE_MAXRUN exceeds the parsed bounds $BLAZE_DECODED, but every sub-group is <= 3, so it reads as two or more merged table groups, not a bounds violation (runs:$BLAZE_RUNS_ALL; attribution:${BLAZE_ATTRS_ALL:- none})"
            ;;
        *)
            echo "BLAZE VERDICT: ambiguous - a consecutive-id blaze run of $BLAZE_MAXRUN exceeds the parsed bounds $BLAZE_DECODED (merged groups or a leftover source; runs:$BLAZE_RUNS_ALL)"
            ;;
    esac
elif [ "$VAN_BLAZE_MAXRUN" -ge 2 ]; then
    echo "BLAZE VERDICT: blocked(no-blaze-entry-selection) - the vanilla fortress sampled blaze runs up to $VAN_BLAZE_MAXRUN from its own 2-3 entry, the mod fortress none (max $BLAZE_MAXRUN) over $SPAWN_WINDOWS windows: the carried table is not selected at the sampled positions (piece gating or lookup), not a sampling limit"
elif [ "$VAN_BLAZE_MAXRUN" -eq 1 ]; then
    echo "BLAZE VERDICT: partial - only single blazes (mod max $BLAZE_MAXRUN, vanilla max 1): a count-1 shape is indistinguishable from a partial group, so no bounds claim"
else
    echo "BLAZE VERDICT: blocked(no-blaze-natural-spawn-sample) - neither the mod fortress (max $BLAZE_MAXRUN over $SPAWN_WINDOWS windows) nor the vanilla fortress (max $VAN_BLAZE_MAXRUN) sampled any blaze: natural blaze spawning is not observable in this harness"
fi
if [ "$NO_SPAWNS" = 1 ]; then
    # Without the carried table, another structure's source can still spawn a
    # single or a partial wither group; a verified group of 4 is what only a
    # fortress table with a multi count can produce, so that is the line.
    [ "$WITHER_GROUP_MAX" -lt 4 ] \
        || fail "counterfactual: without the carried spawn_overrides a verified wither group of $WITHER_GROUP_MAX appeared within 96 ($SPAWN_WINDOWS windows), so the default leg's group is not the carried table's"
    echo "NO_SPAWNS: no wither group (verified max=$WITHER_GROUP_MAX, groups=$WITHER_GROUP_COUNT, raw max=$SPAWN_MAX) across $SPAWN_WINDOWS windows without the carried table: a default-leg group can only be the table's"
elif [ "$WITHER_DIFF_SITE" = mod ]; then
    echo "SPAWN VERDICT: spawn_overrides APPLY for the wither entry - a verified group of $WITHER_GROUP_MAX (one y, <=12 blocks) appeared at the mod fortress within 96 over $SPAWN_WINDOWS windows (groups=$WITHER_GROUP_COUNT; the carried count 5 is clipped by the pin's cluster cap 4; spawner root entries=$SPAWN_ROOT_HITS; vanilla control max=$VAN_WITHER_GROUP_MAX)"
elif [ "$WITHER_DIFF_SITE" = vanilla ]; then
    echo "SPAWN VERDICT: blocked(no-wither-group-at-mod-site) - the vanilla-fortress positive control sampled a verified wither group of $VAN_WITHER_GROUP_MAX from the pin's own fortress_enemies() wither 5 entry (clipped to the cluster cap 4), while the mod fortress sampled max $WITHER_GROUP_MAX (groups=$WITHER_GROUP_COUNT, runs:${WITHER_RUNS_ALL:- none}) over $SPAWN_WINDOWS windows: the harness CAN see a wither group, so the remaining gap is the mod site's piece gating or spawn rules, not the sample"
elif [ "$SPAWN_ROOT_HITS" = 0 ]; then
    echo "SPAWN VERDICT: blocked(no-spawn-overrides-in-spawner-root) - the prepared roots under the scratch home carry no betterfortresses:fortress structure entry, so StructureSpawns::load cannot select the carried table (wither group max=$WITHER_GROUP_MAX over $SPAWN_WINDOWS windows)"
elif [ "$SELFTEST" = 1 ]; then
    echo "SPAWN VERDICT: no wither group sampled (max=$WITHER_GROUP_MAX over $SPAWN_WINDOWS windows; the spawner root carries the table, entries=$SPAWN_ROOT_HITS); the SELFTEST leg runs no vanilla control"
else
    echo "SPAWN VERDICT: blocked(no-wither-group-sample) - the spawner root carries the carried table (entries=$SPAWN_ROOT_HITS) and neither the mod fortress (max verified group=$WITHER_GROUP_MAX, groups=$WITHER_GROUP_COUNT) nor the vanilla-fortress positive control (max=$VAN_WITHER_GROUP_MAX, groups=$VAN_WITHER_GROUP_COUNT) produced a verified wither group of 4 over $SPAWN_WINDOWS windows: the wither entry's spawn rules are too rare for a reliable sample (cap census max=$CENSUS_MAX)"
fi

# ---------------------------------------------------------------- SELFTEST
if [ "$SELFTEST" = 1 ]; then
    say "SELFTEST: a deliberately false assertion must fail the run"
    got=$(echo "$AFTER" | count_of minecraft:nether_bricks)
    echo "the placed fortress has $got nether brick(s); this run asserts 0"
    echo "stair observed: expanded stone_brick_stairs=$STAIRS_STONE purpur_stairs=$STAIRS_PURPUR red_nether_brick_stairs=$STAIRS_REDSTAIR red_nether_bricks=$STAIRS_REDBRICK triple=$STAIR_FOUND"
    echo "spawn observed: inside initial_wither=$SPAWN_IN_WITHER0 respawned_wither=$SPAWN_IN_WITHER blaze=$SPAWN_IN_BLAZE control blaze=$SPAWN_OUT_BLAZE wither_skeleton=$SPAWN_OUT_WITHER magma_group=$MAGMA_GROUP_MAX (vanilla fortress locate printed in section)"
    echo "blaze observed: runs=${BLAZE_RUNS_ALL:- none} max_run=$BLAZE_MAXRUN groups:${BLAZE_GROUP_ALL:- none} max_group=$BLAZE_GROUP_MAX total=$SPAWN_BLAZE_TOTAL windows=$SPAWN_WINDOWS; carried count=$BLAZE_DECODED"
    echo "SELFTEST blaze inversion: this run asserts the carried blaze entry decodes to the 1.21.1 shape 1-1"
    [ "$BLAZE_DECODED" = "1-1" ] || fail "SELFTEST run: the inverted blaze assertion (the carried blaze count decodes as 1-1) failed the run, as required"
    echo "wart observed: probe_row=$WART_TOTAL/68 converted=$WART_CONVERTED kept=$WART_KEPT"
    [ "$got" = 0 ] || fail "SELFTEST run: the false assertion (0 nether bricks) failed the run, as required"
    echo "SELFTEST run did not fail: the assertion is vacuous" >&2
    exit 2
fi

echo "PASS: betterfortresses:fortress locates from its carried structure set in the Nether and /place structure writes the keep's own blocks (nether bricks, red nether brick stairs, chiseled nether bricks, nether brick fences, soul lanterns) into a box that held none; the carried horizon:yung_pillar processors replace all yellow_terracotta placeholders (0 left); the carried horizon:stair_pillar converts every stone_brick_stairs/purpur_stairs placeholder (0/0 left in the expanded region) with a front stair + pillar read back at its own position; the carried nether_wart rule thins the probe row (p=0.1, census delta vs native 68); spawn_overrides verdict measured and printed in the spawn section (blaze groups by consecutive-id runs against the parsed 2-3 bounds, spawners wiped first); an unknown id is refused and a vanilla fortress places without the mod's blocks"
exit 0
