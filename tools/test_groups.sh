#!/usr/bin/env bash
# Unit fixtures for the spawn-group signature in tools/groups.sh.
#
# tools/e2e.sh runs this before the game in every leg, so the hosted pipeline
# checks the signature itself before any window is sampled. The fixtures are
# synthetic id/position tables with exact expected tokens: red when the
# signature regresses to reporting a merged consecutive-id run as one group.
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=groups.sh
. "$HERE/groups.sh"

FAILS=0
check() { # name expected actual
    if [ "$2" = "$3" ]; then
        echo "ok: $1 -> $3"
    else
        echo "UNIT FAIL: $1: expected [$2], got [$3]"
        FAILS=$((FAILS + 1))
    fi
}

sig() { group_signature | sed 's/ $//'; }

# Feed "id x y z" lines on stdin; compare the signature and its verified max.
case_check() { # name expected-signature expected-max
    local name=$1 want_sig=$2 want_max=$3 got_sig got_max
    got_sig=$(sig)
    got_max=$(verified_group_max "$got_sig")
    check "$name signature" "$want_sig" "$got_sig"
    check "$name max" "$want_max" "$got_max"
}

# One consecutive-id run of 7 whose members are two groups on different
# floors: it must split into 4 (y=69) and 3 (y=73), not read as one mixed run.
case_check "merged 4+3 run splits by y" \
    "4:y=69:same-y:spread=3.0 3:y=73:same-y:spread=2.0" 4 <<'EOF'
100 0 69 0
101 1 69 0
102 2 69 0
103 3 69 0
104 0 73 0
105 1 73 0
106 2 73 0
EOF

# Same y, but the fourth member is 16 from the first: the 12-block rule
# starts a new sub-group (the first three stay together, max pairwise 8).
case_check "same-y run splits on the 12-block rule" \
    "3:y=70:same-y:spread=8.0 1:y=70:same-y:spread=0.0" 3 <<'EOF'
200 0 70 0
201 4 70 0
202 8 70 0
203 16 70 0
EOF

# A chain: 11 from the previous member joins, but 22 from the first one does
# not - the rule is max pairwise distance, not nearest-neighbour.
case_check "chain joins nearest but not pairwise" \
    "2:y=71:same-y:spread=11.0 1:y=71:same-y:spread=0.0" 2 <<'EOF'
300 0 71 0
301 11 71 0
302 22 71 0
EOF

# A gap in the ids ends a run even when the positions are close.
case_check "non-consecutive ids are separate runs" \
    "2:y=72:same-y:spread=1.0 2:y=72:same-y:spread=1.0" 2 <<'EOF'
400 0 72 0
401 1 72 0
410 0 72 5
411 1 72 5
EOF

# A single entity is a run of one: no group.
case_check "single entity is no group" "1:y=69:same-y:spread=0.0" 0 <<'EOF'
500 3 69 7
EOF

# Fractional y inside one block is one floor (the signature compares block
# y); the spread still uses the exact positions.
case_check "fractional y in one block joins" "2:y=69:same-y:spread=2.1" 2 <<'EOF'
700 0 69.2 0
701 2 69.8 0
EOF

# Nothing sampled: empty signature, no groups.
case_check "empty input" "" 0 < /dev/null

check "run_lengths of a merged run" "7" \
    "$(printf '100\n101\n102\n103\n104\n105\n106\n' | run_lengths | tr '\n' ' ' | sed 's/ $//')"
# Callers feed entity JSON order, not id order: run_lengths sorts first.
check "run_lengths sorts id order" "4" \
    "$(printf '103\n100\n102\n101\n' | run_lengths | tr '\n' ' ' | sed 's/ $//')"

