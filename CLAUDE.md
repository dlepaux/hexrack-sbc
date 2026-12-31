# hexrack-sbc - 3D-Printable SBC Rack

Modular 3D-printable honeycomb rack for cooling and mounting SBCs with a 92mm Noctua fan. Designed in OpenSCAD with a React + Three.js website for STL preview and download.

## Board

Work is tracked on Kaneo board `HR`, homelab instance (`kaneo.lepaux.com`, MCP server `kaneo`); its columns are in the project description.

## Supported Boards

- Rock 5B+
- Raspberry Pi 5 + Pironman 5 Max

## Structure

```
cad/                   OpenSCAD parametric design
  config.scad            Master configuration
  mesh-guide.scad        Fabric cutting guide (a tool, not a case part)
  glue-support.scad      Grid holding the fabric flat while it is glued (a tool)
  body.scad              Main entry point
  sections/body/         Body modules (face, fan, back, feet)
  components/            Reusable parts (rails, snap-fits, dovetails)
  lib/                   Helpers (shapes, honeycomb, screws, brackets)
  assets/                STL/SVG assets
  SBC_Model_Framework/   Git submodule — precise SBC 3D models
website/                React + Three.js STL viewer and download portal
scripts/                STL generation pipeline
```

## Commands

```bash
npm install             # Website dependencies
npm run dev             # Dev server
./scripts/generate-stl.sh --local  # Generate STL files (requires OpenSCAD nightly)
./scripts/test-variant-matrix.sh   # Test the STL variant matrix (no OpenSCAD needed)
./scripts/test-front-circle.sh     # Face panel front-circle geometry (requires OpenSCAD)
./scripts/test-fan-wire-slots.sh   # Fan web cable-notch geometry (requires OpenSCAD)
./scripts/test-vent-patterns.sh    # Face panel vent pattern modes (requires OpenSCAD)
./scripts/test-canoe-axis.sh       # SBC support (canoe) orientation (requires OpenSCAD)
./scripts/test-lip-fit.sh          # Section snap-lip taper and fit (requires OpenSCAD)
./scripts/test-dust-clip-fit.sh    # Dust filter clip engagement, all vent patterns and dust supports (requires OpenSCAD)
./scripts/test-dust-support.sh     # Dust filter fabric ribs: one body, exact openings, depth, label untouched (requires OpenSCAD)
./scripts/test-feet-fit.sh         # Feet reach the floor and slide onto the bottom groove, every style (requires OpenSCAD)
./scripts/test-back-brackets.sh    # back-top and back-bottom rear brackets end flush at back_depth (requires OpenSCAD)
./scripts/test-board-mount.sh      # Board mount: insert pocket vs pilot hole size, depth, every hole switched (requires OpenSCAD)
./scripts/test-mesh-guide.sh       # Fabric cutting guide: line fits the measured glue pocket, one body, bridges hold the island (requires OpenSCAD)
./scripts/test-glue-support.sh     # Glue support: clear of the glue on every flat, top under the pocket floor, lip fits the chamfer (requires OpenSCAD)
```

## CI/CD (GitHub Actions)

Push to `main` → generate STL files → build React website → deploy to GitHub Pages.

## Conventions

- OpenSCAD (nightly, Manifold backend) for CAD
- Node.js 22+ for website
- React, Three.js, TypeScript
