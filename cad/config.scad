// ============================================================================
// HEXRACK SBC - CONFIGURATION
// ============================================================================
// All parameters in one place for easy customization.
// Include this file in your .scad files: include <config.scad>
// ============================================================================

// ============================================================================
// GENERAL
// ============================================================================
EPS = 0.01;                // Small value for CSG operations (prevents z-fighting)
OVERLAP = 0.1;             // Overlap margin for panel connections
tolerance = 0.4;           // General fit tolerance

// Include screw specifications and API from lib/screws.scad
include <lib/screws.scad>

// ============================================================================
// BODY DIMENSIONS
// ============================================================================
body_width = 150;          // Width and height (square profile)
body_depth = 200;          // Depth (adjustable for final assembly)
// Back
back_depth = 115;
// Fan
fan_depth = 31; // Noctua 92mm

// --- Face section depth -----------------------------------------------------
// The face section holds the dust filter at its front and the vent panel at its back,
// so its depth is the sum of the two plus fit. It is DERIVED rather than typed, because
// the gyroid pattern needs a panel one full tunnel-turn deep and getting the two out of
// step leaves the panel either clipped or rattling.
//
// Sized for the SELECTED panel. This used to take max(face_thickness, gyroid_period), so
// every case was as deep as the gyroid needs (15.3mm) whatever pattern was chosen -- the
// flat patterns carried 9mm of dead plenum, and the case was 164.3mm instead of 155.3mm.
//
// The rejected argument for the max() was that a cosmetic choice must not change the case
// depth or units would not line up. It does not hold here: the vent pattern is a GLOBAL
// choice in the configurator, not per-unit, so a rack is all one depth either way. What it
// does mean is that depth is no longer one number -- caseDepth, the section offsets and the
// M4 stack screw all now depend on the pattern, and every one of them is derived from
// face_depth rather than typed, so they follow it. See cad/layout-export.scad.
//
// These must precede face_depth. OpenSCAD does NOT resolve forward references at file
// scope -- a variable used before its assignment reads as undef, SILENTLY. That is not
// theoretical here: with face_vent_pattern left at its old position further down this file,
// face_panel_thickness() below reads undef and quietly returns face_thickness for every
// pattern, gyroid included, and -D does not help because -D lands where the original
// assignment was.
dust_filter_depth = 4 - OVERLAP;   // sectionDust()'s default depth

// The dust ring's window and the glue pocket behind it, as the `wall` argument
// honeycomb_box_inner_twice() takes -- which insets the flats by TWICE the value, so 6.8
// puts the window 13.6mm in from the outer profile's flats and the pocket 4mm wider than
// the window on every side. The fabric is cut to the pocket, so the mesh cutting guide
// (cad/mesh-guide.scad) reads it from here rather than from a second copy of the number.
dust_window_inset = 6.8;
dust_glue_inset   = dust_window_inset - 2;
dust_glue_depth   = 0.32;          // the pocket's depth into the ring's back face

// Point-to-point diameter of the glue pocket, i.e. the largest fabric hexagon that fits.
function dust_pocket_p2p() = (body_width - tolerance) - 4 * dust_glue_inset / cos(30);
// ... and of the window, at its narrowest: the back, behind the front face's chamfer.
function dust_window_p2p() = (body_width - tolerance) - 4 * dust_window_inset / cos(30);
// The window's 45-degree chamfer on the front face, for a ring `depth` deep. It stops at
// dust_chamfer_max, at the glue pocket, and where it would eat into the label's flat
// (see dust_chamfer_max below): the band between the ring's two hexagons is shared.
function dust_window_chamfer(depth = dust_filter_depth) =
  max(0, min(dust_chamfer_max, depth - dust_glue_depth,
             2 * dust_window_inset - wall_thickness - dust_label_size - 2 * dust_label_margin));

// The dust filter's retaining ribs and the face's receiving grooves are ONE joint seen
// from two parts, so the plane they meet on is defined here and read by both. It is
// anchored to the FRONT of the case, where the filter actually seats.
//
// It must NEVER be anchored to face_depth. face_depth is sized for the deepest panel any
// pattern needs (below), so when the gyroid raised that from 2mm to 11mm, a groove written
// as "face_depth - 2" moved 9mm back and stopped meeting the rib at all -- on every
// pattern, gyroid included. Both parts still exported clean and the assembly still
// rendered; the joint had simply ceased to exist. scripts/test-dust-clip-fit.sh now
// measures the overlap instead of trusting it.
//
// dust_clip_clearance is how far behind the rib the groove sits, so the filter can slide
// in and the rib bite. tolerance + OVERLAP reproduces the fit the joint had before the
// gyroid: OVERLAP is a glue allowance dust_filter_depth subtracts at the BACK of the
// filter, and the seat at the front must not inherit it.
dust_clip_length    = 1.7;         // 45-degree rib, square section
dust_clip_y         = dust_filter_depth - sqrt(2) * dust_clip_length;
dust_clip_clearance = tolerance + OVERLAP;
face_thickness = 2;                // panel depth for voronoi / triangles / grid
// THE gyroid knob: how big one tunnel is. The panel is exactly one period deep, so this
// sets the case depth too -- there is no second knob and no free depth to choose.
//
// The panel MUST span a whole period. That is structural, not aesthetic: the gyroid's
// material is a single connected network only over a full period, and a partial slice
// cuts it into islands. Measured on this panel -- 1.0 turn: one body; 0.7: three bodies;
// 0.6: seven; 0.5: six. A fragmented panel still renders and exports clean, so nothing
// would have said so; scripts/test-vent-patterns.sh counts bodies for exactly this.
//
// NOT freely tunable, despite being a number. Whether the remaining web stays in ONE
// PIECE depends on how the cells happen to fall against the hexagon, its margin ring and
// the front circle -- and that does not vary smoothly. Measured, bodies as
// (front circle on / off):
//
//   period  8 -> 2 / 1      period 11 -> 1 / 1   <- the only value that holds both
//   period 10 -> 2 / 1      period 12 -> 2 / 1
//   period  9 -> 3 / -      period 13 -> 11 / 1
//
// A panel in two pieces renders and exports perfectly cleanly, so nothing in the build
// would say so -- it just falls apart coming off the bed. scripts/test-vent-patterns.sh
// counts bodies for every pattern crossed with the front circle. Change this number and
// run that test; do not assume a nearby value behaves like this one.
//
// At 11: 11mm panel, 164.3mm case, ~52,700 facets, 2.6MB, 2s.
face_vent_gyroid_period = 11;

