#!/usr/bin/env bash
# Consecutive-id spawn-group signature for the spawn sample.
#
# Sourced by tools/e2e.sh and exercised by tools/test_groups.sh (which runs
# before the game in every e2e leg, so a broken signature fails fast).
#
# A spawn group is created in one loop, so its members get consecutive entity
# ids. Consecutive ids alone are not a group, though:
#   - two groups (or a group and a single) can be adjacent in id order when
#     nothing else spawns between them, and
#   - the pin's dead cubes split into 2-4 smaller children with consecutive
#     ids at the parent's position (`split_dead_cube`, creatures/mod.rs:1796;
#     the harness purges mobs in Peaceful so this source is gone, but the
#     signature must not trust a merged run anyway).
# So each consecutive-id run is split into sub-groups by block y and by the
# brief's distance rule (every member within 12 blocks of every other), and
# every sub-group is reported on its own as
#   n:y=<y>:<same-y|mixed-y>:spread=<max pairwise distance>
# Input is "id x y z" lines (one entity each); output is one token per
# sub-group.

# Consecutive-id run lengths of id-sorted lines (raw runs, before the split).
# Sorts first: callers feed entity JSON order, not id order.
run_lengths() {
    sort -n | awk 'NF { if (prev != "" && $1 == prev + 1) { n++ } else { if (n) print n; n = 1 } prev = $1 } END { if (n) print n }'
}

group_signature() {
    sort -n | awk '
        function flush(   i, j, dy, spread, d) {
            if (n == 0) return
            dy = 0
            for (i = 2; i <= n; i++) if (int(ys[i]) != int(ys[1])) dy = 1
            spread = 0
            for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) {
                d = sqrt((xs[i]-xs[j])^2 + (ys[i]-ys[j])^2 + (zs[i]-zs[j])^2)
                if (d > spread) spread = d
            }
            printf "%d:y=%d:%s:spread=%.1f ", n, int(ys[1]), (dy ? "mixed-y" : "same-y"), spread
            n = 0
        }
        function joins(x, y, z,   i, d) {
            if (n == 0) return 0
            if (int(y) != int(ys[1])) return 0
            for (i = 1; i <= n; i++) {
                d = sqrt((xs[i]-x)^2 + (ys[i]-y)^2 + (zs[i]-z)^2)
                if (d > 12) return 0
            }
            return 1
        }
        NF {
            if (prev != "" && $1 == prev + 1 && joins($2, $3, $4)) {
                n++; xs[n]=$2; ys[n]=$3; zs[n]=$4
            } else {
                flush(); n=1; xs[1]=$2; ys[1]=$3; zs[1]=$4
            }
            prev = $1
        }
        END { flush(); print "" }'
}

# Raw-run instrumentation for the magma sample: every consecutive-id run
# printed whole, BEFORE the 12-block split, so a raw run of 4 can be attributed
# instead of guessed. One line per run:
#   raw=<n> y=<first block y> <same-y|mixed-y> yset=<sorted block ys>
#   spread=<max pairwise over all members> subgroups=<split tokens joined by +>
#   positions=[x,y,z ...]
# The pin places a spawn group's members with one shared y and a random walk of
# up to 5 blocks per axis per member (`spawn_category_for_position`,
# spawn_selection.rs), so one group of 4 can spread past 12 blocks on one y -
# the pre-split spread is what tells that apart from two merged groups.
run_report() {
    sort -n | awk '
        function flush(   i, j, k, v, dy, spread, d, ylist, subtokens, pos, sn, sx, sy, sz, sspread, a, b) {
            if (n == 0) return
            dy = 0
            for (i = 2; i <= n; i++) if (int(ys[i]) != int(ys[1])) dy = 1
            spread = 0
            for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) {
                d = sqrt((xs[i]-xs[j])^2 + (ys[i]-ys[j])^2 + (zs[i]-zs[j])^2)
                if (d > spread) spread = d
            }
            # The block ys, sorted ascending and unique.
            ylist = ""
            for (i = 1; i <= n; i++) {
                v = int(ys[i])
                if (!(v in seen_y)) {
                    seen_y[v] = 1
                    k = ++yc
                    while (k > 1 && yl[k-1] > v) { yl[k] = yl[k-1]; k-- }
                    yl[k] = v
                }
            }
            for (i = 1; i <= yc; i++) ylist = ylist (i > 1 ? "," : "") yl[i]
            for (i = 1; i <= yc; i++) delete seen_y[yl[i]]
            yc = 0
            # The sub-groups: the same split group_signature applies (shared
            # block y, every member within 12 of every other).
            subtokens = ""
            sn = 0
            for (i = 1; i <= n; i++) {
                if (sn > 0 && int(ys[i]) == int(sy[1])) {
                    join = 1
                    for (j = 1; j <= sn; j++) {
                        d = sqrt((sx[j]-xs[i])^2 + (sy[j]-ys[i])^2 + (sz[j]-zs[i])^2)
                        if (d > 12) { join = 0; break }
                    }
                } else join = 0
                if (!join) {
                    if (sn > 0) {
                        sspread = 0
                        for (a = 1; a <= sn; a++) for (b = a + 1; b <= sn; b++) {
                            d = sqrt((sx[a]-sx[b])^2 + (sy[a]-sy[b])^2 + (sz[a]-sz[b])^2)
                            if (d > sspread) sspread = d
                        }
                        token = sprintf("%d:y=%d:same-y:spread=%.1f", sn, int(sy[1]), sspread)
                        subtokens = subtokens (subtokens == "" ? "" : "+") token
                    }
                    sn = 0
                }
                sn++; sx[sn] = xs[i]; sy[sn] = ys[i]; sz[sn] = zs[i]
            }
            if (sn > 0) {
                sspread = 0
                for (a = 1; a <= sn; a++) for (b = a + 1; b <= sn; b++) {
                    d = sqrt((sx[a]-sx[b])^2 + (sy[a]-sy[b])^2 + (sz[a]-sz[b])^2)
                    if (d > sspread) sspread = d
                }
                token = sprintf("%d:y=%d:same-y:spread=%.1f", sn, int(sy[1]), sspread)
                subtokens = subtokens (subtokens == "" ? "" : "+") token
            }
            pos = ""
            for (i = 1; i <= n; i++) pos = pos (i > 1 ? " " : "") xs[i] "," ys[i] "," zs[i]
            printf "raw=%d y=%d %s yset=%s spread=%.1f subgroups=%s positions=[%s]\n",
                n, int(ys[1]), (dy ? "mixed-y" : "same-y"), ylist, spread, subtokens, pos
            n = 0
        }
        NF {
            if (prev != "" && $1 == prev + 1) { n++; xs[n]=$2; ys[n]=$3; zs[n]=$4 }
            else { flush(); n=1; xs[1]=$2; ys[1]=$3; zs[1]=$4 }
            prev = $1
        }
        END { flush() }'
}

