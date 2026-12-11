import { describe, expect, it } from 'vitest';
import fixture from '../fixtures/manifest.json';
import { SCHEMA_VERSION, TOOLS_GROUP_ID, type Manifest } from '../types/manifest';
import { DIRECTIONS, cellKey, type CellKey, type Unit } from './rack';
import { backFaceVent, entryName, resolveRack, type RackConfig, type ResolvedPart } from './resolve';

// Resolved against the manifest the build actually emits, not a hand-written stub — a
// stub would pass while the real naming scheme drifted underneath it.
const manifest = fixture as unknown as Manifest;

const rack = (...cells: Array<[number, number, Partial<Unit>?]>): Map<CellKey, Unit> =>
  new Map(
    cells.map(([q, r, over]) => [
      cellKey({ q, r }),
      { board: 'rock5b+', antennas: false, labelTop: '', labelBottom: '', ...over },
    ]),
  );

const config = (over: Partial<RackConfig> = {}): RackConfig => ({
  units: rack([0, 0]),
  ventPattern: 'triangles',
  frontCircle: true,
  feetStyle: 'triangle',
  dustSupport: 'none',
  boardMount: 'insert',
  ...over,
});

/** Asserts a single match: find-first would silently pick one of two engraved dust rows. */
const fileFor = (r: ReturnType<typeof resolveRack>, part: string) => {
  const found = r.parts.filter((p) => p.part === part);
  expect(found, `expected exactly one ${part}`).toHaveLength(1);
  return nameOf(found[0]);
};

const nameOf = (p: ResolvedPart): string =>
  p.source.kind === 'prebuilt' ? p.source.file : p.source.entry;

const dustRows = (r: ReturnType<typeof resolveRack>) => r.parts.filter((p) => p.part === 'dust');

describe('the fixture is a valid v7 manifest', () => {
  it('declares the schema version the resolver expects', () => {
    expect(manifest.schemaVersion).toBe(SCHEMA_VERSION);
    expect(manifest.schemaVersion).toBe(7);
  });

  it('carries machine-readable options on every part', () => {
    for (const p of manifest.parts) {
      expect(p.options, p.file).toBeDefined();
      expect(p.bytes, p.file).toBeGreaterThan(0);
      expect(p.triangles, p.file).toBeGreaterThan(0);
    }
  });
});

describe('tools', () => {
  const toolSlots: string[] = ['glue-support', 'mesh-guide', 'mesh-guide-test-strip'];

  it('are published once each', () => {
    expect(manifest.parts.filter((p) => toolSlots.includes(p.part)).map((p) => p.part).sort()).toEqual(
      toolSlots,
    );
  });

  // The cutting guide is printed once per workshop, not once per case: a rack's parts list,
  // zip and preview must never carry it.
  it('never land in a rack', () => {
    const r = resolveRack(
      manifest,
      config({ units: rack([0, 0], [0, 1], [1, 0]), feetStyle: 'x-pads' }),
    );
    expect(r.missing).toEqual([]);
    expect(r.parts.filter((p) => toolSlots.includes(p.part))).toEqual([]);
  });

  // The configurator's "Print the tools" link scrolls to the group by this id, and
  // hides itself when no group has it: a renamed group would make the link vanish silently.
  it('sit in the gallery group the configurator links to', () => {
    const group = manifest.groups.find((g) => g.id === TOOLS_GROUP_ID);
    expect(group?.parts.map((p) => p.part).sort()).toEqual(toolSlots);
  });
});