// Which pattern the FRONT panel carries. Lives up here, not with the rest of the vent
// configuration, because face_depth below is derived from it -- see the ordering note above.
face_vent_pattern = "triangles";

// Panel depth for a given pattern. Only the gyroid varies through the depth, and it takes
// one whole period for the reason above.
//
// "open" keeps face_thickness although it cuts the panel away: its 2mm are the M4 bosses'
// depth, and keeping them keeps face_depth -- so the case length, the dust seat and every
// part behind the face stay where they are. Dropping them would also move the fabric 2mm
// CLOSER to the fan, the opposite of what the mode is for (plan/silent-front-design.md).
function face_panel_thickness(mode = face_vent_pattern) =
    mode == "gyroid" ? face_vent_gyroid_period : face_thickness;

face_depth = dust_filter_depth + face_panel_thickness() + tolerance;
wall_thickness = 5;        // Wall thickness
corner_radius = 10;        // Radius for rounded corners (exterior)
inner_corner_radius = 6;   // Radius for rounded corners (interior)

// ============================================================================
// FAN SPECIFICATIONS (Noctua NF-A9 PWM 92mm)
// ============================================================================
fan_size = 92;            // Fan width and height (92x92mm)
fan_thickness = 30;        // Fan depth without anti-vibration pads
fan_with_pads = 32;        // Fan depth with anti-vibration pads
fan_extra_space = 1;       // Additional clearance for fan
fan_mount_hole_diameter = 4.3;  // Mounting hole diameter (4mm + tolerance)

// Fan mounting hole patterns (center to center distances)
fan_mount_71 = 71.5;  // 110 x 180 mm pattern (asymmetric)
fan_mount_82_5 = 82.5;     // 92mm fan square pattern (center to center)
fan_screw = "M5-Noctua";   // Screw spec the fan mounting holes are cut with

// Half-pitch of the fan screw square: panel center to a hole, per axis.
// The cable notches in the fan web are sized off this, so the two must not be
// allowed to drift apart. Returns 0 for a fan size with no known pattern --
// callers assert on that rather than silently stacking holes at the center.
function fan_screw_offset(mode) =
    mode == 92 ? fan_mount_82_5 / 2 :
    mode == 80 ? fan_mount_71 / 2 :
    0;

pironman_offset_for_nvme = 7;

// ============================================================================
// PRESETS
// ============================================================================
// Preset format: [board_model, height, x_offset, y_offset, z_offset]
//   - board_model: SBC model name (e.g., "rock5b+", "rpi5_pironman")
//   - height: Drawer height in mm
//   - x_offset: X adjustment from auto-centered position
//   - y_offset: Y adjustment from auto-centered position
//   - z_offset: Z adjustment to normalize board z position
//
//   - standoff_z_offset: Physical standoff height (separate hardware, in mm)
//
//   - drawer_front_board_x_offset: X offset for front board position
//   - drawer_front_board_y_offset: Y offset for front board position
//   - drawer_front_board_mask_x_offset: X offset for front board mask position
//   - drawer_front_board_mask_y_offset: Y offset for front board mask position
//
//   - honeycomb_padding: Padding from left/right edges
//   - honeycomb_padding_top: Honeycomb padding from top edge
//   - honeycomb_padding_bottom: Honeycomb padding from bottom edge
//   - honeycomb_pattern_z_offset: Honeycomb vertical offset adjustment
//
//   - support_mandatory_standoff_height: Height of the bought M2.5 standoffs between the
//     boss tops and the board, in mm. Only the bosses move with it: the board stays at
//     board_z, so a change reprints back-bottom alone and the back face still fits.
//
// Board final Z position calculated as:
//   board_z = z_offset + panel_thickness + standoff_z_offset
//
// Note: Effective width/depth are calculated from natural dimensions + rotation
//       Edit get_natural_board_width/depth() to change board dimensions
//       Use setup.scad to visually configure offset values

// Rock 5B+: 15mm standoffs
board_y_global_offset = -2;
preset_rock5b = [
  "rock5b+", 0, 0, -0.7 + board_y_global_offset, 5,
  49,
  0, 0.75, 0, 1,
  54, 20, 8, 0,
  15,
];

// Pi 5 + Pironman 5 Max: 6mm standoffs, all seven holes (the adapter bosses carry its 3mm step)
preset_pironman = [
  "rpi5_pironman", 0, 40.5, -2.5 + board_y_global_offset, 0,
  28,
  -1.50, 0, -1, 0,
  40, 20, 0, 0,
  6,
];

// Empty (short: 84, large: )
preset_empty = [
  undef, 84, 0, 0, 0,
  0,
  0, 0, 0, 0,
  250, 10, 2, 6.8,
  0,
];