# The merged-group reading of run_report: a one-y run counts as ONE group when
# its max pairwise spread is at most the tolerance - a group placed by the
# pin's own walk can exceed the 12-block split rule without being two groups -
# and its size is capped at the pin's max_cluster_size 4
# (spawn_selection.rs). Mixed-y runs and spreads above the tolerance never
# merge: they keep the split reading. Takes run_report lines as arguments
# (like verified_groups), prints the largest merged group (0 when none).
# Fixtures with exact values: tools/test_groups.sh.
merged_group_max() {
    printf '%s\n' "$@" | awk -v tol=16 -v cap=4 '
        {
            raw = 0; same = 0; spread = -1
            for (i = 1; i <= NF; i++) {
                if ($i ~ /^raw=/) raw = substr($i, 5) + 0
                else if ($i == "same-y") same = 1
                else if ($i ~ /^spread=/) spread = substr($i, 8) + 0
            }
            if (!same || raw < 2 || spread < 0 || spread > tol) next
            g = raw > cap ? cap : raw
            if (g > max) max = g
        }
        END { print max + 0 }'
}

# Attribution of the raw blaze runs against the carried entry's parsed bounds
# (a uniform 2-3): reads run_report lines (as arguments, like merged_group_max;
# embedded newlines keep each report line its own record) and prints the class
# of the largest raw run:
#   raw=<n>:within-2-3   n is 2-3: one table group
#   raw=<n>:merged-2-3   n > 3 but every sub-group is <= 3: two or more merged
#                        table groups, not a bounds violation
#   raw=<n>:non-table    a sub-group exceeds 3: not the carried entry (the
#                        blaze tower's mob_spawner spawns 4 at a time)
#   raw=0:none           no run of >= 2
# The strongest observation wins regardless of raw size
# (non-table > merged-2-3 > within-2-3), the largest raw within a class: a
# 4-run that was one sub-group of 4 is never averaged away by a larger run that
# split cleanly, and a >3 run that split cleanly outranks a within run.
# Fixtures with exact values: tools/test_groups.sh.
blaze_attribution() {
    printf '%s\n' "$@" | awk '
        {
            raw = 0; subs = ""
            for (i = 1; i <= NF; i++) {
                if ($i ~ /^raw=/) raw = substr($i, 5) + 0
                else if ($i ~ /^subgroups=/) subs = substr($i, 11)
            }
            if (raw < 2) next
            maxsub = 0
            k = split(subs, parts, "+")
            for (j = 1; j <= k; j++) { v = parts[j] + 0; if (v > maxsub) maxsub = v }
            if (raw <= 3) cls = "within-2-3"
            else if (maxsub <= 3) cls = "merged-2-3"
            else cls = "non-table"
            rank = (cls == "non-table") ? 3 : (cls == "merged-2-3") ? 2 : 1
            if (rank > maxrank || (rank == maxrank && raw > maxraw)) {
                maxraw = raw; maxrank = rank; maxcls = cls
            }
        }
        END { if (maxraw) print "raw=" maxraw ":" maxcls; else print "raw=0:none" }'
}

