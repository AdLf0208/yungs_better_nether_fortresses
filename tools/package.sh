#!/usr/bin/env bash
# Build the delivered `.hmod` from `content/` at the campaign pin, inject the
# licence notices, and check the result with the pin's own `cargo-horizon-mod`
# (the same code the registry runs).
#
# Run inside a build slot:
#   ports/tools/build-slot.sh run --job betterfortresses-pack --port ports/betterfortresses \
#       --step package -- env CARGO_INCREMENTAL=0 tools/package.sh
set -euo pipefail

PORT=$(cd "$(dirname "$0")/.." && pwd)
CLONE=$(cd "$PORT/../.." && pwd)
HORIZON=${HORIZON:-$CLONE/ports/_shared/pins/horizon-7ec3f5b}
ID=$(basename "$PORT")
LOGS=$PORT/target/ladder
mkdir -p "$LOGS"
cd "$PORT"

CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$PORT/target/carry-tools}
export CARGO_TARGET_DIR
export CARGO_INCREMENTAL=0

(
    cd content
    cargo run --locked --offline --quiet \
        --manifest-path "$HORIZON/crates/cargo-horizon-mod/Cargo.toml" -- horizon-mod build
) 2>&1 | tee "$LOGS/package-hmod.log"
# The delivered package lives in the port root (the brief's "one .hmod in the
# port root"); `content/` is the unpacked source it is built from.
cp "content/target/horizon-mod/$ID.hmod" "$ID.hmod"

# The launcher packs `horizon-mod.toml` + assets/data only, so the notices are
# appended to the delivered archive: the content reader ignores a root
# `LICENSE*`, and a downloaded copy then carries what it is distributed under.
python3 tools/notice.py "$ID.hmod" | tee -a "$LOGS/package-hmod.log"
(
    cd content
    cargo run --locked --offline --quiet \
        --manifest-path "$HORIZON/crates/cargo-horizon-mod/Cargo.toml" -- horizon-mod check "../$ID.hmod"
) 2>&1 | tee -a "$LOGS/package-hmod.log"

echo "== artifact =="
f="$ID.hmod"
size=$(stat -c %s "$f")
sha=$(sha256sum "$f" | cut -d' ' -f1)
entries=$(python3 -c "import sys,zipfile; print(len(zipfile.ZipFile(sys.argv[1]).namelist()))" "$f")
echo "$f size=$size sha256=$sha entries=$entries"
