#!/bin/bash

# ============================================================================
# MANIFEST v7 CONTRACT TEST
# ============================================================================
# The manifest is the ONLY interface between the CI build and the configurator.
# The configurator generates its controls from `.axes` and resolves parts by
# comparing `.parts[].options` — it never parses a filename. So the contract is:
#
#   every combination the axes can express resolves to EXACTLY ONE part
#
# Zero matches is a broken download button. Two matches is worse: the resolver
# picks one arbitrarily and the user prints a part that is not what they chose.
# This walks the whole cross-product and fails on either.
#
# Usage:
#   ./scripts/test-manifest.sh [path/to/manifest.json]
# Defaults to public/manifest.json, falling back to the committed dev fixture.
# ============================================================================

set -uo pipefail

MANIFEST="${1:-}"
if [ -z "$MANIFEST" ]; then
    if   [ -f public/manifest.json ];               then MANIFEST=public/manifest.json
    elif [ -f website/fixtures/manifest.json ];     then MANIFEST=website/fixtures/manifest.json
    else echo "❌ no manifest found (pass one as \$1)"; exit 1
    fi
fi

if ! command -v jq &> /dev/null; then
    echo "❌ jq is required"; exit 1
fi
if [ ! -s "$MANIFEST" ]; then
    echo "❌ manifest missing or empty: $MANIFEST"; exit 1
fi

echo "=== Manifest contract: $MANIFEST ==="

FAILURES=0
fail() { echo "  ✗ $1"; FAILURES=$((FAILURES + 1)); }
pass() { echo "  ✓ $1"; }

# ---------------------------------------------------------------------------
# 1. Shape
# ---------------------------------------------------------------------------
for path in schemaVersion generated commit axes layout labelLimit hardware parts groups; do
    jq -e "has(\"$path\")" "$MANIFEST" > /dev/null \
        || fail "missing top-level key: $path"
done

ver=$(jq -r '.schemaVersion // 0' "$MANIFEST")
[ "$ver" = "7" ] || fail "schemaVersion is $ver, expected 7"

# Every part needs the fields the resolver reads. A part without `part` or `options`
# is invisible to the configurator no matter how well-formed the rest of it is.
bad=$(jq -r '[.parts[] | select((has("part")|not) or (has("options")|not)
                                or (has("file")|not) or (has("bytes")|not)
                                or (has("triangles")|not))] | length' "$MANIFEST")
[ "$bad" = "0" ] || fail "$bad part(s) missing part/options/file/bytes/triangles"

# Triangle counts are what the preview budgets against; a zero means stl_triangles()
# silently failed and the site would under-budget a mesh it cannot afford to load.
zero=$(jq -r '[.parts[] | select(.triangles == 0 or .bytes == 0)] | length' "$MANIFEST")
[ "$zero" = "0" ] || fail "$zero part(s) report 0 bytes or 0 triangles"

dupes=$(jq -r '[.parts[].file] | group_by(.) | map(select(length > 1)) | length' "$MANIFEST")
[ "$dupes" = "0" ] || fail "$dupes filename(s) recorded more than once"

# The configurator gates its engraving field on labelLimit. A missing or non-positive bound
# would ship an UNGATED field, and an overlong label is the one failure OpenSCAD does not
# report: it exits 0 with an unchanged bounding box and the outer glyphs quietly chipped off.
lim=$(jq -r '.labelLimit.safeWidthMm // 0' "$MANIFEST")
if awk -v v="$lim" 'BEGIN { exit !(v > 0) }'; then
    pass "label width limit published (${lim}mm)"
else
    fail "labelLimit.safeWidthMm is '$lim' — the label field would be ungated"
fi

# A per-board count that misses a board totals that board's fasteners as zero, silently.
unpriced=$(jq -r '[.axes.board.values[] as $b | .hardware[] | select(has("perBoard"))
                   | select(.perBoard[$b] == null) | "\(.id)/\($b)"] | join(" ")' "$MANIFEST")
[ -z "$unpriced" ] || fail "hardware without a count for every board: $unpriced"