// Helper functions to extract preset values
function preset_board_model(preset) = preset == undef ? false : preset[0];
function preset_height(preset) = preset == undef ? false : preset[1];
function preset_x_offset(preset) = preset == undef ? false : preset[2];
function preset_y_offset(preset) = preset == undef ? false : preset[3];
function preset_z_offset(preset) = preset == undef ? false : preset[4];
function preset_standoff_z_offset(preset) = preset == undef ? false : preset[5];
function preset_drawer_front_board_x_offset(preset) = preset == undef ? false : preset[6];
function preset_drawer_front_board_y_offset(preset) = preset == undef ? false : preset[7];
function preset_drawer_front_board_mask_x_offset(preset) = preset == undef ? false : preset[8];
function preset_drawer_front_board_mask_y_offset(preset) = preset == undef ? false : preset[9];
function preset_honeycomb_padding(preset) = preset == undef ? false : preset[10];
function preset_honeycomb_padding_top(preset) = preset == undef ? false : preset[11];
function preset_honeycomb_padding_bottom(preset) = preset == undef ? false : preset[12];
function preset_honeycomb_pattern_z_offset(preset) = preset == undef ? false : preset[13];
function preset_support_mandatory_standoff_height(preset) = preset == undef ? false : preset[14];

// Calculate effective dimensions from natural dimensions + rotation
function preset_effective_width(model) =
    let(rotation = get_board_rotation(model))
    (abs(rotation[2]) == 90 || abs(rotation[2]) == 270) ?
        get_natural_board_depth(model) :
        get_natural_board_width(model);

function preset_effective_depth(model) =
    let(rotation = get_board_rotation(model))
    (abs(rotation[2]) == 90 || abs(rotation[2]) == 270) ?
        get_natural_board_width(model) :
        get_natural_board_depth(model);

// ============================================================================
// BOARD POSITIONING (Defaults)
// ============================================================================
// Exclusion zone for honeycomb (board-specific)
// Format: [z_offset, height, width]
//   - z_offset: Vertical offset from board_z position (can be negative)
//   - x_offset: Horizontal offset from board_z position (can be negative)
//   - height: Height of the exclusion zone in mm
//   - width: Width of the exclusion zone in mm
// Note: Width is per single board; drawer.scad calculates total for multiple boards
function get_exclusion_zone(model) =
    model == "rock5b+" ? [-1.5, 0, 22, 100] :
    model == "rpi5_pironman" ? [-0.5, 0, 22.5, 98] :
    [0, 0, 0];

// Board rotation (board-specific)
// Format: [x, y, z] rotation in degrees
function get_board_rotation(model) =
    model == "rock5b+" ? [0, 0, 0] :
    model == "rpi5_pironman" ? [0, 0, -90] :
    [0, 0, 0];

// Natural board dimensions (before rotation)
// Used by setup.scad for visualization
function get_natural_board_width(model) =
    model == "rock5b+" ? 100 :
    model == "rpi5_pironman" ? 85 :
    100;  // Default width

function get_natural_board_depth(model) =
    model == "rock5b+" ? 75 :
    model == "rpi5_pironman" ? 95.83 :
    85;  // Default depth

// ============================================================================
// HONEYCOMB VENTILATION
// ============================================================================
honeycomb_size = 10;               // Size of hexagon cells
honeycomb_wall_thickness = 1.5;    // Thickness of honeycomb walls

// ============================================================================
// DUST FILTER LABELS
// ============================================================================
// Engraved into the dust filter's front face, in the solid band between its outer and
// inner hexagons. That band is 8.6mm at the flats and its top edge is 69mm long
// (59mm at the inner hexagon), and the part prints lying flat with this face upward --
// so it is a top surface, which is the one place on the case that engraves cleanly.
//
// Replaces the old textover_* block, which drove components/textover.scad. That module
// labelled a drawer part which no longer exists, and called preset_textover() and
// preset_board_count(), neither of which has existed since the drawer was removed.
//
// Empty by default: a label is per-unit, so the pre-baked STLs on the website carry
// none. Set these when rendering locally.
dust_label_top = "";
dust_label_bottom = "";

// Liberation Sans is OpenSCAD's own default family, so it resolves on a bare CI runner.
// A missing font falls back silently rather than failing, so scripts/test-dust-label.sh
// asserts the label actually removes material instead of trusting it rendered.
dust_label_font = "Liberation Sans:style=Bold";
dust_label_size = 5;               // Cap height in mm; must fit the band's flat front
dust_label_depth = 1;              // Engraving depth in mm

// THE WINDOW'S FRONT EDGE IS CHAMFERED AT 45 DEGREES, so dust wipes out of it instead of
// packing into the square corner a straight wall makes with the fabric. It opens toward
// the room.
//
// IT SHARES THE 8.6mm BAND WITH THE LABEL, and the label was there first. A chamfer down
// to the fabric would be 3.58 wide and leave 5.02mm of flat front for a 5mm label. So
// sectionDust() takes what the label can spare: the band, less the label, less
// dust_label_margin either side of it -- 2.0mm at these numbers, leaving a 6.6mm flat.
// Shrink dust_label_size and the chamfer deepens by itself, up to the fabric.
dust_label_margin = 0.8;           // flat left above and below the label
dust_chamfer_max  = 4;             // ceiling on the chamfer; 0 switches it off

// The limit is MILLIMETRES, not characters, and dustLabelCutter() derives it: the band's
// usable flat is 2*(band_mid - dust_label_size/2)*tan(30) = 62.4mm at these numbers.
// Character count is not a proxy -- "NODE-01-RACK-A-XY" and "NODE-01-RACK-ABCD" are both
// 17 characters and span 70.8mm and 74.1mm. An overlong label used to render exit-0 with
// an unchanged bounding box and its outer glyphs chipped off; it now trips an assert,
// provided OpenSCAD ran with --enable=textmetrics (the builtin is still experimental).