describe('resolving a single unit', () => {
  it('produces the six parts a lone unit needs, and no feet', () => {
    const r = resolveRack(manifest, config());
    expect(r.missing).toEqual([]);
    expect(r.unitCount).toBe(1);
    expect(r.totalParts).toBe(6);
    expect(r.parts.map((p) => p.part).sort()).toEqual([
      'back-bottom',
      'back-face',
      'back-top',
      'dust',
      'face',
      'fan',
    ]);
  });

  it('takes the un-suffixed filenames for the default configuration', () => {
    const r = resolveRack(manifest, config());
    expect(fileFor(r, 'face')).toBe('body-face.stl');
    expect(fileFor(r, 'dust')).toBe('body-dust.stl');
    // A lone unit has no neighbours, so both dovetail sets are empty -> the "none" variant.
    expect(fileFor(r, 'back-top')).toBe('body-back-top-none.stl');
    expect(fileFor(r, 'back-bottom')).toBe('body-back-bottom-rock5b+-none.stl');
  });

  it('switches the face file with the vent pattern and the front circle', () => {
    expect(fileFor(resolveRack(manifest, config({ ventPattern: 'voronoi' })), 'face')).toBe(
      'body-face-voronoi.stl',
    );
    expect(fileFor(resolveRack(manifest, config({ frontCircle: false })), 'face')).toBe(
      'body-face-nocircle.stl',
    );
    expect(
      fileFor(resolveRack(manifest, config({ ventPattern: 'grid', frontCircle: false })), 'face'),
    ).toBe('body-face-grid-nocircle.stl');
  });

  it('switches the dust filter with its fabric support', () => {
    expect(fileFor(resolveRack(manifest, config({ dustSupport: 'veins' })), 'dust')).toBe(
      'body-dust-veins.stl',
    );
    expect(fileFor(resolveRack(manifest, config({ dustSupport: 'voronoi' })), 'dust')).toBe(
      'body-dust-voronoi.stl',
    );
  });

  it('reports an unknown dust support as missing rather than shipping some other ring', () => {
    const r = resolveRack(manifest, config({ dustSupport: 'mesh' }));
    expect(dustRows(r)).toEqual([]);
    expect(r.missing).toEqual(['dust mesh']);
  });

  it('switches the back bottom with the board mount, keeping the dovetail code last', () => {
    // A lone unit has no neighbour, hence no grooves: the "-none" code.
    expect(fileFor(resolveRack(manifest, config()), 'back-bottom')).toBe('body-back-bottom-rock5b+-none.stl');
    expect(fileFor(resolveRack(manifest, config({ boardMount: 'pilot' })), 'back-bottom')).toBe(
      'body-back-bottom-rock5b+-pilot-none.stl',
    );
    const pair = resolveRack(
      manifest,
      config({ units: rack([0, 0], [1, 0, { board: 'rpi5_pironman' }]), boardMount: 'pilot' }),
    );
    const bottoms = pair.parts.filter((p) => p.part === 'back-bottom').map(nameOf);
    expect(bottoms.length).toBeGreaterThan(0);
    for (const f of bottoms) expect(f).toMatch(/^body-back-bottom-(rock5b\+|rpi5_pironman)-pilot(-[a-z-]+)?\.stl$/);
  });

  it('reports an unknown board mount as missing rather than shipping the insert part', () => {
    const r = resolveRack(manifest, config({ boardMount: 'glue' }));
    expect(r.parts.filter((p) => p.part === 'back-bottom')).toEqual([]);
    expect(r.missing).toEqual(['back-bottom rock5b+ mount=glue none']);
  });

  it('switches the back panel with the board and the antennas', () => {
    const pironman = resolveRack(manifest, config({ units: rack([0, 0, { board: 'rpi5_pironman' }]) }));
    expect(fileFor(pironman, 'back-bottom')).toContain('rpi5_pironman');

    const withAntennas = resolveRack(manifest, config({ units: rack([0, 0, { antennas: true }]) }));
    expect(fileFor(withAntennas, 'back-face')).toContain('-antennas');
  });
});

describe('the back face vent fallback', () => {
  it('passes a supported pattern straight through', () => {
    expect(backFaceVent(manifest, 'grid')).toBe('grid');
  });

  it('substitutes triangles for a pattern the 3mm back face cannot carry', () => {
    // gyroid is not in the build axis yet, but the fallback must already be honoured so
    // the day it ships, the back panel resolves instead of 404ing.
    expect(backFaceVent(manifest, 'gyroid')).toBe('triangles');
  });

  it('resolves the back face through the fallback, not the raw choice', () => {
    const r = resolveRack(manifest, config({ ventPattern: 'gyroid' }));
    expect(fileFor(r, 'back-face')).toBe('body-back-face-rock5b+-none.stl');
  });

  it('keeps a grille on the back when the face is open', () => {
    // The open face exists to clear the fan's intake; the back is downstream and is not
    // the noise source, so it stays triangles.
    expect(backFaceVent(manifest, 'open')).toBe('triangles');
    const r = resolveRack(manifest, config({ ventPattern: 'open' }));
    expect(fileFor(r, 'face')).toBe('body-face-open.stl');
    expect(fileFor(r, 'back-face')).toBe('body-back-face-rock5b+-none.stl');
  });
});

