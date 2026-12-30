// Materials, objects, recipes and blocks.
const canvas = app => app.locator('canvas').first();
const input = label => app => app.locator(`input[name="${label}"], input[aria-label="${label}"]`).first();
const inDialog = label => app => app.getByLabel(label, {exact: true}).last();
const option = (s, text) => s.click(app => app.getByRole('option').filter({hasText: text}).first());
/** Waits for the picture. The film shows the first second of it. */
const settle = async (s, seconds = .8) => {
  const busy = () => s.frame.evaluate(() => /Drawing |Planning water|Partial coverage|so far|Updating…|Refining…|Loading terrain|\/ 1,024 chunks/.test(document.body.innerText));
  await s.wait(.3);
  for (let i = 0; i < 4 && await busy(); i++) await s.wait(.2);
  if (await busy()) await s.cut(async () => { for (let i = 0; i < 200 && await busy(); i++) await s.wait(.2); });
  await s.quiet();
  await s.wait(seconds);
};
/** Where an entry of the list on the left is. */
const row = async (s, name) => {
  for (let i = 0; i < 80; i++, await s.wait(.1)) {
    for (const item of await s.app.getByRole('button', {name, exact: true}).all()) {
      const box = await s.box(item).catch(() => undefined);
      if (!box || box.width < 2 || box.x > 200) continue;
      await item.scrollIntoViewIfNeeded().catch(() => {});
      return s.box(item);
    }
  }
  throw new Error(`The list has no ${name}`);
};
/** Shows the kinds of the pack, or the entries of one. */
const list = async (s, kind) => {
  await s.click('Pack', {after: .3});
  while (await s.has('Back to Pack')) await s.click('Back to Pack', {after: .3});
  if (kind) await s.click(await row(s, kind), {after: .3});
};
/** Searches for an entry that is too far down in the list. */
const seek = async (s, entry) => {
  await s.quiet();
  await s.wait(.4);
  if (!await s.app.getByRole('button', {name: 'Open ' + entry, exact: true}).count()) await s.app.locator('input[placeholder^="Search "]').first().fill(entry);
};
/** Opens an entry of the pack on one of its tabs, or its editor on one of the editor's tabs. */
const open = async (s, kind, entry, tab, page = 'Design') => {
  await list(s, kind);
  if (entry) {
    await seek(s, entry);
    await s.click(await row(s, 'Open ' + entry), {after: .3});
  }
  await s.quiet();
  await alone(s, entry);
  await s.click(page, {after: .3});
  if (tab) await s.click(tab, {after: .3});
  await settle(s, .5);
};
/** Closes the other open entries, so that the row of tabs goes away. */
const alone = async (s, entry) => {
  for (;;) {
    const tabs = await s.app.getByRole('button', {name: /^Close [A-Z][a-z]+ ./}).all();
    if (tabs.length < 2) break;
    const names = await Promise.all(tabs.map(tab => tab.getAttribute('aria-label')));
    await tabs[Math.max(0, names.findIndex(name => !entry || !name.endsWith(' ' + entry)))].click();
    await s.wait(.3);
  }
};
const view = async (s, name) => {
  await s.click('Views', {after: .3});
  await s.click(await row(s, name), {after: .3});
  await settle(s);
};
/** The space that several things take up together. */
const around = async (s, ...targets) => {
  const boxes = [];
  for (const target of targets) boxes.push(await s.area(target));
  const x = Math.min(...boxes.map(box => box.x)), y = Math.min(...boxes.map(box => box.y));
  return {x, y, width: Math.max(...boxes.map(box => box.x + box.width)) - x, height: Math.max(...boxes.map(box => box.y + box.height)) - y};
};
/** Saves the open model from the Download menu of its picture. */
const download = async (s, kind) => {
  await (await s.find('Download')).click();
  const saved = s.page.waitForEvent('download');
  await (await s.find(app => app.getByRole('menuitem', {name: kind, exact: true}))).click();
  return saved;
};
const {inflateRawSync} = require('node:zlib');
const fs = require('node:fs'), {tmpdir} = require('node:os'), {join} = require('node:path');

