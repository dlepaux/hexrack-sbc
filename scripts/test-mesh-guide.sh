#!/bin/bash

# ============================================================================
# HexRack SBC - Mesh Cutting Guide Tests
# ============================================================================
# cad/mesh-guide.scad is the plate the filter fabric is traced with (HR-22). What goes
# wrong with it renders at exit 0:
#
#   1. A line that drifts from the glue pocket cuts fabric that does not fit. So the
#      pocket is MEASURED from the rendered dust ring, not recomputed from the formula
#      the guide itself uses -- that would only prove the formula equals itself.
#   2. A bridge too small, or misplaced, frees an island: the part prints as loose pieces.
#
# Requires OpenSCAD. Usage: ./scripts/test-mesh-guide.sh
# ============================================================================

set -e
export LC_NUMERIC=C

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STATS="$(dirname "$0")/lib/stl-stats.py"

# Same discovery order as generate-stl.sh, and honours an OPENSCAD override.
if [ -z "$OPENSCAD" ]; then
    if [ -f "/Applications/OpenSCAD.app/Contents/MacOS/OpenSCAD" ]; then
        OPENSCAD="/Applications/OpenSCAD.app/Contents/MacOS/OpenSCAD"
    elif command -v openscad-nightly &> /dev/null; then
        OPENSCAD="openscad-nightly"
    elif command -v openscad &> /dev/null; then
        OPENSCAD="openscad"
    else
        echo "❌ OpenSCAD not found — cannot run mesh guide tests"
        exit 1
    fi
fi

BACKEND=""
if "$OPENSCAD" --help 2>&1 | grep -q "\-\-backend"; then
    BACKEND="--backend Manifold"
fi

# Snap-confined OpenSCAD gets a private /tmp, so keep the work directory in-tree.
WORK="$(mktemp -d "$ROOT/.test-work.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FAILURES=0
CHECKS=0
fail() { echo "  ✗ $1"; FAILURES=$((FAILURES + 1)); }
check() {  # check <description> <condition>
    CHECKS=$((CHECKS + 1))
    if [ "$2" = 1 ]; then echo "  ✓ $1"; else fail "$1"; fi
}
# awk does the arithmetic: bash has no floats.
near() { awk -v a="$1" -v b="$2" 'BEGIN { d = a - b; print (d < 0.01 && d > -0.01) ? 1 : 0 }'; }

render() {  # render <out> <scad> [-D ...]
    local out="$1" scad="$2"; shift 2
    # shellcheck disable=SC2086
    if ! "$OPENSCAD" $BACKEND --render --export-format=binstl -o "$out" "$@" "$scad" \
            > "$WORK/render.log" 2>&1; then
        echo "  ✗ render failed: $scad $*"
        sed 's/^/      /' "$WORK/render.log" | head -30
        exit 1
    fi
}
guide() { local out="$1"; shift; render "$out" "$ROOT/cad/mesh-guide.scad" "$@"; }
bodies() { python3 "$STATS" "$1" | awk '{ print $2 }'; }

echo "=== Mesh cutting guide ==="

# ---------------------------------------------------------------------------
# The glue pocket, measured from the ring. A slab inside the pocket's 0.32mm depth, minus
# the ring, leaves two bodies: the room outside the ring and the pocket's hexagon. The
# pocket is the smaller; its X span is point-to-point, its Z span flat-to-flat.
# ---------------------------------------------------------------------------
cat > "$WORK/pocket.scad" <<EOF
include <$ROOT/cad/config.scad>
use <$ROOT/cad/sections/body/dust.scad>
size = body_width - tolerance;
intersection() {
  translate([-10, dust_filter_depth - 0.2, -10]) cube([size + 20, 0.1, size + 20]);
  difference() {
    translate([-10, -10, -10]) cube([size + 20, 30, size + 20]);
    sectionDust();
  }
}
EOF
render "$WORK/pocket.stl" "$WORK/pocket.scad" -D 'dust_label_top=""' -D 'dust_label_bottom=""'
pocket_f2f=$(python3 "$STATS" "$WORK/pocket.stl" --bboxes | sort -n | head -1 | awk '{ print $3 }')
echo "  pocket measured on the ring: ${pocket_f2f}mm across the flats"

# Read back from the CAD so the test follows config.scad rather than restating it.
cat > "$WORK/params.scad" <<EOF
include <$ROOT/cad/config.scad>
echo(str("MG ", mesh_guide_slot_width, " ", mesh_guide_clearance, " ", len(mesh_guide_test_widths)));
EOF
"$OPENSCAD" -o "$WORK/params.echo" --export-format=echo "$WORK/params.scad" > /dev/null 2>&1
read -r width clearance strip_slots < <(sed -n 's/.*"MG \(.*\)".*/\1/p' "$WORK/params.echo")
[ -n "$strip_slots" ] || { echo "  ✗ could not read the guide's parameters"; exit 1; }

# ---------------------------------------------------------------------------
# 1. The line fits the pocket. With the bridges off the island comes loose, and its
#    flat-to-flat plus one slot width is the line's.
# ---------------------------------------------------------------------------
guide "$WORK/free.stl" -D 'mesh_guide_part="guide"' -D mesh_guide_bridge=0
check "bridges off: frame and island are two bodies" \
      "$( [ "$(bodies "$WORK/free.stl")" = 2 ] && echo 1 || echo 0)"
island_f2f=$(python3 "$STATS" "$WORK/free.stl" --bboxes | sort -n | head -1 | awk '{ print $2 }')
line_f2f=$(awk -v i="$island_f2f" -v w="$width" 'BEGIN { print i + w }')
expected=$(awk -v p="$pocket_f2f" -v c="$clearance" 'BEGIN { print p - 2 * c }')
check "the line is ${line_f2f}mm across the flats: the pocket less ${clearance}mm a side" \
      "$(near "$line_f2f" "$expected")"

# ---------------------------------------------------------------------------
# 2. The printed parts: one manifold body each, and one through-hole per opening: the
#    guide's six slot sides between its six bridges plus the three windows between its
#    spokes (a spoke that misses the pad or the band merges two windows), and the strip's
#    straight slots.
# ---------------------------------------------------------------------------
for spec in "guide 9" "test-strip $strip_slots"; do
    read -r part holes <<< "$spec"
    out="$WORK/$part.stl"
    guide "$out" -D "mesh_guide_part=\"$part\""
    label="$part"
    check "$label: one body" "$( [ "$(bodies "$out")" = 1 ] && echo 1 || echo 0)"
    check "$label: manifold" \
          "$( [ "$(python3 "$STATS" "$out" --nonmanifold)" = 0 ] && echo 1 || echo 0)"
    check "$label: $holes openings" \
          "$( [ "$(python3 "$STATS" "$out" --genus)" = "$holes" ] && echo 1 || echo 0)"
done

echo ""
if [ "$FAILURES" -eq 0 ]; then
    echo "✅ All $CHECKS mesh guide checks passed"
else
    echo "❌ $FAILURES of $CHECKS mesh guide checks failed"
    exit 1
fi
