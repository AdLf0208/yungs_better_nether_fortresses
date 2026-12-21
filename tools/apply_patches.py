#!/usr/bin/env python3
"""The hand patches a fresh `horizon-port-pack carry` of betterfortresses needs.

`carry` writes `content/` from the jar; this rewrites the handful of places where
the pin's reader and the jar's author disagree, and it is idempotent so it can be
re-run after a fresh carry. Every patch is listed in `notes.md` with its reason:

1. `structure_set/fortress.json`: `yungsapi:enhanced_random_spread` is a YUNG
   placement type the pin does not read (`Placement::Unsupported` in
   `horizon-world/src/worldgen/structure/start.rs:480`), so the set would never
   place the fortress. It becomes `minecraft:random_spread`, keeping the jar's
   salt, spacing and separation, with its `enhanced_exclusion_zone` written as
   `horizon:exclusion_zone` (the tag resolved to its members, chunk_count kept).
2. `structure/fortress.json`: YUNG's `enhanced_terrain_adaptation` (kernel 24/24,
   carve above) moves to `horizon:enhanced_terrain_adaptation`, the key the pin
   reads (`structure/enhanced_terrain.rs`).
3. `structure/fortress.json`: `size` 46 is YUNG's own bound; the pin applies
   vanilla `JigsawStructure`'s `Codec.intRange(0, 20)` and would leave the
   structure `StructureKind::Unsupported` (nothing starts, `/place` fails). The
   port caps it at 20 — the deepest layout the pin can assemble — and records
   the difference; the original value stays in `notes.md`.
4. Template pools: a `yungsapi:mod_loaded` condition (Create) is not read by the
   pin, so a gated element would always be eligible. Without Create the mod's
   own condition is false, so the two gated elements and their models are
   dropped, which is what YUNG's API does on a pack without Create.
5. Templates: `minecraft:chain` was renamed `minecraft:iron_chain` at 26.3; the
   palette string is rewritten byte for byte (as MVS had to do).
6. `template_pool/halls.json`: the jar's pool names
   `betterfortresses:halls/hall_4` and the jar ships `halls/hall_4_.nbt` (one
   trailing underscore), so that element could never place — an upstream defect
   (the file was renamed and the pool entry was not). The element points at the
   template the jar actually ships.

7. `processor_list/main.json`: the jar's four `betterfortresses:pillar_processor`
   entries are carried as the pin's `horizon:yung_pillar`. The jar supplies every
   field the pin's decoder reads (`target_block`, `target_block_output`,
   `pillar_states`, including `yungsapi:altitude`), so this is a data carry; only
   the 1.21.1 block-state shape (`{"Name": id}`) is rewritten to 26.3 (`{"id": id}`).
   The other Java processors carry no data fields and stay out.
9. `processor_list/main.json`: the jar's `betterfortresses:stair_pillar_processor`
   is carried as `horizon:stair_pillar` with the Java class's constants
   (`StairPillarProcessor.java` @1.21.1: triggers stone_brick_stairs/
   purpur_stairs :36, purpur -> red_nether_bricks :44, stone ->
   red_nether_brick_stairs :46, front red_nether_brick_stairs :62, pillar
   red_nether_bricks :74). Semantic difference: the pin's guard is the piece
   bounding box (`outside_chunk`), the Java guard is the WorldGenRegion centre
   chunk (natural generation only).
10. `processor_list/main.json`: the jar's `betterfortresses:nether_wart_processor`
   is carried as a `minecraft:rule` entry appended to the carried vanilla rules:
   `NetherWartProcessor.java:30-34` turns a nether_wart into air with
   probability 0.1 per position, which is exactly a rule's
   `random_block_match` (p=0.1) -> `output_state` air. No input overlap with
   the carried rules, so first-match order cannot change any other rule.
11. `structure/fortress.json`: the 1.21.1 spawner entries carry
   `minCount`/`maxCount`; 26.3 (and the pin's `parse_entries`,
   `horizon-client-render/src/biome.rs:26`) reads `count` only, so an applying
   table spawned 1 mob per event. Each entry's two numbers become the pin's
   shape: a plain number when they are equal, `minecraft:uniform`
   min/max otherwise. Values are the jar's, unchanged.

Usage: apply_patches.py [--content DIR] [--jar FILE] [--dry-run]
"""

from __future__ import annotations