# Origin re-split of every raw run from its PRINTED positions at a tighter
# tolerance than the 12-block group signature: takes the tolerance first, then
# run_report lines (as arguments, like merged_group_max; embedded newlines keep
# each report line its own record). One token per raw run of >= 2:
#   raw=<n> y=<y> tol<t>=<sub-group sizes joined by +>:<class>
# where class is within-2-3 (n is 2-3), merged-2-3 (n > 3 but every sub-group is
# <= 3: the carried 2-3 entry can only make such pieces, so a 4-run reading 2+2
# at 6 blocks is two merged table groups) or non-table (a sub-group of 4+: no
# single carried group can hold 4). A tighter tolerance can only split more,
# never merge, so a raw=4 that stays one sub-group of 4 at tolerance 6 is not
# two table groups merged by the 12-block rule.
# Fixtures with exact values: tools/test_groups.sh.
resplit_runs() {
    local tol=$1; shift
    printf '%s\n' "$@" | awk -v tol="$tol" '
        {
            raw = 0; y0 = ""; pos = ""
            for (i = 1; i <= NF; i++) {
                if ($i ~ /^raw=/) raw = substr($i, 5) + 0
                else if ($i ~ /^y=/ && y0 == "") y0 = substr($i, 3)
            }
            if (match($0, /positions=\[[^]]*\]/)) pos = substr($0, RSTART + 11, RLENGTH - 12)
            if (raw < 2 || pos == "") next
            n = split(pos, p, " ")
            sn = 0; subs = ""
            for (i = 1; i <= n; i++) {
                split(p[i], c, ",")
                x = c[1] + 0; y = c[2] + 0; z = c[3] + 0
                join = 0
                if (sn > 0 && int(y) == int(sy[1])) {
                    join = 1
                    for (j = 1; j <= sn; j++) {
                        d = sqrt((sx[j]-x)^2 + (sy[j]-y)^2 + (sz[j]-z)^2)
                        if (d > tol) { join = 0; break }
                    }
                }
                if (!join) {
                    if (sn > 0) subs = subs (subs == "" ? "" : "+") sn
                    sn = 0
                }
                sn++; sx[sn] = x; sy[sn] = y; sz[sn] = z
            }
            if (sn > 0) subs = subs (subs == "" ? "" : "+") sn
            maxsub = 0
            k = split(subs, parts, "+")
            for (j = 1; j <= k; j++) { v = parts[j] + 0; if (v > maxsub) maxsub = v }
            cls = (maxsub >= 4) ? "non-table" : (raw <= 3) ? "within-2-3" : "merged-2-3"
            printf "raw=%d y=%d tol%d=%s:%s\n", raw, int(y0), tol, subs, cls
        }'
}

# Verified groups: a sub-group of >= 2 members (the signature already holds
# one y and <= 12 blocks). Prints one "n:y=<y>" token per group.
verified_groups() {
    local token run spread head
    for token in $1; do
        run=${token%%:*}
        [ "$run" -ge 2 ] || continue
        case "$token" in *same-y*) ;; *) continue ;; esac
        spread=${token##*spread=}
        awk -v s="$spread" 'BEGIN{exit !(s <= 12)}' || continue
        head=${token%:spread=*}
        echo "${head%:same-y}"
    done
}

# Largest verified group size in one signature (0 when none).
verified_group_max() {
    local group max=0 run
    for group in $(verified_groups "$1"); do
        run=${group%%:*}
        [ "$run" -gt "$max" ] && max=$run
    done
    echo "$max"
}

# Which site a verified count-4 magma group was sampled at: "mod" (the carried
# table applied at the mod fortress), "vanilla" (the pin's own
# fortress_enemies() list applied at a vanilla fortress - it carries the same
# magma 4 entry, spawn_selection.rs:794-812 - so the harness can see the entry
# at all), or "none" (neither site produced one). The pin clips every species
# to max_cluster_size 4 (spawn_selection.rs:327-345), so 4 is the most a group
# can be. The mod site wins when both sampled one: it is the carried table's.
differential_site() { # mod_group_max vanilla_group_max
    if [ "${1:-0}" -ge 4 ]; then
        echo mod
    elif [ "${2:-0}" -ge 4 ]; then
        echo vanilla
    else
        echo none
    fi
}

