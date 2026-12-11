#!/bin/bash

# ============================================================================
# HexRack SBC - Variant Matrix Tests
# ============================================================================
# The dovetail bitmask expansion decides both the OpenSCAD override and the STL
# filename for 56 of the 66 generated parts, so a silent off-by-one here would
# ship a wall of mislabelled downloads. These assertions run without OpenSCAD.
#
# Usage: ./scripts/test-variant-matrix.sh
# ============================================================================

set -e

# shellcheck source=lib/variant-matrix.sh
. "$(dirname "$0")/lib/variant-matrix.sh"

FAILURES=0
CHECKS=0
SUBSETS=$((ALL_MASK + 1))   # 2^|triple|, the number of variants generated per part

assert_eq() {
    local expected="$1" actual="$2" what="$3"
    CHECKS=$((CHECKS + 1))
    if [ "$expected" != "$actual" ]; then
        echo "  ✗ $what"
        echo "      expected: $expected"
        echo "      actual:   $actual"
        FAILURES=$((FAILURES + 1))
    fi
}

echo "=== Variant matrix ==="

# --- Bitmask -> OpenSCAD list literal ---------------------------------------
# Bit i selects the i-th face of the triple, so the mask reads little-endian.
assert_eq 'dovetail_intercase=["top","top-right","top-left"]' \
          "$(dovetail_defn 7 "${MALE_FACES[@]}")" "mask 7 selects the whole male triple"
assert_eq 'dovetail_intercase=[]' \
          "$(dovetail_defn 0 "${MALE_FACES[@]}")" "mask 0 selects nothing"
assert_eq 'dovetail_intercase=["top"]' \
          "$(dovetail_defn 1 "${MALE_FACES[@]}")" "mask 1 selects bit 0 only"
assert_eq 'dovetail_intercase=["top-right"]' \
          "$(dovetail_defn 2 "${MALE_FACES[@]}")" "mask 2 selects bit 1 only"
assert_eq 'dovetail_intercase=["top-left"]' \
          "$(dovetail_defn 4 "${MALE_FACES[@]}")" "mask 4 selects bit 2 only"
assert_eq 'dovetail_intercase=["top","top-left"]' \
          "$(dovetail_defn 5 "${MALE_FACES[@]}")" "mask 5 skips the middle face"
assert_eq 'dovetail_intercase=["bottom","bottom-left"]' \
          "$(dovetail_defn 3 "${FEMALE_FACES[@]}")" "the female triple expands independently"

# --- Bitmask -> filename code -----------------------------------------------
assert_eq "all"   "$(dovetail_code 7 "${MALE_FACES[@]}")"   "mask 7 is the default, named 'all'"
assert_eq "none"  "$(dovetail_code 0 "${MALE_FACES[@]}")"   "mask 0 is named 'none'"
assert_eq "t"     "$(dovetail_code 1 "${MALE_FACES[@]}")"   "single male face abbreviates"
assert_eq "t-tl"  "$(dovetail_code 5 "${MALE_FACES[@]}")"   "abbreviations join with a dash"
assert_eq "b-bl"  "$(dovetail_code 3 "${FEMALE_FACES[@]}")" "female faces abbreviate distinctly"
assert_eq "bl-br" "$(dovetail_code 6 "${FEMALE_FACES[@]}")" "female diagonals abbreviate distinctly"

# --- Bitmask -> display label -----------------------------------------------
assert_eq "All faces"       "$(dovetail_label 7 "${MALE_FACES[@]}")" "default label"
assert_eq "No dovetails"    "$(dovetail_label 0 "${MALE_FACES[@]}")" "empty label"
assert_eq "top + top-left"  "$(dovetail_label 5 "${MALE_FACES[@]}")" "labels join with a plus"

# --- The names must be ones the CAD actually recognises ----------------------
# dovetail_defn emits these strings verbatim into dovetail_intercase, and the CAD's
# contains() returns false for anything its own literal list does not name — with no
# dovetail, no warning and no error. A renamed face on either side would ship eight
# geometrically identical STLs under eight distinct names, so pin the strings to
# their consumers rather than trusting them to stay in step.
CAD_SECTIONS="$(dirname "$0")/../cad/sections/body"

