#!/bin/bash

# ============================================================================
# HexRack SBC - Glue Support Tests
# ============================================================================
# cad/glue-support.scad is the grid a heavy mesh lies on while the glue on the dust
# ring's ledge sets (HR-25). What goes wrong with it renders at exit 0:
#
#   1. A grid that touches the ring near the ledge gets glued in with the mesh.
#   2. A grid top above the glue pocket's floor lifts the mesh off the glue at the edge.
#   3. A lip that misses the window's chamfer either jams or lets the grid wander.
#   4. A ring placed upside down in the assembly puts the pocket on the table, and every
#      measurement above is then taken against the wrong face.
#
# So the window, the chamfer and the pocket are MEASURED on the rendered ring as it lies
# on the support, not recomputed from the formulas the support itself uses.
#
# Requires OpenSCAD. Usage: ./scripts/test-glue-support.sh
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
        echo "❌ OpenSCAD not found — cannot run glue support tests"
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
near() {  # near <a> <b> [tolerance]
    awk -v a="$1" -v b="$2" -v t="${3:-0.01}" 'BEGIN { d = a - b; print (d <= t && d >= -t) ? 1 : 0 }'
}
calc() { awk "BEGIN { print $1 }"; }

# Renders <body> (OpenSCAD source, the support's modules in scope) to <out>. Answers
# "empty" on stdout when the result has no geometry, so an overlap test can ask for one.
render() {  # render <out> <body>
    cat > "$WORK/probe.scad" <<EOF
include <$ROOT/cad/config.scad>
use <$ROOT/cad/glue-support.scad>
$2
EOF
    # shellcheck disable=SC2086
    if ! "$OPENSCAD" $BACKEND --render --export-format=binstl -o "$1" "$WORK/probe.scad" \
            > "$WORK/render.log" 2>&1; then
        if grep -q "top level object is empty" "$WORK/render.log"; then echo empty; return; fi
        echo "  ✗ render failed: $2" >&2
        sed 's/^/      /' "$WORK/render.log" | head -30 >&2
        exit 1
    fi
    grep -q "top level object is empty" "$WORK/render.log" && echo empty || true
}

# Flat-to-flat of a horizontal slab [z0, z1]: the window's (or pocket's) hexagon through the
# ring, and the support's own outline. The hexagons have a vertex on +X, so Y spans flats.
# The slab minus the ring leaves the room outside the ring and the hole inside it; the hole
# is the smaller. Over a slab, a bbox reports the widest point, i.e. the slab's lower face
# on the chamfer.
slab() { echo "translate([-100, -100, $1]) cube([200, 200, $2 - ($1)]);"; }
hole_f2f() {
    render "$WORK/hole.stl" "intersection() { $(slab "$1" "$2") difference() { $(slab "$1" "$2") ringOnTable(); } }" > /dev/null
    python3 "$STATS" "$WORK/hole.stl" --bboxes | sort -n | head -1 | awk '{ print $2 }'
}
support_f2f() {
    render "$WORK/support-slab.stl" "intersection() { $(slab "$1" "$2") glueSupport(); }" > /dev/null
    python3 "$STATS" "$WORK/support-slab.stl" --bboxes | awk '{ print $2 }'
}

echo "=== Glue support ==="

# Read back from the CAD so the test follows config.scad rather than restating it.
cat > "$WORK/params.scad" <<EOF
include <$ROOT/cad/config.scad>
echo(str("GS ", glue_support_gap, " ", glue_support_lip_clearance, " ", glue_support_lip_height,
         " ", glue_support_drop, " ", glue_support_layer, " ", dust_filter_depth, " ", dust_glue_depth));
EOF
"$OPENSCAD" -o "$WORK/params.echo" --export-format=echo "$WORK/params.scad" > /dev/null 2>&1
read -r gap lip_clear lip_h drop layer depth glue_depth \
    < <(sed -n 's/.*"GS \(.*\)".*/\1/p' "$WORK/params.echo")
