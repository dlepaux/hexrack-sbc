#!/bin/bash

# ============================================================================
# HexRack SBC - Board Mount Test
# ============================================================================
# board_mount picks what the board's M2.5 screws hold in: a heat-set insert pocket or a
# pilot hole the screw cuts its own thread in. Two places cut that hole (the supports
# themselves and back-bottom, after the envelope intersection), so the risk is one of
# them still cutting an insert pocket under a pilot: the part renders, looks right in a
# preview, and the screw spins in a 4mm hole.
#
# Checks:
#   1. Each mask's diameter below the lead-in and its depth: pilot at the M2.5 tap drill
#      plus a little for PETG (2.1mm), both as deep as the insert pocket.
#   2. Per board, the pilot back-bottom renders as one body with no non-manifold edge
#      the insert part lacks, and outweighs the insert part by exactly holes x (pocket - pilot) volume.
#      Exact, so a single hole still cut as a pocket fails it.
#
# Requires OpenSCAD. Usage: ./scripts/test-board-mount.sh
# ============================================================================

set -e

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
        echo "❌ OpenSCAD not found — cannot run board mount tests"
        exit 1
    fi
fi

BACKEND=""
if "$OPENSCAD" --help 2>&1 | grep -q "\-\-backend"; then
    BACKEND="--backend Manifold"
fi

# Beside the sources, not /tmp: a snap-confined OpenSCAD cannot see the host's /tmp.
WORK="$(mktemp -d "$ROOT/.test-work.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

PASSED=0
FAILED=0
pass() { echo "  ✓ $1"; PASSED=$((PASSED + 1)); }
fail() { echo "  ✗ $1"; FAILED=$((FAILED + 1)); }
near() { awk -v a="$1" -v b="$2" -v t="$3" 'BEGIN { d = a - b; exit !(d <= t && d >= -t) }'; }

# render <out.stl> <source.scad> [-D ...]
render() {
    local out="$1" src="$2"; shift 2
    # shellcheck disable=SC2086
    if ! "$OPENSCAD" $BACKEND --render --export-format=binstl -o "$out" "$@" "$src" \
            > "$out.log" 2>&1; then
        echo "  ✗ render failed: $(basename "$out")"
        sed 's/^/    /' "$out.log" | head -40
        exit 1
    fi
}

echo "=== Board mount ==="

# --- 1. The masks ------------------------------------------------------------
# section=full is the whole mask; section=shaft is a slab below the lead-in, where the
# diameter is the hole's own. $fn puts a vertex on +X, so dx is the true diameter.
cat > "$WORK/mask.scad" <<EOF
include <$ROOT/cad/config.scad>
use <$ROOT/cad/lib/sbc-helpers.scad>
section = "full";
if (section == "full") boardMountHoleMask(board_mount);
else intersection() {
  boardMountHoleMask(board_mount);
  translate([-5, -5, -4]) cube([10, 10, 2]);
}
EOF

for mount in insert pilot; do
    case "$mount" in
        insert) want_d=4.0 ;;     # Ruthex RX-M2.5x5.7 hole, cad/lib/theaded-inserts.scad
        pilot)  want_d=2.1 ;;     # M2.5 tap drill 2.05, plus a little for PETG
    esac
    render "$WORK/$mount-full.stl"  "$WORK/mask.scad" -D "board_mount=\"$mount\"" -D 'section="full"'
    render "$WORK/$mount-shaft.stl" "$WORK/mask.scad" -D "board_mount=\"$mount\"" -D 'section="shaft"'
    d=$(python3 "$STATS" "$WORK/$mount-shaft.stl" --bboxes | awk '{ print $1 }')
    depth=$(python3 "$STATS" "$WORK/$mount-full.stl" --bboxes | awk '{ print $3 }')
    if near "$d" "$want_d" 0.01; then pass "$mount hole is ${d}mm across"
    else fail "$mount hole is ${d}mm across, want $want_d"; fi
    # hole_depth 6.7 plus the 0.01 that pokes through the support top
    if near "$depth" 6.71 0.01; then pass "$mount hole is ${depth}mm deep"
    else fail "$mount hole is ${depth}mm deep, want 6.71"; fi
done

v_insert_mask=$(python3 "$STATS" "$WORK/insert-full.stl" --volume)
v_pilot_mask=$(python3 "$STATS" "$WORK/pilot-full.stl" --volume)

# --- 2. back-bottom, per board -----------------------------------------------
# Hole counts as cad/hardware-export.scad counts them: four on the Rock 5B+, seven with
# the Pironman adapter's three.
for entry in "rock5b+:4" "rpi5_pironman:7"; do
    board="${entry%%:*}"; holes="${entry##*:}"
    for mount in insert pilot; do
        render "$WORK/bb-$board-$mount.stl" "$ROOT/cad/body.scad" \
            -D 'body_part="back-bottom"' -D "show_sbc=false" -D "show_antennas=false" \
            -D "drawer_board=\"$board\"" -D "board_mount=\"$mount\""
    done
    # Against the insert part, not against zero: the Pironman back-bottom carries two
    # non-manifold edges on main already (HR-27), which the mount has no part in.
    read -r _ bodies < <(python3 "$STATS" "$WORK/bb-$board-pilot.stl")
    open_insert=$(python3 "$STATS" "$WORK/bb-$board-insert.stl" --nonmanifold)
    open_pilot=$(python3 "$STATS" "$WORK/bb-$board-pilot.stl" --nonmanifold)
    if [ "$bodies" = 1 ] && [ "$open_pilot" = "$open_insert" ]; then
        pass "$board back-bottom, pilot: one body, no non-manifold edge the insert part lacks"
    else
        fail "$board back-bottom, pilot: $bodies bodies, $open_pilot non-manifold edges against the insert part's $open_insert"
    fi
    v_insert=$(python3 "$STATS" "$WORK/bb-$board-insert.stl" --volume)
    v_pilot=$(python3 "$STATS" "$WORK/bb-$board-pilot.stl" --volume)
    got=$(awk -v a="$v_pilot" -v b="$v_insert" 'BEGIN { printf "%.2f", a - b }')
    want=$(awk -v n="$holes" -v i="$v_insert_mask" -v p="$v_pilot_mask" \
               'BEGIN { printf "%.2f", n * (i - p) }')
    # 1% of the difference; one hole left as a pocket is 1/holes of it.
    tol=$(awk -v w="$want" 'BEGIN { printf "%.2f", w * 0.01 }')
    if near "$got" "$want" "$tol"; then
        pass "$board: every one of the $holes holes is the pilot (+${got}mm³)"
    else
        fail "$board: the pilot part gains ${got}mm³ over the insert part, want $want ($holes holes)"
    fi
done

echo ""
if [ "$FAILED" -eq 0 ]; then
    echo "✅ $PASSED checks passed"
    exit 0
fi
echo "❌ $FAILED of $((PASSED + FAILED)) checks failed"
exit 1