# The magma differential: which site sampled a verified count-4 magma group.
# The vanilla-fortress positive control spawns from the pin's own
# fortress_enemies() list, whose magma entry is the same count 4 as the carried
# one, so a group there proves the harness can see the entry at all; a group at
# the mod fortress is the carried table's. Exact expected values:
check "differential site: mod group of 4" "mod" "$(differential_site 4 0)"
check "differential site: vanilla group of 4" "vanilla" "$(differential_site 0 4)"
check "differential site: neither reaches 4" "none" "$(differential_site 3 2)"
check "differential site: mod wins when both" "mod" "$(differential_site 4 4)"
check "differential site: vanilla when mod is short" "vanilla" "$(differential_site 2 4)"
check "differential site: nothing sampled" "none" "$(differential_site 0 0)"
# The wither differential: which site sampled a verified wither group of 4.
# The carried wither count is 5 but the pin clips a species to
# max_cluster_size 4, so 4 is the largest observable group - and the
# vanilla-fortress positive control can sample it from the pin's own
# fortress_enemies() wither 5 entry, which proves the harness can see the
# entry at all. Exact expected values:
check "wither differential: mod group of 4" "mod" "$(wither_differential 4 0)"
check "wither differential: vanilla group of 4" "vanilla" "$(wither_differential 0 4)"
check "wither differential: neither reaches 4" "none" "$(wither_differential 3 2)"
check "wither differential: mod wins when both" "mod" "$(wither_differential 4 4)"
check "wither differential: vanilla when mod is short" "vanilla" "$(wither_differential 3 4)"
check "wither differential: nothing sampled" "none" "$(wither_differential 0 0)"
merged_sig=$(printf '100 0 69 0\n101 1 69 0\n102 2 69 0\n103 3 69 0\n104 0 73 0\n105 1 73 0\n106 2 73 0\n' | sig)
check "verified groups of the merged fixture" "4:y=69 3:y=73" \
    "$(verified_groups "$merged_sig" | tr '\n' ' ' | sed 's/ $//')"

# The in-piece chamber's floor extent: the bounding box of the probe cells that
# answered in-piece ("dx dz 1"), and nothing when no cell did. The mod site's
# carried entry is piece-bounded, so only floors inside a jigsaw piece count
# there; the extent is what the harness carves. Exact expected values:
extent() { printf '%s\n' "$@" | piece_floor_extent; }
check "piece extent: cross of five cells" "-8 -8 8 8" \
    "$(extent '-8 0 1' '0 0 1' '8 0 1' '0 -8 1' '0 8 1')"
check "piece extent: one cell, the failed ones ignored" "0 0 0 0" \
    "$(extent '0 0 1' '8 0 0' '0 8 0')"
check "piece extent: nothing in a piece" "" \
    "$(extent '-8 0 0' '0 0 0' '8 -8 0')"
check "piece extent: opposite corners span the grid" "-16 -16 16 16" \
    "$(extent '-16 -16 1' '16 16 1')"
check "piece extent: malformed lines are ignored" "8 8 8 8" \
    "$(extent '8 8 1' 'bad line' '1 2')"

# The in-piece carve plan for one candidate floor's 3-block air space: per
# column, the floor goes under the lowest probed level that answered in-piece
# (that exact level is the spawn position) and the block above it becomes air
# (the mob needs both); higher in-piece levels of the column are air too, and a
# column answered only at its top level gets air but no floor (the next floor's
# block is its headroom). Exact expected lines:
plan() { printf '%s\n' "$@" | in_piece_plan | tr '\n' '|' | sed 's/|$//'; }
check "in-piece plan: all three levels in one column" \
    "79 0 0 floor|80 0 0 air|81 0 0 air|82 0 0 air" \
    "$(plan '80 0 0 1' '81 0 0 1' '82 0 0 1')"
check "in-piece plan: middle level only puts the floor under it" \
    "80 0 0 floor|81 0 0 air|82 0 0 air" \
    "$(plan '80 0 0 0' '81 0 0 1' '82 0 0 0')"
check "in-piece plan: top level only is air without a floor" \
    "82 0 0 air" \
    "$(plan '80 0 0 0' '81 0 0 0' '82 0 0 1')"
check "in-piece plan: no in-piece cell carves nothing" "" \
    "$(plan '80 0 0 0' '81 0 0 0' '82 0 0 0')"