// ============================================================================
// DUST FILTER SUPPORT
// ============================================================================
// What holds the fabric flat across the dust ring's ~102mm window. Pair it with
// face_vent_pattern = "open": the ribs replace the grille, and they live HERE, in front
// of the fabric, because that is as far from the blades as the compact case allows
// (~5.5mm to the fan frame, against the grille's 3mm) and the fabric smooths each rib's
// wake before the fan meets it. See plan/silent-front-design.md.
//
//   "none"    - The plain ring; the fabric is glued taut across the open window (default,
//               so body-dust.stl keeps meaning the ring it always was)
//   "veins"   - Three curved ribs from the window edge to a hub in front of the motor
//   "voronoi" - A handful of large organic cells
dust_supports = ["none", "veins", "voronoi"];
dust_support  = "none";

// Every rib has a WING SECTION through the depth: a round nose at the front face, where
// the air arrives, tapering toward the fabric. A flat-sided web sheds a wake that hits the
// blades as a pulse; a faired one lets the air close in behind it. Symmetric NACA 00xx
// thickness, maximum at 30% of the chord, which is the ring's depth down to the glue pocket.
// The part prints front face up, so the section stands in the print's Z: the rib narrows
// toward the bed by (max - tail)/2 over 70% of the chord, ~9 degrees off vertical here.
dust_rib_max  = 1.6;   // thickest point of the section, mm
dust_rib_tail = 0.8;   // the section never thins below this: two 0.4mm lines, so it prints
dust_rib_layer = 0.2;  // one slab of the stepped section per print layer

// -- veins -------------------------------------------------------------------
// The count shares no factor with the NF-A9's 7 blades (counted on the real fan,
// 2026-11-27), so no two veins are ever met by blades at the same instant.
dust_vein_count = 3;
// Each vein is a circular arc that turns by this much from the hub to the edge. Straight
// spokes are crossed by a blade along their whole length at once; a curved one is crossed
// a little at a time, which spreads the pulse out. 0 makes them straight.
dust_vein_bend  = 45;
// Which way the veins curve, seen from the front: +1 counter-clockwise from the hub
// outward, -1 clockwise. Set it AGAINST the blades' sweep, so a leading edge crosses a vein
// at an angle instead of lying along it -- read the rotation arrow on the fan's frame.
dust_vein_sweep = 1;
dust_vein_angle = 90;  // first vein's direction from the hub; 90 = straight up
// The veins meet on a disc in front of the fan's motor hub, where there is no airflow, so
// the junction costs nothing acoustically. Must stay inside the motor hub (~35mm).
dust_vein_hub   = 12;

// -- voronoi -----------------------------------------------------------------
// Seeds in mm from the window centre, seen from the front (+x right, +y up). Hand-placed,
// not random: a few large cells read organic, and a seed too near its neighbour or the
// edge leaves a sliver cell that is all rib. The cells are computed, not imported, so these
// stay editable.
dust_voronoi_seeds = [[-6, 5], [27, 24], [-30, 28], [-34, -22], [7, -33], [36, -10]];
dust_voronoi_round = 4;  // corner radius of each cell, mm

// ============================================================================
// MESH CUTTING GUIDE (cad/mesh-guide.scad)
// ============================================================================
// A flat plate laid on the filter mesh, with a hexagonal slot the pen runs in, so the
// line cannot wander and the mesh is held down on both sides of it. Cut down the middle
// of the drawn line. Not a case part: it is the tool the fabric is cut with (HR-22).
//
// The line is the glue pocket (dust_pocket_p2p) less mesh_guide_clearance at every flat,
// so a piece cut slightly off the line still drops into the pocket.
//
// One hexagon, 148 x 131mm: a short print that fits any bed printing the case.
// A three-cell plate sharing its inner edges was built and dropped as overkill (HR-22).
mesh_guide_clearance  = 0.5;      // per flat, between the line and the pocket wall, mm
mesh_guide_slot_width = 2.0;      // the pen's tip; pick it with the test strip. 1.5 was too
                                  // narrow for David's pen on the first print (HR-22)
mesh_guide_thickness  = 3;
mesh_guide_chamfer    = 1;        // 45-degree lead-in at the top of the slot
mesh_guide_margin     = 10;       // frame left outside the outermost line
// The island is held to the frame by a disc at each of the line's six corners. The pen
// line stops short of each corner by about half of this; the scissors join the sides.
mesh_guide_bridge     = 6;        // diameter, mm; 0 frees the island (tests only)
// The island is open in the middle (HR-22: "just the practical zones to hold it down").
mesh_guide_band       = 8;        // solid band inside the line, pressing the mesh flat
mesh_guide_pad        = 40;       // centre pad the hand presses, diameter
mesh_guide_spoke      = 8;        // width of the three spokes from the pad to the band

// The pen test strip: one straight slot per width, each engraved with its width.
mesh_guide_test_widths = [1.0, 1.5, 2.0, 2.5];

