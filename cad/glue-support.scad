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

// The lip: a hexagonal band round the foot whose outer face runs parallel to the window's
// 45-degree chamfer, glue_support_lip_clearance inside it, so the ring drops over it and
// is centred. Inside, it reaches halfway under the grid's rim: overlapping, not flush,
// since a lip whose inner wall lies on the rim's leaves coincident faces where the ribs meet.
module glueSupportLip(join) {
  chamfer = dust_window_chamfer();
  h = glue_support_lip_height;
  out = glue_window_apothem() + chamfer - glue_support_lip_clearance;
  assert(chamfer > 0, "the ring has no front chamfer for the lip to fit");
  assert(h < chamfer, "the lip is taller than the chamfer it sits in");
  difference() {
    cylinder(d1 = hex_p2p(out), d2 = hex_p2p(out - h), h = h, $fn = 6);
    translate([0, 0, -1]) cylinder(d = hex_p2p(join), h = h + 2, $fn = 6);
  }
}

module glueSupport() {
  a = glue_support_apothem();
  h = glue_support_height();
  inner = a - glue_support_rim;
  assert(inner > glue_support_pitch, "the rim leaves no room for the grid");
  assert(h > glue_support_lip_height, "the glue pocket floor is below the lip");

  glueSupportLip(a - glue_support_rim / 2);
  linear_extrude(height = h)
    union() {
      difference() {
        circle(d = hex_p2p(a), $fn = 6);
        circle(d = hex_p2p(inner), $fn = 6);
      }
      intersection() {
        circle(d = hex_p2p(inner) + EPS, $fn = 6);
        triangleGrid(hex_p2p(a) / 2, glue_support_pitch, glue_support_rib);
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
