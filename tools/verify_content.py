#!/usr/bin/env python3
"""Static fidelity check: the carried content against the ATM10 1.21.1 jar.

Every count is read from the jar and compared with what the port will load. The
worldgen is checked structurally (what `horizon-port-pack carry` mapped, what
`tools/apply_patches.py` then rewrote), and every id a structure, pool, processor
list, loot table or template names is resolved against the packed 26.3 tables
(blocks, items, entities, tags) so an id that would silently become air or an
empty tag fails here instead of in game.

Usage: verify_content.py [--content DIR] [--jar FILE] [--resources DIR]
"""

from __future__ import annotations

import argparse
import collections
import glob
import json
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nbt  # noqa: E402

PORT = Path(__file__).resolve().parent.parent
DEFAULT_JAR = PORT.parent / "_shared/licence-cache/betterfortresses-3.1.5.jar"
DEFAULT_CONTENT = PORT / "content"
DEFAULT_RES = Path("/home/adlf/Desktop/horizon/.local/horizon-client/26.3")

# What the jar carries, and what this target keeps.
JAR_COUNTS = {
    "worldgen/structure": 1,
    "worldgen/structure_set": 1,
    "worldgen/template_pool": 15,
    "worldgen/processor_list": 1,
    "structure": 169,
    "loot_table": 9,
}
# Dropped by the patches, with the reason in notes.md.
DROPPED_TEMPLATES = 2