// ============================================================================
// GLUE SUPPORT (cad/glue-support.scad)
// ============================================================================
// A grid that holds a heavy mesh flat across the dust ring's window while the glue sets
// (HR-25). The ring lies front face down on the table, the grid stands inside its window,
// and the mesh lies on the glue ledge and the grid's top. Not a case part.
//
// The grid stops glue_support_gap short of the window on every flat, so glue squeezed
// through the mesh at the ledge has nothing of the grid to bond to.
glue_support_gap   = 3;     // per flat, between the grid and the window wall, mm
// The grid's top sits just BELOW the glue pocket's floor, never above it: a grid even a
// layer too tall lifts the mesh off the glue at the edge, one a little low only lets it
// sag a fraction of a mm. So the height is whole layers, at least the drop under the floor.
glue_support_drop  = 0.1;
glue_support_layer = 0.2;   // the print's layer height
glue_support_rim   = 3;     // solid edge, so the mesh is carried right up to the gap
glue_support_rib   = 1.6;   // grid rib width: four 0.4mm lines
glue_support_pitch = 20;    // triangle grid spacing, rib to rib
// A sloped lip round the foot fits the window's front chamfer, so the grid sits centred in
// the ring instead of wandering inside the gap. It touches the ring only there, at the front
// face, well below the glue. Its height must stay under the chamfer's (2mm at defaults).
glue_support_lip_height    = 1.5;
glue_support_lip_clearance = 0.2;   // per flat, between the lip's slope and the chamfer

// ============================================================================
// SBC MOUNTING SUPPORTS
// ============================================================================
mounting_hole_clearance = 0.3;          // Extra clearance for easier mounting
support_pillar_inset = 2.75;            // Wall thickness around screw hole
support_inner_diameter_modifier = 0.5;  // Multiplier to reduce inner hole
support_base_diameter_ratio = 3.0;      // Bottom/top diameter ratio
support_taper_power = 0.6;              // Taper curve strength
support_layers = 20;                    // Layers for smooth taper

// What the board's M2.5 standoffs thread into at the support tops (the board screws
// then go into the standoffs).
//   "insert" - A Ruthex M2.5 heat-set insert pocket (default, so body-back-bottom-*.stl
//              keeps meaning the part it always was). Strongest, but pressing four to
//              seven inserts square into small bosses is slow and easy to botch.
//   "pilot"  - A plain hole the standoff's male end cuts its own thread in, as
//              pi5-runners does; the board is mounted once, so a printed thread is enough.
//              Sized off the thread's ROOT, not its nominal 2.5mm: M2.5x0.45 has a ~1.95mm
//              root and a 2.05mm tap drill. 2.375 (5% under nominal) left ~0.06mm of
//              thread per side, a clearance hole in all but name. 2.1 is the tap drill
//              plus a little for PETG, which spreads rather than cuts. Tune it here if a
//              print strips (narrower) or splits the boss (wider).
// The pilot hole is as deep as the insert pocket, so the bosses need no extra height and
// anything that threads into an insert threads into the pilot without bottoming out.
board_mounts = ["insert", "pilot"];
board_mount  = "insert";
board_mount_pilot_d = 2.1;
assert(board_mount_pilot_d > 1.95 && board_mount_pilot_d < 2.5,
       str("board_mount_pilot_d ", board_mount_pilot_d,
           " must sit between the M2.5 root (1.95) and nominal (2.5), or nothing threads"));

// ============================================================================
// Dovetails
// ============================================================================
dovetail_rail_height = 2.5;
dovetail_rail_base_width = 3;
dovetail_rail_mouting_z = 3;
dovetail_rail_penetration = 1.5;
dovetail_stop_distance = 10;
dovetail_clearance = 0.15;
dovetail_offset_x=3.5;
dovetail_rail_base_width_intercase=10;

// ============================================================================
// Section snap lips
// ============================================================================
// Tongue-and-groove ring that joins two stacked body sections. The male tongue
// rides on a section's near face and enters the groove cut into the far face of
// the section ahead of it.
//
// This is an open rebate, not a closed groove: the female cutter reaches past the
// section's outer surface, so the tongue's OUTER face becomes the case's visible
// skin across the seam and must stay flush. The only locating surface is the
// tongue's inner face against the rebate, and lip_clearance is the gap there --
// a location fit that the M3 screws then clamp, not a press fit.
lip_wall        = 1.2;
lip_clearance   = 0.1;
lip_female_wall = lip_wall + lip_clearance;

// The rebate mouth is deliberately NOT chamfered: the locating band sits right at
// it, so breaking that edge would move the band inward and loosen the fit. The
// tongue arrives on a long 45-degree lead-in, so a sharp mouth is not a hazard.
//
// Gentle thinning of the tongue over the rebate, for easier entry. Zero on
// purpose: at 45 degrees every 0.1mm of taper is 0.1mm added straight to the seam
// gap (see lip_floor_ramp), and it buys nothing -- the tongue's tip is already a
// lip_floor_ramp-long 45-degree lead-in, which guides the joint far better than a
// 0.3mm taper spread over 3mm ever did. Raise it only if the joint binds on entry.
lip_taper       = 0;
// Thinnest the tongue's tip may get. It follows the ramp down until it hits this,
// and that is what stops it -- see lipMaleOverlap(). One extrusion width.
lip_tip_min     = 0.4;

// Axial relief: the rebate is cut this much deeper than the tongue is long. The
// two sections must seat on their annular faces, never on the tongue tip. Without
// it the tip lands on the rebate floor with one EPS to spare, so any elephant's
// foot -- or the small radius a nozzle always leaves in an internal corner --
// holds the joint open.
lip_floor_gap   = 0.3;

