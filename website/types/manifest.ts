/**
 * Manifest v2 — the only interface between the CI build and the configurator.
 *
 * The configurator builds its controls from `axes` and resolves parts by comparing
 * `parts[].options`. It never parses a filename and never hardcodes an enum, so a
 * pattern that stops being built simply stops being offered, and one that starts
 * being built appears with no frontend change.
 *
 * Emitted by scripts/generate-stl.sh; the cross-product is checked by
 * scripts/test-manifest.sh, which fails the build if any reachable combination
 * does not resolve to exactly one part.
 */

// v3 added the required `labelLimit`. Required rather than optional on purpose: an absent
// limit would let the configurator ship an unbounded label input, and an overlong label is
// the one failure mode that renders exit-0 with its glyphs quietly chipped off.
// v4 added the required `axes.feetStyle`, which parts[].options.feetStyle resolves against.
// v5 added `hardware[].perBoard`: a page ignoring it would total the board mount as zero.
// v6 added the required `axes.dustSupport`, which the dust slot resolves against: a page
// ignoring it would take the first dust part it found and could ship the wrong ring.
// v7 added the required `axes.boardMount`, which back-bottom resolves against, and
// `hardware[].boardMount`: a page ignoring them would ship whichever back-bottom it found
// first and count both the inserts and the bare screws.
export const SCHEMA_VERSION = 7;

export type Board = string;
export type VentPattern = string;

/** The three faces a case presents upward. Rails (male) are unioned onto Back Top. */
export type MaleFace = 'top' | 'top-right' | 'top-left';
/** The three it presents downward. Grooves (female) are cut into Back Bottom AND Back Face. */
export type FemaleFace = 'bottom' | 'bottom-left' | 'bottom-right';
export type Face = MaleFace | FemaleFace;

/** The seven printed parts of one case. */
export type PartSlot =
  | 'dust' | 'face' | 'fan' | 'feet' | 'feet-pad'
  | 'back-top' | 'back-bottom' | 'back-face';

/**
 * Printed tools, not case parts: the fabric cutting guide and the pen test strip it is
 * sized with (cad/mesh-guide.scad), and the grid that holds the fabric flat while it is
 * glued (cad/glue-support.scad). Gallery only. The resolver asks for case slots by
 * name, so a tool can never land in a unit's parts list, its zip or its preview; adding
 * them needed no schema bump, because a page that predates them shows them in the
 * gallery and resolves exactly as before.
 */
export type ToolSlot = 'mesh-guide' | 'mesh-guide-test-strip' | 'glue-support';

/** The gallery group generate-stl.sh files the tools under. */
export const TOOLS_GROUP_ID = 'tools';

export interface PartOptions {
  board?: Board;
  ventPattern?: VentPattern;
  frontCircle?: boolean;
  antennas?: boolean;
  dovetails?: Face[];
  feetStyle?: string;
  dustSupport?: string;
  boardMount?: string;
}

export interface Part {
  id: string;
  /** Stable slot this part fills. The resolver keys off this, not off `id` or `file`. */
  part: PartSlot | ToolSlot;
  name: string;
  file: string;
  options: PartOptions;
  bytes: number;
  triangles: number;
  /** Human label, for the gallery only. Never parsed. */
  variant?: string;
  excludeFromDownloadAll?: boolean;
}

/** A part that fills a case slot: what the resolver returns. */
export type CasePart = Part & { part: PartSlot };

export interface Axes {
  board: { values: Board[]; labels: Record<string, string> };
  ventPattern: {
    values: VentPattern[];
    default: VentPattern;
    /**
     * Patterns the 3mm back face cannot carry, and what it uses instead. The back panel
     * follows the face's pattern except where this says otherwise — the client must apply
     * it rather than reimplement the rule.
     */
    backFaceFallback: Record<string, VentPattern>;
  };
  frontCircle: { values: boolean[]; default?: boolean };
  antennas: { values: boolean[]; default?: boolean };
  /** Looks only: every style drops the same half case and slides on the same rail. */
  feetStyle: { values: string[]; default: string; labels: Record<string, string> };
  /** What holds the filter fabric flat across the dust ring's window. Dust slot only. */
  dustSupport: { values: string[]; default: string; labels: Record<string, string> };
  /** What the board screws hold in: a heat-set insert or a pilot hole. Back Bottom only. */
  boardMount: { values: string[]; default: string; labels: Record<string, string> };
  faces: { male: MaleFace[]; female: FemaleFace[]; mates: Record<Face, Face> };
}

/**
 * The part of the layout that moves with the face panel's depth.
 *
 * face_depth is derived from the SELECTED pattern's panel thickness, so the gyroid's 11mm
 * panel gives a 164.3mm case where the flat patterns give a 155.3mm one, and everything
 * behind the face shifts with it.
 */
export interface VentPatternLayout {
  caseDepth: number;
  /** Section placement along Y, from cad/body.scad at bodyAssembly_space = 0. */
  partOffsetY: Record<PartSlot, number>;
}

export interface Layout {
  units: string;
  hex: { pointToPoint: number; flatToFlat: number; orientation: string };
  gridPitch: { column: number; row: number; columnStagger: number };
  /**
   * Keyed by vent pattern. There is deliberately no top-level caseDepth/partOffsetY
   * fallback: a default is precisely what would go unnoticed while being wrong for the
   * one pattern that differs. Read `byVentPattern[config.ventPattern]`.
   */
  byVentPattern: Record<VentPattern, VentPatternLayout>;
  feet: { drop: number; rule: string };
}

/**
 * The bound on an engraved label, derived by the CAD and harvested at build time.
 *
 * Never re-derived in TypeScript: the derivation needs sectionDust()'s inner-wall literal,
 * and a second copy of that number is exactly the drift cad/layout-export.scad exists to
 * prevent. dustLabelCutter() echoes it, scripts/generate-stl.sh reads the echo, and the
 * build fails if it is missing.
 */
export interface LabelLimit {
  /** Usable flat of the hexagon band, in mm. A label wider than this loses its outer glyphs. */
  safeWidthMm: number;
  /** The CAD's dust_label_size. The browser needs it to reproduce OpenSCAD's text metrics. */
  sizeMm: number;
  /** Fontconfig pattern the CAD engraves with; public/fonts carries the matching TTF. */
  font: string;
}

export interface Fastener {
  id: string;
  name: string;
  perUnit: number;
  perAntennaUnit?: number;
  /** Per unit of that board, on top of perUnit. Counted by cad/hardware-export.scad. */
  perBoard?: Record<string, number>;
  /** Counted only when the rack's board mount is this one. Absent: counted for every mount. */
  boardMount?: string;
}

export interface PartGroup {
  id: string;
  name: string;
  description: string;
  parts: Part[];
}

export interface Manifest {
  schemaVersion: number;
  generated: string;
  commit: string;
  axes: Axes;
  layout: Layout;
  labelLimit: LabelLimit;
  hardware: Fastener[];
  parts: Part[];
  /** Retained so the full gallery keeps working alongside the configurator. */
  groups: PartGroup[];
}