check "in-piece plan: two columns are planned independently" \
    "79 0 0 floor|80 0 0 air|81 0 0 air|80 8 0 floor|81 8 0 air|82 8 0 air" \
    "$(plan '80 0 0 1' '80 8 0 0' '81 0 0 0' '81 8 0 1' '82 0 0 0' '82 8 0 0')"
check "in-piece plan: malformed lines are ignored" \
    "79 0 0 floor|80 0 0 air|81 0 0 air" \
    "$(plan 'bad line' '80 0 0 1' '81 0 0 0' '82 0 0 0')"

# The per-level in-piece counts of one floor's probe: one "y=<y> hits=<n>"
# token per probed level, in input order, a zero-hit level included (it is the
# measurement). Exact expected values:
counts() { printf '%s\n' "$@" | in_piece_level_counts | tr '\n' '|' | sed 's/|$//'; }
check "in-piece level counts: hits per level in input order" \
    "y=80 hits=2|y=81 hits=0|y=82 hits=2" \
    "$(counts '80 0 0 1' '80 8 0 1' '81 0 0 0' '81 8 0 0' '82 0 0 1' '82 8 0 1')"

# The raw-run report: every consecutive-id run with its member positions, its
# y set, the max pairwise spread computed BEFORE the 12-block split, and the
# sub-groups the split produces. This is the attribution instrument for a raw
# magma run of 4: the pin places a spawn group's members with one shared y and
# a random walk of up to 5 blocks per axis per member (`spawn_selection.rs`,
# `spawn_category_for_position`), so a one-y run can spread past 12 without
# being two groups. Exact expected lines:
report() { printf '%s\n' "$@" | run_report | tr '\n' '|' | sed 's/|$//'; }
check "raw report: merged 4+3 run" \
    "raw=7 y=69 mixed-y yset=69,73 spread=5.0 subgroups=4:y=69:same-y:spread=3.0+3:y=73:same-y:spread=2.0 positions=[0,69,0 1,69,0 2,69,0 3,69,0 0,73,0 1,73,0 2,73,0]" \
    "$(report '100 0 69 0' '101 1 69 0' '102 2 69 0' '103 3 69 0' '104 0 73 0' '105 1 73 0' '106 2 73 0')"
check "raw report: one-y run of 4, spread 14.1, split 3+1" \
    "raw=4 y=79 same-y yset=79 spread=14.1 subgroups=3:y=79:same-y:spread=8.0+1:y=79:same-y:spread=0.0 positions=[0,79,0 4,79,0 8,79,0 10,79,10]" \
    "$(report '100 0 79 0' '101 4 79 0' '102 8 79 0' '103 10 79 10')"
check "raw report: empty input" "" "$(printf '' | run_report)"

# The merged-group reading of the raw report: a one-y run counts as ONE group
# (its size capped at the pin's max_cluster_size 4, spawn_selection.rs) when
# the max pairwise spread is at most 16 - the tolerance covering the pin's own
# placement walk. A mixed-y run, or a one-y spread above 16, never merges.
# It takes the report lines as arguments (the same form e2e.sh calls it with).
merged() { merged_group_max "$(printf '%s\n' "$@" | run_report)"; }
check "merged group: one-y spread 14.1 is one group of 4" "4" \
    "$(merged '100 0 79 0' '101 4 79 0' '102 8 79 0' '103 10 79 10')"
check "merged group: one-y spread exactly 16 still merges" "4" \
    "$(merged '100 0 79 0' '101 8 79 0' '102 16 79 0' '103 8 79 8')"
check "merged group: one-y spread above 16 keeps the split" "0" \
    "$(merged '100 0 79 0' '101 5 79 0' '102 10 79 0' '103 16 79 5')"
check "merged group: mixed-y never merges" "0" \
    "$(merged '100 0 70 0' '101 2 70 0' '102 0 72 0' '103 2 72 0')"