const crc = data => {
  let sum = -1;
  for (const byte of data) {
    sum ^= byte;
    for (let i = 0; i < 8; i++) sum = sum >>> 1 ^ (sum & 1 ? 0xedb88320 : 0);
  }
  return ~sum >>> 0;
};
const unzip = zip => {
  const files = {}, end = zip.lastIndexOf(Buffer.from('PK\x05\x06', 'latin1'));
  for (let i = 0, at = zip.readUInt32LE(end + 16); i < zip.readUInt16LE(end + 10); i++) {
    const size = zip.readUInt32LE(at + 20), nameSize = zip.readUInt16LE(at + 28), head = zip.readUInt32LE(at + 42);
    const start = head + 30 + zip.readUInt16LE(head + 26) + zip.readUInt16LE(head + 28), data = zip.subarray(start, start + size);
    const file = zip.toString('utf8', at + 46, at + 46 + nameSize);
    if (!file.endsWith('/')) files[file] = zip.readUInt16LE(at + 10) === 8 ? inflateRawSync(data) : Buffer.from(data);
    at += 46 + nameSize + zip.readUInt16LE(at + 30) + zip.readUInt16LE(at + 32);
  }
  return files;
};
const zipOf = files => {
  const local = [], central = [];
  let at = 0;
  for (const [file, data] of Object.entries(files)) {
    const path = Buffer.from(file), head = Buffer.alloc(30), entry = Buffer.alloc(46), sum = crc(data);
    head.writeUInt32LE(0x04034b50, 0); head.writeUInt16LE(20, 4); head.writeUInt16LE(0x21, 12);
    head.writeUInt32LE(sum, 14); head.writeUInt32LE(data.length, 18); head.writeUInt32LE(data.length, 22); head.writeUInt16LE(path.length, 26);
    entry.writeUInt32LE(0x02014b50, 0); entry.writeUInt16LE(20, 4); entry.writeUInt16LE(20, 6); entry.writeUInt16LE(0x21, 14);
    entry.writeUInt32LE(sum, 16); entry.writeUInt32LE(data.length, 20); entry.writeUInt32LE(data.length, 24); entry.writeUInt16LE(path.length, 28); entry.writeUInt32LE(at, 42);
    local.push(head, path, data); central.push(entry, path);
    at += head.length + path.length + data.length;
  }
  const list = Buffer.concat(central), end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(central.length / 2, 8); end.writeUInt16LE(central.length / 2, 10);
  end.writeUInt32LE(list.length, 12); end.writeUInt32LE(at, 16);
  return Buffer.concat([...local, list, end]);
};
/** An oak whose crown is so wide that no log is near its edge. */
const wideOak = (size = 23) => {
  const blocks = [], height = 14, half = size >> 1, noise = (x, y, z) => (crc(Buffer.from([x, y, z])) & 255) / 255;
  for (let y = 0; y < 11; y++) blocks.push([half, y, half, 'oak_log[axis=y]']);
  for (let x = 0; x < size; x++) for (let y = 7; y < height; y++) for (let z = 0; z < size; z++) {
    const far = Math.hypot(x - half, z - half) / (half - .4) + noise(x, y, z) * .12, up = (y - 8) / 5;
    if (far * far + up * up < 1 && !(x === half && z === half && y < 11)) blocks.push([x, y, z, 'oak_leaves[distance=7,persistent=true]']);
  }
  const parts = [], names = [...new Set(blocks.map(block => block[3]))];
  const int = n => { const b = Buffer.alloc(4); b.writeInt32BE(n); parts.push(b); };
  const short = n => { const b = Buffer.alloc(2); b.writeInt16BE(n); parts.push(b); };
  const text = words => { short(words.length); parts.push(Buffer.from(words, 'latin1')); };
  int(size); int(height); int(size);
  text('Iris V2 IOB;');
  short(names.length);
  names.forEach(name => text('minecraft:' + name));
  int(blocks.length);
  for (const [x, y, z, name] of blocks) { short(x - half); short(y - (height >> 1)); short(z - half); short(names.indexOf(name)); }
  int(0);
  return Buffer.concat(parts);
};
/** Models of the library as files of a pack, by the folders and names they have there. */
const library = (...paths) => {
  const data = require('node:zlib').gunzipSync(fs.readFileSync(join(__dirname, '../../../app/lib/assets/landscapes.gz'))), start = 4 + data.readUInt32LE(0), found = {};
  let at = start;
  for (const [name, size] of JSON.parse(data.subarray(4, start))) {
    const file = name.replace(/^overworld\//, '');
    if (file.endsWith('.iob') && paths.some(path => file.startsWith('objects/' + path))) found[file] = Buffer.from(data.subarray(at, at + size));
    at += size;
  }
  return found;
};
/** Opens a project of a template with some of its files changed, off camera. Edits are JSON values, functions of the old JSON or null. */
const prepare = async (s, template, edits) => {
  await s.create(template, 'Amber Hills');
  await (await s.find('Export dimension')).click();
  const button = await s.find('Save ZIP');
  const [saved] = await Promise.all([s.page.waitForEvent('download'), button.click()]);
  const folder = fs.mkdtempSync(join(tmpdir(), 'pack-')), path = join(folder, 'amber-hills.zip');
  await saved.saveAs(path);
  const files = unzip(fs.readFileSync(path)), root = Object.keys(files).find(file => file.includes('dimensions/')).split('dimensions/')[0];
  for (const [file, edit] of Object.entries(edits)) {
    if (edit === null) delete files[root + file];
    else if (Buffer.isBuffer(edit)) files[root + file] = edit;
    else {
      const old = files[root + file] && JSON.parse(files[root + file]);
      files[root + file] = Buffer.from(JSON.stringify(typeof edit === 'function' ? edit(old) ?? old : edit, null, 2));
    }
  }
  fs.writeFileSync(path, zipOf(files));
  await s.load(path);
  fs.rmSync(folder, {recursive: true, force: true});
};
// Recipes that show one setting at several values, side by side.
const mat = (role, block, more) => ({role, block: 'minecraft:' + block, ...more});
const mix = (role, blocks, style, zoom, more) => ({role, palette: {style: {style}, zoom, palette: blocks.map(block => ({block: 'minecraft:' + block}))}, ...more});
/** Places parts from left to right as the preview shows them. */
const inRow = (gap, ...parts) => parts.map((part, i) => {
  const d = Math.round((i - (parts.length - 1) / 2) * gap), at = part.offset ?? {};
  return {...part, offset: {...at, x: d + (at.x ?? 0), z: -d + (at.z ?? 0)}};
});
const each = (gap, values, make) => inRow(gap, ...values.map(make));
const wood = [mat('wood', 'oak_log')], bare = [mat('wood', 'oak_wood')], rock = [mix('rock', ['stone', 'andesite'], 'SIMPLEX', 5)];
const tree = [mat('wood', 'oak_wood'), mat('leaves', 'azalea_leaves')];
const brick = [mat('wall', 'stone_bricks'), mat('trim', 'polished_andesite'), mat('window', 'iron_bars'), mat('floor', 'spruce_planks'), mat('roof', 'dark_oak_planks'), mat('gable', 'white_terracotta'), mat('fence', 'oak_planks')];
const house = [mat('wall', 'white_terracotta'), mat('foundation', 'cobblestone'), mat('frame', 'oak_log'), mat('trim', 'oak_planks'), mat('floor', 'oak_planks'), mat('roof', 'dark_oak_planks'), mat('door', 'spruce_planks'), mat('shutter', 'spruce_planks')];
const make = (materials, parts, more) => ({variants: 1, seed: 1337, materials, parts, ...more});
// The direction that is to the right in the preview.
const right = 135, near = 45;
const stems = (gap, list, base = {}, materials = wood, more = {}) => make(materials, each(gap, list, value => ({...more, stem: {length: 12, facing: right, ...base, ...value}})));
const blobs = (gap, list, base = {}, materials = rock) => make(materials, each(gap, list, value => ({blob: {radius: 4, ...base, ...value}})));
const plain = [mat('rock', 'clay')];
const fields = (gap, list, base = {}, materials = plain) => make(materials, each(gap, list, value => ({field: {radius: 6, height: 10, facing: right, erosion: .2, ...base, ...value}})));
const boughs = (gap, list, base = {}) => make(bare, each(gap, list, value => ({stem: {length: 14, radius: .5, lean: 0}, children: [{branches: {count: 8, azimuth: 'GOLDEN', along: {from: .3, to: 1}, pitch: 15, part: {stem: {length: 4}}, ...base, ...value}}]})));
const peg = {role: 'peg', stem: {length: 3, radius: .5, lean: 0}};
const groups = (gap, list, base = {}) => make([mat('plate', 'smooth_stone'), mat('peg', 'orange_terracotta')], each(gap, list, value => ({box: {width: 15, height: 1, depth: 15}, children: [{cluster: {count: 9, radius: 5, facing: 0, part: peg, ...base, ...value}}]})));
const clump = {role: 'leaves', mode: 'FILL', blob: {radius: 1.7, height: 1.3}};
const crowns = (gap, list, base = {}, leafy = false) => make(tree, each(gap, list, value => ({colony: {radius: 6, height: 9, trunk: 4, trunkRadius: .7, facing: right, ...base, ...value, ...(leafy ? {part: clump} : {})}})));
const skin = [mix('skin', ['stone', 'andesite'], 'SIMPLEX', .2), mat('joint', 'cobblestone'), mat('nail', 'cobbled_deepslate'), mat('sinew', 'tuff'), mat('water', 'water'), mat('fall', 'water[level=8]')];
const hands = (gap, list, base = {}) => make(skin, each(gap, list, value => ({role: 'skin', hand: {size: 22, side: 'RIGHT', facing: near, gnarl: .15, arm: {length: .8}, jointRole: 'joint', nailRole: 'nail', sinewRole: 'sinew', ...base, ...value}})));
const poses = (gap, names, size = 22) => hands(gap, names.map(([pose, facing = near]) => ({pose, facing})), {size});
const boxes = (gap, list, base = {}) => make(brick, each(gap, list, value => ({box: {width: 7, height: 6, depth: 7, ...base, ...value}})));
const walls = (gap, list, base = {}) => make(brick, each(gap, list, value => ({wall: {length: 11, height: 6, ...base, ...value}})));
const roofs = (gap, list, base = {}, box = {}) => make(brick, each(gap, list, value => ({box: {width: 9, height: 3, depth: 9, round: value.round ?? false, ...box}, children: [{role: 'roof', roof: {...base, ...value}}]})));
const homes = (gap, list, base = {}, more) => make(house, each(gap, list, value => ({building: {width: 11, depth: 11, frames: ['CORNERS'], windows: [{width: 1, height: 2}], doors: [{porch: 'NONE'}], ...base, ...value}})), more);
const moss = [mix('rock', ['stone', 'andesite'], 'STATIC', 1)];
const dressed = spots => make(spots.map(role => mat(role, 'smooth_stone')), each(12, spots, role => ({role, stem: {length: 14, lean: 0}, children: [.3, .85].map(at => ({at, blob: {radius: 3.4, height: .4, depth: .4}}))})), {decorations: spots.map(at => ({block: 'minecraft:gold_block', on: [at], at, chance: 1}))});
const gallery = {
  'stem-helix': stems(11, [{helixRadius: 2.5, helixTurns: 1}, {helixRadius: 2.5, helixTurns: 3}, {helixRadius: [[0, 4], [1, 0]], helixTurns: 3}], {length: 36, lean: 0, radius: .8}, bare, {joined: true}),
  'blob-shell': make([mat('cap', 'red_mushroom_block')], inRow(17, ...[{}, {shell: 1}, {shell: 3}, {shell: 1, open: true}].map(value => ({blob: {radius: 6, height: 9, depth: 0, profile: [[0, 1], [.7, 1], [1, .8]], ...value}, children: [{mode: 'CARVE', at: 0, offset: {x: 6, y: -1, z: 6}, box: {width: 12, height: 20, depth: 12}}]})))),
  'part-mode': make([mat('rock', 'smooth_stone'), mat('second', 'orange_terracotta')], [...each(16, [0, 1, 2], () => ({box: {width: 9, height: 7, depth: 9}})), ...each(16, ['ADD', 'FILL', 'CARVE'], mode => ({role: 'second', mode, offset: {x: 4, y: 3, z: 4}, blob: {radius: 4, depth: 3}})), ...each(16, [0, 1, 2], () => ({mode: 'CARVE', offset: {y: 4}, box: {width: 19, height: 9, depth: 19}}))]),
  'wall-openings': walls(12, [{openings: [{count: 1, width: 3, height: 4, sill: 0, shape: 'ARCHED'}]}, {openings: [{count: 3, width: 1, height: 2, sill: 2}]}, {openings: [{count: 2, width: 3, height: 3, sill: 2}]}]),
  'building-jetty': homes(13, [{jetty: 0}, {jetty: 1}], {storeys: 3, roofs: [{shape: 'GABLE', ridge: 'SIDEWAYS'}]}),
  'decoration-spots': dressed(['ABOVE', 'BELOW', 'SIDE']),
  'decoration-spots-2': dressed(['TOP', 'BOTTOM', 'TIPS']),
  'decoration-ground': make([mat('rock', 'stone')], [{field: {radius: 4, height: 5, erosion: .2}}], {decorations: [{block: 'minecraft:gold_block', at: 'GROUND', radius: 4, chance: .35}]}),
  // Stem
  'stem-length': stems(6, [{length: 4}, {length: 8}, {length: 14}], {lean: 0}),
  'stem-radius': stems(8, [{radius: .5}, {radius: 1}, {radius: 2.5}], {lean: 0}),
  'stem-taper': stems(9, [{}, {taper: [[0, 1], [1, 0]]}, {taper: [[0, 1.7], [.25, 1], [1, .5]]}], {length: 16, radius: 2, lean: 0}),
  'stem-section': stems(8, ['ROUND', 'SQUARE', 'DIAMOND', 'HEX'].map(section => ({section})), {length: 6, radius: 2.6, lean: 0}, [mat('stone', 'smooth_stone')]),
  'stem-pitch': stems(10, [{pitch: 90}, {pitch: 45}, {pitch: 0}], {length: 10, azimuth: right}, wood, {joined: true}),
  'stem-lean': stems(8, [{lean: 0}, {lean: 25}, {lean: 60}], {length: 14}, wood, {joined: true}),
  'stem-bend': stems(11, [{bend: 0}, {bend: 90}, {bend: 180}], {length: 18}, wood, {joined: true}),
  'stem-droop': stems(13, [{droop: 0}, {droop: .2}, {droop: .5}], {length: 12, pitch: 35, azimuth: right}, wood, {joined: true}),
  'stem-sway': stems(9, [{sway: 0}, {sway: 2}, {sway: 5}], {length: 18, lean: 0, facing: near}, wood, {joined: true}),
  'stem-wave': stems(9, [{wave: 0}, {wave: 2, wavePeriods: 1}, {wave: 2, wavePeriods: 3}], {length: 20, lean: 0, facing: near}, wood, {joined: true}),
  'stem-roughness': stems(10, [{roughness: 0}, {roughness: .5}, {roughness: 1}], {length: 14, radius: 3, lean: 0}, rock),
  'stem-jitter': stems(10, [{jitter: 0}, {jitter: .3}, {jitter: .8}], {length: 14, radius: 3, lean: 0}, rock),
  // Blob
  'blob-radius': blobs(11, [{radius: 2}, {radius: 4}, {radius: 6}]),
  'blob-height': blobs(11, [{height: 1.5}, {}, {height: 7}], {depth: 1}),
  'blob-depth': blobs(11, [{depth: 0}, {depth: 2}, {}]),
  'blob-stretch': blobs(13, [{}, {stretchX: .3}, {stretchZ: .3}, {stretchX: 1.6, stretchZ: 1.6}]),
  'blob-profile': blobs(11, [{}, {profile: [[0, 1], [1, 0]]}, {profile: [[0, 1], [1, 1]]}, {profile: [[0, .3], [.7, 1], [1, .6]]}], {height: 5, depth: 4}),
  'blob-section': blobs(11, ['ROUND', 'SQUARE', 'DIAMOND', 'HEX'].map(section => ({section})), {profile: [[0, 1], [1, 1]], height: 3, depth: 2}, [mat('stone', 'smooth_stone')]),
  'blob-roughness': blobs(17, [{roughness: 0}, {roughness: .5}, {roughness: 1}], {radius: 7}),
  // Branches
  'branches-count': boughs(11, [{count: 4}, {count: 8}, {count: 18}]),
  'branches-along': boughs(11, [{along: {from: 0, to: 1}}, {along: {from: .6, to: 1}}, {along: {from: 1, to: 1}}]),
  'branches-azimuth': boughs(12, ['RANDOM', 'GOLDEN', 'ALTERNATE'].map(azimuth => ({azimuth})), {count: 8}),
  'branches-azimuth-2': boughs(12, ['WHORL', 'EVEN', 'FAN'].map(azimuth => ({azimuth})), {count: 8, along: {from: .8, to: 1}}),
  'branches-pitch': boughs(11, [{pitch: -35}, {pitch: 0}, {pitch: 50}]),
  'branches-depth': boughs(15, [{depth: 1}, {depth: 2}, {depth: 3}], {count: 5, part: {stem: {length: 5}}}),
  'branches-curve': boughs(13, [{part: {stem: {length: 4}}}, {part: {stem: {length: [[0, 6], [1, 1]]}}}, {part: {stem: {length: [[0, 1], [1, 6]]}}}], {count: 22, pitch: 0}),
  // Cluster
  'cluster-layout': groups(16, ['RANDOM', 'RING', 'LINE'].map(layout => ({layout}))),
  'cluster-layout-2': groups(16, ['GOLDEN', 'GRID'].map(layout => ({layout}))),
  'cluster-count': groups(16, [{count: 4}, {count: 9}, {count: 24}], {layout: 'GOLDEN'}),
  'cluster-radius': groups(16, [{radius: 2}, {radius: 4}, {radius: 6}], {layout: 'RING'}),
  'cluster-tilt': make([mat('crystal', 'amethyst_block')], each(16, [0, 25, 55], tilt => ({cluster: {layout: 'RING', count: 6, radius: 2, tilt, part: {stem: {length: 9, radius: 1.1, section: 'HEX', taper: [[0, 1], [.6, .9], [1, 0]]}}}}))),
  'cluster-surface': make([mat('a', 'oak_log'), mat('b', 'oak_log'), mat('c', 'oak_log'), mat('fungus', 'red_mushroom_block')], [
    ...each(11, ['a', 'b', 'c'], role => ({role, offset: {y: 2}, box: {width: 7, height: 5, depth: 7}})),
    ...each(0, [['a', 'UP'], ['b', 'SIDE'], ['c', 'ANY']], ([on, face]) => ({role: 'fungus', cluster: {layout: 'SURFACE', on, face, count: 16, spacing: 2, part: {stem: {length: 2}}}}))]),
  'cluster-spacing': groups(16, [{spacing: 2}, {spacing: 4}, {spacing: 6}], {layout: 'GRID', count: 9}),
  // Colony
  'colony-crown': crowns(24, ['ROUND', 'DOME', 'CONE', 'VASE'].map(crown => ({crown})), {radius: 9, height: 16, points: 260, trunk: 5}, true),
  'colony-crown-2': crowns(24, ['COLUMN', 'UMBRELLA', 'TIERS'].map(crown => ({crown})), {radius: 9, height: 16, points: 260, trunk: 5}, true),
  'colony-radius': crowns(18, [{radius: 4}, {radius: 6}, {radius: 9}], {}, true),
  'colony-height': crowns(16, [{height: 5}, {height: 9}, {height: 15}], {}, true),
  'colony-trunk': crowns(16, [{trunk: 1}, {trunk: 5}, {trunk: 11}], {}, true),
  'colony-trunkradius': crowns(16, [{trunkRadius: .5}, {trunkRadius: 1.2}, {trunkRadius: 2.2}]),
  'colony-points': crowns(16, [{points: 15}, {points: 80}, {points: 350}]),
  'colony-flatten': crowns(22, [{flatten: 0}, {flatten: .5}, {flatten: .9}], {radius: 9, height: 13, points: 300, spacing: 1.5, facing: 90}),
  'colony-sweep': crowns(19, [{sweep: 0}, {sweep: 4}, {sweep: 9}], {}, true),
  'colony-hollow': crowns(22, [{hollow: 0}, {hollow: .5}, {hollow: .9}], {radius: 9, height: 15, points: 300, spacing: 1.5}),
  'colony-taper': crowns(24, [{taper: 1}, {taper: 2}, {taper: 6}], {radius: 11, height: 16, trunk: 6, trunkRadius: 2.5, points: 60}),
  'colony-spacing': crowns(18, [{spacing: 1}, {spacing: 2}, {spacing: 4}], {radius: 7, height: 11, points: 250}),
  'colony-gnarl': crowns(20, [{gnarl: 0}, {gnarl: .3}, {gnarl: 1}], {radius: 8, height: 12, trunk: 10, points: 40}),
  'colony-reach': crowns(24, [{}, {reach: 6}, {reach: 3}], {radius: 10, height: 15, points: 200}),
  'colony-droop': crowns(20, [{droop: -1}, {droop: 0}, {droop: 1.2}], {radius: 7, trunk: 11, points: 120}),
  // Hand
  'hand-pose': poses(24, [['OPEN'], ['REACHING', 95], ['GRASPING', 95], ['FIST']]),
  'hand-pose-2': poses(24, [['POINTING', right], ['CLAW', 80], ['BECKONING', 95], ['LIMP', right]]),
  'hand-pose-3': poses(24, [['CRAWLING', 80], ['DIGGING'], ['BURIED'], ['WAVING']]),
  'hand-pose-4': poses(30, [['WARDING', 80], ['CUPPED', 80], ['HOLDING', 80], ['AWAKENING', right]]),
  'hand-pose-5': poses(74, [['PRAYING', 0], ['CREATING']]),
  'hand-blend': hands(20, [0, .35, .7, 1].map(blend => ({blend})), {into: 'FIST'}),
  'hand-size': hands(20, [{size: 8}, {size: 16}, {size: 30}]),
  'hand-fingers': hands(22, [{fingers: 2}, {fingers: 4}, {fingers: 6}]),
  'hand-length': hands(22, [{length: .6}, {length: 1}, {length: 1.6}]),
  'hand-thickness': hands(22, [{thickness: .7}, {thickness: 1}, {thickness: 1.5}]),
  'hand-spread': hands(26, [{spread: 0}, {spread: 10}, {spread: 22}]),
  'hand-bend': hands(24, [{bend: 0}, {bend: 40}, {bend: 85}], {facing: right}),
  'hand-curl': hands(24, [{curl: 0}, {curl: .4}, {curl: 1}], {facing: 95}),
  'hand-claws': hands(22, [{claws: 0}, {claws: .5}, {claws: 1.5}], {pose: 'CLAW'}),
  'hand-broken': hands(22, [{}, {broken: .6}, {missing: .6}]),
  'hand-wrist': hands(26, [{wrist: -60}, {wrist: 0}, {wrist: 80}], {facing: right, elbow: 0}),
  'hand-twist': hands(22, [{twist: 0}, {twist: 90}, {twist: 180}]),
  'hand-elbow': hands(34, [{elbow: 0}, {elbow: 45}, {elbow: 100}], {facing: right, arm: {length: 1.4}}),
  'hand-elbows': hands(50, [{arm: {length: 2.4}}, {arm: {length: 2.4, elbows: 3}}], {pose: 'REACHING', facing: right, elbow: 70}),
  'hand-buried': hands(26, [{buried: 0}, {buried: .6}, {buried: 1.5}], {pose: 'CLAW', facing: 80}),
  'hand-flesh': hands(24, [{flesh: 0}, {flesh: .5}, {flesh: 1}], {size: 28}),
  'hand-joints': hands(24, [{joints: 0}, {joints: 1}, {joints: 2}], {size: 28}),
  'hand-sinews': hands(24, [{sinews: 0}, {sinews: .5}, {sinews: 1.6}], {size: 28, facing: 225}),
  'hand-gnarl': hands(26, [{gnarl: 0}, {gnarl: .3}, {gnarl: 1}]),
  'hand-roughness': hands(24, [{roughness: 0}, {roughness: .4}, {roughness: 1}], {size: 28}),
  'hand-web': hands(24, [{palm: {web: 0}}, {palm: {web: .5}}, {palm: {web: 1}}], {spread: 14}),
  'hand-cup': hands(30, [{cup: 0}, {cup: .6}, {cup: 1}], {pose: 'CUPPED', facing: 80, poolRole: 'water', fallRole: 'fall'}),
  'hand-pair': hands(46, [{pair: 'PALMS', facing: 0}, {pair: 'EDGES', pose: 'CUPPED', facing: near}, {pair: 'CROSSED'}]),
  // Field
  'field-size': fields(20, [{radius: 3, height: 5}, {radius: 6, height: 8}, {radius: 6, height: 18}]),
  'field-profile': fields(17, [{}, {profile: [[0, 1], [1, .1]]}, {profile: [[0, .5], [.55, .45], [.7, 1], [1, .9]]}], {height: 14}),
  'field-erosion': fields(18, [{erosion: 0}, {erosion: .4}, {erosion: 1}], {radius: 7, height: 12}),
  'field-scale': fields(26, [{scale: 2}, {scale: 5}, {scale: 12}], {radius: 10, height: 14, erosion: .7}),
  'field-ledges': fields(24, [{ledges: 0}, {ledges: .5}, {ledges: 1}], {radius: 9, height: 16, erosion: 0}),
  'field-layer': fields(24, [{layer: 1}, {layer: [2, 3]}, {layer: 5}], {radius: 9, height: 16, ledges: 1, erosion: 0}),
  'field-dip': fields(26, [{dip: 0}, {dip: 20}, {dip: 50}], {radius: 10, height: 16, ledges: 1, layer: 3, erosion: 0}),
  'field-holes': fields(20, [{holes: 0}, {holes: .4}, {holes: 1}], {radius: 5, height: 16, stretch: 2.4, facing: 90, erosion: 0, profile: [[0, 1], [1, 1]], holeSize: 4}),
  'field-holesize': fields(20, [{holeSize: 2}, {holeSize: 4}, {holeSize: 6}], {radius: 5, height: 16, stretch: 2.4, facing: 90, erosion: 0, profile: [[0, 1], [1, 1]], holes: 1}),
  'field-shell': make(plain, inRow(19, ...[{}, {shell: 2}].map(value => ({field: {radius: 7, height: 11, erosion: .2, facing: right, ...value}, children: [{mode: 'CARVE', at: 0, offset: {x: 6, y: -1, z: 6}, box: {width: 12, height: 20, depth: 12}}]})))),
  'field-terraces': fields(18, [{terraces: 0}, {terraces: 2}, {terraces: 4}], {radius: 8, height: 12, profile: [[0, 1], [1, .1]]}),
  'field-facets': fields(18, [{facets: 0}, {facets: 6}, {facets: 14}], {radius: 7, height: 12, erosion: 0}),
  'field-cracks': fields(24, [{cracks: 0}, {cracks: 2}, {cracks: 6}], {radius: 9, height: 14, erosion: 0, profile: [[0, 1], [.8, 1], [1, .7]]}),
  'field-undercut': fields(24, [{undercut: 0}, {undercut: .5}, {undercut: 1}], {radius: 8, height: 14, erosion: .1, profile: [[0, 1], [.8, 1], [1, .7]]}),
  'field-stretch': fields(20, [{stretch: 1}, {stretch: 2}, {stretch: 4}], {radius: 3.5, height: 8}),
  'field-lean': fields(18, [{lean: 0}, {lean: 4}, {lean: 10}], {radius: 5, height: 14}),
  // Built shapes
  'box-size': boxes(13, [{width: 5, height: 4, depth: 5}, {width: 9, height: 4, depth: 5}, {width: 5, height: 10, depth: 5}]),
  'box-round': boxes(12, [{round: false}, {round: true}], {width: 9, depth: 9}),
  'box-taper': boxes(13, [{taper: 0}, {taper: .25}, {taper: 1}], {width: 11, depth: 11, height: 6}),
  'box-walls': boxes(11, [{}, {walls: 1}, {walls: 1, lid: true}, {walls: 2, floor: false}]),
  'wall-top': walls(12, [{}, {coping: true}, {battlements: true}]),
  'wall-pillars': walls(12, [{}, {pillars: 5}, {pillars: 5, sloped: true}]),
  'wall-broken': walls(12, [{broken: 0}, {broken: .4}, {broken: 1}], {height: 8}),
  'roof-shape': roofs(13, ['GABLE', 'HIP', 'GAMBREL', 'SHED'].map(shape => ({shape}))),
  'roof-shape-2': roofs(13, [{shape: 'FLAT'}, {shape: 'CONE', round: true}, {shape: 'DOME', round: true}]),
  'roof-pitch': roofs(13, [{pitch: .5}, {pitch: 1}, {pitch: 2}]),
  'roof-overhang': roofs(16, [{overhang: 0}, {overhang: 1}, {overhang: 3}]),
  'roof-ridge': roofs(15, ['LONG', 'SIDEWAYS', 'FRONT_TO_BACK'].map(ridge => ({ridge})), {}, {width: 7, depth: 11}),
  'roof-flare': roofs(16, [{flare: 0}, {flare: 3}], {pitch: 2, shape: 'HIP'}, {width: 11, depth: 11}),
  'roof-parapet': roofs(13, [{parapet: 0}, {parapet: 2}, {parapet: 1, battlements: true}], {shape: 'FLAT'}),
  'steps': make(brick, inRow(9, ...[{}, {solid: false}, {railing: true}, {shape: 'SPIRAL', width: 3, height: 9}].map(value => ({role: 'wall', steps: {height: 6, width: 3, ...value}})))),
  'blocks': make([mat('post', 'spruce_planks')], inRow(6,
    {blocks: [...[0, 1, 2].map(up => ({up, fixture: {block: 'minecraft:spruce_fence'}})), {up: 3, fixture: {block: 'minecraft:lantern'}}]},
    {blocks: [-1, 0, 1].map(right => ({right, fixture: {block: 'minecraft:spruce_stairs[facing=north]'}}))},
    {blocks: [{fixture: {block: 'minecraft:barrel'}}, {right: 1, fixture: {block: 'minecraft:barrel[facing=up]'}}, {up: 1, fixture: {block: 'minecraft:flower_pot'}}]})),
 // Settings every part has
  'part-density': make(tree, each(12, [1, .5, .15], density => ({role: 'leaves', density, blob: {radius: 5}}))),
  'part-pattern': make(tree, each(12, [{pattern: 'RANDOM'}, {pattern: 'PATCHES', scale: 3}, {pattern: 'PATCHES', scale: 7}], value => ({role: 'leaves', density: .5, ...value, blob: {radius: 5}}))),
  'part-falloff': make(tree, each(14, [0, 1, 3], falloff => ({role: 'leaves', falloff, blob: {radius: 6}}))),
  'part-joined': stems(9, [{}, {}], {length: 20, lean: 40}),
  'part-at': make(tree, each(9, [0, .5, 1], at => ({stem: {length: 12, lean: 0}, children: [{role: 'leaves', mode: 'FILL', at, blob: {radius: 3}}]}))),
  'part-chance': make(tree, each(9, [0, 1, 2, 3, 4], () => ({stem: {length: 8, lean: 0}, children: [{role: 'leaves', chance: .5, blob: {radius: 3}}]})), {variants: 6}),
  // Materials
  'palette-weight': make([1, 3, 9].map((weight, i) => ({role: 'r' + i, palette: {style: {style: 'STATIC'}, zoom: 1, palette: [{block: 'minecraft:moss_block', weight}, {block: 'minecraft:orange_terracotta'}]}})), each(18, [0, 1, 2], i => ({role: 'r' + i, box: {width: 17, height: 2, depth: 17}}))),
  'rule-face': make(['UP', 'SIDE', 'DOWN', 'ANY'].map(face => mat(face, 'stone', {rules: [{block: 'minecraft:moss_block', face}]})), each(12, ['UP', 'SIDE', 'DOWN', 'ANY'], role => ({role, stem: {length: 4, lean: 0, radius: 1.5}, children: [{blob: {radius: 4, height: 3, depth: 2}}]}))),
  'rule-height': make([[0, .3], [.4, .6], [.8, 1]].map(([from, to], i) => mat('r' + i, 'stone', {rules: [{block: 'minecraft:snow_block', height: {from, to}}]})), each(16, [0, 1, 2], i => ({role: 'r' + i, field: {radius: 7, height: 15, erosion: 0, profile: [[0, 1], [1, .1]]}}))),
  'rule-pattern': make([{chance: .15}, {chance: .5}, {chance: .5, pattern: 'PATCHES'}, {chance: [[0, 1], [1, 0]]}].map((rule, i) => mat('r' + i, 'stone', {rules: [{block: 'minecraft:moss_block', ...rule}]})), each(13, [0, 1, 2, 3], i => ({role: 'r' + i, box: {width: 7, height: 10, depth: 7}}))),
  // Decorations
  'decoration-length': make(['a', 'b', 'c'].map(role => mat(role, 'azalea_leaves')), each(13, ['a', 'b', 'c'], role => ({role, offset: {y: 12}, blob: {radius: 4, height: 3, depth: 2}})), {decorations: [['a', 1], ['b', 4], ['c', [3, 11]]].map(([role, length]) => ({block: 'minecraft:vine', on: [role], at: 'SIDE', chance: .5, length}))}),
  'decoration-chance': make(['a', 'b', 'c'].map(role => mat(role, 'stone')), each(14, ['a', 'b', 'c'], role => ({role, blob: {radius: 5, height: 3, depth: 1}})), {decorations: [['a', .1], ['b', .4], ['c', 1]].map(([role, chance]) => ({block: 'minecraft:moss_carpet', on: [role], at: 'ABOVE', chance}))}),
  // Buildings
  'building-footprints': homes(19, ['RECTANGLE', 'L', 'T', 'U'].map(footprint => ({footprints: [footprint]})), {width: 17, depth: 17}),
  'building-footprints-2': homes(20, [{footprints: ['COURTYARD']}, {footprints: ['OCTAGON'], roofs: [{shape: 'CONE'}]}, {footprints: ['ROUND'], roofs: [{shape: 'CONE'}]}], {width: 17, depth: 17}),
  'building-size': homes(17, [{width: 7, depth: 7}, {width: 11, depth: 11}, {width: 19, depth: 11}]),
  'building-storeys': homes(12, [{storeys: 1}, {storeys: 2}, {storeys: 4}]),
  'building-storeyheight': homes(12, [{storeyHeight: 4}, {storeyHeight: 6}, {storeyHeight: 9}], {storeys: 2}),
  'building-wingstoreys': homes(20, [{wingStoreys: 1}, {wingStoreys: 2}, {wingStoreys: 4}], {width: 17, depth: 17, storeys: 2, footprints: ['U']}),
  'building-raised': homes(12, [{raised: 0}, {raised: 1}, {raised: 3}]),
  'building-taper': homes(15, [{taper: 0}, {taper: .5}, {taper: 1}], {storeys: 4, width: 13, depth: 13}),
  'building-crown': homes(14, [{crown: 0}, {crown: 1}], {storeys: 3, footprints: ['ROUND'], roofs: [{shape: 'FLAT', battlements: true}]}),
  'building-turret': homes(17, [{turret: 0}, {turret: 1}], {storeys: 2, width: 15, depth: 13}),
  'building-bay': homes(16, [{bay: 2}, {bay: 3}, {bay: 5}], {width: 15, storeys: 2, frames: ['TIMBER']}),
  'building-roofs': homes(12, ['GABLE', 'HIP', 'GAMBREL', 'FLAT'].map(shape => ({roofs: [{shape}]})), {storeys: 2}),
};
gallery['part-joined'].parts[1].joined = true;
gallery['part-joined'].parts[0].joined = false;
/** Photographs some of the gallery. Studio saves the model itself, on a clear background. */
const photograph = async (s, wanted) => {
  const keys = Object.keys(gallery).filter(wanted);
  await prepare(s, 'Rolling hills', Object.fromEntries(keys.map(key => [`procedural/gallery/${key}.json`, gallery[key]])));
  for (const key of keys) {
    const words = key.replaceAll('-', ' ');
    await open(s, 'Recipes', words[0].toUpperCase() + words.slice(1));
    await portrait(s, 'blocks/recipe-' + key);
  }
};
/** Keeps the model in the preview as a picture without the space around it. */
const portrait = async (s, id, size) => {
  const saved = await download(s, 'Picture');
  const sharp = require('sharp'), file = join(s.out, id + '.webp');
  fs.mkdirSync(join(file, '..'), {recursive: true});
  const picture = await sharp(await saved.path()).trim({threshold: 6}).toBuffer({resolveWithObject: true});
  const fitted = size ? await sharp(picture.data).resize({...size, fit: 'contain', background: '#1a1c1d'}).toBuffer() : picture.data;
  await sharp(fitted).extend({top: 26, bottom: 26, left: 26, right: 26, background: '#1a1c1d'}).flatten({background: '#1a1c1d'}).webp({quality: 88, effort: 6}).toFile(file);
  s.stills.push({name: id, labels: []});
};
module.exports = {
  'blocks/recipes-lines': s => photograph(s, key => /^(stem|blob|branches)/.test(key)),
  'blocks/recipes-crowns': s => photograph(s, key => /^(cluster|colony)/.test(key)),
  'blocks/recipes-hands': s => photograph(s, key => /^hand/.test(key)),
  'blocks/recipes-rocks': s => photograph(s, key => /^(field|box|wall|roof|steps|blocks)/.test(key)),
  'blocks/recipes-materials': s => photograph(s, key => /^(part|palette|material|rule|decoration|building)/.test(key)),
};
/** Takes a block in the block picker. */
const pick = async (s, block) => {
  await s.type('Find a block', block, {pace: .05});
  await s.wait(.6);
  await s.click(app => app.getByRole('button', {name: block, exact: true}).first());
  await s.wait(.3);
  await s.click('Use block');
  await s.quiet();
};
/** Opens the materials of Rolling hills, with other layers when the scene needs them. */
const palettes = async (s, layers) => {
  if (layers) await prepare(s, 'Rolling hills', {'biomes/starter.json': biome => ({...biome, layers})}); else await s.create('Rolling hills', 'Amber Hills');
  await open(s, 'Biomes', 'Rolling hills', 'Materials');
};
const forest = [
  {palette: [{block: 'minecraft:grass_block', weight: 7}, {block: 'minecraft:podzol', weight: 2}, {block: 'minecraft:coarse_dirt'}]},
  {minHeight: 2, maxHeight: 4, palette: [{block: 'minecraft:dirt', weight: 8}, {block: 'minecraft:rooted_dirt', weight: 2}]},
  {minHeight: 2, maxHeight: 3, palette: [{block: 'minecraft:stone', weight: 5}, {block: 'minecraft:andesite'}]},
];
const section = {x: 382, y: 159, width: 460, height: 259};
/** Photographs Rolling hills in the 3D world, always from the same place. */
const shootLand = async (s, id) => {
  await view(s, '3D world'); await settle(s, 1.6);
  await s.still(id, [], {crop: {x: 445, y: 126, width: 660, height: 468}, pad: 0});
};
Object.assign(module.exports, {
  'blocks/palettes': async s => {
    await palettes(s, forest);
    await s.still('blocks/palettes', [
      [{x: 4, y: 84, width: 260, height: 616}, 'List', 'foot'], [await around(s, 'Sea water', 'Slabs', {x: 284, y: 126, width: 66, height: 28}), 'Tabs', 'right'], [canvas, 'Section', 'inside'],
      [await around(s, 'Only this layer', 'Resample'), 'Solo', 'right'], [await around(s, 'Add layer', 'Material templates'), 'Add', 'right'], [await around(s, 'Layer 1', 'Layer 3'), 'Layers', 'foot'],
      [{x: 970, y: 122, width: 299, height: 196}, 'Layer', 'end'], [{x: 970, y: 331, width: 299, height: 371}, 'Blocks', 'left'],
    ]);
  },
  'blocks/palettes-layers': async s => {
    await palettes(s);
    await s.roll();
    await s.say('This biome has one layer: grass, one block thick.');
    await s.mark('Layer 1', 'One layer');
    await s.say('Add layer puts another one below it. First you choose a block.');
    await s.click('Add layer');
    await pick(s, 'dirt');
    await s.say('The dirt should be two to four blocks thick.');
    await s.type('Maximum thickness', '4', {enter: true});
    await s.type('Minimum thickness', '2', {enter: true});
    await s.quiet();
    await s.say('Across the land the dirt is two, three or four blocks deep.');
    await s.wait(.8);
    await s.say('Add a third layer of andesite, three blocks thick.');
    await s.click('Add layer');
    await pick(s, 'andesite');
    await s.type('Maximum thickness', '3', {enter: true});
    await s.type('Minimum thickness', '3', {enter: true});
    await s.quiet();
    await s.say('Drag the picture with the right button to look at the cut from the side.');
    await s.drag(canvas, 90, -40, {button: 'right'});
    await s.say('The arrows change the order. The top layer is the one you walk on.');
    await s.click('Move layer up');
    await s.quiet();
    await s.wait(1);
  },
  'blocks/palettes-mix': async s => {
    await palettes(s);
    await s.roll();
    await s.say('A layer can hold several blocks. Add material puts in another one.');
    await s.click('Add material');
    await pick(s, 'podzol');
    await s.say('Both have weight 1, so each block gets half of the ground.');
    await s.mark('Weight 1', 'Weight');
    await s.say('Grass with weight 4 gets four shares. Podzol keeps one.');
    await s.type('Weight 1', '4', {enter: true});
    await s.quiet();
    await s.say('The percentages show what each block gets.');
    await s.click('Add material');
    await pick(s, 'coarse_dirt');
    await s.wait(.6);
    await s.say('Resample rolls the dice again. It only changes this picture.');
    await s.click('Resample');
    await s.wait(.4);
    await s.click('Resample');
    await s.wait(.8);
  },
  'blocks/palettes-template': async s => {
    await palettes(s);
    await s.roll();
    await s.say('Material templates holds finished stacks of layers.');
    await s.click('Material templates');
    await s.say('Append adds the stack below your layers. Replace swaps all of them.');
    await s.mark('Replace with Sandstone', 'Replace');
    await s.click('Replace with Sandstone');
    await s.quiet();
    await s.say('The grass is gone. The ground is sand now, with sandstone below.');
    await s.wait(.6);
    await s.say('Open the 3D world to see the biome in the land.');
    await s.press('5');
    await settle(s, .4);
    await s.say('Most of this land is the biome you changed.');
    await s.drag({x: 700, y: 200, width: 300, height: 300}, 160, 25, {button: 'right', seconds: 1.8});
    await s.wait(1);
  },
  'blocks/palettes-block': async s => {
    await palettes(s);
    await s.roll();
    await s.say('The plus button beside Blocks opens the block picker.');
    await s.click('Add block');
    await s.say('It lists every block of this Minecraft version. Type part of a name.');
    await s.type('Find a block', 'oak_log');
    await s.wait(.6);
    await s.click(app => app.getByRole('button', {name: 'oak_log', exact: true}).first());
    await s.say('Some blocks have states. The axis of a log says how it lies.');
    await s.mark({x: 988, y: 212, width: 180, height: 56}, 'State');
    await s.click(app => app.getByRole('button', {name: 'x', exact: true}).first());
    await s.wait(.5);
    await s.say('Use block takes the block with the states you chose.');
    await s.click('Use block');
    await s.quiet();
    await s.wait(1);
  },
  'blocks/palettes-picker': async s => {
    await palettes(s);
    await s.click('Add block');
    await s.type('Find a block', 'log');
    await s.wait(1);
    await s.click(app => app.getByRole('button', {name: 'oak_log', exact: true}).first());
    await s.wait(.6);
    await s.still('blocks/palettes-picker', [
      [{x: 14, y: 107, width: 946, height: 32}, 'Search', 'below'], ['oak_log', 'Block'],
      [{x: 990, y: 58, width: 276, height: 62}, 'Name'], ['Use block', 'Use'], [{x: 988, y: 178, width: 190, height: 90}, 'States'], ['Set state', 'Own'],
    ]);
  },
  'blocks/palettes-noise': async s => {
    await palettes(s);
    await s.click('Layer noise'); await s.quiet(); await s.wait(.6);
    await s.click(app => app.getByText('STATIC', {exact: true}).last()); await s.wait(1.2);
    await s.still('blocks/palettes-noise', [], {crop: {x: 306, y: 34, width: 668, height: 656}, pad: 0});
  },
  // The same cut through the ground with one value changed. The small zoom brings the change into the picture.
  'blocks/palettes-values': async s => {
    await palettes(s, forest.map((layer, i) => i === 1 ? {...layer, zoom: .5} : layer));
    await s.still('blocks/palettes-thin', [], {crop: section, pad: 0});
    await s.click('Layer 2');
    await s.type('Maximum thickness', '10', {enter: true}); await s.quiet(); await s.wait(.5);
    await s.still('blocks/palettes-uneven', [], {crop: section, pad: 0});
    await s.type('Minimum thickness', '10', {enter: true}); await s.quiet(); await s.wait(.5);
    await s.still('blocks/palettes-thick', [], {crop: section, pad: 0});
  },
  // The same land with other layers.
  'blocks/palettes-land': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await shootLand(s, 'blocks/palettes-land-grass');
    await open(s, 'Biomes', 'Rolling hills', 'Materials');
    await s.click('Material templates'); await s.click('Replace with Glacial shelf'); await s.quiet();
    await shootLand(s, 'blocks/palettes-land-ice');
  },
  ...Object.fromEntries([['static', 'STATIC', 5], ['patches', 'SIMPLEX', 1], ['fields', 'SIMPLEX', 2]].map(([id, style, zoom]) => ['blocks/palettes-pattern-' + id, async s => {
    await prepare(s, 'Rolling hills', {'biomes/starter.json': biome => ({...biome, layers: [{style: {style}, zoom, palette: [{block: 'minecraft:grass_block'}, {block: 'minecraft:coarse_dirt'}]}, {minHeight: 3, maxHeight: 3, palette: [{block: 'minecraft:dirt'}]}]})});
    await shootLand(s, 'blocks/palettes-pattern-' + id);
  }])),
  ...Object.fromEntries([['any', {}], ['flat', {slopeCondition: {maximumSlope: 2}}]].map(([id, limit]) => ['blocks/palettes-slope-' + id, async s => {
    await prepare(s, 'Rolling hills', {'biomes/starter.json': biome => ({...biome, generators: biome.generators.map(entry => ({...entry, max: 60})), layers: [{palette: [{block: 'minecraft:grass_block'}], ...limit}, {minHeight: 3, maxHeight: 3, palette: [{block: 'minecraft:stone'}]}]})});
    await shootLand(s, 'blocks/palettes-slope-' + id);
  }])),
});
const trial = {x: 167, y: 118, width: 645, height: 440};
const objects = async (s, kind, entry) => {
  await s.create('Rolling hills', 'Amber Hills');
  await open(s, kind, entry);
};
/** Opens a project that holds some buildings of the library. */
const collection = (s, edits) => prepare(s, 'Rolling hills', {...library(...['lost-outposts', 'oak-spindles', 'sandstone-ruins', 'stone-gates', 'temple', 'watchtowers', 'woodland-homes'].map(name => `wild/${name}/`)), ...edits});
/** Opens the object grid of the pack, in one of its folders. */
const grid = async (s, name) => {
  await collection(s);
  await list(s, 'Objects');
  await s.click('Object grid', {after: .3});
  await s.quiet();
  if (name) await s.click(name, {after: .3});
  await settle(s, .5);
};
/** Two buildings as schematics on the disk, together with a structure file. */
const builds = async (s, more) => {
  const home = fs.mkdtempSync(join(tmpdir(), 'object-')), paths = [];
  await collection(s);
  for (const [entry, name] of [['Rustic 4', 'forest-house'], ['Ruin 2', 'mossy-ruin']]) {
    await open(s, 'Objects', entry);
    paths.push(join(home, name + '.schem'));
    await (await download(s, 'Schematic')).saveAs(paths.at(-1));
  }
  if (more) fs.writeFileSync(paths[paths.push(join(home, 'watch-hut.nbt')) - 1], more());
  return {paths, remove: () => fs.rmSync(home, {recursive: true, force: true})};
};
/** A small hut as a structure block saves it, with a block of a mod and an armor stand. */
const hut = () => {
  const text = value => { const data = Buffer.from(value), size = Buffer.alloc(2); size.writeUInt16BE(data.length); return Buffer.concat([size, data]); };
  const int = value => { const data = Buffer.alloc(4); data.writeInt32BE(value); return data; };
  const tag = (type, name, data) => Buffer.concat([Buffer.from([type]), text(name), data]);
  const listOf = (type, items) => Buffer.concat([Buffer.from([type]), int(items.length), ...items]), end = Buffer.from([0]);
  const names = ['oak_planks', 'oak_log', 'spruce_slab', 'air'].map(name => 'minecraft:' + name).concat('lanterns:brass_lamp'), blocks = [];
  for (let y = 0; y < 5; y++) for (let x = 0; x < 5; x++) for (let z = 0; z < 5; z++) {
    const edge = (x % 4 === 0) + (z % 4 === 0), lamp = x === 2 && z === 2 && y === 3, door = z === 4 && x === 2 && y > 0 && y < 3;
    blocks.push([x, y, z, y === 4 ? 2 : lamp ? 4 : door ? 3 : y === 0 || edge === 1 ? 0 : edge === 2 ? 1 : 3]);
  }
  const at = values => tag(9, 'pos', listOf(3, values.map(int)));
  return require('node:zlib').gzipSync(Buffer.concat([Buffer.from([10, 0, 0]),
    tag(3, 'DataVersion', int(3955)), tag(9, 'size', listOf(3, [5, 5, 5].map(int))),
    tag(9, 'palette', listOf(10, names.map(name => Buffer.concat([tag(8, 'Name', text(name)), end])))),
    tag(9, 'blocks', listOf(10, blocks.map(([x, y, z, state]) => Buffer.concat([at([x, y, z]), tag(3, 'state', int(state)), end])))),
    tag(9, 'entities', listOf(10, [Buffer.concat([tag(10, 'nbt', Buffer.concat([tag(8, 'id', text('minecraft:armor_stand')), end])), end])])), end]));
};
/** Opens the trial of a placement in a biome. */
const tryOut = async (s, biome) => {
  await s.click('Place object', {after: .5});
  await option(s, biome);
  await s.wait(1); await settle(s, 1.5);
};
/** Changes one value of the placement and photographs the land from the same place. */
const values = async (s, id, change) => {
  await change();
  await s.wait(.8); await settle(s, 1.5);
  await s.still('blocks/' + id, [], {crop: trial, pad: 0});
};
Object.assign(module.exports, {
  'blocks/objects': async s => {
    await collection(s, {'biomes/starter.json': biome => ({...biome, objects: [...biome.objects ?? [], {place: ['wild/watchtowers/tower'], chance: .02}]})});
    await open(s, 'Objects', 'Tower');
    await s.still('blocks/objects', [
      [{x: 4, y: 84, width: 260, height: 616}, 'List', 'foot'], [canvas, 'Preview', 'inside'], ['Object layer', 'Slices', 'left'],
      [await around(s, 'Frame selection', 'Download'), 'Buttons', 'below'], [await around(s, 'Import objects', 'Replace object'), 'Files', 'right'], ['Place object', 'Place', 'right'],
      [{x: 970, y: 238, width: 300, height: 60}, 'Used by', 'end'], [{x: 970, y: 316, width: 300, height: 380}, 'Blocks', 'end'],
    ]);
  },
  'blocks/objects-look': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await list(s);
    await s.roll();
    await s.say('Trees are one of the kinds in the Pack tab.');
    await s.click(await row(s, 'Trees'));
    await s.type(app => app.locator('input[placeholder^="Search "]').first(), 'Young');
    await s.wait(.5);
    await s.click(await row(s, 'Open Young orange'));
    await s.quiet();
    await s.say('The tab Design shows the tree.');
    await s.click('Design');
    await s.quiet();
    await s.say('Drag with the right button to turn it.');
    await s.drag(canvas, 170, 30, {button: 'right', seconds: 1.6});
    await s.say('The slider on the right cuts the top off, so you can look inside.');
    await s.drag('Object layer', 0, 250, {y: .02, seconds: 2});
    await s.wait(.7);
    await s.click('Surface');
    await s.say('Click a block in the list to see where the object uses it.');
    await s.click(app => app.locator('[aria-label^="Highlight "]').first());
    await s.wait(1.4);
    await s.click('Clear highlight');
    await s.wait(.5);
  },
  'blocks/objects-grid': async s => {
    await grid(s, 'objects/wild');
    await s.still('blocks/objects-grid', [
      ['Search objects', 'Search'], [{x: 274, y: 82, width: 206, height: 610}, 'Folders', 'inside'], ['Select', 'Select', 'below'], [await around(s, 'Smaller pictures', 'Larger pictures'), 'Size', 'below'],
      ['Show in Views', 'Views', 'below'], ['Import', 'Import', 'below'], ['Ruin 2', 'Object'],
    ]);
  },
  'blocks/objects-several': async s => {
    await grid(s);
    await s.roll();
    await s.say('The object grid shows the pack in pictures. Choose a folder.');
    await s.click('objects/wild');
    await s.quiet(); await s.wait(.6);
    await s.say('Select marks several objects.');
    await s.click('Select');
    for (const name of ['Tower', 'Tower twin']) await s.click('Select ' + name);
    await s.say('Place puts them into a biome together.');
    await s.click('Place');
    await option(s, 'Rolling hills');
    await s.quiet(); await s.wait(.8);
    await s.say('This is one placement. Iris picks one of the two for every copy.');
    await s.wait(1.6);
  },
  'blocks/objects-leaves': async s => {
    await prepare(s, 'Rolling hills', {'objects/trees/oak/wide-oak.iob': wideOak()});
    await open(s, 'Trees', 'Wide oak');
    await s.roll();
    await s.say('Fix leaves looks for leaves that no log reaches.');
    await s.click('Fix leaves');
    await settle(s, .8);
    await s.say('Leaves hides them, so you see the wood.');
    await s.click('Leaves');
    await settle(s, .6);
    await s.say('Original shows the tree without the new branches.');
    await s.click('Original');
    await settle(s, .8);
    await s.click('Fixed');
    await settle(s, .6);
    await s.cut(() => s.still('blocks/objects-leaves'));
    await s.say('Apply puts the branches into the object.');
    await s.click('Apply');
    await settle(s, 1.4);
  },
  'blocks/objects-leaves-several': async s => {
    await prepare(s, 'Rolling hills', {'objects/trees/oak/wide-oak.iob': wideOak(), 'objects/trees/oak/young-oak.iob': wideOak(17)});
    await list(s, 'Trees');
    await s.click('Object grid', {after: .3});
    await s.quiet();
    await s.click('objects/trees', {after: .3});
    await s.click('Fix leaves');
    await settle(s, 1);
    await s.still('blocks/objects-leaves-several');
  },
  'blocks/objects-import': async s => {
    const files = await builds(s);
    await open(s, 'Objects', 'Tower');
    await s.roll();
    await s.say('The plus button adds objects from files. Choose as many as you like.');
    await s.choose('New object', files.paths);
    await s.quiet(); await s.wait(.6);
    await s.say('Every file is listed with its size. Pick a folder for them.');
    await s.click('Choose folder'); await s.wait(.3);
    await s.type('Search choices', 'outposts'); await s.wait(.4);
    await s.click('Use outposts');
    await s.wait(.5);
    await s.click('Import 2 objects');
    await s.quiet(); await s.wait(.6);
    await s.say('Both are in the pack and still selected. Place gives them a biome.');
    await s.wait(1.4);
    files.remove();
  },
  'blocks/objects-import-panel': async s => {
    const files = await builds(s, hut);
    await s.choose('New object', files.paths);
    await s.quiet(); await s.wait(.6);
    const line = (from, ...to) => around(s, app => app.getByText(from, {exact: true}).last(), ...to);
    await s.still('blocks/objects-import-panel', [
      [await line('forest-house.schem', 'Remove watch-hut.nbt'), 'Files', 'left'], [await line('Folder', 'Choose folder'), 'Folder', 'left'], [await line('True', 'Keep air'), 'Keep air', 'left'],
      [await line(/^Not in Minecraft/, 'lanterns:brass_lamp'), 'Unknown', 'left'], [await line('Left out', 'entity'), 'Left out', 'left'],
    ], {crop: await line('Import objects', app => app.getByRole('button', {name: 'Close', exact: true}).last(), 'Cancel'), pad: 44});
    files.remove();
  },
  'blocks/objects-place': async s => {
    await objects(s, 'Trees', 'Young orange');
    await s.roll();
    await s.say('Place object puts this tree into a biome.');
    await s.click('Place object');
    await s.say('Choose the biome it should grow in.');
    await option(s, 'Rolling hills');
    await s.cut(async () => { await s.wait(1); await settle(s, 1); });
    await s.say('This is a piece of that land with the tree on it.');
    await s.wheel(trial, -700);
    await s.say('Chance 0.1 puts a tree into every tenth chunk. Try 1.');
    await s.type('Chance per chunk', '1');
    await s.cut(async () => { await s.wait(.8); await settle(s, .5); });
    await s.wait(.8);
    await s.say('Density says how many each of those chunks gets.');
    await s.type('Density per chunk', '4');
    await s.cut(async () => { await s.wait(.8); await settle(s, .5); });
    await s.wait(1);
    await s.say('Add placement writes it into the biome.');
    await s.click('Add placement');
    await s.quiet();
    await s.wait(.8);
    await s.say('The entry opens in the biome, with all the settings an object can have.');
    await s.wait(1.2);
  },
  'blocks/objects-trial': async s => {
    await objects(s, 'Trees', 'Young orange');
    await tryOut(s, 'Rolling hills');
    await s.still('blocks/objects-trial', [
      [await around(s, 'Placed', 'Original', 'Object'), 'Tabs', 'left'], [trial, 'Land'], ['Fit region', 'Fit'],
      [{x: 854, y: 95, width: 288, height: 120}, 'Distribution', 'end'], [{x: 854, y: 226, width: 288, height: 104}, 'Height', 'end'], [{x: 854, y: 343, width: 288, height: 86}, 'Surface', 'end'], [{x: 854, y: 443, width: 288, height: 206}, 'Mode', 'end'], ['Add placement', 'Add'],
    ]);
    await s.wheel(trial, -700);
    await values(s, 'objects-chance-low', async () => {});
    await values(s, 'objects-chance-high', () => s.type('Chance per chunk', '1'));
    await values(s, 'objects-density', () => s.type('Density per chunk', '4'));
    await values(s, 'objects-spacing-12', () => s.type('Spacing', '12'));
    await values(s, 'objects-spacing-40', () => s.type('Spacing', '40'));
  },
  'blocks/objects-fit': async s => {
    const plate = make([mat('wall', 'white_concrete'), mat('trim', 'orange_concrete'), mat('roof', 'orange_concrete')], [{role: 'wall', box: {width: 13, height: 4, depth: 13}, children: [{role: 'roof', roof: {shape: 'HIP', overhang: 1}}]}]);
    await prepare(s, 'Rolling hills', {
      'procedural/sites/hut.json': plate,
      'biomes/starter.json': biome => ({...biome, generators: biome.generators.map(entry => ({...entry, max: 60}))}),
    });
    await open(s, 'Recipes', 'Hut', 'Placement');
    await tryOut(s, 'Rolling hills');
    await s.type('Chance per chunk', '1'); await s.type('Spacing', '30'); await s.wait(1); await s.quiet();
    await s.wheel(trial, -900);
    await values(s, 'objects-mode-center', async () => {});
    for (const mode of ['MIN_HEIGHT', 'MAX_HEIGHT', 'STILT', 'PAINT']) await values(s, 'objects-mode-' + mode.toLowerCase().replace('_', '-'), () => s.click(mode));
    await s.click('CENTER_HEIGHT');
    await values(s, 'objects-offset-low', () => s.type('Y offset', '-4'));
    await values(s, 'objects-offset-high', () => s.type('Y offset', '6'));
  },
  'blocks/objects-turned': async s => {
    await collection(s, {'procedural/gallery/turned.json': make([mat('a', 'stone')], each(16, [0, 90, 180, 270], facing => ({object: {place: ['wild/woodland-homes/rustic4'], facing}})))});
    await open(s, 'Recipes', 'Turned');
    await portrait(s, 'blocks/objects-turned');
  },
  'blocks/objects-water': async s => {
    await collection(s);
    await view(s, '3D world');
    await s.type(input('Region X'), '-1', {enter: true});
    await s.type(input('Region Z'), '1', {enter: true});
    await settle(s);
    await open(s, 'Objects', 'Tower');
    await tryOut(s, 'Ocean Deep');
    await s.type('Chance per chunk', '0.3'); await s.wait(1); await s.quiet();
    await s.wheel(trial, -900);
    await values(s, 'objects-water-on', () => s.click('On water'));
  },
  'blocks/objects-settings': async s => {
    await objects(s, 'Trees', 'Young orange');
    await tryOut(s, 'Rolling hills');
    await s.click('Add placement'); await s.quiet(); await alone(s, 'Rolling hills'); await s.wait(1);
    await s.still('blocks/objects-settings', [
      [{x: 278, y: 82, width: 160, height: 30}, 'Where'], ['Search nested', 'Search'], ['Add property', 'Add'],
      [{x: 280, y: 115, width: 560, height: 30}, 'Find'], [await around(s, app => app.getByRole('button', {name: /^All \d/}).first(), app => app.getByRole('button', {name: /^Set \d/}).first()), 'Filter'],
    ]);
    await s.roll();
    await s.say('This is the placement in the biome. Gray lines are settings you can add.');
    await s.type('Find a setting', 'slope');
    await s.wait(.6);
    await s.say('Keep the tree off steep hills.');
    await s.click('Add slopeCondition'); await s.quiet(); await s.wait(.8);
    await s.click('Add maximumSlope'); await s.quiet(); await s.wait(.8);
    await s.type(input('maximumSlope'), '2', {enter: true}); await s.quiet(); await s.wait(1);
    await s.say('With 2, it only stands on gentle ground.');
    await s.wait(2);
  },
  'blocks/objects-fixed': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await open(s, 'Dimension', undefined, undefined, 'Settings');
    await s.roll();
    await s.say('An object at one fixed spot belongs to the dimension.');
    await s.type('Find a setting', 'staticObjects');
    await s.wait(.5);
    await s.click('Add staticObjects'); await s.quiet(); await s.wait(.5);
    await s.click('Add item'); await s.quiet(); await s.wait(.6);
    await s.say('Choose the object.');
    await s.click('Edit object'); await s.wait(.5);
    await s.type('Search choices', 'Young orange', {pace: .03}); await s.wait(.4);
    await option(s, 'Young orange'); await s.quiet(); await s.wait(.5);
    await s.say('Then its position in the world.');
    await s.click('Edit position'); await s.quiet(); await s.wait(.6);
    for (const [axis, value] of [['x', '120'], ['y', '96'], ['z', '-40']]) {
      await s.click('Add ' + axis); await s.quiet(); await s.wait(.4);
      await s.type(input(axis), value, {enter: true}); await s.quiet(); await s.wait(.3);
    }
    await s.say('The object stands there in every world of this dimension.');
    await s.wait(1.6);
  },
});
const redCap = {
  variants: 8, seed: 1337,
  materials: [mat('stalk', 'mushroom_stem'), mat('cap', 'red_mushroom_block', {rules: [{block: 'minecraft:white_concrete_powder', face: 'UP', chance: .12}]}), mat('gills', 'shroomlight')],
  parts: [{role: 'stalk', stem: {length: [6, 12], radius: .8, lean: [0, 20], sway: .6}, children: [
    {role: 'cap', blob: {radius: [3.5, 5.5], height: 3, depth: 0, shell: 1.2, open: true}, children: [{role: 'gills', mode: 'FILL', density: .4, at: .3, blob: {radius: 2.5, height: .5}}]},
  ]}],
};
const blossom = [mat('wood', 'cherry_wood'), mat('leaves', 'cherry_leaves')];
const oak = variants => ({'procedural/trees/blossom-oak.json': make(blossom, [{role: 'wood', colony: {radius: [4, 7], height: [6, 10], trunk: [3, 6], trunkRadius: .8, part: {...clump}}}], {variants})});
const part = (s, key) => s.click('Select ' + key);
const amount = async (s, field, value) => { await s.type(field, value, {enter: true}); await s.quiet(); };
/** Chooses what a new entry starts with. */
const start = async (s, choice) => {
  await s.click('Choose start', {after: .5});
  await option(s, choice);
  await s.wait(.3);
};
Object.assign(module.exports, {
  // Recipe editor
  'blocks/inspect-recipe': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await list(s);
    await s.click('New', {after: .4});
    await s.click(app => app.getByRole('button', {name: 'Recipe', exact: true}).last());
    await s.type(inDialog('Name'), 'Gallery');
    await start(s, 'Fitted gallery');
    await s.click('Create');
    await s.quiet();
    await alone(s, 'Gallery');
    await s.find('Pick a block');
    await s.roll();
    await s.say('Pick a window to find the part that made it.');
    await s.click({x: 673, y: 299, width: 2, height: 2});
    await s.find('Edit repetition');
    await s.say('Highlight shows every copy. Handles opens a slider for the selected part.');
    await s.click('Highlight');
    await s.click('Handles');
    await s.wait(1);
    await s.click('Handles');
    await s.click('Highlight');
    await s.click('Edit repetition');
    await s.say('The cluster fits as many windows as the wall allows.');
    await s.wait(1.2);
    await s.click('Play build');
    await s.say('Watch each part appear. Pause at any stage to inspect it.');
    await s.wait(2.4);
    await s.click('Pause');
    await s.wait(1);
    await s.click('Close playback');
    await s.click('Object graph');
    await s.say('Material nodes shows the rules for the wall. The first match supplies the block.');
    await s.click('Material nodes');
    await s.click('Edit rule 2');
    await s.click('Bypass rule');
    await s.wait(.7);
    await s.click('Enable rule');
    await s.say('Use Find node to jump to the shear that leans the wall.');
    await s.click('Find node');
    await s.click('Shear');
    await s.click('Paint in 3D');
    await s.say('Paint a column through the roof. The blue selection receives the shear.');
    for (const x of [580, 590, 600]) await s.click({x, y: 521 + (x - 580) / 2, width: 1, height: 1});
    await s.wait(1);
    await s.click('Done');
    await s.wait(1);
  },
  'blocks/recipe-instance': async s => {
    const wall = [mat('stone', 'stone_bricks')];
    await prepare(s, 'Rolling hills', {
      'procedural/build/pier.json': make(wall, [{role:'stone', box:{width:3,height:{param:'rise'},depth:3}}],
        {params:[{name:'rise',value:6}]}),
      'procedural/build/terrace.json': make(wall, [{role:'stone', object:{place:['procedural/build/pier']}}]),
    });
    await open(s, 'Recipes', 'Terrace');
    await part(s, 'parts.0');
    await s.find('Set rise');
    await s.roll();
    await s.say('This pier comes from a linked recipe. Its height is a parameter called rise.');
    await s.wait(1);
    await s.click('Set rise');
    await s.say('Give a single copy its own height or reset it to follow the source.');
    await s.wait(1.4);
    await s.click('Reset rise');
    await s.wait(1);
    await s.say('Open the linked recipe to edit the original pier.');
    await s.click('Open linked recipe');
    await s.wait(1.5);
  },
  'blocks/designer': async s => {
    await prepare(s, 'Rolling hills', {'procedural/fungi/red-cap.json': redCap});
    await open(s, 'Recipes', 'Red cap');
    await part(s, 'parts.0'); await s.wait(.6);
    await s.still('blocks/designer', [
      ['Object graph', 'Graph'], ['New template', 'New'], ['Vary seed', 'Seed'], [{x: 488, y: 120, width: 392, height: 312}, 'Preview'], [{x: 486, y: 456, width: 394, height: 34}, 'Decay'],
      [{x: 486, y: 494, width: 396, height: 140}, 'Variants'], [await around(s, 'Add root', 'Add child'), 'Add'], [await around(s, 'Whole model', 'Only this subtree'), 'Show'],
      [{x: 273, y: 153, width: 202, height: 90}, 'Parts', 'below'], [{x: 273, y: 669, width: 202, height: 32}, 'Tools'], [await around(s, 'Parts', 'Placement'), 'Tabs'], [{x: 903, y: 121, width: 366, height: 580}, 'Settings', 'foot'],
    ]);
    await s.click('Add child'); await s.wait(.6);
    await s.still('blocks/designer-add', [], {crop: {x: 306, y: 34, width: 400, height: 656}, pad: 0});
  },
  'blocks/linked-values': async s => {
    await prepare(s, 'Rolling hills', {'procedural/fungi/red-cap.json': redCap});
    await open(s, 'Recipes', 'Red cap');
    await s.click('Object graph'); await s.roll();
    await s.say('Bend changes the shape after all the parts have grown.');
    await s.click('Modifier'); await s.click('Bend'); await s.quiet();
    await s.say('Limit the bend to the cap. The stalk stays in place.');
    await s.click('Add mask'); await s.click('Cap'); await s.wait(.6);
    await s.say('Preview the stage and step back to see the shape before it bent.');
    await s.click('Preview to here'); await s.click('Previous stage'); await s.wait(.7);
    await s.click('Next stage'); await s.click('Full result');
    await s.say('Give the bend a named value. Multiply takes two inputs.');
    await s.click('Value'); await s.type('Name', 'reach'); await s.click('Add value'); await s.click('Multiply');
    await s.say('Connect reach to Amount on the Bend node.');
    await s.click('Connect to'); await s.click('Bend'); await s.click('Amount');
    await s.click('Show all nodes'); await s.wait(.8);
    await s.say('Change the number and watch the cap move.');
    await amount(s, input('Value'), '9'); await s.wait(1);
    await s.click('Bypass formula'); await s.click('Enable formula'); await s.wait(.8);
  },
  'blocks/paint-mask': async s => {
    await prepare(s, 'Rolling hills', {'procedural/fungi/red-cap.json': redCap});
    await open(s, 'Recipes', 'Red cap');
    await s.click('Object graph'); await s.roll();
    await s.say('A painted mask limits a bend to part of the shape.');
    await s.click('Modifier'); await s.click('Bend'); await s.click('Add mask');
    await s.click('Paint mask'); await s.quiet();
    await s.wheel('Close brush', 280);
    await s.say('Draw through the cap from the front. Release to apply the bend.');
    await s.drag('Paint the silhouette', 88, 8, {x:.51, y:.14, seconds:1.7});
    await s.wait(.8); await s.drag('Paint the silhouette', -78, 10, {x:.9,y:.21,seconds:1.3});
    await s.say('Above sends the same brush strokes down through the model.');
    await s.click('Above'); await s.wait(1); await s.click('Front');
    await s.say('Erase a few cells or remove the painted selection.');
    await s.click('Erase'); await s.drag('Paint the silhouette', 0, 52, {x:.57,y:.07,seconds:1.3});
    await s.wait(.5); await s.click('Remove paint'); await s.click('Close brush'); await s.wait(.6);
  },
  'blocks/crown-profile': async s => {
    await prepare(s,'Rolling hills',oak(6));
    await open(s,'Trees','Blossom oak'); await part(s,'parts.0');
    await s.roll(); await s.say('Draw one edge of the crown. The other side follows it.');
    await s.drag('Draw crown profile', -96, -91, {x:.9, y:.83,seconds:2});
    await s.quiet(); await s.wait(.8);
    await s.say('Pull out the upper branches and narrow the base.');
    await s.drag('Draw crown profile', 95, -60, {x:.55, y:.86, seconds:1.7});
    await s.wait(1); await s.say('Use crown shape returns to the built-in outline.');
    await s.click('Use crown shape'); await s.wait(1);
  },
  'blocks/object-graph': async s => {
    const mushroom = make([mat('stalk', 'mushroom_stem'), mat('cap', 'red_mushroom_block')], [
      {role: 'stalk', stem: {length: 14, radius: 1.3, lean: 0}, children: [
        {role: 'cap', blob: {radius: 7, height: 3, depth: 0}},
      ]},
    ], {variants: 6, seed: 309});
    await prepare(s, 'Rolling hills', {'procedural/fungi/bent-cap.json': mushroom});
    await open(s, 'Recipes', 'Bent cap');
    await s.roll();
    await s.say('Open the object graph. The cap grows on the stem.');
    await s.click('Object graph');
    await s.wait(.8);
    await s.say('Add warp connects a noise to the whole mushroom.');
    await s.click('Add warp');
    await s.quiet();
    await s.say('Drag Shift X to bend the stalk and move the cap.');
    await s.drag('Shift X', 27, 0, {x: 35 / 64, y: .5, seconds: 2});
    await s.wait(.6);
    await s.say('Noise shows the pattern that moves the blocks.');
    await s.click('Edit warp noise');
    await s.wait(1);
    await s.say('Bypass warp shows the straight stalk again.');
    await s.click('Bypass warp');
    await s.wait(.9);
    await s.click('Enable warp');
    await s.wait(1);
  },
  'blocks/designer-build': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await list(s);
    await s.roll();
    await s.say('Make an empty recipe. New lists everything a pack can hold.');
    await s.click('New');
    await s.click(app => app.getByRole('button', {name: 'Recipe', exact: true}).last());
    await s.type(inDialog('Name'), 'Red cap');
    await start(s, 'Required fields only');
    await s.click('Create');
    await s.quiet();
    await s.say('It is empty. Add root puts a part on the ground.');
    await s.click('Add root');
    await s.say('A stem is a line that grows. It becomes the stalk.');
    await s.click('Add stem');
    await s.quiet();
    await amount(s, 'Length', '7');
    await s.say('Add child puts a part on the stem. It grows from the tip.');
    await s.click('Add child');
    await s.click('Add blob');
    await s.quiet();
    await s.say('Radius 4 and depth 0 make half a ball.');
    await amount(s, 'Radius', '4');
    await amount(s, 'Depth', '0');
    await s.say('Half a ball on a stalk: the shape of a mushroom is done.');
    await s.drag(canvas, 120, 20, {button: 'right', seconds: 1.6});
    await s.wait(1);
  },
  'blocks/designer-materials': async s => {
    await prepare(s, 'Rolling hills', {'procedural/fungi/red-cap.json': make([mat('main', 'stone')], [{stem: {length: 7}, children: [{blob: {radius: 4, depth: 0}}]}], {variants: 6})});
    await open(s, 'Recipes', 'Red cap');
    await s.roll();
    await s.say('Materials gives the parts their blocks.');
    await s.click('Materials');
    await s.click('Choose main block');
    await pick(s, 'mushroom_stem');
    await s.say('The cap needs a material of its own.');
    await s.click('Add role');
    await s.type('Role', 'cap');
    await s.click(app => app.getByRole('button', {name: 'Add role', exact: true}).last());
    await s.quiet();
    await s.click('Choose cap block');
    await pick(s, 'red_mushroom_block');
    await s.say('Select the blob and choose its role.');
    await part(s, 'parts.0.children.0');
    await s.click('Choose Role');
    await option(s, 'cap');
    await s.quiet();
    await s.say('A giant mushroom, with two parts and two materials.');
    await s.drag(canvas, 120, 20, {button: 'right', seconds: 1.6});
    await s.wait(1);
  },
  'blocks/designer-number': async s => {
    const needle = {role: 'rock', stem: {length: 12, radius: 1.6, lean: 0}};
    await prepare(s, 'Rolling hills', {'procedural/shapes/needles.json': make([mix('rock', ['stone', 'andesite'], 'SIMPLEX', 5)], [{role: 'rock', cluster: {layout: 'LINE', count: 5, radius: 12, facing: right, part: needle}}], {variants: 6})});
    await open(s, 'Recipes', 'Needles');
    await part(s, 'parts.0.cluster.part');
    await s.quiet();
    await s.roll();
    await s.say('These five needles are copies of one stem, all 12 blocks long.');
    await s.say('The pencil opens the other ways to write a number.');
    await s.click('Value of Length');
    await s.click('Range');
    await s.say('With a range, each copy draws a length of its own.');
    await s.type('Minimum value', '6');
    await s.type('Maximum value', '22');
    await s.click('Apply Length');
    await s.quiet();
    await s.wait(1.4);
    await s.say('Keyframes change a value along the stem. Taper is its thickness.');
    await s.click('Value of Taper');
    await s.click('Keyframes');
    await s.say('Left is the foot, right is the tip. Drag the tip down to 0.');
    await s.drag({x: 954, y: 115, width: 8, height: 8}, 0, 208, {seconds: 1.2});
    await s.wait(.8);
    await s.click('Apply Taper');
    await s.quiet();
    await s.say('Every needle ends in a point.');
    await s.wait(1.6);
  },
  'blocks/designer-library': async s => {
    await prepare(s, 'Rolling hills', {'procedural/fungi/red-cap.json': redCap, 'procedural/shapes/boulder.json': make([mix('rock', ['stone', 'andesite'], 'SIMPLEX', 5)], [{role: 'rock', field: {radius: 7, height: 7}}], {variants: 4})});
    await open(s, 'Recipes', 'Red cap');
    await part(s, 'parts.0');
    await s.roll();
    await s.say('Save part keeps the selected part, with everything on it.');
    await s.click('Save part');
    await s.type('Part name', 'Red mushroom');
    await s.click('Save to library');
    await s.quiet();
    await s.say('Open another recipe. This one is a boulder.');
    await s.type(app => app.locator('input[placeholder^="Search "]').first(), 'Boulder');
    await s.wait(.5);
    await s.click(await row(s, 'Open Boulder'));
    await s.quiet();
    if (!await s.has('Add child')) await s.click('Design');
    await s.say('Add child lists your saved parts below the shapes.');
    await s.click('Add child');
    await s.wheel({x: 420, y: 380, width: 440, height: 140}, 500);
    await s.click('Insert Red mushroom');
    await s.quiet();
    await s.say('The mushroom grows on the boulder. Its materials came along.');
    await s.drag(canvas, 120, 10, {button: 'right', seconds: 1.4});
    await s.click('Materials');
    await s.wait(1.4);
  },
  // Compare
  'blocks/compare': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Objects');
    await s.click('Young orange'); await s.click('Compare'); await s.quiet(); await s.wait(.6);
    await s.click('Right model'); await s.type('Search choices', 'Young amber poplar'); await s.wait(.4); await option(s, 'Young amber poplar'); await s.quiet(); await s.wait(.6);
    await s.click('Toggle sidebar'); await s.quiet(); await s.wait(.6);
    await s.frame.evaluate(() => document.activeElement?.blur()); await s.move({x: 700, y: 640, width: 20, height: 20}); await s.wait(.6);
    await s.still('blocks/compare', [
      ['Left model', 'Left'], ['Swap sides', 'Swap', 'above'], ['Right model', 'Right'], ['Open Right model', 'Open', 'above'], [{x: 778, y: 376, width: 250, height: 28}, 'Size'],
      [{x: 778, y: 414, width: 104, height: 26}, 'Blocks'], [{x: 1080, y: 414, width: 196, height: 220}, 'Counts', 'left'],
    ]);
  },
  'blocks/compare-two': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Objects');
    await s.click('Young orange'); await s.quiet();
    await s.roll();
    await s.say('Compare shows two models side by side.');
    await s.click('Compare');
    await s.quiet();
    await s.say('Click a name to choose the model for that side.');
    await s.click('Right model');
    await s.type('Search choices', 'Young amber poplar');
    await s.wait(.4);
    await option(s, 'Young amber poplar');
    await s.quiet();
    await s.say('Each side turns on its own.');
    await s.drag(app => app.locator('canvas').nth(1), 110, 10, {button: 'right', seconds: 1.4});
    await s.say('Change is the right number minus the left number.');
    await s.mark({x: 1064, y: 414, width: 208, height: 160}, 'Counts', {side: 'left'});
    await s.wait(.8);
    await s.say('Swap sides turns the comparison around.');
    await s.click('Swap sides');
    await s.quiet();
    await s.wait(1.2);
  },
  // Recipes
  'blocks/recipe-template': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await open(s, 'Trees', 'Young orange');
    await s.roll();
    await s.say('The plus button makes a new tree.');
    await s.click('New tree');
    await s.type(inDialog('Name'), 'Blossom oak');
    await s.say('Start with lists finished recipes. This one is a branching oak.');
    await start(s, 'Branching oak');
    await s.click('Create');
    await s.quiet();
    await s.say('The recipe grows six different oaks. Click one to look at it.');
    await s.click('Variant 2');
    await s.wait(.6);
    await s.say('The trunk is the first part. Make it taller.');
    await part(s, 'parts.0');
    await s.click('Value of Length');
    await s.type('Maximum value', '16');
    await s.type('Minimum value', '12');
    await s.click('Apply Length');
    await s.quiet();
    await s.say('Under Materials, give the leaves another block.');
    await s.click('Materials');
    await s.click('Choose crown block');
    await pick(s, 'cherry_leaves');
    await s.wait(.5);
    await s.drag(canvas, 120, 15, {button: 'right', seconds: 1.5});
    await s.wait(1);
  },
  'blocks/recipe-variants': async s => {
    await prepare(s, 'Rolling hills', oak(6));
    await open(s, 'Trees', 'Blossom oak');
    await s.roll();
    await s.say('One recipe, six variants. The world picks one for each tree.');
    await s.click('Variant 1'); await s.wait(.5);
    await s.click('Variant 3'); await s.wait(.5);
    await s.say('The Variants tab sets how many there are.');
    await s.click(app => app.getByRole('button', {name: 'Variants', exact: true}).first());
    await amount(s, input('Variants'), '12');
    await s.say('The seed decides what they look like. Try one before you keep it.');
    await amount(s, input('Preview seed'), '77');
    await s.wait(.6);
    await s.click('Use seed');
    await s.quiet();
    await s.say('Open the gallery to compare twelve sketches.');
    await s.click('Variant gallery'); await s.wait(.9); await s.click('Inspect variant 4'); await s.wait(.7);
    await s.click('Hide gallery');
    await s.say('Mutate changes all amounts a little. A lock keeps one of them.');
    await s.click('Trunk');
    await s.click('Mutate');
    await s.quiet(); await s.wait(.8);
    await s.click('Mutate');
    await s.quiet(); await s.wait(.8);
    await s.say('Undo brings the old numbers back.');
    await s.press('ControlOrMeta+z', {shown: 'Ctrl + Z'});
    await s.quiet();
    await s.wait(1.2);
  },
  'blocks/recipe-place': async s => {
    await prepare(s, 'Rolling hills', oak(12));
    await open(s, 'Trees', 'Blossom oak');
    await s.roll();
    await s.say('The Placement tab puts the recipe into the world.');
    await s.click('Placement');
    await s.say('Place object uses all variants. Place #0 uses only this one.');
    await s.click('Place object');
    await option(s, 'Rolling hills');
    await s.cut(async () => { await s.wait(1); await settle(s, .5); });
    await s.say('Chance 1 and density 2 give two trees in every chunk.');
    await s.type('Chance per chunk', '1');
    await s.type('Density per chunk', '2');
    await s.cut(async () => { await s.wait(1); await settle(s, 1); });
    await s.wheel(trial, -900);
    await s.wait(1);
    await s.click('Add placement');
    await s.quiet();
    await s.say('Open the 3D world to see the forest.');
    await s.click('Views', {after: .5});
    await s.click(await row(s, '3D world'));
    await settle(s, 1.4);
    await s.wheel({x: 700, y: 380, width: 80, height: 80}, -500);
    await s.wait(1.6);
  },
  'blocks/recipe-templates': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    for (const template of ['Branching oak', 'Tall spruce', 'Willow', 'Palm', 'Mangrove', 'Jungle giant', 'Umbrella tree', 'Balloon tree', 'Bush', 'Boulder', 'Crystal fan', 'Stalactite', 'Stone arch', 'Basalt spires', 'Giant mushroom', 'Giant hand', 'Cupped hand', 'Almost touching hands', 'Fitted gallery']) {
      const isTree = ['Branching oak', 'Tall spruce', 'Willow', 'Palm', 'Mangrove', 'Jungle giant', 'Umbrella tree', 'Balloon tree'].includes(template);
      await list(s);
      await s.click('New', {after: .4});
      await s.click(app => app.getByRole('button', {name: isTree ? 'Tree' : 'Recipe', exact: true}).last(), {after: .4});
      await s.type(inDialog('Name'), 'My ' + template.toLowerCase(), {pace: .01});
      await start(s, template);
      await s.click('Create'); await s.quiet(); await alone(s, 'My ' + template.toLowerCase()); await s.wait(.6);
      await portrait(s, 'blocks/template-' + template.toLowerCase().replaceAll(' ', '-'), {width: 420, height: 380});
    }
  },
  'blocks/recipe-wear': async s => {
    const old = {...make(house, [{building: {width: 13, depth: 9, storeys: 2, frames: ['CORNERS'], windows: [{width: 1, height: 2}], doors: [{porch: 'NONE'}]}}]), wear: {decay: 0, rubble: .4}};
    await prepare(s, 'Rolling hills', {'procedural/sites/old-house.json': old});
    await open(s, 'Recipes', 'Old house');
    for (const decay of [0, .3, .6, .9]) {
      await (await s.find('Decay')).fill(String(decay)); await s.quiet(); await s.wait(.6);
      await portrait(s, `blocks/recipe-decay-${Math.round(decay * 100)}`, {width: 700, height: 560});
    }
  },
  'blocks/recipe-themes': async s => {
    const themes = [['stone', 'stone_bricks', 'polished_andesite'], ['desert', 'cut_sandstone', 'smooth_sandstone'], ['nether', 'nether_bricks', 'polished_blackstone']];
    const stones = ([stone, base]) => [mat('stone', stone), mat('base', base)];
    await prepare(s, 'Rolling hills', {'procedural/sites/waystone.json': {variants: 12, seed: 1337, params: [{name: 'height', whole: true, value: [3, 7]}], themes: themes.map(([name, ...blocks]) => ({name, materials: stones(blocks)})), materials: stones(themes[0].slice(1)),
      parts: [{role: 'base', box: {width: 3, height: 1, depth: 3}, children: [{role: 'stone', choose: [{weight: 2, part: {stem: {length: {param: 'height'}, section: 'SQUARE', lean: 0}}}, {part: {box: {width: 3, height: {param: 'height'}, depth: 3, taper: .2}}}]}]}]}});
    await open(s, 'Recipes', 'Waystone', 'Themes');
    await s.still('blocks/recipe-themes', [], {crop: {x: 482, y: 80, width: 790, height: 622}, pad: 0});
    await s.click('Params'); await s.wait(.4);
    await s.still('blocks/recipe-params', [], {crop: {x: 900, y: 82, width: 372, height: 180}, pad: 0});
  },
  // Blocks and mods
  'blocks/blocks-view': async s => {
    await prepare(s, 'Rolling hills', {
      'blocks/mossy-path.json': {block: 'minecraft:mossy_cobblestone_stairs', data: {facing: 'east'}, backup: {block: 'minecraft:cobblestone_stairs'}},
      'biomes/starter.json': biome => ({...biome, layers: [{palette: [{block: 'minecraft:grass_block', weight: 8}, {block: 'mossy-path'}]}, ...biome.layers]}),
    });
    await open(s, 'Blocks', 'Mossy path');
    await s.still('blocks/blocks-view', [
      [{x: 234, y: 83, width: 28, height: 28}, 'New', 'left'], ['Edit block and states', 'Edit'], [{x: 500, y: 120, width: 220, height: 240}, 'Picture'], [{x: 280, y: 398, width: 664, height: 180}, 'States'],
      [{x: 970, y: 168, width: 300, height: 30}, 'Weight'], [{x: 970, y: 244, width: 300, height: 90}, 'Backup'], ['Add tile data', 'Tile'],
    ]);
  },
  'blocks/blocks-backup': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await list(s);
    await s.roll();
    await s.say('An entry for a block gives it a name of its own in the pack.');
    await s.click('New');
    await s.click(app => app.getByRole('button', {name: 'Block', exact: true}).last());
    await s.type(inDialog('Name'), 'Amber floor');
    await s.click('Create');
    await s.quiet();
    await s.click('Design');
    await s.say('This one uses a block of a mod. Type its full name.');
    await s.click('Edit block and states');
    await s.type('Find a block', 'amberworks:amber_tiles');
    await s.click('Select amberworks:amber_tiles');
    await s.wait(.4);
    await s.click('Use block');
    await s.quiet();
    await s.say('Without the mod that block does not exist. Choose a backup.');
    await s.click('Choose backup');
    await pick(s, 'orange_terracotta');
    await s.wait(.6);
    await s.cut(() => open(s, 'Biomes', 'Rolling hills', 'Materials'));
    await s.say('In the materials of a biome, Pack blocks shows the blocks of your pack.');
    await s.click('Add material');
    await s.click(app => app.getByRole('button', {name: /^Pack blocks/}).first());
    await s.wait(.4);
    await s.click(app => app.getByRole('button', {name: /amber.floor/i}).first());
    await s.wait(.5);
    await s.click('Use block');
    await s.quiet();
    await s.wait(1.4);
  },
});