// The rebate is a step cut into the outer surface, so where it ends it leaves a
// square internal corner running right around the hexagon -- in profile:
//
//     outer surface      ____                  ____
//                       |          becomes    /
//     rebate face   ____|                ____/
//
// lip_floor_ramp fades the cut out over this length instead.
//
// It also sets the gap left on show at each seam. The ramp brings the section's
// face back out at lip_female_wall / lip_floor_ramp per mm and the tongue has to
// retreat at the same rate to clear it, so the tongue runs out of wall first:
//
//     lipSeamGap() = lip_floor_ramp x (lip_clearance + lip_taper + lip_tip_min)
//                                     -------------------------------------
//                                              lip_female_wall
//
// Set to lip_female_wall the ramp is exactly 45 degrees -- the usual FDM overhang
// limit, and what this face needs if the print puts it underneath -- and the
// formula collapses to
//
//     lipSeamGap() = lip_clearance + lip_taper + lip_tip_min  =  0.5mm
//
// independent of lip_wall and of the ramp length. So at 45 degrees those three are
// the only levers, and two of them are physics: lip_clearance IS the fit, and
// lip_tip_min is one extrusion width. 0.5mm is the floor; the tongue cannot be
// lengthened past it because there is no wall left to print. Shorter ramps close
// the seam proportionally but steepen the face and eat the seating margin, and 0
// closes the seam entirely at the cost of a square corner.
lip_floor_ramp  = lip_female_wall;

// NOT a tunable knob, despite being named. The 3mm lip depth is also baked into
// eleven other literals that were derived from it by hand and do not reference
// it: the half-section trim cubes (back-bottom.scad:51-52 as `- 3` and `+ 3`,
// back-top.scad:35), the fan's 3mm web and its cable notches (fan.scad:24, 27,
// 55), the intercase dovetail rail offsets (back-top.scad:76 as 1.1 / -3.1), the
// back-face dovetail pass-through (back-face.scad:152), and the rear screw
// patterns (back-bottom.scad:166, 183 and back-top.scad:95 as `-wall_thickness - 3`).
// Changing this alone leaves those stale and silently ships a half-clipped tongue
// that renders clean and only fails on the printer. Retuning the depth for real
// means auditing all twelve together.
// ponytail: depth hardcoded across 12 sites; wire the derived literals to this
// constant if the joint depth ever actually needs to move.
lip_depth       = 3;

// ============================================================================
// Canoe
// ============================================================================
// Tolerance for treating two X values as "the same column"
canoe_group_tol   = 0.5;
// Extra width beyond the insert boss diameter (0 = exactly boss width)
canoe_wall        = 0.0;
// How far the canoe runs past the outermost holes. The supports are intersected
// with the part envelope, so anything >= the part depth makes the canoe span the
// full part — one continuous rail, fused to both walls, for a stronger print.
canoe_overrun     = back_depth;
// Lens bulge factor: 1.0 = circular arc, lower = flatter sides
canoe_bulge       = 0.75;
// Fillet radius where the canoe meets the floor
canoe_base_fillet = 1.5;

// ============================================================================
// Pads
// ============================================================================
pad_total_width=16;
pad_length=16;
pad_x_offset=16;

// ============================================================================
// RENDER PARTS (File-based rendering)
// ============================================================================
// Each file renders its own content. Open the file you want to print/preview:
//   main.scad   → Full assembly preview
//   body.scad   → Body parts for printing
//   drawer.scad → Drawer parts for printing
//
// body_part: Which body part to render in body.scad
//   "assembly"     - Full body assembly (preview)
//   "dust"         - Decorative front grille (for printing)
//   "face"         - Decorative front grille (for printing)
//   "fan"          - Front section (for printing)
//   "feet"         - Back section with rails (for printing)
//   "back"         - Back section with rails (for printing)
//   "back-top"     - Back section with rails (for printing)
//   "back-face"    - Back section with rails (for printing)
//   "back-bottom"  - Back section with rails (for printing)
body_part = "assembly";
bodyAssembly_space = 50;

back_mounting_brackets_bevel_size = 10;
back_mounting_brackets_width=10;
back_mounting_brackets_back_width=back_mounting_brackets_width*3;
back_mounting_brackets_height=10;
back_mounting_brackets_depth=25;

back_face_thickness=2;

// ============================================================================
// WIFI ANTENNAS (back panel, symmetric around port cutout)
// ============================================================================
enable_wifi_antennas = false;            // Toggle antenna holes in back panel
antenna_thread_diameter = 6.2;          // Male thread Ø (major)
antenna_clearance = 0.4;                // Print fit tolerance (hole + nut trap)
antenna_nut_flats = 8;                  // Nut width across flats (8mm AF)
antenna_nut_thickness = 2;              // Nut depth (sits in trap on inside face)
antenna_thread_length = 10;             // Male post length (full thread)

// Placement — symmetric around body_width/2
antenna_x_spread = 120;                 // Distance between the two holes (mm)
antenna_sides = [-1, 1];                // One post each side of the port cutout

// Reinforcement pad — solid disc around each hole, fills voronoi cutouts
// so the panel has continuous material to grip the threaded post.
antenna_pad_diameter = 18;              // Solid pad Ø around each antenna hole

// Visualization (preview-only, not part of printed geometry)
show_antennas = true;                   // Render mounting post + nut for debug

// body_front_face_style: Which drawer style to use for front face
//   "fractal"           - Fractal pattern (default)
//   "pa602"             - PA602 pattern (alternative)
//   "louvered"          - Louvered pattern (alternative)
//   "warhammer"         - Warhammer pattern (alternative)
body_front_face_style = "fractal";

// Drawer board
//   "rpi5_pironman" - Pironman (Raspberry PI 5)
//   "rock5b+"            - Rock5b+
//   "test"               - Rock5b+
//   "empty"              - No board
// drawer_board = "rock5b+";
drawer_board = "rpi5_pironman";

drawer_preset =
  drawer_board == "rock5b+" ? preset_rock5b
  : drawer_board == "rpi5_pironman" ? preset_pironman
  : preset_empty; // Default fallback

