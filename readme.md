# HexRack SBC

Modular 3D-printable honeycomb rack for cooling and mounting SBCs with a 92mm Noctua fan.

A stackable, parametric enclosure system designed in OpenSCAD. Each unit houses one SBC with board-specific back panels and connector cutouts. Features hexagonal shell design with voronoi ventilation patterns, dovetail rail system, and silent Noctua cooling.

## Supported Boards

- Rock 5B+
- Raspberry Pi 5 + Pironman 5 Max

## Project Structure

```
cad/                   OpenSCAD parametric design
  config.scad            Master configuration (dimensions, presets, tolerances)
  mesh-guide.scad        Fabric cutting guide (a tool, not a case part)
  glue-support.scad      Grid holding the fabric flat while it is glued (a tool)
  body.scad              Main entry point for rendering
  sections/body/         Body modules (face, fan, back, feet)
  components/            Reusable parts (rails, snap-fits, dovetails)
  lib/                   Helpers (shapes, honeycomb, screws, brackets)
  assets/                STL/SVG assets (fan model, voronoi pattern)
  SBC_Model_Framework/   Git submodule with precise SBC 3D models
website/                React + Three.js STL viewer and download portal
scripts/                STL generation pipeline
```

## Quick Start

### View & Download Parts

Visit the [live website](https://dlepaux.github.io/hexrack-sbc/) to preview 3D models and download STL files.

### Build Locally

```bash
# Install website dependencies
npm install

# Fetch the OpenSCAD WebAssembly runtime the configurator engraves with (~3MB, once)
./scripts/fetch-openscad-wasm.sh

# Dev server
npm run dev

# Generate STL files (requires OpenSCAD nightly)
chmod +x scripts/generate-stl.sh
./scripts/generate-stl.sh --local
```

### Requirements

- [OpenSCAD](https://openscad.org/downloads.html) (nightly recommended for Manifold backend)
- [Node.js](https://nodejs.org/) 22+ (for website)

## Hardware

Per unit, as counted from the CAD's hole patterns by `cad/hardware-export.scad`:

- **Fan**: Noctua NF-A9 PWM (92mm) — ×1, fixed with the 4 screws that come with it
- **M4×50 + M4 nut**: ×2, joining the front sections to the back
- **M3×10**: ×2, back panel
- **M2.5 screws**: ×4 for Rock 5B+, ×7 for Pi 5 + Pironman 5 Max
- **M2.5 heat-set inserts** (Ruthex RX-M2.5×5.7): as many, unless the configurator's board
  mount is set to *Pilot hole*, where the standoffs thread straight into the print
- **M2.5 male-female standoffs**: 15mm ×4 for Rock 5B+, 6mm ×7 for Pi 5 + Pironman 5 Max
- **SMA antenna post + nut**: ×2, only on units with WiFi antennas
- **Filament**: PLA, PETG (preferred)

Units joined into a rack need no extra fasteners — the intercase dovetail is entirely
printed. The [configurator](https://dlepaux.github.io/hexrack-sbc/) totals the hardware
for a whole rack.

## How It Works

Each unit is one SBC enclosure. The body is split into printable sections that snap together:

1. **Face** - Front panel with voronoi ventilation pattern
2. **Dust Filter** - Removable filter compartment, optionally engraved (see below)
3. **Fan Section** - 92mm Noctua mount with airflow channel
4. **Back Top** - Upper shell half with dovetail rails and diamond stacking keys for vertical/horizontal alignment
5. **Back Bottom** - Lower shell half with SBC mounting supports, screw pillars, and board-specific standoffs
6. **Feet** - Under units in a staggered column: an inverted triangle (default, open or closed) that continues the case's lower faces to the floor, an inverted pyramid that tapers the same way along the depth (prints upside down, with supports), an X flat on both the case and the floor (optionally on printed TPU pads), a half-cell that fills the gap between the neighbours and carries the face's vent pattern, or a tree trunk. Both slide into the back bottom's groove on a dovetail rail

The back panels are generated per-board configuration, so each unit gets precise mounting holes and connector openings for its specific SBC. Units stack on top of each other.

### Engraved labels

Each unit's dust filter can carry two engraved lines — a hostname, a rack position — cut
into the flat band between its two hexagons, which is the one outward-facing surface on
the assembled case that prints as a top face.

A label is per-unit, so it cannot be pre-built: CI publishes only the blank filter. The
configurator instead runs **real OpenSCAD, compiled to WebAssembly, in a Web Worker over
this repository's own `cad/` sources**, with the label passed as `-D`. That is the point
of carrying a 3MB runtime rather than doing the text in JavaScript: the mesh comes out of
the same Manifold engine and the same sources as every other published part, so an
engraved filter is the published one plus the text, not a lookalike. The browser's output
has been verified bit-identical to a native OpenSCAD render, vertex for vertex.

The runtime is fetched only when a label is actually set, so an unlabelled configuration
downloads nothing extra.

The limit on a label is a **width in millimetres, not a character count** — `dustLabelCutter()`
derives it from the hexagon band and publishes it as `manifest.labelLimit`. "NODE-01-RACK-A-XY"
and "NODE-01-RACK-ABCD" are both 17 characters and span 70.8mm and 74.1mm. Past the limit
the glyphs run off the flat and quietly stop cutting, so the field measures the real text
in the real font and the CAD asserts it again during the render.

### Cutting the filter fabric

The fabric is glued into a hexagonal pocket at the back of the dust filter. To cut it
from a sheet, print the guide (in the [configurator](https://dlepaux.github.io/hexrack-sbc/)'s
published parts, under Tools, or from `cad/mesh-guide.scad`): a flat plate with a hexagonal slot the pen
runs in, so the line can't wander and the mesh is held down on both sides of it. The
line is the pocket less 0.5mm on every flat, computed from the same numbers as the ring.

1. Print the test strip first (`mesh_guide_part = "test-strip"`, about 10 minutes) and
   set `mesh_guide_slot_width` to the slot your pen runs in without play.
2. Print the guide: one hexagon, 148 × 131mm.
3. Lay it flat side down on the mesh and draw around the slot. For the next piece, lay
   one side of the slot over a line already drawn, so neighbouring pieces share it.
4. Cut down the middle of the line. The small gap at each corner is where the plate's
   bridges hold the inner islands; join the sides there with the scissors.

### Gluing the filter fabric

A heavy mesh sags into the window while the glue sets, and comes out domed. The glue
support (under Tools too, or `cad/glue-support.scad`) is a triangle grid that carries the
mesh flat across the whole opening without touching the glue.

1. Stand the support on the table, lip down, and drop the dust filter over it, front face
   down: the lip sits in the window's front chamfer and centres the ring.
2. Glue the ledge and lay the mesh. The grid stands 3mm off the window on every flat
   (`glue_support_gap`) and its top a whole layer under the ledge, so the mesh lies flat
   on it and the glue never reaches it.
3. Once dry, lift the ring off.

Open the file with `glue_support_part = "assembly"` or `"section"` to see the gap.

## CI/CD

Pushing to `main` triggers GitHub Actions which:
1. Generates all STL files with OpenSCAD
2. Builds the React website
3. Deploys to GitHub Pages

## License

[CC BY-NC-SA 4.0](license.md) - David Lepaux

You are free to share and adapt this work for non-commercial purposes, with attribution and under the same license.

For commercial licensing inquiries, reach out at [david.lepaux.com](https://david.lepaux.com).

The site also serves two unmodified third-party components under their own terms: the
OpenSCAD WebAssembly build (GPL-2.0 with the CGAL linking exception) and Liberation Sans
Bold (SIL OFL 1.1). Notices and licence texts are in [`public/licences/`](public/licences/).