check "merged group: a long one-y run is capped at 4" "4" \
    "$(merged '100 0 79 0' '101 2 79 0' '102 4 79 0' '103 6 79 0' '104 8 79 0' '105 10 79 0')"
check "merged group: a one-y pair with spread 13 reads 2" "2" \
    "$(merged '100 0 79 0' '101 5 79 12')"
check "merged group: empty input" "0" "$(merged_group_max)"

# The blaze raw-run attribution: the class of the largest consecutive-id blaze
# run against the carried entry's parsed bounds (uniform 2-3). A run of 4 whose
# every sub-group is <= 3 is two or more merged table groups; one sub-group of 4
# is not the carried entry (the blaze tower's spawner spawns 4 at a time).
# Exact expected values:
attr() { blaze_attribution "$(printf '%s\n' "$@" | run_report)"; }
check "blaze attribution: one 2-run is within" "raw=2:within-2-3" \
    "$(attr '100 0 79 0' '101 1 79 0')"
check "blaze attribution: one 3-run is within" "raw=3:within-2-3" \
    "$(attr '100 0 79 0' '101 1 79 0' '102 2 79 0')"
check "blaze attribution: a 4-run of one sub-group is non-table" "raw=4:non-table" \
    "$(attr '100 0 79 0' '101 2 79 0' '102 4 79 0' '103 6 79 0')"
check "blaze attribution: a 4-run split 2+2 is merged" "raw=4:merged-2-3" \
    "$(attr '100 0 79 0' '101 2 79 0' '102 16 79 0' '103 18 79 0')"
check "blaze attribution: a 6-run split 3+3 is merged" "raw=6:merged-2-3" \
    "$(attr '100 0 79 0' '101 1 79 0' '102 2 79 0' '103 20 79 0' '104 21 79 0' '105 22 79 0')"
check "blaze attribution: a 5-run with a 4 sub-group is non-table" "raw=5:non-table" \
    "$(attr '100 0 79 0' '101 1 79 0' '102 2 79 0' '103 3 79 0' '104 30 79 0')"
check "blaze attribution: a mixed-y 4-run split 2+2 is merged" "raw=4:merged-2-3" \
    "$(attr '100 0 70 0' '101 2 70 0' '102 0 72 0' '103 2 72 0')"
check "blaze attribution: the largest run wins over a small one" "raw=4:non-table" \
    "$(blaze_attribution "raw=2 y=79 same-y yset=79 spread=1.0 subgroups=2:y=79:same-y:spread=1.0 positions=[0,79,0 1,79,0]" \
        "raw=4 y=79 same-y yset=79 spread=6.0 subgroups=4:y=79:same-y:spread=6.0 positions=[0,79,0 2,79,0 4,79,0 6,79,0]")"
check "blaze attribution: a 4-run tie keeps the non-table reading" "raw=4:non-table" \
    "$(blaze_attribution "raw=4 y=79 same-y yset=79 spread=18.0 subgroups=2:y=79:same-y:spread=2.0+2:y=79:same-y:spread=2.0 positions=[0,79,0 2,79,0 16,79,0 18,79,0]" \
        "raw=4 y=79 same-y yset=79 spread=6.0 subgroups=4:y=79:same-y:spread=6.0 positions=[0,79,0 2,79,0 4,79,0 6,79,0]")"
check "blaze attribution: a non-table 4-run outranks a larger merged run" "raw=4:non-table" \
    "$(blaze_attribution "raw=5 y=53 mixed-y yset=53,79 spread=50.6 subgroups=1:y=53:same-y:spread=0.0+3:y=79:same-y:spread=4.5+1:y=79:same-y:spread=0.0 positions=[148.5,53.0,145.5 123.9,79.0,123.9 125.5,79.0,126.5 127.5,79.0,126.5 110.3,79.0,124.8]" \
        "raw=4 y=71 same-y yset=71 spread=4.7 subgroups=4:y=71:same-y:spread=4.7 positions=[109.5,71.0,112.5 107.3,71.0,113.6 112.1,71.0,113.5 110.5,71.0,112.5]")"