// ============================================================================
// DEBUG / VISUALIZATION TOGGLES
// ============================================================================
add_corner_brackets = true;              // Triangular structural brackets
add_honeycomb = true;                    // Honeycomb ventilation pattern
add_mounting_supports = true;            // Cylindrical support pillars
show_pads = true;                   // Show middle support
show_snap_fits = true;                   // Show middle support
show_sbc = true;                         // Show SBC model (transparent)
show_fan = false;                        // Show fan model (transparent)
fan_size_mode = 92;                        // Show fan model (transparent)
show_drawers = true;                    // Show drawers in body (transparent)
show_sides_support=true;

// Highlight the section snap lips (#) in preview. They are normally invisible in
// body_part="assembly": bodyAssembly_space is 0, so each section sits flush against
// its neighbour and every tongue is swallowed by the neighbour's rebate. To actually
// look at a lip, render ONE section -- body_part="fan" is the clearest -- or set
// bodyAssembly_space above 0 to pull the stack apart.
debug_lips = false;

// ============================================================================
// FACE VENT PATTERN
// ============================================================================
// The decorative perforation cut into the face panel, in front of the fan.
// Every mode produces holes only, so switching one never moves the panel
// outline, the mounting bosses, or the front circle.
//
//   "voronoi"   - Organic cells imported from assets/voronoi_svg.svg (default)
//   "gyroid"    - Continuous open channels. A true gyroid cross-section, so the
//                 slots never close into cells and the panel reads as one flow.
//   "triangles" - Rounded equilateral lattice
//   "grid"      - Staggered horizontal slots (cyberpunk)
//   "open"      - No panel in front of the fan: the rim, the shell and the two M4
//                 bosses are all that is left. The quiet front. A grille 4-5mm from
//                 the blades is what makes the case whine, so this mode removes it
//                 and leaves holding the filter to the dust ring (dust_support).
face_vent_patterns = ["voronoi", "gyroid", "triangles", "grid", "open"];

// The pattern the BACK face carries. It can never be the gyroid: that panel is
// back_face_thickness (3mm) and a gyroid needs a whole period of depth or its web falls
// into separate pieces -- rendering back-face with gyroid selected gives FIVE bodies.
//
// Enforced here, in the geometry, and not only in scripts/lib/variant-matrix.sh. The
// build script resolves the fallback before it renders, so the published STLs were always
// right; but anyone opening cad/body.scad with gyroid selected got a back panel in five
// pieces that exported perfectly cleanly. Now the substitution is part of the model, so
// the gyroid is a front-face pattern at every entry point.
//
// "open" falls back too, for a different reason: the back face is the case's rear wall
// and stops fingers and cables reaching the board. It sits ~115mm downstream of the fan,
// so its grille is not what anyone hears.
function back_face_vent_pattern(mode = face_vent_pattern) =
    (mode == "gyroid" || mode == "open") ? "triangles" : mode;
// face_vent_pattern itself is assigned near face_depth, which is derived from it.

// Solid rim kept inside the hexagon edge, measured at the flats. Load-bearing,
// not cosmetic: a gyroid strand runs the full width of the panel, so with
// nothing tying the two halves together it saws the face into separate bodies
// the moment enable_front_circle stops filling the ring outside the fan bore.
face_vent_margin = 3;

// -- gyroid ------------------------------------------------------------------
// THE ONE KNOB is face_vent_gyroid_period, up in BODY DIMENSIONS because the face
// section's depth derives from it: a tunnel only completes its turn if the panel is one
// whole period deep, so cell size and panel depth are the same number and cannot be set
// independently without breaking the effect.
//
// Everything below is fixed by the committed asset and is not a tuning surface.
//
// The tunnels come from assets/gyroid-tunnels.stl, meshed offline by
// scripts/generate-gyroid-asset.py. The previous implementation solved a 2D slice in
// closed form and stacked the slices as prisms, which is bounded by real mathematics:
// that solution exists only while |sin(phase)| <= sqrt(1/2), capping a panel at 90
// degrees of sweep -- a QUARTER turn, at any thickness or period. A tunnel that turns
// needs a genuine isosurface, which OpenSCAD cannot mesh, so it is meshed once and
// imported. Same approach as assets/voronoi_svg.svg and assets/noctua-92.stl.

// The asset is normalised to one period per unit, so the physical cell size is a
// scale(). These three describe what was actually generated; changing one without
// regenerating the asset silently mis-sizes the pattern, so vent-patterns.scad asserts
// the panel fits inside them.
face_vent_gyroid_asset = "../assets/gyroid-tunnels.stl";
face_vent_gyroid_asset_cells = [20, 18];  // periods spanned in X and Z
face_vent_gyroid_asset_depth = 1.4;       // periods spanned in Y; > 1 so the tunnels
                                          // break through both faces of the panel

// -- triangles ---------------------------------------------------------------
face_vent_triangle_cell = 14;     // Lattice edge length
face_vent_triangle_wall = 1.6;      // Web left between neighbouring holes
face_vent_triangle_radius = 1.2;  // Corner rounding on each hole
// Fraction of a cell that alternate rows shift by. 0.5 nests each row into the
// gaps of the one below and is also what makes the lattice mirror onto itself
// about the panel's midline -- the reflection that maps an up triangle onto a
// down one flips the row parity, so it needs that half-cell offset to land on
// anything. At 0 you get the strict lattice, evenly spread but not symmetric.
face_vent_triangle_stagger = 0.5;

// -- grid --------------------------------------------------------------------
face_vent_grid_slot = 4;          // Slot height
face_vent_grid_gap = 2;           // Web between rows
face_vent_grid_segment = 18;      // Slot length
face_vent_grid_spine = 3;         // Web between slots within a row
face_vent_grid_stagger = 0;       // Fraction of a column pitch alternate rows shift by
                                  // (0 = aligned grid, 0.5 = brick bond)