# Which site a verified wither group was sampled at: "mod" (the carried table
# applied at the mod fortress), "vanilla" (the pin's own fortress_enemies()
# list applied at a vanilla fortress - it carries the same wither 5 entry,
# spawn_selection.rs:794-812 - so the harness can see the entry at all), or
# "none" (neither site produced one). The pin clips every species to
# max_cluster_size 4 (spawn_selection.rs:327-345), so the carried count 5 can
# appear as at most 4: a verified group of 4 is the largest observable one and
# the only unambiguous size. The mod site wins when both sampled one: it is
# the carried table's. Fixtures with exact values: tools/test_groups.sh.
wither_differential() { # mod_group_max vanilla_group_max
    if [ "${1:-0}" -ge 4 ]; then
        echo mod
    elif [ "${2:-0}" -ge 4 ]; then
        echo vanilla
    else
        echo none
    fi
}

# Bounding box of the in-piece probe cells on one chamber level: reads
# "dx dz 1|0" lines (one per probed cell) and prints "dxmin dzmin dxmax dzmax",
# or nothing when no cell answered in-piece. The mod site's carried entry is
# piece-bounded, so the harness carves only floors whose probe cells are inside
# a jigsaw piece; the bbox is the area those cells bound.
# Fixtures with exact values: tools/test_groups.sh.
piece_floor_extent() {
    awk 'NF >= 3 && $3 == 1 {
        if (!n) { x0 = x1 = $1; z0 = z1 = $2 }
        if ($1 < x0) x0 = $1
        if ($1 > x1) x1 = $1
        if ($2 < z0) z0 = $2
        if ($2 > z1) z1 = $2
        n++
    } END { if (n) print x0, z0, x1, z1 }'
}

# In-piece carve plan for one candidate floor's 3-block air space: reads
# "<y> <dx> <dz> 1|0" lines (one per probed cell, any number of levels) and
# prints "<y> <dx> <dz> air|floor" placements. Per column, the lowest level that
# answered in-piece is the spawn position: a floor goes under it and it and the
# block above it become air (a mob needs both empty). Higher in-piece levels of
# the same column are air too - a spawn attempt only reads its own exact y, so
# an air cell is never worse - while a column answered only at its top level
# gets air but no floor: the next floor's block is the only headroom above it.
# Fixtures with exact values: tools/test_groups.sh.
in_piece_plan() {
    awk 'NF >= 4 {
            key = $2 " " $3
            if (!(key in seen)) { seen[key] = 1; order[++n] = key }
            if (!(key in first) || $1 + 0 < first[key]) first[key] = $1 + 0
            if (!(key in last) || $1 + 0 > last[key]) last[key] = $1 + 0
            if ($4 == 1) ok[key, $1 + 0] = 1
        }
        END {
            for (i = 1; i <= n; i++) {
                key = order[i]
                split(key, p, " ")
                s = ""
                for (y = first[key]; y <= last[key]; y++) if (ok[key, y]) { s = y; break }
                if (s == "") continue
                if (s == last[key]) { print s, p[1], p[2], "air"; continue }
                print s - 1, p[1], p[2], "floor"
                print s, p[1], p[2], "air"
                print s + 1, p[1], p[2], "air"
                for (y = s + 2; y <= last[key]; y++) if (ok[key, y]) print y, p[1], p[2], "air"
            }
        }'
}

# In-piece hits per probed level of one floor: reads the same
# "<y> <dx> <dz> 1|0" lines and prints "y=<y> hits=<n>" per level in input
# order, a zero-hit level included (it is the measurement). Fixtures with exact
# values: tools/test_groups.sh.
in_piece_level_counts() {
    awk 'NF >= 4 {
            if (!($1 in seen)) { seen[$1] = 1; order[++n] = $1 }
            if ($4 == 1) hit[$1]++
        }
        END { for (i = 1; i <= n; i++) printf "y=%s hits=%d\n", order[i], hit[order[i]] + 0 }'
}

# Floor levels of a carved spawn chamber: the same 4-floor chamber every spawn
# sample has used (one level below the player, then every 4) is always emitted,
# and every further 4-spaced level is added while its spawn position (floor + 1)
# is still at or above `lowest`, the lowest y holding a block of the structure.
# A structure's bounding box is a superset of its placed blocks, so a spawn
# position at or above the lowest block is inside the box: at the
# vanilla-fortress positive control the list is chosen by in_bounds, so every
# such floor is a valid spawn floor, while the mod site's carried entry is
# piece-bounded (in_piece) and only floors inside a piece count there.
# Fixtures with exact lists: tools/test_groups.sh.
chamber_floors() { # vy lowest -> one floor y per line
    local vy=$1 lowest=$2 fy
    for fy in $((vy - 1)) $((vy - 5)) $((vy - 9)) $((vy - 13)); do
        echo "$fy"
    done
    fy=$((vy - 17))
    while [ $((fy + 1)) -ge "$lowest" ]; do
        echo "$fy"
        fy=$((fy - 4))
    done
}