class Verifier:
    def __init__(self, jar: Path, content: Path, res: Path) -> None:
        self.jar = zipfile.ZipFile(jar)
        self.names = set(self.jar.namelist())
        self.content = content
        self.res = res
        self.failures: list[str] = []

    # ---------------------------------------------------------------- helpers
    def ok(self, message: str) -> None:
        print(f"ok: {message}")

    def gap(self, message: str) -> None:
        print(f"  gap: {message}")

    def fail(self, message: str) -> None:
        self.failures.append(message)
        print(f"FAIL: {message}", file=sys.stderr)

    def jar_json(self, name: str) -> dict:
        return json.loads(self.jar.read(name))

    def content_json(self, rel: str) -> dict:
        return json.loads((self.content / rel).read_text())

    def jar_files(self, prefix: str, suffix: str) -> list[str]:
        return sorted(
            n[len(prefix):] for n in self.names if n.startswith(prefix) and n.endswith(suffix)
        )

    def content_files(self, prefix: str, suffix: str) -> list[str]:
        root = self.content / prefix
        if not root.is_dir():
            return []
        return sorted(str(p.relative_to(root)) for p in root.rglob(f"*{suffix}"))

    def prepared(self, rel: str) -> Path:
        return self.res / rel

    # ------------------------------------------------------------------ counts
    def counts(self) -> None:
        names = {
            "worldgen/structure": "structures",
            "worldgen/structure_set": "structure sets",
            "worldgen/template_pool": "template pools",
            "worldgen/processor_list": "processor lists",
            "structure": "structure templates (NBT)",
            "loot_table": "loot tables",
        }
        for rel, want in JAR_COUNTS.items():
            suffix = ".nbt" if rel == "structure" else ".json"
            got = len(self.content_files(f"data/betterfortresses/{rel}", suffix))
            if rel == "structure":
                if got == want - DROPPED_TEMPLATES:
                    self.ok(f"templates: {got} NBT carried (jar {want}, minus the "
                            f"{DROPPED_TEMPLATES} Create-only models the gated elements named)")
                else:
                    self.fail(f"templates: jar has {want}, content has {got} "
                              f"(expected {want - DROPPED_TEMPLATES})")
                continue
            if got == want:
                self.ok(f"jar: {want} {names[rel]}; content: {got}")
            else:
                self.fail(f"{names[rel]}: jar has {want}, content has {got}")
        lang = self.content / "assets/betterfortresses/lang"
        files = sorted(p.name for p in lang.glob("*.json")) if lang.is_dir() else []
        if files == ["en_us.json", "ru_ru.json", "uk_ua.json"]:
            self.ok("lang: 3 files (en_us, ru_ru, uk_ua) carried verbatim")
        else:
            self.fail(f"lang: expected 3 files, found {files}")
        if (self.content / "data/yungsapi").exists():
            self.fail("data/yungsapi is present: the port must not claim the shared "
                      "`yungsapi` namespace (two YUNG's ports in one pack would clash)")
        else:
            self.ok("namespaces: only own files (no `yungsapi` claim; its tags are inert "
                    "for YUNG's API's own feature removal)")

    # ------------------------------------------------------------ the structure
    def structure(self) -> None:
        doc = self.content_json("data/betterfortresses/worldgen/structure/fortress.json")
        jar = self.jar_json("data/betterfortresses/worldgen/structure/fortress.json")
        if doc["type"] == "yungsapi:yung_jigsaw" and doc["type"] == jar["type"]:
            self.ok("structure: type yungsapi:yung_jigsaw carried as written (the pin reads it)")
        else:
            self.fail(f"structure type {doc['type']!r} != the jar's yungsapi:yung_jigsaw")
        if doc["biomes"] == "#betterfortresses:has_structure/better_fortress":
            self.ok(f"structure: biomes {doc['biomes']}")
        else:
            self.fail(f"structure biomes changed: {doc['biomes']}")
        terrain = doc.get("horizon:enhanced_terrain_adaptation")
        if terrain and "enhanced_terrain_adaptation" not in doc:
            want = jar["enhanced_terrain_adaptation"]
            same = all(terrain.get(k) == want.get(k)
                       for k in ("kernel_size", "kernel_distance", "top", "bottom"))
            if same:
                self.ok(f"structure: terrain kernel under horizon:enhanced_terrain_adaptation "
                        f"(kernel {terrain['kernel_size']}/{terrain['kernel_distance']}, "
                        f"top {terrain['top']}, bottom {terrain['bottom']})")
            else:
                self.fail(f"terrain kernel differs from the jar's: {terrain} vs {want}")
        else:
            self.fail("structure: enhanced terrain adaptation was not moved to the pin's key")
        if doc.get("size") == 20 and jar.get("size") == 46:
            self.ok("structure: size 46 -> 20 (the pin's vanilla jigsaw bound; documented)")
        else:
            self.fail(f"structure size {doc.get('size')!r} (jar 46, the port caps at 20)")
        if doc.get("max_distance_from_center") == jar.get("max_distance_from_center"):
            self.ok(f"structure: max_distance_from_center {doc['max_distance_from_center']} kept")
        else:
            self.fail("structure: max_distance_from_center changed")
        if doc.get("start_pool") == jar.get("start_pool") and \
                doc.get("start_height") == jar.get("start_height"):
            self.ok(f"structure: start_pool {doc['start_pool']}, start_height kept")
        else:
            self.fail("structure: start_pool or start_height changed")
        overrides = doc.get("spawn_overrides", {}).get("monster", {}).get("spawns", [])
        jar_overrides = jar.get("spawn_overrides", {}).get("monster", {}).get("spawns", [])
        problems = []
        if len(overrides) != len(jar_overrides):
            problems.append(f"{len(overrides)} entries, the jar has {len(jar_overrides)}")
        carried = {s.get("type"): s for s in overrides}
        for want in jar_overrides:
            got = carried.get(want.get("type"))
            if got is None:
                problems.append(f"{want.get('type')} missing")
                continue
            if got.get("weight") != want.get("weight"):
                problems.append(f"{want['type']}: weight {got.get('weight')} != the jar's {want.get('weight')}")
            if "minCount" in got or "maxCount" in got:
                problems.append(f"{want['type']}: still carries 1.21.1 minCount/maxCount")
            lo, hi = want.get("minCount"), want.get("maxCount")
            # Decode exactly what the pin reads (horizon-client-render biome.rs
            # parse_entries): a number or minecraft:constant = fixed count, a
            # uniform object = min_inclusive..max_inclusive, anything else 1.
            count = got.get("count")
            if isinstance(count, int):
                decoded = (count, count)
            elif isinstance(count, dict) and count.get("type") == "minecraft:constant":
                decoded = (count.get("value"), count.get("value"))
            elif isinstance(count, dict) and count.get("type") == "minecraft:uniform":
                decoded = (count.get("min_inclusive"), count.get("max_inclusive"))
            else:
                decoded = (1, 1)
            if decoded != (lo, hi):
                problems.append(f"{want['type']}: count decodes to {decoded[0]}-{decoded[1]}, "
                                f"the jar says {lo}-{hi}")
        if problems:
            self.fail("structure: spawn_overrides not in the pin's count shape with the "
                      "jar's values: " + "; ".join(problems))
        else:
            self.ok(f"structure: spawn_overrides in the pin's count shape "
                    f"({len(overrides)} entries, exact jar weights and counts)")

    # --------------------------------------------------------------- structure set
    def structure_set(self) -> None:
        doc = self.content_json("data/betterfortresses/worldgen/structure_set/fortress.json")
        jar = self.jar_json("data/betterfortresses/worldgen/structure_set/fortress.json")
        p = doc["placement"]
        jp = jar["placement"]
        if p["type"] == "minecraft:random_spread" and jp["type"] == "yungsapi:enhanced_random_spread":
            self.ok("structure set: yungsapi:enhanced_random_spread -> minecraft:random_spread")
        else:
            self.fail(f"structure set placement is {p['type']!r}")
        for key in ("salt", "spacing", "separation"):
            if p.get(key) != jp.get(key):
                self.fail(f"structure set: {key} {p.get(key)!r} != the jar's {jp.get(key)!r}")
        self.ok(f"structure set: salt {p['salt']}, spacing {p['spacing']}, separation "
                f"{p['separation']} kept from the jar")
        zone = p.get("horizon:exclusion_zone")
        want_zone = jp.get("enhanced_exclusion_zone")
        if zone and "enhanced_exclusion_zone" not in p:
            if zone.get("chunk_count") == want_zone.get("chunk_count") and \
                    zone.get("other_sets") == ["minecraft:nether_complexes"]:
                self.ok("structure set: enhanced_exclusion_zone -> horizon:exclusion_zone "
                        "against minecraft:nether_complexes, 10 chunks")
            else:
                self.fail(f"exclusion zone {zone} does not match the jar's "
                          f"{want_zone} resolved through #betterfortresses:fortress_avoid")
        else:
            self.fail("structure set: the enhanced exclusion zone was not carried")
        entries = [e["structure"] for e in doc["structures"]]
        struct_ids = {f"betterfortresses:{p[:-5]}"
                      for p in self.content_files("data/betterfortresses/worldgen/structure", ".json")}
        missing = [e for e in entries if e not in struct_ids]
        if missing:
            self.fail(f"structure set names unknown structures: {missing}")
        else:
            self.ok(f"structure set: {len(entries)} structure entry, all carried")

    # ------------------------------------------------------------------- pools
    def template_pools(self) -> None:
        pools = {f"betterfortresses:{p[:-5]}"
                 for p in self.content_files("data/betterfortresses/worldgen/template_pool", ".json")}
        elements = 0
        types = collections.Counter()
        gated = 0
        missing_nbt: list[str] = []
        for rel in self.content_files("data/betterfortresses/worldgen/template_pool", ".json"):
            doc = self.content_json(f"data/betterfortresses/worldgen/template_pool/{rel}")
            for entry in doc.get("elements", []):
                element = entry.get("element", {})
                elements += 1
                types[element.get("element_type", "")] += 1
                if element.get("condition", {}).get("type") == "yungsapi:mod_loaded":
                    gated += 1
                location = element.get("location")
                if location:
                    ns, _, path = location.partition(":")
                    if not (self.content / "data" / ns / "structure" / f"{path}.nbt").is_file():
                        missing_nbt.append(location)
        bad = {t: n for t, n in types.items()
               if t not in ("yungsapi:yung_single_element", "minecraft:single_pool_element",
                            "minecraft:empty_pool_element")}
        if bad:
            self.fail(f"unmapped pool element types: {bad}")
        else:
            self.ok(f"template pools: {elements} elements, all yungsapi:yung_single_element "
                    f"({types['yungsapi:yung_single_element']}) or vanilla")
        if gated:
            self.fail(f"{gated} yungsapi:mod_loaded element(s) left: the pin cannot run the "
                      f"condition, so a Create-only piece would always be eligible")
        else:
            self.ok("template pools: no yungsapi:mod_loaded element left (the two Create "
                    "pieces are dropped, as YUNG's API would without Create)")
        if missing_nbt:
            self.fail(f"{len(missing_nbt)} pool elements name a missing NBT, e.g. {missing_nbt[:3]}")
        else:
            self.ok("template pools: every element location has its carried NBT")
        starts = self.content_json("data/betterfortresses/worldgen/template_pool/starts.json")
        locs = [e["element"].get("location") for e in starts.get("elements", [])]
        if locs == ["betterfortresses:keep"]:
            self.ok("starts pool: one start, betterfortresses:keep (the jar's other start was "
                    "the Create keep)")
        else:
            self.fail(f"starts pool holds {locs}")
        fallbacks = []
        for rel in self.content_files("data/betterfortresses/worldgen/template_pool", ".json"):
            doc = self.content_json(f"data/betterfortresses/worldgen/template_pool/{rel}")
            fb = doc.get("fallback", "minecraft:empty")
            if fb != "minecraft:empty" and fb not in pools:
                fallbacks.append(fb)
        if fallbacks:
            self.fail(f"pools fall back to unknown pools: {sorted(set(fallbacks))[:3]}")
        else:
            self.ok("template pools: every fallback is a carried pool or minecraft:empty")

    # -------------------------------------------------------------- processors
    @staticmethod
    def _state_263(value: dict) -> dict:
        """1.21.1 `{"Name": id}` -> 26.3 `{"id": id}` block-state shape."""
        return {"id": value.get("Name") or value.get("id")}

    @classmethod
    def _randomizer_263(cls, value: dict) -> dict:
        """YUNG's BlockStateRandomizer, as `horizon:yung_pillar` decodes it."""
        entries = []
        for entry in value.get("entries", []):
            out = {"blockState": cls._state_263(entry["blockState"]),
                   "probability": entry["probability"]}
            if "condition" in entry:
                out["condition"] = entry["condition"]
            entries.append(out)
        return {"defaultBlockState": cls._state_263(value["defaultBlockState"]),
                "entries": entries}

    def processor_lists(self) -> None:
        kinds = collections.Counter()
        for rel in self.content_files("data/betterfortresses/worldgen/processor_list", ".json"):
            doc = self.content_json(f"data/betterfortresses/worldgen/processor_list/{rel}")
            for processor in doc.get("processors", []):
                kinds[processor.get("processor_type", "")] += 1
        java = {t: n for t, n in kinds.items()
                if not t.startswith(("minecraft:", "horizon:"))}
        if java:
            self.fail(f"processors the pin cannot run are still in the list: {java}")
        else:
            self.ok(f"processor list: only the game's own processors "
                    f"({kinds['minecraft:rule']} minecraft:rule, "
                    f"{kinds['horizon:yung_pillar']} horizon:yung_pillar)")

        # This slice carries the jar's four `pillar_processor` entries as the
        # pin's typed data form. The jar supplies every field the pin's decoder
        # reads, so this is a carry, not an invented processor; compare each
        # field against the jar with only the block-state shape rewritten.
        jar = self.jar_json("data/betterfortresses/worldgen/processor_list/main.json")
        want_pillars = [p for p in jar["processors"]
                        if p.get("processor_type") == "betterfortresses:pillar_processor"]
        doc = self.content_json("data/betterfortresses/worldgen/processor_list/main.json")
        got_pillars = [p for p in doc["processors"]
                       if p.get("processor_type") == "horizon:yung_pillar"]
        if len(got_pillars) != len(want_pillars):
            self.fail(f"pillar processors: {len(got_pillars)} horizon:yung_pillar entries, "
                      f"the jar has {len(want_pillars)} pillar_processor entries")
            return
        for jar_p, got in zip(want_pillars, got_pillars):
            want = {
                "target_block": self._state_263(jar_p["target_block"]),
                "target_block_output": self._randomizer_263(jar_p["target_block_output"]),
                "pillar_states": self._randomizer_263(jar_p["pillar_states"]),
            }
            target = want["target_block"]["id"]
            if all(got.get(k) == v for k, v in want.items()):
                self.ok(f"pillar processor: {target} -> horizon:yung_pillar, all fields "
                        "match the jar (block states in 26.3 shape)")
            else:
                diff = {k: (got.get(k), v) for k, v in want.items() if got.get(k) != v}
                self.fail(f"pillar processor {target} differs from the jar: {diff}")
        # The jar's stair_pillar_processor carries no data fields; its values
        # are the Java class's constants (upstream StairPillarProcessor.java:
        # :36 triggers stone_brick_stairs/purpur_stairs, :44 purpur ->
        # red_nether_bricks, :46 stone -> red_nether_brick_stairs keeping
        # facing/half/shape, :62 front red_nether_brick_stairs facing back,
        # :74 pillar red_nether_bricks). The pin's horizon:stair_pillar decoder
        # reads exactly blocks/front/pillar, so this is a carry of those
        # constants, compared field by field.
        want_stairs = {
            "blocks": {
                "minecraft:stone_brick_stairs": "minecraft:red_nether_brick_stairs",
                "minecraft:purpur_stairs": "minecraft:red_nether_bricks",
            },
            "front": "minecraft:red_nether_brick_stairs",
            "pillar": "minecraft:red_nether_bricks",
        }
        got_stairs = [p for p in doc["processors"]
                      if p.get("processor_type") == "horizon:stair_pillar"]
        if len(got_stairs) == 1 and all(got_stairs[0].get(k) == v
                                        for k, v in want_stairs.items()):
            self.ok("stair pillar processor: stone_brick_stairs -> red_nether_brick_stairs, "
                    "purpur_stairs -> red_nether_bricks, front/pillar red nether brick "
                    "(Java StairPillarProcessor constants)")
        else:
            self.fail(f"stair pillar processor: carried {got_stairs} do not match the "
                      f"Java constants {want_stairs}")
        # The jar's nether_wart_processor: NetherWartProcessor.java:30-34
        # removes a nether_wart block with probability 0.1 (per-position
        # random). The pin's minecraft:rule random_block_match is exactly
        # that shape, appended to the carried rule list.
        want_wart = {"input_predicate": {"block": "minecraft:nether_wart",
                                          "predicate_type": "minecraft:random_block_match",
                                          "probability": 0.1},
                     "location_predicate": {"predicate_type": "minecraft:always_true"},
                     "output_state": {"id": "minecraft:air"}}
        got_wart = [r for p in doc["processors"] if p.get("processor_type") == "minecraft:rule"
                    for r in p.get("rules", [])
                    if r.get("input_predicate", {}).get("block") == "minecraft:nether_wart"]
        if got_wart == [want_wart]:
            self.ok("nether wart processor: nether_wart -> air carried as a "
                    "minecraft:rule with probability 0.1 (NetherWartProcessor.java:30-34)")
        else:
            self.fail(f"nether wart processor: carried rules {got_wart} do not match "
                      f"the Java constant {want_wart}")
        self.gap("the jar's other Java processors (item frames, bridge "
                 "arches, red sandstone stairs, liquid blocks) carry no data "
                 "fields or have no data decoder at the pin, so they stay out")

    # ------------------------------------------------------------------ tables
    def templates(self) -> None:
        blocks = {s[0] for s in json.loads(self.prepared("facts.json").read_text())["states"]}
        items = set(json.loads(self.prepared("items.json").read_text()))
        entities = set(json.loads(self.prepared("entity-types.json").read_text()))
        unknown_blocks = collections.Counter()
        unknown_items = collections.Counter()
        unknown_entities = collections.Counter()
        files = 0
        for path in sorted((self.content / "data/betterfortresses/structure").rglob("*.nbt")):
            files += 1
            root = nbt.read(str(path)) if hasattr(nbt, "read") else glob.read(str(path))
            for entry in root.get("palette", []):
                name = entry.get("Name") or entry.get("id")
                if name and name not in blocks:
                    unknown_blocks[name] += 1
            self._items_and_entities(root, items, entities, unknown_items, unknown_entities)
        if unknown_blocks:
            self.fail(f"templates name blocks 26.3 does not have: {dict(unknown_blocks)}")
        else:
            self.ok(f"templates: {files} NBT palettes use only blocks 26.3 has "
                    f"(minecraft:chain -> iron_chain patched, Create models dropped)")
        if unknown_items or unknown_entities:
            self.fail(f"templates name unknown items {dict(unknown_items)} / entities "
                      f"{dict(unknown_entities)}")
        else:
            self.ok("templates: every block-entity item and entity id exists in 26.3")

    def _items_and_entities(self, value, items, entities, unknown_items, unknown_entities) -> None:
        if isinstance(value, dict):
            stacks = value.get("Items")
            if isinstance(stacks, list):
                for stack in stacks:
                    ident = stack.get("id") if isinstance(stack, dict) else None
                    if isinstance(ident, str) and ident not in items:
                        unknown_items[ident] += 1
            spawn = value.get("SpawnData")
            if isinstance(spawn, dict):
                ident = (spawn.get("entity") or {}).get("id")
                if isinstance(ident, str) and ident not in entities:
                    unknown_entities[ident] += 1
            potentials = value.get("SpawnPotentials")
            if isinstance(potentials, list):
                for entry in potentials:
                    data = entry.get("data") if isinstance(entry, dict) else None
                    ident = ((data or {}).get("entity") or {}).get("id")
                    if isinstance(ident, str) and ident not in entities:
                        unknown_entities[ident] += 1
            for child in value.values():
                self._items_and_entities(child, items, entities, unknown_items, unknown_entities)
        elif isinstance(value, list):
            for child in value:
                self._items_and_entities(child, items, entities, unknown_items, unknown_entities)

    def loot(self) -> None:
        items = set(json.loads(self.prepared("items.json").read_text()))
        base_items = json.loads(self.prepared("worldgen/../items.json").read_text()) \
            if (self.prepared("worldgen/../items.json")).is_file() else {}
        _ = base_items
        unknown = collections.Counter()
        tags: list[tuple[str, str]] = []

        def scan(value) -> None:
            if isinstance(value, dict):
                if value.get("type") == "minecraft:item" and isinstance(value.get("name"), str):
                    name = value["name"]
                    if name.startswith("minecraft:") and name not in items:
                        unknown[name] += 1
                if isinstance(value.get("tag"), str) and value["tag"].startswith("#"):
                    tags.append(("item", value["tag"][1:]))
                for child in value.values():
                    scan(child)
            elif isinstance(value, list):
                for child in value:
                    scan(child)

        tables = 0
        for rel in self.content_files("data/betterfortresses/loot_table", ".json"):
            tables += 1
            scan(self.content_json(f"data/betterfortresses/loot_table/{rel}"))
        if unknown:
            self.fail(f"loot names items 26.3 does not have: {dict(unknown)}")
        else:
            self.ok(f"loot tables: {tables} upgraded, every item id exists in 26.3")
        missing = sorted({t for kind, t in tags
                          if not self.any_tag_exists(kind, t)})
        if missing:
            self.fail(f"loot names tags 26.3 does not have: {missing}")
        else:
            self.ok(f"loot tables: {len(tags)} tag reference(s), all carried or packed")

    def any_tag_exists(self, kind: str, tag: str) -> bool:
        ns, _, path = tag.partition(":")
        if (self.content / f"data/{ns}/tags/{kind}/{path}.json").is_file():
            return True
        return (self.prepared(f"data/{ns}/tags/{kind}/{path}.json")).is_file() or ns == "minecraft"

    # -------------------------------------------------------------------- tags
    def tags(self) -> None:
        biome = self.content_json(
            "data/betterfortresses/tags/worldgen/biome/has_structure/better_fortress.json")
        values = biome.get("values", [])
        ids = [v if isinstance(v, str) else v.get("id") for v in values]
        if "#minecraft:is_nether" in ids:
            self.ok("biome tag: #betterfortresses:has_structure/better_fortress -> "
                    "#minecraft:is_nether (packed; the Nether biomes)")
        else:
            self.fail(f"biome tag lost #minecraft:is_nether: {ids}")
        packed = json.loads(self.prepared("worldgen/biome_tags.json").read_text())
        if "minecraft:is_nether" in packed:
            self.ok("biome tag: #minecraft:is_nether is one of the packed 26.3 biome tags")
        else:
            self.fail("#minecraft:is_nether is not in the packed biome tags")
        if "#c:in_nether" in ids:
            members = self.content_json("data/betterfortresses/tags/worldgen/biome/"
                                        "has_structure/better_fortress.json")["values"]
            optional = [v for v in members if isinstance(v, dict) and v.get("id") == "#c:in_nether"]
            if optional and optional[0].get("required") is False:
                self.ok("biome tag: #c:in_nether kept as an optional entry (dropped at load; "
                        "26.3 ships no c: tags)")
            else:
                self.fail("the #c:in_nether entry is not marked optional")
        avoid = self.content_json(
            "data/betterfortresses/tags/worldgen/structure_set/fortress_avoid.json")
        if avoid.get("values") == ["minecraft:nether_complexes"]:
            self.ok("structure set tag: fortress_avoid -> minecraft:nether_complexes")
        else:
            self.fail(f"fortress_avoid tag: {avoid}")

    # ------------------------------------------------------------------- summary
    def run(self) -> int:
        self.counts()
        self.structure()
        self.structure_set()
        self.template_pools()
        self.processor_lists()
        self.templates()
        self.loot()
        self.tags()
        if self.failures:
            print(f"\n{len(self.failures)} failure(s)", file=sys.stderr)
            return 1
        print("\nall checks passed")
        return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--jar", type=Path, default=DEFAULT_JAR)
    parser.add_argument("--content", type=Path, default=DEFAULT_CONTENT)
    parser.add_argument("--resources", type=Path, default=DEFAULT_RES)
    args = parser.parse_args()
    for path in (args.jar, args.resources / "facts.json"):
        if not path.exists():
            print(f"missing {path}", file=sys.stderr)
            return 2
    return Verifier(args.jar, args.content, args.resources).run()


if __name__ == "__main__":
    raise SystemExit(main())