// Mods and datapacks
const tints = {amber: [226, 132, 22], stone: [122, 118, 114], bark: [110, 66, 34], leaf: [232, 160, 44], stem: [78, 132, 52], jet: [44, 38, 48]};
/** A picture of 16 by 16 pixels. [paint] gives each pixel a color and how bright it is. */
const texture = paint => {
  const pixels = [];
  for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
    const [color, light, solid = true] = paint(x, y, seed => (crc(Buffer.from([x, y, seed])) & 255) / 255);
    pixels.push(...color.map(part => Math.max(0, Math.min(255, Math.round(part * light)))), solid ? 255 : 0);
  }
  return require('sharp')(Buffer.from(pixels), {raw: {width: 16, height: 16, channels: 4}}).png().toBuffer();
};
const paints = {
  amber_ore: (x, y, grain) => [[4, 4], [11, 3], [7, 10], [2, 12], [13, 11]].some(([a, b]) => Math.hypot(x - a, y - b) < 1.9) ? [tints.amber, .85 + grain(1) * .4] : [tints.stone, .85 + grain(2) * .25],
  jet_ore: (x, y, grain) => [[3, 6], [10, 5], [6, 12], [13, 12]].some(([a, b]) => Math.hypot(x - a, y - b) < 2.2) ? [tints.jet, .8 + grain(1) * .6] : [tints.stone, .85 + grain(2) * .25],
  amber_tiles: (x, y, grain) => [tints.amber, x % 8 === 7 || y % 8 === 7 ? .5 : ((x >> 3) + (y >> 3)) % 2 ? .92 + grain(3) * .08 : .74 + grain(3) * .08],
  polished_amber: (x, y, grain) => [tints.amber, x === 0 || y === 0 ? 1.18 : x === 15 || y === 15 ? .62 : .94 + grain(4) * .07],
  amber_bricks: (x, y, grain) => [tints.amber, y % 4 === 3 || (x + (y >> 2) % 2 * 4) % 8 === 7 ? .5 : .82 + grain(5) * .14],
  amberwood_log: (x, y, grain) => [tints.bark, .7 + (crc(Buffer.from([x])) & 255) / 510 + grain(6) * .12],
  amberwood_leaves: (x, y, grain) => [tints.leaf, .62 + grain(7) * .5, grain(8) > .16],
  amber_bell: (x, y, grain) => y > 6 ? [tints.stem, .8 + grain(9) * .3, Math.abs(x - 7.5) < 1 || y > 10 && Math.abs(Math.abs(x - 7.5) - (y - 10)) < 1] : [tints.amber, .85 + grain(9) * .3, Math.hypot(x - 7.5, (y - 4) * 1.2) < 3.6],
  amber: (x, y, grain) => [tints.amber, x + y < 13 ? 1.12 : .8 + grain(10) * .1, Math.hypot(x - 7.5, y - 7.5) + grain(11) < 5.8],
};
/** Amberworks is made up. It has an ore, flowers, a tree, a biome, blocks and an item. */
const amberworks = async () => {
  const id = 'amberworks', of = name => id + ':' + name, files = {};
  const cubes = ['amber_ore', 'jet_ore', 'amber_tiles', 'polished_amber', 'amber_bricks', 'amberwood_log', 'amberwood_leaves'];
  const words = name => name.replaceAll('_', ' ').replace(/^./, first => first.toUpperCase());
  const state = name => ({type: 'minecraft:simple_state_provider', state: {Name: of(name)}});
  const onLand = count => [{type: 'minecraft:count', count}, {type: 'minecraft:in_square'}, {type: 'minecraft:heightmap', heightmap: 'MOTION_BLOCKING_NO_LEAVES'}, {type: 'minecraft:biome'}];
  const ore = (name, size, count, top) => [{type: 'minecraft:ore', config: {size, discard_chance_on_air_exposure: 0, targets: [{target: {predicate_type: 'minecraft:tag_match', tag: 'minecraft:stone_ore_replaceables'}, state: {Name: of(name)}}]}},
    [{type: 'minecraft:count', count}, {type: 'minecraft:in_square'}, {type: 'minecraft:height_range', height: {type: 'minecraft:uniform', min_inclusive: {absolute: 0}, max_inclusive: {absolute: top}}}, {type: 'minecraft:biome'}]];
  const features = {
    amber_ore: ore('amber_ore', 9, 14, 70), jet_ore: ore('jet_ore', 17, 8, 40),
    amber_bells: [{type: 'minecraft:simple_block', config: {to_place: state('amber_bell')}}, onLand(6)],
    amberwood: [{type: 'minecraft:tree', config: {
      minimum_size: {type: 'minecraft:two_layers_feature_size', limit: 1, lower_size: 0, upper_size: 1}, decorators: [],
      trunk_provider: state('amberwood_log'), foliage_provider: state('amberwood_leaves'), dirt_provider: {type: 'minecraft:simple_state_provider', state: {Name: 'minecraft:dirt'}},
      trunk_placer: {type: 'minecraft:straight_trunk_placer', base_height: 5, height_rand_a: 2, height_rand_b: 0},
      foliage_placer: {type: 'minecraft:blob_foliage_placer', radius: 2, offset: 0, height: 3},
    }}, onLand(3)],
  };
  const everywhere = {ores: [['amber_ore', 'jet_ore'], 'underground_ores'], bells: [['amber_bells'], 'vegetal_decoration']};
  const entries = {
    [`assets/${id}/lang/en_us.json`]: {...Object.fromEntries([...cubes, 'amber_bell'].map(name => [`block.${id}.${name}`, words(name)])), [`item.${id}.amber`]: 'Amber', [`biome.${id}.amber_grove`]: 'Amber grove'},
    [`data/${id}/worldgen/biome/amber_grove.json`]: {temperature: .7, downfall: .6, has_precipitation: true, spawners: {}, spawn_costs: {}, carvers: [],
      effects: {sky_color: 0xf2b45c, fog_color: 0xf6d7a4, water_color: 0x3f9f98, water_fog_color: 0x1d4f4b, grass_color: 0xc9a43c, foliage_color: 0xd8942c},
      features: [[], [], [], [], [], [], [], [], [], [of('amberwood')]]},
    [`data/minecraft/tags/worldgen/biome/is_overworld.json`]: {values: [of('amber_grove')]},
  };
  for (const [name, [feature, placement]] of Object.entries(features)) {
    entries[`data/${id}/worldgen/configured_feature/${name}.json`] = feature;
    entries[`data/${id}/worldgen/placed_feature/${name}.json`] = {feature: of(name), placement};
  }
  for (const [name, [added, step]] of Object.entries(everywhere)) entries[`data/${id}/neoforge/biome_modifier/${name}.json`] = {type: 'neoforge:add_features', biomes: '#minecraft:is_overworld', features: added.map(of), step};
  for (const name of [...cubes, 'amber_bell']) {
    const shape = name === 'amber_bell' ? {parent: 'minecraft:block/cross', textures: {cross: of('block/' + name)}} : {parent: 'minecraft:block/cube_all', textures: {all: of('block/' + name)}};
    entries[`assets/${id}/blockstates/${name}.json`] = {variants: {'': {model: of('block/' + name)}}};
    entries[`assets/${id}/models/block/${name}.json`] = shape;
    entries[`assets/${id}/items/${name}.json`] = {model: {type: 'minecraft:model', model: of('block/' + name)}};
  }
  entries[`assets/${id}/items/amber.json`] = {model: {type: 'minecraft:model', model: of('item/amber')}};
  entries[`assets/${id}/models/item/amber.json`] = {parent: 'minecraft:item/generated', textures: {layer0: of('item/amber')}};
  for (const [file, entry] of Object.entries(entries)) files[file] = Buffer.from(JSON.stringify(entry));
  for (const [name, paint] of Object.entries(paints)) files[`assets/${id}/textures/${name === 'amber' ? 'item' : 'block'}/${name}.png`] = await texture(paint);
  files['META-INF/neoforge.mods.toml'] = Buffer.from(`modLoader="javafml"\nloaderVersion="[1,)"\nlicense="MIT"\n[[mods]]\nmodId="${id}"\nversion="2.1.0"\ndisplayName="Amberworks"\n`);
  return zipOf(files);
};
/** Adds Amberworks to the project, as a person does it. */
const addAmberworks = async s => {
  const folder = fs.mkdtempSync(join(tmpdir(), 'mod-')), file = join(folder, 'amberworks-2.1.0.jar');
  fs.writeFileSync(file, await amberworks());
  await s.choose('Add mod or datapack', file);
  await s.find('Remove Amberworks');
  await s.quiet();
  fs.rmSync(folder, {recursive: true, force: true});
};
Object.assign(module.exports, {
  'blocks/mods-view': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await list(s, 'Mods and datapacks');
    await addAmberworks(s);
    await s.click('Amber ore: Iris');
    await s.quiet();
    await s.still('blocks/mods-view', [
      [{x: 306, y: 82, width: 178, height: 28}, 'Name'], ['Update Amberworks from a file', 'Update', 'left'], ['Remove Amberworks', 'Remove', 'foot'],
      [await around(s, 'Ores', 'Items'), 'Tabs'], [{x: 276, y: 154, width: 994, height: 28}, 'Search', 'within'], [await around(s, 'Jet ore: Mod', 'Jet ore: Off'), 'Choice', 'left'],
    ]);
  },
  'blocks/mods-add': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await list(s, 'Mods and datapacks');
    await s.roll();
    await s.say('Choose the jar file of a mod. Studio reads what it has.');
    await addAmberworks(s);
    await s.wait(1);
    await s.say('Click Iris beside an ore. It then grows in the biomes of your pack.');
    await s.click('Amber ore: Iris');
    await s.quiet();
    await s.wait(1);
    await s.say('A biome of the mod goes into one of your regions.');
    await s.click('Biomes');
    await s.click('Add Amber grove to region');
    await s.wait(.8);
    await s.click('Add to 1 region');
    await s.quiet();
    await s.wait(1);
    await s.say('Mix in gives blocks of the mod a share of a block that you have.');
    await s.click('Blocks');
    await s.click('Select');
    await s.click('Select Amber tiles');
    await s.click('Select Polished amber');
    await s.click('Mix in');
    await s.wait(1.2);
    await s.click(app => app.getByRole('button', {name: /^Mix into \d+ files$/}).first());
    await s.quiet();
    await s.wait(.5);
    await s.say('The map has the Amber grove between your own biomes.');
    await view(s, 'Map');
    await s.move('Amber grove');
    await s.wait(1.4);
  },
});