describe('resolving a rack', () => {
  it('derives paired dovetail files for a vertical stack', () => {
    const r = resolveRack(manifest, config({ units: rack([0, 0], [0, 1]) }));
    expect(r.missing).toEqual([]);
    expect(r.unitCount).toBe(2);
    // Lower unit presents a rail upward; upper unit receives it.
    const files = r.parts.map(nameOf);
    expect(files).toContain('body-back-top-t.stl');
    expect(files).toContain('body-back-bottom-rock5b+-b.stl');
    expect(files).toContain('body-back-face-rock5b+-b.stl');
  });

  it('gives Back Bottom and Back Face the same dovetail code, which is the print-pairing rule', () => {
    const r = resolveRack(manifest, config({ units: rack([0, 0], [0, 1], [1, 0]) }));
    const suffix = (f: string) => f.replace(/^body-back-(bottom|face)-rock5b\+/, '');
    const bottoms = r.parts.filter((p) => p.part === 'back-bottom').map((p) => suffix(nameOf(p)));
    const faces = r.parts.filter((p) => p.part === 'back-face').map((p) => suffix(nameOf(p)));
    expect(new Set(bottoms)).toEqual(new Set(faces));
  });

  it('aggregates identical parts instead of listing them per unit', () => {
    const r = resolveRack(manifest, config({ units: rack([0, 0], [0, 1], [0, 2]) }));
    const dust = r.parts.find((p) => p.part === 'dust');
    expect(dust?.quantity).toBe(3);
    // Three units, but only one dust row.
    expect(r.parts.filter((p) => p.part === 'dust')).toHaveLength(1);
  });

  it('adds feet only for the staggered column', () => {
    const r = resolveRack(manifest, config({ units: rack([0, 0], [0, 1], [1, 0]) }));
    const feet = r.parts.find((p) => p.part === 'feet');
    expect(feet?.quantity).toBe(1);
  });

  it('prints the feet style that was picked', () => {
    const staggered = rack([0, 0], [1, 0]);
    expect(fileFor(resolveRack(manifest, config({ units: staggered })), 'feet')).toBe('body-feet.stl');
    expect(
      fileFor(resolveRack(manifest, config({ units: staggered, feetStyle: 'trunk' })), 'feet'),
    ).toBe('body-feet-trunk.stl');
    expect(
      fileFor(resolveRack(manifest, config({ units: staggered, feetStyle: 'triangle-closed' })), 'feet'),
    ).toBe('body-feet-triangle-closed.stl');
    expect(
      fileFor(resolveRack(manifest, config({ units: staggered, feetStyle: 'x' })), 'feet'),
    ).toBe('body-feet-x.stl');
  });

  it('gives a half-cell foot the vent pattern the faces carry', () => {
    const staggered = rack([0, 0], [1, 0]);
    const foot = (ventPattern: string) =>
      fileFor(resolveRack(manifest, config({ units: staggered, feetStyle: 'half-cell', ventPattern })), 'feet');
    expect(foot('triangles')).toBe('body-feet-half-cell.stl');
    expect(foot('gyroid')).toBe('body-feet-half-cell-gyroid.stl');
  });

  it('tells the printer the pyramid needs supports, and no other foot does', () => {
    const units = rack([0, 0], [1, 0]);
    const note = (feetStyle: string) =>
      resolveRack(manifest, config({ units, feetStyle })).parts.find((p) => p.part === 'feet')?.note;
    expect(fileFor(resolveRack(manifest, config({ units, feetStyle: 'pyramid' })), 'feet')).toBe(
      'body-feet-pyramid.stl',
    );
    expect(note('pyramid')).toMatch(/supports/);
    expect(note('triangle')).not.toMatch(/supports/);
  });

  it('adds one set of TPU pads per padded foot, and none for other feet', () => {
    const units = rack([0, 0], [1, 0], [-1, 1]);
    const pads = (feetStyle: string) =>
      resolveRack(manifest, config({ units, feetStyle })).parts.find((p) => p.part === 'feet-pad');
    expect(pads('x-pads')?.quantity).toBe(2);
    expect(pads('x')).toBeUndefined();
    expect(resolveRack(manifest, config({ units, feetStyle: 'x-pads' })).missing).toEqual([]);
  });

  it('cuts the bottom groove into both halves a foot slides under', () => {
    const r = resolveRack(manifest, config({ units: rack([0, 0], [1, 0]) }));
    // (1,0) takes bottom-left from (0,0) and bottom from its foot: the "b-bl" pair.
    const files = r.parts.map(nameOf);
    expect(files).toContain('body-back-bottom-rock5b+-b-bl.stl');
    expect(files).toContain('body-back-face-rock5b+-b-bl.stl');
    expect(r.missing).toEqual([]);
  });

  it('resolves every part of a fully surrounded unit', () => {
    const r = resolveRack(
      manifest,
      config({ units: rack([0, 0], [0, 1], [1, 0], [-1, 1], [0, -1], [-1, 0], [1, -1]) }),
    );
    expect(r.missing).toEqual([]);
    expect(r.unitCount).toBe(7);
  });

  it('sums bytes across quantities so the download figure is honest', () => {
    const one = resolveRack(manifest, config());
    const three = resolveRack(manifest, config({ units: rack([0, 0], [0, 1], [0, 2]) }));
    expect(three.prebuiltBytes).toBeGreaterThan(one.prebuiltBytes);
    const dust = three.parts.find((p) => p.part === 'dust')!;
    expect(dust.quantity).toBe(3);
  });
});

