// Glue support for the dust filter fabric (HR-25).
//
// A heavy mesh sags into the dust ring's window while the glue on the ledge sets. Lay the
// grid on the table, drop the ring over it front face down (its lip centres the ring),
// glue the ledge and lay the mesh: the grid carries it flat across the opening. Lift the
// ring off once dry.
//
// Open this file to preview or print:
//   glue_support_part = "support"   the grid, printed flat as rendered, lip down
//   glue_support_part = "assembly"  the grid with the ring on it, to see the gap
//   glue_support_part = "section"   the assembly cut in half across two flats
//
// Every dimension is in config.scad.

include <config.scad>
use <sections/body/dust.scad>

glue_support_part = "support";

function hex_p2p(apothem) = 2 * apothem / cos(30);

// Centre-to-flat of the window at its narrowest, and of the grid inside it.
function glue_window_apothem() = dust_window_p2p() * cos(30) / 2;
function glue_support_apothem() = glue_window_apothem() - glue_support_gap;

// The glue pocket's floor, measured up from the ring's front face as it lies on the table.
function glue_floor_height() = dust_filter_depth - dust_glue_depth;

// Whole layers, at least glue_support_drop under the floor (see config.scad).
function glue_support_height() =
  floor((glue_floor_height() - glue_support_drop) / glue_support_layer) * glue_support_layer;

// Three families of ribs, parallel to the hexagon's flats, crossing at the centre. Each
// rib spans the full circumradius both ways: one only as long as the hexagon is wide across
// its flats stops short of the corners and ends in the air there.
module triangleGrid(radius, pitch, rib) {
  n = ceil(radius / pitch);
  for (a = [0, 60, 120])
    rotate(a)
      for (i = [-n : n])
        translate([-radius, i * pitch - rib / 2]) square([2 * radius, rib]);
}

// One solid, built without a union: a hexagonal plate whose foot widens into the lip, with
// the grid's openings cut straight through it. The lip is a band round the foot whose outer
// face runs parallel to the window's 45-degree chamfer, glue_support_lip_clearance inside it,
// so the ring drops over it and is centred.
//
// Why no union: the lip and the plate both lie on the bed, and a union of solids sharing a
// face is up to the CSG kernel. OpenSCAD 2026.01 merged them; the 2026.11 nightly CI runs
// left the shared bed face doubled, which is a non-manifold part a slicer has to guess at.
// rotate_extrude with $fn = 6 turns the profile into a hexagon with a vertex on +X, the
// same orientation as circle($fn = 6), so the profile's radii are circumradii.
module glueSupport() {
  a = glue_support_apothem();
  h = glue_support_height();
  inner = a - glue_support_rim;
  chamfer = dust_window_chamfer();
  lip_h = glue_support_lip_height;
  out = glue_window_apothem() + chamfer - glue_support_lip_clearance;
  r = function(apothem) hex_p2p(apothem) / 2;
  assert(inner > glue_support_pitch, "the rim leaves no room for the grid");
  assert(h > lip_h, "the glue pocket floor is below the lip");
  assert(chamfer > 0, "the ring has no front chamfer for the lip to fit");
  assert(lip_h < chamfer, "the lip is taller than the chamfer it sits in");
  assert(out - lip_h > a, "the lip's top is inside the rim: no step for the ring to sit over");

  difference() {
    rotate_extrude($fn = 6)
      polygon([[0, 0], [r(out), 0], [r(out - lip_h), lip_h], [r(a), lip_h], [r(a), h], [0, h]]);
    translate([0, 0, -1])
      linear_extrude(height = h + 2)
        difference() {
          circle(d = hex_p2p(inner), $fn = 6);
          triangleGrid(r(a), glue_support_pitch, glue_support_rib);
        }
  }
}

// The dust ring as it lies on the support: front face down on z = 0, back face up, its
// hexagon centred on the origin with a vertex on +X like the grid's. sectionDust() runs
// its depth along +Y and centres the hexagon at (size / 2, size / 2 - z_shift) in XZ.
module ringOnTable() {
  size = body_width - tolerance;
  z_shift = (size - size * cos(30)) / 2 - tolerance / 2;
  rotate([90, 0, 0])
    translate([-size / 2, 0, -(size / 2 - z_shift)])
      sectionDust();
}

module glueAssembly() {
  color("orange") glueSupport();
  color("silver", 0.6) ringOnTable();
}

if (glue_support_part == "support") glueSupport();
if (glue_support_part == "assembly") glueAssembly();
if (glue_support_part == "section")
  intersection() {
    glueAssembly();
    translate([-200, -200, -1]) cube([200, 400, 20]);
  }