assert_face_known() {
    local name="$1" file="$2"
    CHECKS=$((CHECKS + 1))
    if ! grep -q "\"$name\"" "$CAD_SECTIONS/$file"; then
        echo "  ✗ $file never tests for face \"$name\""
        FAILURES=$((FAILURES + 1))
    fi
}

for name in "${MALE_FACES[@]}"; do
    assert_face_known "$name" "back-top.scad"
done
for name in "${FEMALE_FACES[@]}"; do
    assert_face_known "$name" "back-bottom.scad"
    assert_face_known "$name" "back-face.scad"
done

# --- The axis lists must be the ones the CAD accepts --------------------------
# The build passes each value verbatim as a -D override. One the CAD does not list trips
# its assert and that part is skipped with a warning; one the CAD lists and the build
# does not is a variant nobody can download. Compared as sets: the CAD's order is its own.
CONFIG="$(dirname "$0")/../cad/config.scad"
cad_list() {
    sed -n "s/^$1 *= *\[\(.*\)\];.*/\1/p" "$CONFIG" | tr -d ' "' | tr ',' '\n' | sort | tr '\n' ' '
}
sh_list() { printf '%s\n' "$@" | sort | tr '\n' ' '; }

assert_eq "$(cad_list face_vent_patterns)" "$(sh_list "${FACE_VENT_PATTERNS[@]}")" \
          "FACE_VENT_PATTERNS matches cad/config.scad's face_vent_patterns"
assert_eq "$(cad_list dust_supports)" "$(sh_list "${DUST_SUPPORTS[@]}")" \
          "DUST_SUPPORTS matches cad/config.scad's dust_supports"
assert_eq "none" "$DEFAULT_DUST_SUPPORT" \
          "the plain ring keeps the un-suffixed body-dust.stl"
assert_eq "$(cad_list board_mounts)" "$(sh_list "${BOARD_MOUNTS[@]}")" \
          "BOARD_MOUNTS matches cad/config.scad's board_mounts"
assert_eq "insert" "$DEFAULT_BOARD_MOUNT" \
          "the insert pocket keeps the un-suffixed body-back-bottom-<board>.stl"

# --- Back-face fallback -------------------------------------------------------
# The back panel is 3mm (no gyroid period fits) and downstream of the fan (no reason to
# open it), so both fall back; every other pattern is carried through.
assert_eq "triangles" "$(back_face_vent gyroid)" "gyroid face -> triangles back"
assert_eq "triangles" "$(back_face_vent open)"   "open face -> triangles back"
assert_eq "voronoi"   "$(back_face_vent voronoi)" "voronoi is carried to the back"
assert_eq "triangles voronoi grid" "$(back_face_patterns)" \
          "the back face is built once per distinct pattern"

# --- Codes must be unique, or variants silently overwrite each other ---------
for triple in male female; do
    if [ "$triple" = male ]; then faces=("${MALE_FACES[@]}"); else faces=("${FEMALE_FACES[@]}"); fi

    codes=""
    count=0
    for mask in $DOVETAIL_MASKS; do
        codes="$codes$(dovetail_code "$mask" "${faces[@]}")
"
        count=$((count + 1))
    done

    assert_eq "$SUBSETS" "$count" "$triple triple enumerates every subset"
    assert_eq "$SUBSETS" "$(printf '%s' "$codes" | sort -u | wc -l | tr -d ' ')" \
              "$triple triple yields one distinct filename code per subset"
done

# The two triples share a filename namespace only across different parts, but a
# collision would still make the download page ambiguous.
all_codes=""
for mask in $DOVETAIL_MASKS; do
    all_codes="$all_codes$(dovetail_code "$mask" "${MALE_FACES[@]}")
$(dovetail_code "$mask" "${FEMALE_FACES[@]}")
"
done
assert_eq $((2 * SUBSETS - 2)) "$(printf '%s' "$all_codes" | sort -u | wc -l | tr -d ' ')" \
          "male and female codes overlap only on 'all' and 'none'"

echo ""
if [ "$FAILURES" -eq 0 ]; then
    echo "✅ $CHECKS checks passed"
else
    echo "❌ $FAILURES of $CHECKS checks failed"
    exit 1
fi