[ -n "$glue_depth" ] || { echo "  ✗ could not read the support's parameters"; exit 1; }
floor=$(calc "$depth - $glue_depth")

# ---------------------------------------------------------------------------
# 1. The ring lies as the support expects: on the table, back face up. Nothing of it below
#    the table, and the pocket -- wider than the window -- at the top, ending at the floor.
# ---------------------------------------------------------------------------
below=$(render "$WORK/below.stl" "intersection() { $(slab -5 -0.02) ringOnTable(); }")
check "the ring rests on the table: nothing of it below z = 0" \
      "$( [ "$below" = empty ] && echo 1 || echo 0)"
window=$(hole_f2f 2.2 "$(calc "$floor - 0.05")")
pocket=$(hole_f2f "$(calc "$floor + 0.05")" "$(calc "$depth - 0.05")")
echo "  window measured on the ring: ${window}mm across the flats, pocket above ${floor}mm: ${pocket}mm"
check "the glue pocket is on top, starting at ${floor}mm (wider than the window above it only)" \
      "$(awk -v p="$pocket" -v w="$window" 'BEGIN { print (p > w + 1) ? 1 : 0 }')"

# ---------------------------------------------------------------------------
# 2. Clear of the glue: the gap at every flat, and no overlap anywhere.
# ---------------------------------------------------------------------------
grid=$(support_f2f "$(calc "$lip_h + 0.2")" "$(calc "$floor - 0.3")")
measured_gap=$(calc "($window - $grid) / 2")
check "the grid stands ${measured_gap}mm off the window on every flat (want ${gap})" \
      "$(near "$measured_gap" "$gap")"
clash=$(render "$WORK/clash.stl" "intersection() { glueSupport(); ringOnTable(); }")
check "the support and the ring share no volume" \
      "$( [ "$clash" = empty ] && echo 1 || echo 0)"

# ---------------------------------------------------------------------------
# 3. The grid's top sits in the last whole layer under the floor, at least drop below it.
# ---------------------------------------------------------------------------
render "$WORK/support.stl" "glueSupport();" > /dev/null
top=$(python3 "$STATS" "$WORK/support.stl" --bboxes | awk '{ print $3 }')
check "the top, ${top}mm, is at least ${drop}mm under the floor and within a layer of that" \
      "$(awk -v t="$top" -v f="$floor" -v d="$drop" -v l="$layer" \
             'BEGIN { print (t <= f - d + 1e-6 && t > f - d - l) ? 1 : 0 }')"

# ---------------------------------------------------------------------------
# 4. The lip sits in the chamfer with its clearance: measured at the table, where the
#    chamfer's mouth is widest. (0.03 of slack: the chamfer is cut EPS past the face.)
# ---------------------------------------------------------------------------
mouth=$(hole_f2f 0 0.05)
lip=$(support_f2f 0 0.05)
lip_gap=$(calc "($mouth - $lip) / 2")
check "the lip clears the chamfer by ${lip_gap}mm a flat (want ${lip_clear})" \
      "$(near "$lip_gap" "$lip_clear" 0.03)"
check "the lip is wider than the window, so it centres the ring" \
      "$(awk -v l="$lip" -v w="$window" 'BEGIN { print (l > w) ? 1 : 0 }')"

# ---------------------------------------------------------------------------
# 5. The printed part: one manifold body.
# ---------------------------------------------------------------------------
check "support: one body" \
      "$( [ "$(python3 "$STATS" "$WORK/support.stl" | awk '{ print $2 }')" = 1 ] && echo 1 || echo 0)"
check "support: manifold" \
      "$( [ "$(python3 "$STATS" "$WORK/support.stl" --nonmanifold)" = 0 ] && echo 1 || echo 0)"

echo ""
if [ "$FAILURES" -eq 0 ]; then
    echo "✅ All $CHECKS glue support checks passed"
else
    echo "❌ $FAILURES of $CHECKS glue support checks failed"
    exit 1
fi