// ============================================================================
// FRONT CIRCLE (face panel)
// ============================================================================
// A solid band traced across the voronoi panel at the fan bore diameter, so the
// front of the case reads as a circle inside the hexagon and lines up with the
// fan behind it. It interrupts the pattern rather than opening it, so the panel
// keeps its ventilation area -- unlike the fan section's web, which is a true bore.
enable_front_circle = false;             // Toggle the band on the face panel
front_circle_diameter = fan_size_mode;  // Band centreline Ø — tracks the fan bore
front_circle_band = 3;                  // Radial width of the band

// ============================================================================
// FAN CABLE NOTCHES (fan section web)
// ============================================================================
// The fan drops into the web's bore and lands on its four frame corners, so its
// cable has no path through to the case interior. These notches bite into the
// bore edge so it has one.
//
// The four sit at 90 degree spacing, which is the load-bearing invariant: the fan
// can be fitted in any of its four rotations and its one cable corner always meets
// an identically placed opening. They are NOT on the corner diagonals, because the
// cable does not leave the frame at the corner -- it runs out along a strut and
// pierces the frame rail. Measured on assets/noctua-92.stl that exit sits 14.85
// degrees past the diagonal, at r = 53.2 from the fan centre; on the diagonal the
// cable misses the notch entirely.
//
// The offset costs the four notches their identical footing against the hexagon
// (two now land near a vertex, two near a flat), but they clear the tightest
// boundary by more than 10mm, so only the 90 degree spacing actually matters.
//
// The sign follows the fan's flow direction. Flipping the fan over mirrors the
// panel-plane position of its cable, so a reversed fan wants a negated angle.
//
// They open into the bore instead of being closed holes because the 4-pin
// connector has to be threaded through during assembly, and a closed hole wide
// enough for it would leave under a millimetre of material beside the M5 boss.
// In service the fan's own frame corner covers the opening, so it costs no
// airflow.
enable_fan_wire_slots = true;      // Toggle the cable notches in the fan web
fan_wire_slot_angle = 13;          // Degrees past the corner diagonal (cable exit is at 14.85)
fan_wire_slot_radius = 7;          // Radius of the notch disc
fan_wire_slot_reach = 6.4;         // How far the notch reaches outward past the bore edge
                                   // Tuned for the 92: a smaller fan puts its screws
                                   // proportionally closer to the bore and wants less.
fan_wire_slot_chamfer = 0.6;       // Edge break on both faces so the cable cannot chafe

// Asserted, not derived: the module measures the true distance from the notch to
// every fan screw countersink and refuses to render below this. Rotating the notch
// off the diagonal relieves it a lot -- 1.6mm at 0 degrees, 6.4mm at 15 -- so the
// guard has to measure rather than assume the screw sits straight outboard.
fan_wire_slot_clearance = 1.5;     // Minimum material between notch and screw countersink

// Radius and reach are independent: reach pins the outer edge, and the disc grows
// inward from there. So widening the notch opens it further along the bore edge
// without ever moving towards the screw boss -- at radius 7 the opening measures
// 14mm across where it crosses the bore, and whatever falls inside the bore edge
// is cutting empty space. It has to cross that edge, though: a radius below half
// the reach closes the notch into a separate hole, which the module rejects.

// Dovetail Intercases
//   "top"
//   "top-right"
//   "top-left"
//   "bottom"
//   "bottom-right"
//   "bottom-left"
dovetail_intercase = [
  "top",
  "top-right",
  "top-left",
  "bottom",
  "bottom-right",
  "bottom-left"
];
// list = [2, 3, 1];
// isin = len(search(1, list)) > 0 ? 100 : 0;
// echo(isin);

function contains(arr, val) = len([for (i = arr) if (i == val) i]) > 0;

// ============================================================================
// FEET
// ============================================================================
// A foot bridges the half-case step under a staggered column (see sectionFeet()).
// The style is looks only: both drop exactly half a case and slide onto the case
// above with the same "top" intercase rail.
//   "triangle" - Inverted triangle that continues the unit's two lower faces down
//                until they meet, on a single edge, at the floor (default)
//   "triangle-closed" - The same triangle, solid: its ends read as flat faces, not a tube
//   "pyramid"  - The triangle in side view too: solid, down to one point. Needs supports
//   "x"        - Two triangles tip to tip, flat on the case and flat on the floor
//   "x-pads"   - The X, 1mm shorter, with pockets for the TPU pads that make up the
//                difference (body_part "feet-pad")
//   "half-cell" - Fills the whole gap: the upper half of the missing cell, flush with both
//                neighbours, with the face's vent pattern on its front
//   "trunk"    - Organic tree trunk (assets/TreeTrunk.stl)
feet_style = "triangle";

// Half-cell: gap to each neighbour's slanted face, so the foot slides in past them over
// the full case depth. A fit knob -- tighten it against a real print, not in theory.
feet_side_clearance = 0.3;

// X pads, printed in TPU. The foot is shortened by the protrusion, so foot + pad still
// drops exactly half a case: an uncompressed pad lifts nothing off its neighbours.
feet_pad_protrusion = 1;     // Below the foot's base
feet_pad_pocket     = 1.5;   // Pocket depth into the 5mm base plate
feet_pad_size       = [55, 20];  // Pocket footprint, X by Y
feet_pad_inset      = 20;    // From each end of the foot to the near edge of a pocket
feet_pad_fit        = 0.1;   // Pad smaller than its pocket per side; TPU grips at this
