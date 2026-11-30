// Mesh cutting guide for the dust filter fabric (HR-22).
//
// Open this file to preview or print:
//   mesh_guide_part = "guide"       the slot plate, one fabric piece per placement
//   mesh_guide_part = "test-strip"  one straight slot per pen width, print it first
//
// Both print flat, face up as rendered: the chamfered slot edges are on top, the flat
// underside goes on the mesh. Every dimension is in config.scad.

include <config.scad>

mesh_guide_part = "guide";

// Regular hexagons with a vertex on +X, as cylinder($fn = 6) makes them and as the
// fabric sits in the dust ring. The apothem is centre-to-flat, half the flat-to-flat.
function hex_apothem(p2p) = p2p * cos(30) / 2;
function hex_p2p(apothem) = 2 * apothem / cos(30);

// The drawn line's apothem: the pocket, less the clearance at every flat.
function mesh_guide_line_apothem() =
  hex_apothem(dust_pocket_p2p()) - mesh_guide_clearance;

// The line's six corners, where the bridges hold the island.
function mesh_guide_vertices(apothem) =
  let (r = hex_p2p(apothem) / 2)
  [for (k = [0 : 5]) r * [cos(60 * k), sin(60 * k)]];

module hexPrism(apothem, h) {
  cylinder(d = hex_p2p(apothem), h = h, $fn = 6);
}

// A hexagon whose apothem grows from a0 at z = 0 to a1 at z = h.
module hexFrustum(a0, a1, h) {
  cylinder(d1 = hex_p2p(a0), d2 = hex_p2p(a1), h = h, $fn = 6);
}

// The island's open middle: everything inside a band along the line, except three spokes
// from the bridged corners to a pad in the centre. The band holds the mesh flat beside the
// line, the pad is where the hand presses, and the spokes carry that press to the band.
// Three spokes, not six: they already reach every other bridge, and each one more is
// print time and a shorter window to see the mesh through.
module meshGuideWindows(apothem, thickness) {
  inner = apothem - mesh_guide_slot_width / 2 - mesh_guide_band;
  assert(inner > mesh_guide_pad / 2 + mesh_guide_spoke,
         "the band and the pad leave no room for windows");
  translate([0, 0, -1])
    linear_extrude(height = thickness + 2)
      difference() {
        circle(d = hex_p2p(inner), $fn = 6);
        circle(d = mesh_guide_pad, $fn = 64);
        for (k = [0 : 2])
          rotate(120 * k) translate([0, -mesh_guide_spoke / 2]) square([apothem, mesh_guide_spoke]);
      }
}

// What the slot removes: the band either side of the line, opened by the chamfer at the top.
module meshGuideSlot(apothem, width, chamfer, thickness) {
  outer = apothem + width / 2;
  inner = apothem - width / 2;
  difference() {
    union() {
      translate([0, 0, -EPS]) hexPrism(outer, thickness + 2 * EPS);
      translate([0, 0, thickness - chamfer])
        hexFrustum(outer, outer + chamfer + EPS, chamfer + EPS);
    }
    // The island, its top edge chamfered back by the same amount.
    translate([0, 0, -2 * EPS]) hexPrism(inner, thickness - chamfer + 2 * EPS);
    translate([0, 0, thickness - chamfer])
      hexFrustum(inner, inner - chamfer - EPS, chamfer + EPS);
  }
}

module meshGuide() {
  apothem = mesh_guide_line_apothem();
  width = mesh_guide_slot_width;
  t = mesh_guide_thickness;
  chamfer = min(mesh_guide_chamfer, t - 1);   // keep 1mm of straight wall for the pen
  assert(width < apothem, "the slot is wider than the hexagon it traces");

  difference() {
    linear_extrude(height = t)
      offset(r = mesh_guide_margin, $fn = 48)
        circle(d = hex_p2p(apothem + width / 2), $fn = 6);

    meshGuideWindows(apothem, t);
    difference() {
      meshGuideSlot(apothem, width, chamfer, t);
      if (mesh_guide_bridge > 0)
        for (v = mesh_guide_vertices(apothem))
          translate([v[0], v[1], -1]) cylinder(d = mesh_guide_bridge, h = t + 2, $fn = 32);
    }
  }
}

// One closed slot per width, the width engraved above it. Closed so the strip stays one
// piece; scripts/test-mesh-guide.sh counts the slots as through-holes.
module meshGuideTestStrip(widths = mesh_guide_test_widths) {
  pitch = 12;
  slot_length = 30;
  label_band = 8;
  edge = 6;
  t = mesh_guide_thickness;
  chamfer = min(mesh_guide_chamfer, t - 1);
  length = len(widths) * pitch;
  depth = edge + slot_length + label_band + edge / 2;

  difference() {
    cube([length, depth, t]);
    for (i = [0 : len(widths) - 1]) {
      w = widths[i];
      x = pitch * (i + 0.5);
      translate([x - w / 2, edge, -EPS]) cube([w, slot_length, t + 2 * EPS]);
      // The same lead-in as the guide's slot, so the strip tests the real fit.
      hull() {
        translate([x - w / 2, edge, t - chamfer]) cube([w, slot_length, EPS]);
        translate([x - w / 2 - chamfer, edge - chamfer, t])
          cube([w + 2 * chamfer, slot_length + 2 * chamfer, EPS]);
      }
      translate([x, edge + slot_length + label_band / 2 + 1, t - 0.6])
        linear_extrude(height = 0.6 + EPS)
          text(w == floor(w) ? str(w, ".0") : str(w), size = 4, font = dust_label_font, halign = "center", valign = "center");
    }
  }
}

if (mesh_guide_part == "guide") meshGuide();
if (mesh_guide_part == "test-strip") meshGuideTestStrip();