# Board-mount hardware is counted only under its own mount. An entry naming a mount the
# axis lacks is never counted; a mount with no entry totals its board fasteners as zero.
stray=$(jq -r '[.hardware[] | select(has("boardMount")) | .boardMount] - .axes.boardMount.values
               | join(" ")' "$MANIFEST")
[ -z "$stray" ] || fail "hardware for board mount(s) the axis does not offer: $stray"
unmounted=$(jq -r '. as $m | [.axes.boardMount.values[]
                   | select(. as $v | [$m.hardware[] | select(.boardMount == $v)] | length != 1)]
                   | join(" ")' "$MANIFEST")
[ -z "$unmounted" ] || fail "board mount(s) without exactly one hardware entry: $unmounted"

# Every slot is one the website knows. An unknown one is a part no resolver asks for: a
# typo in generate-stl.sh would publish a case part the configurator can never download.
unknown=$(jq -r '[.parts[].part] | unique
                 - ["dust","face","fan","feet","feet-pad","back-top","back-bottom","back-face",
                    "mesh-guide","mesh-guide-test-strip","glue-support"] | join(" ")' "$MANIFEST")
[ -z "$unknown" ] || fail "part slot(s) the website does not know: $unknown"

[ "$FAILURES" -eq 0 ] && pass "shape"

# ---------------------------------------------------------------------------
# 1b. Tools
# ---------------------------------------------------------------------------
# The fabric cutting guide, its pen test strip and the glue support: each built once, and
# listed in the gallery's Tools group, never among a case's parts.
for slot in mesh-guide mesh-guide-test-strip glue-support; do
    n=$(jq -r --arg s "$slot" '[.parts[] | select(.part == $s)] | length' "$MANIFEST")
    groups=$(jq -r --arg s "$slot" \
             '[.groups[] | select(any(.parts[]; .part == $s)) | .id] | join(",")' "$MANIFEST")
    if [ "$n" = 1 ] && [ "$groups" = tools ]; then
        pass "tool $slot published once, in the Tools group"
    else
        fail "tool $slot: $n part(s), in group(s) '${groups}' (want 1, in 'tools')"
    fi
done

# generate-stl.sh fills values read from the CAD into the group copy ({slot_width}). One
# it failed to fill would reach the page as a literal placeholder.
unfilled=$(jq -r '[.groups[] | select(.description | test("\\{[a-z_]+\\}")) | .id] | join(" ")' "$MANIFEST")
if [ -z "$unfilled" ]; then
    pass "group descriptions carry no unfilled {placeholder}"
else
    fail "group description(s) with an unfilled {placeholder}: $unfilled"
fi

# ---------------------------------------------------------------------------
# 2. Completeness over the axis cross-product
# ---------------------------------------------------------------------------
# Resolution rules, expressed once here and mirrored by the website resolver:
#   face         <- ventPattern x frontCircle
#   back-top     <- male dovetail subset
#   back-bottom  <- board x boardMount x female subset
#   back-face    <- board x antennas x backFaceVent(ventPattern) x female subset
#   feet         <- feetStyle (x ventPattern, for a style whose parts carry one)
#   dust         <- dustSupport
#   feet-pad     <- no options; the x-pads style needs it
#   fan has no options
#
# Dovetail subsets are compared as SETS, so the order the build wrote them in cannot
# make a lookup miss.
RESULT=$(jq -r '
  def subsets($xs):
    if ($xs | length) == 0 then [[]]
    else ( subsets($xs[1:]) ) as $rest
         | $rest + ($rest | map([$xs[0]] + .))
    end;
  def sameset($a; $b): ($a | sort) == ($b | sort);

  . as $m
  | $m.axes as $ax
  | ($ax.ventPattern.values)            as $vents
  | ($ax.ventPattern.backFaceFallback // {}) as $fallback
  | ($ax.board.values)                  as $boards
  | ($ax.frontCircle.values)            as $circles
  | ($ax.antennas.values)               as $antennas
  | ($ax.feetStyle.values)              as $feetStyles
  | ($ax.dustSupport.values)            as $dustSupports
  | ($ax.boardMount.values)             as $boardMounts
  | subsets($ax.faces.male)             as $maleSets
  | subsets($ax.faces.female)           as $femaleSets

  | [
      # --- unconditional parts -------------------------------------------
      ( ["fan","feet-pad"][] as $p
        | { want: $p,
            n: ([ $m.parts[] | select(.part == $p) ] | length) } ),

      # --- dust -----------------------------------------------------------
      ( $dustSupports[] as $d
        | { want: "dust support=\($d)",
            n: ([ $m.parts[]
                  | select(.part == "dust" and .options.dustSupport == $d) ] | length) } ),

      # --- feet -----------------------------------------------------------
      ( $feetStyles[] as $f
        | ([ $m.parts[] | select(.part == "feet" and .options.feetStyle == $f) ]) as $mine
        | if any($mine[]; .options | has("ventPattern"))
          then ( $vents[] as $v
                 | { want: "feet \($f) vent=\($v)",
                     n: ([ $mine[] | select(.options.ventPattern == $v) ] | length) } )
          else { want: "feet \($f)", n: ($mine | length) }
          end ),

      # --- face -----------------------------------------------------------
      ( $vents[] as $v | $circles[] as $c
        | { want: "face \($v) circle=\($c)",
            n: ([ $m.parts[]
                  | select(.part == "face"
                           and .options.ventPattern == $v
                           and .options.frontCircle == $c) ] | length) } ),

      # --- back-top --------------------------------------------------------
      ( $maleSets[] as $s
        | { want: "back-top \($s)",
            n: ([ $m.parts[]
                  | select(.part == "back-top" and sameset(.options.dovetails; $s)) ]
                | length) } ),

      # --- back-bottom -----------------------------------------------------
      ( $boards[] as $b | $boardMounts[] as $mt | $femaleSets[] as $s
        | { want: "back-bottom \($b) mount=\($mt) \($s)",
            n: ([ $m.parts[]
                  | select(.part == "back-bottom"
                           and .options.board == $b
                           and .options.boardMount == $mt
                           and sameset(.options.dovetails; $s)) ] | length) } ),

      # --- back-face -------------------------------------------------------
      # The chosen face pattern maps through backFaceFallback first, exactly as the
      # website must. That is what makes a fallback entry testable rather than folklore.
      ( $boards[] as $b | $antennas[] as $a | $vents[] as $v | $femaleSets[] as $s
        | ($fallback[$v] // $v) as $bv
        | { want: "back-face \($b) ant=\($a) vent=\($v)->\($bv) \($s)",
            n: ([ $m.parts[]
                  | select(.part == "back-face"
                           and .options.board == $b
                           and .options.antennas == $a
                           and .options.ventPattern == $bv
                           and sameset(.options.dovetails; $s)) ] | length) } )
    ]
  | map(select(.n != 1))
  | if length == 0 then "OK"
    else (map("\(if .n == 0 then "MISSING" else "AMBIGUOUS(\(.n))" end)  \(.want)")
          | .[0:25] | join("\n")) + "\n__COUNT__\(length)"
    end
' "$MANIFEST")

if [ "$RESULT" = "OK" ]; then
    total=$(jq -r '[.parts[]] | length' "$MANIFEST")
    pass "every axis combination resolves to exactly one part ($total parts)"
else
    n=$(printf '%s' "$RESULT" | sed -n 's/^__COUNT__//p')
    printf '%s\n' "$RESULT" | grep -v '^__COUNT__' | sed 's/^/      /'
    fail "${n:-?} axis combination(s) do not resolve to exactly one part"
fi

# ---------------------------------------------------------------------------
# 3. Cross-checks against the CAD
# ---------------------------------------------------------------------------
# The default vent pattern must be the one cad/config.scad actually defaults to, or the
# un-suffixed body-face.stl stops meaning what old links expect.
if [ -f cad/config.scad ]; then
    cad_default=$(sed -n 's/^face_vent_pattern *= *"\([a-z]*\)".*/\1/p' cad/config.scad | head -1)
    man_default=$(jq -r '.axes.ventPattern.default' "$MANIFEST")
    if [ -n "$cad_default" ] && [ "$cad_default" != "$man_default" ]; then
        fail "axes.ventPattern.default is '$man_default' but cad/config.scad defaults to '$cad_default'"
    else
        pass "default vent pattern agrees with cad/config.scad ('$man_default')"
    fi

    # Same for feet: the un-suffixed body-feet.stl is the default style.
    cad_feet=$(sed -n 's/^feet_style *= *"\([a-z]*\)".*/\1/p' cad/config.scad | head -1)
    man_feet=$(jq -r '.axes.feetStyle.default' "$MANIFEST")
    if [ -n "$cad_feet" ] && [ "$cad_feet" != "$man_feet" ]; then
        fail "axes.feetStyle.default is '$man_feet' but cad/config.scad defaults to '$cad_feet'"
    else
        pass "default feet style agrees with cad/config.scad ('$man_feet')"
    fi

    # And for the dust ring: the un-suffixed body-dust.stl is the default support.
    cad_dust=$(sed -n 's/^dust_support *= *"\([a-z]*\)".*/\1/p' cad/config.scad | head -1)
    man_dust=$(jq -r '.axes.dustSupport.default' "$MANIFEST")
    if [ -n "$cad_dust" ] && [ "$cad_dust" != "$man_dust" ]; then
        fail "axes.dustSupport.default is '$man_dust' but cad/config.scad defaults to '$cad_dust'"
    else
        pass "default dust support agrees with cad/config.scad ('$man_dust')"
    fi

    # And for the board mount: the un-suffixed body-back-bottom-<board>.stl is the default.
    cad_mount=$(sed -n 's/^board_mount *= *"\([a-z]*\)".*/\1/p' cad/config.scad | head -1)
    man_mount=$(jq -r '.axes.boardMount.default' "$MANIFEST")
    if [ -n "$cad_mount" ] && [ "$cad_mount" != "$man_mount" ]; then
        fail "axes.boardMount.default is '$man_mount' but cad/config.scad defaults to '$cad_mount'"
    else
        pass "default board mount agrees with cad/config.scad ('$man_mount')"
    fi

    # The bound is only meaningful for the cap height it was derived at: safeWidthMm shrinks
    # as dust_label_size grows. A manifest built from a stale echo would let the browser
    # accept labels that no longer fit the band.
    cad_size=$(sed -n 's/^dust_label_size *= *\([0-9.]*\).*/\1/p' cad/config.scad | head -1)
    man_size=$(jq -r '.labelLimit.sizeMm // "none"' "$MANIFEST")
    if [ -n "$cad_size" ] && ! awk -v a="$cad_size" -v b="$man_size" \
         'BEGIN { exit !(a - b < 0.001 && b - a < 0.001) }'; then
        fail "labelLimit.sizeMm is $man_size but cad/config.scad sets dust_label_size=$cad_size"
    else
        pass "label size agrees with cad/config.scad (${man_size}mm)"
    fi
fi

# The layout offsets drive the client-side assembled preview; a wrong one is a preview
# with a floating panel, which reads as a CAD bug rather than a manifest bug.
#
# Compared against what the CAD says NOW, never against literals here. face_depth is
# derived from the gyroid's cell size, so every one of these moves when that changes --
# a copy written into this test would be exactly the drift the test exists to catch.
if [ -n "${OPENSCAD:-}" ] || command -v openscad-nightly &> /dev/null \
   || command -v openscad &> /dev/null \
   || [ -f "/Applications/OpenSCAD.app/Contents/MacOS/OpenSCAD" ]; then
    OS="${OPENSCAD:-}"
    [ -z "$OS" ] && [ -f "/Applications/OpenSCAD.app/Contents/MacOS/OpenSCAD" ] \
        && OS="/Applications/OpenSCAD.app/Contents/MacOS/OpenSCAD"
    [ -z "$OS" ] && command -v openscad-nightly &> /dev/null && OS="openscad-nightly"
    [ -z "$OS" ] && OS="openscad"

    # EVERY pattern, not just the default. face_depth follows the selected panel, so a
    # single-pattern check would pass while the gyroid's 164.3mm case was published as
    # 155.3mm -- which is the exact drift this block exists to catch.
    lay_bad=0
    for vp in $(jq -r '.axes.ventPattern.values[]' "$MANIFEST"); do
        # In-tree: snap-confined OpenSCAD cannot see the host's /tmp.
        lay_tmp="$(mktemp "./.test-work.layout.XXXXXX")"
        "$OS" -o "$lay_tmp" --export-format=echo \
            -D "face_vent_pattern=\"$vp\"" cad/layout-export.scad > /dev/null 2>&1
        echo_line=$(grep -o 'HEXRACK_LAYOUT[^"]*' "$lay_tmp" | head -1)
        rm -f "$lay_tmp"
        if [ -z "$echo_line" ]; then
            fail "cad/layout-export.scad emitted no layout for $vp"
            lay_bad=1
            continue
        fi
        cad_val() { printf '%s' "$echo_line" | tr ' ' '\n' | sed -n "s/^$1=//p"; }
        for pair in "dust:dust" "face:face" "fan:fan" \
                    "back-bottom:backBottom" "back-top:backTop" "back-face:backFace" \
                    "feet:feet" "feet-pad:feetPad"; do
            key="${pair%%:*}"; src="${pair##*:}"
            got=$(jq -r --arg v "$vp" --arg k "$key" \
                     '.layout.byVentPattern[$v].partOffsetY[$k]' "$MANIFEST")
            want=$(cad_val "$src")
            if ! awk -v a="$got" -v b="$want" 'BEGIN { exit !(a - b < 0.001 && b - a < 0.001) }'; then
                fail "layout.byVentPattern.$vp.partOffsetY.$key is $got but the CAD says $want"
                lay_bad=1
            fi
        done
        got=$(jq -r --arg v "$vp" '.layout.byVentPattern[$v].caseDepth' "$MANIFEST")
        want=$(cad_val caseDepth)
        if ! awk -v a="$got" -v b="$want" 'BEGIN { exit !(a - b < 0.001 && b - a < 0.001) }'; then
            fail "layout.byVentPattern.$vp.caseDepth is $got but the CAD says $want"
            lay_bad=1
        fi
    done
    [ "$lay_bad" -eq 0 ] && pass "assembly layout offsets agree with the CAD, on every pattern"
else
    echo "  · skipped layout cross-check (no OpenSCAD)"
fi

# Fastener counts must be the ones cad/hardware-export.scad counts from the hole patterns --
# the hand-written list this replaced was out by a factor of two to four.
if [ -n "${OS:-}" ]; then
    hw_bad=0
    for board in $(jq -r '.axes.board.values[]' "$MANIFEST"); do
        hw_tmp="$(mktemp "./.test-work.hardware.XXXXXX")"
        "$OS" -o "$hw_tmp" --export-format=echo \
            -D "drawer_board=\"$board\"" cad/hardware-export.scad > /dev/null 2>&1
        hw_line=$(grep -o 'HEXRACK_HARDWARE[^"]*' "$hw_tmp" | head -1)
        rm -f "$hw_tmp"
        if [ -z "$hw_line" ]; then
            fail "cad/hardware-export.scad emitted no hardware for $board"; hw_bad=1; continue
        fi
        hw_val() { printf '%s' "$hw_line" | tr ' ' '\n' | sed -n "s/^$1=//p"; }
        for pair in "fan-screws:perUnit:fanScrews" "m4-50:perUnit:stack" "m3-10:perUnit:backPanel" \
                    "antenna:perAntennaUnit:antennaPosts"; do
            id="${pair%%:*}"; rest="${pair#*:}"; field="${rest%%:*}"; src="${rest#*:}"
            got=$(jq -r --arg i "$id" --arg f "$field" '.hardware[] | select(.id == $i) | .[$f]' "$MANIFEST")
            want=$(hw_val "$src")
            [ "$got" = "$want" ] || { fail "hardware $id.$field is $got but the CAD cuts $want"; hw_bad=1; }
        done
        want=$(hw_val boardHoles)
        for id in $(jq -r '.hardware[] | select(has("boardMount")) | .id' "$MANIFEST"); do
            got=$(jq -r --arg i "$id" --arg b "$board" '.hardware[] | select(.id == $i) | .perBoard[$b]' "$MANIFEST")
            [ "$got" = "$want" ] || { fail "hardware $id for $board is $got but the CAD cuts $want holes"; hw_bad=1; }
        done
    done
    [ "$hw_bad" -eq 0 ] && pass "fastener counts agree with the CAD, for every board"
fi

# Feet drop must equal half the hexagon's flat-to-flat, because that is the offset a
# staggered column has to bridge.
feet_ok=$(jq -r '((.layout.hex.flatToFlat / 2) - .layout.feet.drop | fabs) < 0.01' "$MANIFEST")
[ "$feet_ok" = "true" ] && pass "feet drop equals half a case height" \
                        || fail "layout.feet.drop is not flatToFlat/2"

echo ""
if [ "$FAILURES" -eq 0 ]; then
    echo "✅ Manifest contract OK"
    exit 0
fi
echo "❌ Manifest contract: $FAILURES failure(s)"
exit 1