import argparse
import gzip
import json
import sys
import zipfile
from pathlib import Path

PORT = Path(__file__).resolve().parent.parent
DEFAULT_CONTENT = PORT / "content"
DEFAULT_JAR = PORT.parent / "_shared/licence-cache/betterfortresses-3.1.5.jar"

# YUNG's own `size` for the fortress, and the pin's vanilla bound.
YUNG_SIZE = 46
PIN_SIZE_CAP = 20


def read_json(path: Path) -> dict:
    return json.loads(path.read_text())


def write_json(path: Path, doc: dict) -> None:
    path.write_text(json.dumps(doc, indent=2) + "\n")


def patch_structure_set(content: Path, dry: bool) -> list[str]:
    path = content / "data/betterfortresses/worldgen/structure_set/fortress.json"
    doc = read_json(path)
    placement = doc["placement"]
    changed: list[str] = []
    if placement.get("type") == "yungsapi:enhanced_random_spread":
        placement["type"] = "minecraft:random_spread"
        changed.append("placement type yungsapi:enhanced_random_spread -> minecraft:random_spread")
    zone = placement.pop("enhanced_exclusion_zone", None)
    if zone is not None:
        tag = zone.get("other_set", "")
        members: list[str] = []
        if tag.startswith("#"):
            tag_path = content / "data" / f"{tag[1:].split(':', 1)[0]}/tags/worldgen/structure_set/" \
                f"{tag[1:].split(':', 1)[1]}.json"
            members = list(read_json(tag_path)["values"])
        placement["horizon:exclusion_zone"] = {
            "other_sets": members,
            "chunk_count": zone.get("chunk_count"),
        }
        changed.append(f"enhanced_exclusion_zone -> horizon:exclusion_zone {members}")
    if not dry and changed:
        write_json(path, doc)
    return changed


def patch_structure(content: Path, dry: bool) -> list[str]:
    path = content / "data/betterfortresses/worldgen/structure/fortress.json"
    doc = read_json(path)
    changed: list[str] = []
    terrain = doc.pop("enhanced_terrain_adaptation", None)
    if terrain is not None:
        terrain.pop("type", None)
        doc["horizon:enhanced_terrain_adaptation"] = terrain
        changed.append("enhanced_terrain_adaptation -> horizon:enhanced_terrain_adaptation")
    if doc.get("size") == YUNG_SIZE:
        doc["size"] = PIN_SIZE_CAP
        changed.append(f"size {YUNG_SIZE} -> {PIN_SIZE_CAP} (the pin's jigsaw bound)")
    if not dry and changed:
        write_json(path, doc)
    return changed


def patch_pool_conditions(content: Path, dry: bool) -> list[str]:
    """Drops elements whose `yungsapi:mod_loaded` condition can never hold."""
    changed: list[str] = []
    pools = content / "data/betterfortresses/worldgen/template_pool"
    dropped_templates: set[str] = set()
    for path in sorted(pools.rglob("*.json")):
        doc = read_json(path)
        elements = doc.get("elements")
        if not isinstance(elements, list):
            continue
        kept = []
        for entry in elements:
            element = entry.get("element", {})
            condition = element.get("condition", {})
            if condition.get("type") == "yungsapi:mod_loaded":
                modid = condition.get("modid")
                location = element.get("location", "")
                changed.append(
                    f"{path.relative_to(pools)}: dropped {location} (yungsapi:mod_loaded {modid})")
                if location:
                    dropped_templates.add(location)
                continue
            kept.append(entry)
        if len(kept) != len(elements):
            doc["elements"] = kept
            if not dry:
                write_json(path, doc)
    for location in sorted(dropped_templates):
        ns, _, path = location.partition(":")
        template = content / "data" / ns / "structure" / f"{path}.nbt"
        if template.is_file():
            changed.append(f"dropped template {location} (only reachable through the gated element)")
            if not dry:
                template.unlink()
    return changed


def patch_hall_4(content: Path, dry: bool) -> list[str]:
    """Points `halls.json` at the template the jar ships (`hall_4_`)."""
    path = content / "data/betterfortresses/worldgen/template_pool/halls.json"
    doc = read_json(path)
    changed: list[str] = []
    for entry in doc.get("elements", []):
        element = entry.get("element", {})
        if element.get("location") == "betterfortresses:halls/hall_4":
            element["location"] = "betterfortresses:halls/hall_4_"
            changed.append("halls.json: element location halls/hall_4 -> halls/hall_4_ "
                           "(the jar's template name)")
    if changed and not dry:
        write_json(path, doc)
    return changed