describe('hardware', () => {
  it('scales the fastener counts with the number of units', () => {
    const one = resolveRack(manifest, config());
    const two = resolveRack(manifest, config({ units: rack([0, 0], [0, 1]) }));
    const fan = (r: ReturnType<typeof resolveRack>) =>
      r.hardware.find((h) => h.name.includes('Noctua NF-A9'))!.quantity;
    expect(fan(one)).toBe(1);
    expect(fan(two)).toBe(2);
  });

  it('does not list antenna hardware unless a unit has antennas', () => {
    const plain = resolveRack(manifest, config());
    expect(plain.hardware.some((h) => h.name.includes('SMA'))).toBe(false);

    const withAntennas = resolveRack(manifest, config({ units: rack([0, 0, { antennas: true }]) }));
    expect(withAntennas.hardware.find((h) => h.name.includes('SMA'))?.quantity).toBe(2);
  });

  it('counts the two stack screws and two back-panel screws a case actually has', () => {
    const r = resolveRack(manifest, config({ units: rack([0, 0], [0, 1]) }));
    const qty = (s: string) => r.hardware.find((h) => h.name.startsWith(s))?.quantity;
    expect(qty('M4×50')).toBe(4);
    expect(qty('M3×10')).toBe(4);
    expect(qty('Noctua fan screws')).toBe(8);
  });

  it('counts board-mount inserts per board, since the Pironman adapter adds three', () => {
    const inserts = (units: Map<CellKey, Unit>) =>
      resolveRack(manifest, config({ units })).hardware.find((h) => h.name.startsWith('M2.5'))
        ?.quantity;
    expect(inserts(rack([0, 0]))).toBe(4);
    expect(inserts(rack([0, 0, { board: 'rpi5_pironman' }]))).toBe(7);
    expect(inserts(rack([0, 0], [0, 1, { board: 'rpi5_pironman' }]))).toBe(11);
  });

  it('counts the board-mount hardware of the chosen mount only', () => {
    const names = (boardMount: string) =>
      resolveRack(manifest, config({ units: rack([0, 0], [0, 1, { board: 'rpi5_pironman' }]), boardMount }))
        .hardware.filter((h) => h.name.startsWith('M2.5'));
    expect(names('insert')).toEqual([
      { name: 'M2.5 heat-set insert + M2.5 screw — board mount', quantity: 11 },
    ]);
    // Same holes, same count: only what goes in them changes.
    expect(names('pilot')).toEqual([
      { name: 'M2.5 screw — board mount; the standoff threads into the pilot hole', quantity: 11 },
    ]);
  });

  it('never offers M3-16, which the CAD does not use', () => {
    const r = resolveRack(manifest, config());
    expect(r.hardware.some((h) => h.name.includes('M3×16'))).toBe(false);
    expect(r.hardware.some((h) => h.name.includes('M4×50'))).toBe(true);
  });
});