check "blaze attribution: a merged >3 run outranks a smaller within run" "raw=5:merged-2-3" \
    "$(blaze_attribution "raw=2 y=93 same-y yset=93 spread=2.0 subgroups=2:y=93:same-y:spread=2.0 positions=[116.5,93.0,113.5 116.5,93.0,115.5]" \
        "raw=5 y=53 mixed-y yset=53,79 spread=50.6 subgroups=1:y=53:same-y:spread=0.0+3:y=79:same-y:spread=4.5+1:y=79:same-y:spread=0.0 positions=[148.5,53.0,145.5 123.9,79.0,123.9 125.5,79.0,126.5 127.5,79.0,126.5 110.3,79.0,124.8]")"
check "blaze attribution: empty input" "raw=0:none" "$(blaze_attribution)"
check "blaze attribution: a single entity is no run" "raw=0:none" \
    "$(attr '500 3 69 7')"

# The blaze 4-run origin re-split: every raw run is re-split from its printed
# positions at tolerance 6, tighter than the 12-block group signature. The
# carried blaze entry is a uniform 2-3, so a 4-run that reads 2+2 at 6 blocks is
# two merged table groups, while one that stays a single sub-group of 4 is a
# non-table source (a single table group can never hold 4). A tighter tolerance
# can only split more, never merge: a raw=4 that splits at 6 cannot be one group.
# Exact expected tokens:
resplit() { resplit_runs 6 "$(printf '%s\n' "$@" | run_report)"; }
check "resplit: a tight 4-run stays one non-table group" \
    "raw=4 y=79 tol6=4:non-table" \
    "$(resplit '100 0 79 0' '101 1 79 0' '102 2 79 0' '103 3 79 0')"
check "resplit: a 4-run 2+2 at 6 blocks is merged table groups" \
    "raw=4 y=79 tol6=2+2:merged-2-3" \
    "$(resplit '100 0 79 0' '101 2 79 0' '102 10 79 0' '103 12 79 0')"
check "resplit: a mixed-y 4-run splits by y at the tighter tolerance" \
    "raw=4 y=70 tol6=2+2:merged-2-3" \
    "$(resplit '100 0 70 0' '101 1 70 0' '102 0 72 0' '103 1 72 0')"
check "resplit: a 4-run 3+1 is still table-consistent" \
    "raw=4 y=79 tol6=3+1:merged-2-3" \
    "$(resplit '100 0 79 0' '101 1 79 0' '102 2 79 0' '103 20 79 0')"
check "resplit: a run of 2 is reported too" \
    "raw=2 y=79 tol6=2:merged-2-3" \
    "$(resplit '100 0 79 0' '101 1 79 0')"
check "resplit: empty input" "" "$(printf '' | resplit_runs 6)"

# The carved chamber's floor levels: the same 4-floor chamber (one level below
# the player, then every 4) is always carved, and every further 4-spaced level
# is added while it stays inside the measured in-bounds extent (the lowest
# structure block y). Exact expected lists:
floors() { chamber_floors "$1" "$2" | tr '\n' ' ' | sed 's/ $//'; }
check "chamber floors: extent at the chamber bottom keeps the 4-floor chamber" \
    "79 75 71 67" "$(floors 80 67)"
check "chamber floors: extent above the chamber still keeps the same four" \
    "79 75 71 67" "$(floors 80 80)"
check "chamber floors: one in-bounds level below adds one floor" \
    "79 75 71 67 63" "$(floors 80 64)"
check "chamber floors: a deep extent adds every in-bounds level" \
    "79 75 71 67 63 59 55 51 47 43 39 35 31" "$(floors 80 30)"
check "chamber floors: anchored on another player y" \
    "89 85 81 77 73 69 65 61 57 53 49" "$(floors 90 50)"

if [ "$FAILS" -gt 0 ]; then
    echo "UNIT RESULT: $FAILS check(s) failed"
    exit 1
fi
echo "UNIT RESULT: all fixtures passed"