def patch_chain(content: Path, dry: bool) -> list[str]:
    """`minecraft:chain` -> `minecraft:iron_chain` in the length-prefixed NBT."""
    changed: list[str] = []
    old = b"minecraft:chain"
    new = b"minecraft:iron_chain"
    templates = content / "data/betterfortresses/structure"
    for path in sorted(templates.rglob("*.nbt")):
        raw = path.read_bytes()
        tag = gzip.decompress(raw)
        hits = tag.count(b"\x00\x0fminecraft:chain")
        if hits == 0:
            continue
        # The tag is length-prefixed, so the new name is one byte longer and the
        # prefix has to grow with it; every hit is a palette entry here.
        tag = tag.replace(b"\x00\x0fminecraft:chain", b"\x00\x14minecraft:iron_chain")
        assert tag.count(old) == 0, path
        assert tag.count(new) == hits, path
        changed.append(f"{path.relative_to(templates)}: {hits} x minecraft:chain -> minecraft:iron_chain")
        if not dry:
            with gzip.GzipFile(filename="", mode="wb", fileobj=open(path, "wb"), mtime=0) as out:
                out.write(tag)
    return changed


def patch_pillars(content: Path, jar: Path, dry: bool) -> list[str]:
    """Carry the jar's four Java pillar processors as `horizon:yung_pillar`.

    The jar's `pillar_processor` entry already names every field the pin's
    `horizon:yung_pillar` decoder reads, so this is a faithful data carry. Only
    the block-state shape changes from 1.21.1's `{"Name": id}` to 26.3's
    `{"id": id}`. Idempotent: re-running leaves an already-patched list alone.
    """
    path = content / "data/betterfortresses/worldgen/processor_list/main.json"
    doc = read_json(path)
    processors = doc["processors"]
    if any(p.get("processor_type") == "horizon:yung_pillar" for p in processors):
        return []

    with zipfile.ZipFile(jar) as archive:
        original = json.loads(archive.read(
            "data/betterfortresses/worldgen/processor_list/main.json"))

    def state(value: dict) -> dict:
        return {"id": value.get("Name") or value.get("id")}

    def randomizer(value: dict) -> dict:
        entries = []
        for entry in value.get("entries", []):
            out = {"blockState": state(entry["blockState"]),
                   "probability": entry["probability"]}
            if "condition" in entry:
                out["condition"] = entry["condition"]
            entries.append(out)
        return {"defaultBlockState": state(value["defaultBlockState"]),
                "entries": entries}

    carried = [{
        "processor_type": "horizon:yung_pillar",
        "target_block": state(p["target_block"]),
        "target_block_output": randomizer(p["target_block_output"]),
        "pillar_states": randomizer(p["pillar_states"]),
    } for p in original["processors"]
        if p.get("processor_type") == "betterfortresses:pillar_processor"]
    if not carried:
        return []

    # Insert before the carried `minecraft:rule`, keeping the vanilla rules last.
    index = next((i for i, p in enumerate(processors)
                  if p.get("processor_type") == "minecraft:rule"), len(processors))
    for offset, processor in enumerate(carried):
        processors.insert(index + offset, processor)
    if not dry:
        write_json(path, doc)
    return [f"processor list: {len(carried)} jar pillar_processor entries -> "
            f"horizon:yung_pillar (26.3 block-state shape)"]


def patch_stairs(content: Path, dry: bool) -> list[str]:
    """Carry the jar's `stair_pillar_processor` as `horizon:stair_pillar`.

    The jar entry has no fields; the values are the Java class constants
    (StairPillarProcessor.java @1.21.1 :36/:44/:46/:62/:74 — see the module
    docstring). Inserted first, mirroring the jar list's order. Idempotent.
    """
    path = content / "data/betterfortresses/worldgen/processor_list/main.json"
    doc = read_json(path)
    if any(p.get("processor_type") == "horizon:stair_pillar" for p in doc["processors"]):
        return []
    entry = {
        "processor_type": "horizon:stair_pillar",
        "blocks": {
            "minecraft:stone_brick_stairs": "minecraft:red_nether_brick_stairs",
            "minecraft:purpur_stairs": "minecraft:red_nether_bricks",
        },
        "front": "minecraft:red_nether_brick_stairs",
        "pillar": "minecraft:red_nether_bricks",
    }
    doc["processors"].insert(0, entry)
    if not dry:
        write_json(path, doc)
    return ["processor list: stair_pillar_processor Java constants -> horizon:stair_pillar"]