describe('every reachable configuration resolves', () => {
  // The build-time completeness check covers the manifest; this covers the resolver that
  // reads it. Between them, no combination the UI can express can 404.
  it('resolves all board x pattern x circle x antenna x dust combinations for a lone unit', () => {
    for (const board of manifest.axes.board.values) {
      for (const ventPattern of manifest.axes.ventPattern.values) {
        for (const frontCircle of manifest.axes.frontCircle.values) {
          for (const antennas of manifest.axes.antennas.values) {
            for (const dustSupport of manifest.axes.dustSupport.values) {
              const r = resolveRack(
                manifest,
                config({
                  units: rack([0, 0, { board, antennas }]),
                  ventPattern,
                  frontCircle,
                  dustSupport,
                }),
              );
              expect(
                r.missing,
                `${board}/${ventPattern}/${frontCircle}/${antennas}/${dustSupport}`,
              ).toEqual([]);
            }
          }
        }
      }
    }
  });

  it('resolves every dovetail subset a neighbour can produce, in every feet style', () => {
    // Half of these pairs stagger, so each one also resolves a foot.
    for (const feetStyle of manifest.axes.feetStyle.values) {
      for (const d of DIRECTIONS) {
        const r = resolveRack(manifest, config({ units: rack([0, 0], [d.dq, d.dr]), feetStyle }));
        expect(r.missing, `neighbour ${d.face}, ${feetStyle} feet`).toEqual([]);
      }
    }
  });
});