def patch_wart(content: Path, dry: bool) -> list[str]:
    """Carry the jar's `nether_wart_processor` as a `minecraft:rule` entry.

    NetherWartProcessor.java:30-34: nether_wart -> air with probability 0.1
    (per-position random). Appended to the carried minecraft:rule processor;
    the input block is disjoint from every carried rule's input, so order
    cannot change their behaviour. Idempotent.
    """
    path = content / "data/betterfortresses/worldgen/processor_list/main.json"
    doc = read_json(path)
    rule_processor = next(
        (p for p in doc["processors"] if p.get("processor_type") == "minecraft:rule"), None)
    if rule_processor is None:
        return []
    rules = rule_processor.setdefault("rules", [])
    if any(r.get("input_predicate", {}).get("block") == "minecraft:nether_wart" for r in rules):
        return []
    rules.append({
        "input_predicate": {
            "block": "minecraft:nether_wart",
            "predicate_type": "minecraft:random_block_match",
            "probability": 0.1,
        },
        "location_predicate": {"predicate_type": "minecraft:always_true"},
        "output_state": {"id": "minecraft:air"},
    })
    if not dry:
        write_json(path, doc)
    return ["processor list: nether_wart_processor (p=0.1 -> air) carried as a "
            "minecraft:rule entry"]


def patch_spawn_counts(content: Path, dry: bool) -> list[str]:
    """Rewrite the 1.21.1 spawner entries into the pin's `count` shape.

    The jar (and 1.21.1) writes `minCount`/`maxCount`; 26.3 and the pin's
    `parse_entries` (`horizon-client-render/src/biome.rs:26`) read `count`
    (a number, `minecraft:constant` or `minecraft:uniform`), so every other key
    fell back to a count of 1. Values are the jar's: equal bounds become a
    plain number, a range becomes uniform min/max. Idempotent.
    """
    path = content / "data/betterfortresses/worldgen/structure/fortress.json"
    doc = read_json(path)
    spawns = doc.get("spawn_overrides", {}).get("monster", {}).get("spawns", [])
    changed = []
    for entry in spawns:
        if "minCount" not in entry and "maxCount" not in entry:
            continue
        lo = entry.pop("minCount")
        hi = entry.pop("maxCount")
        entry["count"] = lo if lo == hi else {
            "type": "minecraft:uniform",
            "min_inclusive": lo,
            "max_inclusive": hi,
        }
        changed.append(f"{entry.get('type')} {lo}-{hi}")
    if changed and not dry:
        write_json(path, doc)
    if not changed:
        return []
    return [f"structure spawn_overrides: 1.21.1 minCount/maxCount -> the pin's count "
            f"({', '.join(changed)})"]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--content", type=Path, default=DEFAULT_CONTENT)
    parser.add_argument("--jar", type=Path, default=DEFAULT_JAR)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if not (args.content / "horizon-mod.toml").is_file():
        print(f"not a content mod: {args.content}", file=sys.stderr)
        return 2
    if not args.jar.is_file():
        print(f"missing jar for the pillar carry: {args.jar}", file=sys.stderr)
        return 2
    changed: list[str] = []
    changed += patch_structure_set(args.content, args.dry_run)
    changed += patch_structure(args.content, args.dry_run)
    changed += patch_pool_conditions(args.content, args.dry_run)
    changed += patch_hall_4(args.content, args.dry_run)
    changed += patch_chain(args.content, args.dry_run)
    changed += patch_pillars(args.content, args.jar, args.dry_run)
    changed += patch_stairs(args.content, args.dry_run)
    changed += patch_wart(args.content, args.dry_run)
    changed += patch_spawn_counts(args.content, args.dry_run)
    if not changed:
        print("patches: nothing to do (already applied)")
        return 0
    for line in changed:
        print(f"patch: {line}")
    if args.dry_run:
        print(f"patches: {len(changed)} change(s) not written (--dry-run)")
    else:
        print(f"patches: {len(changed)} change(s) written")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