describe('engraving', () => {
  // The published body-dust.stl carries no label, because a label is per-unit. Anything
  // else has to be cut in the browser, and these tests pin exactly where that line falls.

  it('keeps an unlabelled dust filter on the published file', () => {
    const r = resolveRack(manifest, config());
    const dust = dustRows(r)[0];
    expect(dust.source.kind).toBe('prebuilt');
    expect(fileFor(r, 'dust')).toBe('body-dust.stl');
    expect(r.engravedCount).toBe(0);
  });

  it('treats a whitespace-only label as no label', () => {
    // OpenSCAD does not: it engraves three spaces, producing a mesh that differs from the
    // blank filter while looking identical. That would silently make this a generated part.
    const r = resolveRack(manifest, config({ units: rack([0, 0, { labelTop: '   ' }]) }));
    expect(dustRows(r)[0].source.kind).toBe('prebuilt');
    expect(r.engravedCount).toBe(0);
  });

  it('sends a labelled unit to an engraved source instead of a published file', () => {
    const r = resolveRack(manifest, config({ units: rack([0, 0, { labelTop: 'NODE 01' }]) }));
    const dust = dustRows(r)[0];
    expect(dust.source).toMatchObject({
      kind: 'engraved',
      labelTop: 'NODE 01',
      labelBottom: '',
    });
    expect(r.engravedCount).toBe(1);
  });

  it('gives two units with different labels two rows', () => {
    const r = resolveRack(
      manifest,
      config({ units: rack([0, 0, { labelTop: 'ALPHA' }], [0, 1, { labelTop: 'BETA' }]) }),
    );
    const dust = dustRows(r);
    expect(dust).toHaveLength(2);
    expect(dust.every((d) => d.quantity === 1)).toBe(true);
    expect(new Set(dust.map(nameOf)).size).toBe(2);
  });

  it('still collapses two units that share a label into one row', () => {
    const r = resolveRack(
      manifest,
      config({ units: rack([0, 0, { labelTop: 'SAME' }], [0, 1, { labelTop: 'SAME' }]) }),
    );
    const dust = dustRows(r);
    expect(dust).toHaveLength(1);
    expect(dust[0].quantity).toBe(2);
  });

  it('strips a label that would inject OpenSCAD code', () => {
    // The label is spliced into -D dust_label_top="...". A quote closes it and the rest
    // executes -- and an injected assert exits 0 with a valid STL, so nothing downstream
    // would notice. Verified against real OpenSCAD in scripts/test-dust-label.sh.
    const r = resolveRack(
      manifest,
      config({ units: rack([0, 0, { labelTop: 'X"; assert(false); z="' }]) }),
    );
    const source = dustRows(r)[0].source;
    expect(source.kind).toBe('engraved');
    if (source.kind !== 'engraved') return;
    expect(source.labelTop).not.toContain('"');
    // The statement separators go too, so what survives cannot even be a statement.
    expect(source.labelTop).toBe('X assert(false) z');
  });

  it('strips a label the shared link could not encode', () => {
    // btoa throws outside Latin1, which would break the copy-link button rather than the label.
    const r = resolveRack(manifest, config({ units: rack([0, 0, { labelTop: 'ラック' }]) }));
    expect(dustRows(r)[0].source.kind).toBe('prebuilt');
  });

  it('never gives two different labels the same file name', () => {
    // JSZip silently OVERWRITES a colliding entry, so a collision ships one filter twice
    // and the other never. Two labels that slug identically are the case that matters.
    const r = resolveRack(
      manifest,
      config({ units: rack([0, 0, { labelTop: 'NODE 01' }], [0, 1, { labelTop: 'NODE-01' }]) }),
    );
    const names = dustRows(r).map(nameOf);
    expect(names).toHaveLength(2);
    expect(new Set(names).size).toBe(2);
  });

  it('builds a file name from the unit letters, which partition the rack', () => {
    expect(entryName('NODE 01', '', ['A'])).toBe('body-dust-node-01-A.stl');
    expect(entryName('NODE 01', 'RACK', ['B', 'D'])).toBe('body-dust-node-01-rack-BD.stl');
    // A label with no ASCII contributes no slug, and the letters alone carry uniqueness.
    expect(entryName('', '', ['C'])).toBe('body-dust-C.stl');
  });

  it('leaves an engraved part out of prebuiltBytes, because its size does not exist yet', () => {
    const plain = resolveRack(manifest, config());
    const labelled = resolveRack(
      manifest,
      config({ units: rack([0, 0, { labelTop: 'NODE 01' }]) }),
    );
    const dustBytes = manifest.parts.find((p) => p.part === 'dust')!.bytes;
    expect(labelled.prebuiltBytes).toBe(plain.prebuiltBytes - dustBytes);
    expect(labelled.engravedCount).toBe(1);
    // The part count is unchanged: it still has to be printed, it just has to be cut first.
    expect(labelled.totalParts).toBe(plain.totalParts);
  });

  it('hands the worker the blank facet count, so a blank result can be detected', () => {
    const r = resolveRack(manifest, config({ units: rack([0, 0, { labelTop: 'NODE 01' }]) }));
    const source = dustRows(r)[0].source;
    if (source.kind !== 'engraved') throw new Error('expected an engraved dust filter');
    expect(source.blankTriangles).toBe(manifest.parts.find((p) => p.part === 'dust')!.triangles);
  });

  it('engraves the ring that was picked, and counts its facets, not the plain ring\'s', () => {
    // The worker renders the support it is handed, and refuses a result no richer than
    // blankTriangles -- so a ribbed ring checked against the plain ring's 96 facets would
    // pass even if the label never cut.
    const r = resolveRack(
      manifest,
      config({ units: rack([0, 0, { labelTop: 'NODE 01' }]), dustSupport: 'veins' }),
    );
    const source = dustRows(r)[0].source;
    if (source.kind !== 'engraved') throw new Error('expected an engraved dust filter');
    expect(source.dustSupport).toBe('veins');
    expect(source.blankTriangles).toBe(
      manifest.parts.find((p) => p.part === 'dust' && p.options.dustSupport === 'veins')!.triangles,
    );
    expect(source.entry).toBe('body-dust-veins-node-01-A.stl');
  });

  it('keeps the plain ring\'s engraved file name unchanged', () => {
    const r = resolveRack(manifest, config({ units: rack([0, 0, { labelTop: 'NODE 01' }]) }));
    const source = dustRows(r)[0].source;
    if (source.kind !== 'engraved') throw new Error('expected an engraved dust filter');
    expect(source.dustSupport).toBe('none');
    expect(source.entry).toBe('body-dust-node-01-A.stl');
  });

  it('does not disturb any other part', () => {
    const r = resolveRack(manifest, config({ units: rack([0, 0, { labelTop: 'NODE 01' }]) }));
    expect(r.missing).toEqual([]);
    expect(r.parts.filter((p) => p.part !== 'dust').every((p) => p.source.kind === 'prebuilt')).toBe(
      true,
    );
  });
});
