// Terrain shapes, image maps, creatures, uses and load layers.
const fs = require('node:fs'), {crc32} = require('node:zlib'), {tmpdir} = require('node:os'), {dirname, join} = require('node:path');

// Packs made for one picture

function zip(files) {
  const parts = [], list = [];
  let at = 0;
  for (const [name, content] of Object.entries(files)) {
    const data = Buffer.isBuffer(content) ? content : Buffer.from(JSON.stringify(content, null, 2)), path = Buffer.from(name);
    const facts = Buffer.alloc(26);
    facts.writeUInt16LE(20, 0);
    facts.writeUInt16LE(0x21, 8);
    facts.writeUInt32LE(crc32(data), 10);
    facts.writeUInt32LE(data.length, 14);
    facts.writeUInt32LE(data.length, 18);
    facts.writeUInt16LE(path.length, 22);
    const place = Buffer.alloc(14);
    place.writeUInt32LE(at, 10);
    parts.push(Buffer.from('PK\x03\x04', 'latin1'), facts, path, data);
    list.push(Buffer.from('PK\x01\x02\x14\x00', 'latin1'), facts, place, path);
    at += 30 + path.length + data.length;
  }
  const names = Buffer.concat(list), end = Buffer.alloc(22), count = Object.keys(files).length;
  end.write('PK\x05\x06', 'latin1');
  end.writeUInt16LE(count, 8);
  end.writeUInt16LE(count, 10);
  end.writeUInt32LE(names.length, 12);
  end.writeUInt32LE(at, 16);
  return Buffer.concat([...parts, names, end]);
}

const block = name => ({block: 'minecraft:' + name});
const layer = (style, more = {}) => ({seed: 12, style: typeof style === 'string' ? {style} : style, ...more});
const generator = (composite, more = {}) => ({
  seed: 310, interpolator: {function: 'BILINEAR_STARCAST_6', horizontalScale: 7}, composite: [composite].flat(), ...more,
});

/** Amber Hills with one grass biome, its generators and whatever else a scene needs. */
function amber({generators = {hills: generator(layer({style: 'SIMPLEX', zoom: 2}))}, links, biome = {}, dimension = {}, region = {}, files = {}} = {}) {
  const pack = {
    'dimensions/amber-hills.json': {
      name: 'Amber Hills', version: 1, mode: {type: 'OVERWORLD'}, regions: ['meadows'],
      logicalHeight: 384, dimensionHeight: {min: -64, max: 320}, ...dimension,
    },
    'regions/meadows.json': {name: 'Meadows', landBiomes: ['meadow'], seaBiomes: ['meadow'], shoreBiomes: ['meadow'], ...region},
    'biomes/meadow.json': {
      name: 'Amber Meadow', derivative: 'minecraft:plains', vanillaDerivative: 'minecraft:plains',
      layers: [{palette: [block('grass_block')]}, {minHeight: 3, maxHeight: 4, palette: [block('dirt')]}, {minHeight: 60, maxHeight: 60, palette: [block('stone')]}],
      generators: links ?? [{generator: Object.keys(generators)[0], min: 4, max: 54}],
      ...biome,
    },
    ...Object.fromEntries(Object.entries(generators).map(([key, value]) => ['generators/' + key + '.json', value])),
    ...files,
  };
  return Object.fromEntries(Object.entries(pack).map(([path, value]) => ['amber-hills/' + path, value]));
}

async function load(s, files) {
  const file = join(fs.mkdtempSync(join(tmpdir(), 'pack-')), 'amber-hills.zip');
  fs.writeFileSync(file, zip(files));
  try { await s.load(file); } finally { fs.rmSync(dirname(file), {recursive: true, force: true}); }
}

// Finding the way

const input = label => app => app.locator(`input[name="${label}"], input[aria-label="${label}"]`).first();
const inDialog = label => app => app.getByLabel(label, {exact: true}).last();
const option = (s, text) => s.click(app => app.getByRole('option').filter({hasText: text}).first());
const titled = key => (key[0].toUpperCase() + key.slice(1)).replaceAll('-', ' ');
const canvas = app => app.locator('canvas').first();
/** Waits for the picture. The film shows the first second of it. */
const settle = async (s, seconds = .8) => {
  const busy = () => s.frame.evaluate(() => /Drawing |Planning water|Partial coverage|so far|Updating…|Refining…|Sampling…|Loading terrain|\/ 1,024 chunks/.test(document.body.innerText));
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
    // A long list has only the rows that it shows.
    if (i > 8 && i % 4 === 0) await s.frame.evaluate(() => {
      let list = document.elementFromPoint(120, 450);
      while (list && list.scrollHeight <= list.clientHeight + 1) list = list.parentElement;
      if (list) list.scrollTop = list.scrollTop + list.clientHeight >= list.scrollHeight - 2 ? 0 : list.scrollTop + list.clientHeight * .8;
    });
  }
  throw new Error(`The list has no ${name}`);
};
/** Shows the kinds of the pack, or the entries of one. */
const list = async (s, kind) => {
  await s.click('Pack', {after: .3});
  while (await s.has('Back to Pack')) await s.click('Back to Pack', {after: .3});
  if (kind) await s.click(await row(s, kind), {after: .3});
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
/** Opens an entry of the pack on one of its tabs, or its editor on one of the editor's tabs. */
const open = async (s, kind, entry, tab, page = 'Design') => {
  if (kind) await list(s, kind);
  if (entry) await s.click(await row(s, 'Open ' + entry), {after: .3});
  await s.quiet();
  await alone(s, entry);
  await s.click(page, {after: .3});
  if (tab) await s.click(tab, {after: .3});
  await settle(s, .5);
};
const view = async (s, name) => {
  await s.click('Views', {after: .3});
  await s.click(await row(s, name), {after: .3});
  await settle(s);
};
/** Chooses a style in the open list of noise styles. */
const style = async (s, text, name = text.toUpperCase()) => {
  await s.type('Search choices', text);
  await s.click(app => app.getByRole('option').filter({hasText: new RegExp('^' + name)}).first());
};
/** The space that several things take up together. */
const around = async (s, ...targets) => {
  const boxes = [];
  for (const target of targets) boxes.push(await s.area(target));
  const x = Math.min(...boxes.map(box => box.x)), y = Math.min(...boxes.map(box => box.y));
  return {x, y, width: Math.max(...boxes.map(box => box.x + box.width)) - x, height: Math.max(...boxes.map(box => box.y + box.height)) - y};
};
/** A heading with a number behind it. */
const heading = name => app => app.getByText(new RegExp(`^${name}\\s+\\d+$`)).first();
/** The place in a picture with the highest [score], such as the lightest or the reddest one. */
const spot = async (s, target, score, cells = 24) => {
  const box = await s.area(target);
  const shot = await s.page.screenshot({clip: await s.onFilm(box)});
  const data = await require('sharp')(shot).removeAlpha().resize(cells, cells, {fit: 'fill'}).blur(1).raw().toBuffer();
  let most = -Infinity, at;
  for (let y = 3; y < cells - 3; y++) for (let x = 3; x < cells - 3; x++) {
    const value = score(...data.subarray((y * cells + x) * 3, (y * cells + x) * 3 + 3));
    if (value > most) [most, at] = [value, {x: box.x + (x + .5) / cells * box.width - 6, y: box.y + (y + .5) / cells * box.height - 6, width: 12, height: 12}];
  }
  return at;
};
/** Switches the open map to one of its layers. */
const tab = async (s, name) => {
  await s.click(name, {after: .3});
  await settle(s, .4);
};
const field = {x: 290, y: 120, width: 640, height: 530};
/** Moves the map to a place, off camera. */
const place = async (s, x, z, scale) => {
  await s.click('Position', {after: .3});
  for (const [name, value] of [['Block X', x], ['Block Z', z], ['Blocks per pixel', scale]]) await inDialog(name)(s.app).fill(String(value));
  await s.click('Go to position', {after: .4});
  await settle(s);
};

// Terrain shapes

const picture = app => app.getByLabel('Noise samples', {exact: true}).first();
const relief = app => app.getByLabel('Noise terrain', {exact: true}).first();
/** A square in the middle of the picture. */
const square = async (s, target = picture) => {
  const box = await s.area(target), side = Math.min(box.width, box.height);
  return {x: box.x + (box.width - side) / 2, y: box.y + (box.height - side) / 2, width: side, height: side};
};
/** The values under the picture. */
const below = async s => {
  const box = await s.area(picture);
  return {x: box.x + 4, y: box.y + box.height + 2, width: box.width - 8, height: 78};
};
/** The settings beside the picture, down to [bottom]. */
const right = bottom => ({x: 942, y: 77, width: 338, height: bottom - 77});
const range = async (s, blocks) => {
  await s.click('View');
  await s.type(input('Span in blocks'), blocks, {enter: true});
};
/** One picture of the noise for each terrain shape, all from the same place. */
async function noises(s, prefix, generators, {span = 256, colors = 'Grayscale', lifted = false, whole = false, files} = {}) {
  await load(s, amber({generators, files}));
  const names = Object.keys(generators);
  await open(s, 'Terrain shapes', titled(names[0]));
  await s.click(colors);
  await range(s, span);
  if (lifted) await s.click('3D');
  for (const [i, name] of names.entries()) {
    if (i) await open(s, '', titled(name));
    await settle(s, .3);
    await s.page.mouse.move(5, 5);
    await s.still(`generators/${prefix}-${name}`, [], {crop: lifted ? relief : whole ? await square(s) : picture, pad: 0});
  }
}

const land = {x: 400, y: 130, width: 750, height: 464};
/** The 3D world of a pack. */
async function world(s, name, files, {tilt = -28} = {}) {
  await load(s, files);
  await view(s, '3D world');
  await settle(s, .6);
  // The browser refuses image maps for heights, biomes and noise. Only Iris itself draws them.
  if (await s.frame.evaluate(() => /does not show|needs the engine/.test(document.body.innerText))) throw new Error('The browser does not draw this world');
  await s.drag({x: 460, y: 160, width: 600, height: 400}, 0, tilt, {button: 'right', seconds: .3});
  await settle(s, .6);
  await s.still('generators/' + name, [], {crop: land, pad: 0});
}

const simplex = (more = {}, style = {}) => ({seed: 279, style: {style: 'SIMPLEX', ...style}, ...more});
const wide = {zoom: 2.5};
/** The same hills with cliffs. Iris adds the cliff heights to the seed, so the layer seed takes them out again. */
const cliffs = (min, max, more = {}) => generator(
  simplex({seed: 279 + Math.trunc(min * 10 + 10 + max * 310) - 10}, wide), {cliffHeightMin: min, cliffHeightMax: max, ...more});
const grain = opacity => ({seed: 40, style: {style: 'STATIC'}, opacity});
/** The hills of the before and after pictures. Water fills what lies under Y 63. */
const shore = (more, style, extra) => amber({
  generators: {hills: generator(simplex(more, {zoom: 2, ...style}), extra)}, links: [{generator: 'hills', min: -44, max: 84}],
});
/** Terrain shapes with one layer of a style each. */
const styled = names => Object.fromEntries(names.map(name => [name, generator({seed: 279, style: {style: name.toUpperCase().replaceAll('-', '_')}})]));

// Image maps

const png = async (size, color, channels = 1) => {
  const raw = Buffer.alloc(size * size * channels);
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
    const value = color((x + .5) / size * 2 - 1, (y + .5) / size * 2 - 1);
    [value].flat().forEach((v, c) => { raw[(y * size + x) * channels + c] = Math.max(0, Math.min(255, Math.round(v))); });
  }
  const sharp = require('sharp');
  const image = sharp(raw, {raw: {width: size, height: size, channels}});
  return (channels === 1 ? image.toColourspace('b-w') : image).png({palette: false}).toBuffer();
};
/** Smooth bumps between 0 and 1. */
const bumps = (x, y) => {
  let sum = 0, weight = 0;
  for (const [scale, share] of [[2.2, 1], [5, .45], [11, .2], [23, .1]]) {
    sum += share * (Math.sin(x * scale + 1.7 * Math.cos(y * scale * .8 + 2)) * Math.cos(y * scale * 1.1 + 1.3 * Math.sin(x * scale * .7 + .5)) * .5 + .5);
    weight += share;
  }
  return sum / weight;
};
const coast = (x, y) => Math.hypot(x * .95 + .16 * Math.sin(y * 3 + 1), y * 1.1 + .2 * Math.sin(x * 2.6 + .4)) + .09 * Math.sin(x * 5 + 1) * Math.cos(y * 4.3) + .04 * Math.sin(y * 11 + x * 7);
const island = (x, y) => 255 * Math.min(1, Math.max(0, 1 - coast(x, y) / .78) ** .8 * (.98 * bumps(x, y) + .5));
const zones = (x, y) => {
  const d = coast(x, y);
  return d > .74 ? [29, 78, 216] : d > .65 ? [221, 184, 146] : bumps(x, y) > .52 ? [45, 106, 79] : [216, 162, 58];
};
const at96 = {sourceOrigin: {x: 96, z: 96}, outOfBounds: 'CLAMP'};
const heights = more => ({source: 'island', type: 'GRAYSCALE_HEIGHT', sampling: 'BILINEAR', minimumHeight: 40, maximumHeight: 130, ...at96, ...more});
const biomes = () => {
  const biome = (name, top) => ({name, derivative: 'minecraft:plains', layers: [{palette: [block(top)]}], generators: [{generator: 'hills', min: 4, max: 40}]});
  return {
    'biomes/forest.json': biome('Forest', 'moss_block'), 'biomes/steppe.json': biome('Steppe', 'coarse_dirt'),
    'biomes/beach.json': biome('Beach', 'sand'), 'biomes/sea.json': biome('Sea', 'gravel'),
  };
};
const places = {landBiomes: ['meadow', 'forest', 'steppe'], seaBiomes: ['sea'], shoreBiomes: ['beach']};

const side = {x: 928, y: 77, width: 352, height: 586};
/** An image map with the name of its picture. */
const mapped = name => name + ' · Image map';
const drawing = app => app.getByLabel('World sampling', {exact: true}).first();
/** The world side of several image maps, one picture each. A camera is how many steps to zoom out and how far the picture lies to the east. */
async function images(s, maps, cameras = {}) {
  await load(s, amber({
    dimension: {worldBoundary: {size: 192}},
    files: {
      'images/island.png': await png(192, island), 'images/zones.png': await png(192, zones, 3), 'images/tiny.png': await png(12, island),
      'images/noisy.png': await png(192, (x, y) => island(x, y) * (.75 + .5 * (Math.abs(Math.sin(x * 9973 + y * 7919) * 43758.5453) % 1))),
      'images/arrow.png': await png(192, (x, y) => (Math.abs(x) < .16 && y > -.3 && y < .75) || (y <= -.3 && y > -.8 && Math.abs(x) < (y + .8) * 1.1) || (x > 0 && x < .55 && y > .45 && y < .62) ? 255 : 40),
      ...Object.fromEntries(Object.entries(maps).map(([key, value]) => ['image-maps/' + key + '.json', value])),
    },
  }));
  for (const [i, name] of Object.keys(maps).entries()) {
    await open(s, i ? '' : 'Image maps', ['arrow', 'noisy'].includes(name) ? mapped(titled(name)) : titled(name));
    if (!i && !Object.keys(cameras).length) await s.click('World boundary');
    const [steps = 0, east = 0] = cameras[name] ?? [];
    if (steps) await s.move(drawing);
    for (let step = 0; step < steps; step++) { await s.page.mouse.wheel(0, 100); await s.wait(.2); }
    if (east) await s.drag(drawing, east * (await s.area(drawing)).width / (215 / .8 ** steps), 0, {seconds: .3});
    await s.page.mouse.move(5, 5);
    await settle(s, .3);
    await s.still('generators/map-' + name, [], {crop: drawing, pad: 0});
  }
}

/** The island as a 500 block wide map in the middle of the first 3D region, with [bindings] in the dimension. */
const bound = async bindings => {
  const middle = {blocksPerPixel: 2.6, ...at96, origin: {x: 256, z: 256}}, zone = (source, colors) => ({source, type: 'COLOR_MAP', ...middle, unknownColor: 'IGNORE', colors});
  return amber({
    region: places, dimension: {imageMaps: bindings}, files: {
      ...biomes(), 'images/island.png': await png(192, island), 'images/zones.png': await png(192, zones, 3),
      'images/inlet.png': await png(192, (x, y) => 255 * Math.max(0, Math.min(1, 3.5 - Math.hypot(x, y) * 3.6))),
      'images/arrow.png': await png(192, (x, y) => (Math.abs(x) < .16 && y > -.3 && y < .75) || (y <= -.3 && y > -.8 && Math.abs(x) < (y + .8) * 1.1) ? [255, 255, 255] : [0, 0, 0], 3),
      'image-maps/island.json': heights(middle), 'image-maps/inlet.json': {source: 'inlet', type: 'GRAYSCALE_MASK', ...middle, sampling: 'BILINEAR'},
      'image-maps/zones.json': zone('zones', {'#1D4ED8': 'sea', '#DDB892': 'beach', '#2D6A4F': 'forest', '#D8A23A': 'steppe'}),
      'image-maps/arrow.json': zone('arrow', {'#FFFFFF': 'minecraft:white_concrete'}),
    },
  });
};
const bind = (map, application, more = {}) => ({key: map, map, application, ...more});

// Creatures

/** A fixed object from blocks at X, Y and Z. */
function iob(blocks) {
  const parts = [], size = i => Math.max(...blocks.map(b => b[i])) + 1;
  const int = n => { const b = Buffer.alloc(4); b.writeInt32BE(n); parts.push(b); };
  const short = n => { const b = Buffer.alloc(2); b.writeInt16BE(n); parts.push(b); };
  const text = s => { short(s.length); parts.push(Buffer.from(s, 'latin1')); };
  const names = [...new Set(blocks.map(b => b[3]))];
  int(size(0)); int(size(1)); int(size(2));
  text('Iris V2 IOB;');
  short(names.length);
  names.forEach(name => text('minecraft:' + name));
  int(blocks.length);
  for (const [x, y, z, name] of blocks) { short(x - (size(0) >> 1)); short(y - (size(1) >> 1)); short(z - (size(2) >> 1)); short(names.indexOf(name)); }
  int(0);
  return Buffer.concat(parts);
}
const shrine = () => {
  const blocks = [];
  for (let x = 0; x < 9; x++) for (let z = 0; z < 9; z++) {
    const corner = x % 8 === 0 && z % 8 === 0;
    blocks.push([x, 0, z, x === 4 && z === 4 ? 'chiseled_stone_bricks' : (x * 7 + z * 5) % 4 ? 'stone_bricks' : 'mossy_stone_bricks']);
    if (corner) for (let y = 1; y < 2 + (x + z * 2) / 5; y++) blocks.push([x, y, z, 'cobblestone_wall']);
  }
  return iob(blocks);
};
const people = () => ({
  'spawners/hills/guard.json': {group: 'NORMAL', maxEntitiesPerChunk: 2, timeBlock: {startHour: 20, endHour: 5}, spawns: [{entity: 'hills/guard', rarity: 1, minSpawns: 1, maxSpawns: 2}]},
  'entities/hills/guard.json': {type: 'minecraft:skeleton', customName: 'Hill Guard', surface: 'LAND', helmet: {type: 'minecraft:iron_helmet', rarity: 4}, loot: {tables: ['hills/guard']}},
  'entities/hills/sheep.json': {type: 'minecraft:sheep', surface: 'ANIMAL'},
  'loot/hills/guard.json': {name: 'Hill Guard', minPicked: 1, maxPicked: 2, maxTries: 8, loot: [
    {type: 'minecraft:bone', rarity: 1, minAmount: 1, maxAmount: 3}, {type: 'minecraft:iron_ingot', rarity: 3, minAmount: 1, maxAmount: 2},
  ]},
  'markers/hills/guard.json': {spawners: ['hills/guard']},
  'objects/ruins/shrine.iob': shrine(),
});

module.exports = {
  'generators/shapes-a': s => noises(s, 'value', {
    base: generator(simplex()),
    zoom: generator(simplex({}, {zoom: 3})),
    small: generator(simplex({}, {zoom: .5})),
    seed: generator(simplex({seed: 291})),
    offset: generator(simplex({offsetX: 40})),
    exponent: generator(simplex({exponent: 3})),
    lift: generator(simplex({exponent: .35})),
    negative: generator(simplex({negative: true})),
    parametric: generator(simplex({parametric: true})),
    bezier: generator(simplex({bezier: true})),
    sine: generator(simplex({sinCentered: true})),
  }),
  'generators/shapes-b': s => noises(s, 'value', {
    octaves: generator(simplex({octaves: 4}, {zoom: 2})),
    octave: generator(simplex({}, {zoom: 2})),
    static: generator({seed: 279, style: {style: 'STATIC'}}),
    cells: generator({seed: 279, style: {style: 'STATIC', cellularFrequency: 3}}),
    'cells-big': generator({seed: 279, style: {style: 'STATIC', cellularFrequency: 3, cellularZoom: 2}}),
    warp: generator(simplex({}, {fracture: {style: 'SIMPLEX', zoom: .35, multiplier: 18}})),
    'warp-strong': generator(simplex({}, {fracture: {style: 'SIMPLEX', zoom: .35, multiplier: 60}})),
    'warp-fine': generator(simplex({}, {fracture: {style: 'SIMPLEX', zoom: .1, multiplier: 18}})),
    veins: generator({seed: 279, style: {style: 'VASCULAR'}}),
    'veins-warp': generator({seed: 279, style: {style: 'VASCULAR', fracture: {style: 'NOWHERE', zoom: .2, multiplier: 18}}}),
  }),
  'generators/mixes-a': s => noises(s, 'mix', {
    big: generator(simplex({}, wide)),
    small: generator(simplex({seed: 226}, {zoom: .5})),
    half: generator([simplex({}, wide), simplex({seed: 226}, {zoom: .5})]),
    light: generator([simplex({}, wide), simplex({seed: 226, opacity: .2}, {zoom: .5})]),
    multiply: generator([simplex({}, wide), simplex({seed: 226}, {zoom: .5})], {multiplicitive: true}),
    exponent: generator(simplex({}, wide), {exponent: 2.5}),
    opacity: generator(simplex({}, wide), {opacity: .5}),
    detail: generator([simplex({}, wide), grain(.35)]),
    smooth: generator([simplex({}, wide), grain(.35)], {surfaceDetail: 0}),
  }, {span: 440}),
  'generators/mixes-b': s => noises(s, 'mix', {
    cliffs: cliffs(20, 20.01),
    'cliffs-tall': cliffs(48, 48.01),
    'cliffs-mixed': cliffs(8, 60, {cliffHeightGenerator: {seed: 279, style: {style: 'CELLULAR'}}}),
    cracks: generator(simplex({}, wide), {cellFractureHeight: .3, cellPercentSize: .3}),
    'cracks-less': generator(simplex({}, wide), {cellFractureHeight: .3, cellPercentSize: .6}),
    'cracks-zoom': generator(simplex({}, wide), {cellFractureHeight: .3, cellPercentSize: .3, cellFractureZoom: .5}),
    'cracks-even': generator(simplex({}, wide), {cellFractureHeight: .3, cellPercentSize: .3, cellFractureShuffle: 0}),
  }, {span: 440}),
  'generators/reliefs': s => noises(s, 'relief', {
    hills: generator(simplex({}, wide)),
    exponent: generator(simplex({exponent: 3}, wide)),
    lift: generator(simplex({exponent: .35}, wide)),
    cliffs: cliffs(20, 20.01),
    'cliffs-tall': cliffs(48, 48.01),
  }, {lifted: true, colors: 'Terrain'}),
  'generators/templates': s => noises(s, 'template', {
    continents: generator([{seed: 411, style: {style: 'IRIS', zoom: 5.5}}, {seed: 897, style: {style: 'SIMPLEX', zoom: 1.67}, opacity: .23}]),
    ridges: generator({seed: 351, style: {style: 'SIMPLEX', zoom: 2}, sinCentered: true, exponent: 3}),
    valleys: generator({seed: 513, style: {style: 'SIMPLEX'}, negative: true, exponent: 1.7}),
    dunes: generator({seed: 147, style: {style: 'SIMPLEX', zoom: .7}, bezier: true, sinCentered: true}),
    cliffs: generator([{seed: 39, style: {style: 'CELLULAR_HEIGHT', zoom: 2}, fracture: [{seed: 86, style: {style: 'SIMPLEX'}}]}, {seed: 202, style: {style: 'SIMPLEX'}, opacity: .17}]),
  }, {whole: true, span: 640}),
  'generators/styles': async s => {
    const smooth = ['simplex', 'clouds', 'iris', 'nowhere', 'fractal-billow-simplex', 'fractal-rm-simplex', 'fractal-smoke', 'fractal-water',
      'cellular', 'cellular-iris', 'cellular-height', 'vascular', 'hexagon', 'hex-james', 'clover', 'glob', 'dune', 'crater', 'vortex', 'strata',
      'gyroid', 'truchet', 'scales', 'sierpinski-triangle', 'flat', 'static'];
    await noises(s, 'style', styled(smooth), {whole: true, span: 470});
  },
  'generators/styles-land': s =>
    noises(s, 'style', styled(['plateau', 'mounds', 'ranges', 'alpine', 'terrace', 'karst', 'ravine', 'eroded']), {whole: true, span: 512}),
  'generators/land-a': async s => {
    const links = (min, max) => ({generators: {hills: generator(simplex({}, {zoom: 2}))}, links: [{generator: 'hills', min, max}]});
    await world(s, 'land-hills', shore());
    await world(s, 'land-low', amber(links(4, 16)));
    await world(s, 'land-mid', amber(links(4, 54)));
    await world(s, 'land-high', amber(links(4, 150)));
    await world(s, 'land-sea', amber(links(-50, 40)));
    await world(s, 'land-small', shore({}, {zoom: .7}));
    await world(s, 'land-big', shore({}, {zoom: 5}));
  },
  'generators/land-b': async s => {
    await world(s, 'land-exponent', shore({exponent: 2.5}));
    await world(s, 'land-lift', shore({exponent: .4}));
    await world(s, 'land-negative', shore({negative: true}));
    await world(s, 'land-ridges', shore({sinCentered: true, exponent: 3}));
    await world(s, 'land-cracks', shore({}, {}, {cellFractureHeight: .3, cellPercentSize: .3}));
  },
  'generators/land-c': async s => {
    const two = (more, extra) => amber({
      generators: {hills: generator([simplex({}, {zoom: 2}), more], extra)}, links: [{generator: 'hills', min: -44, max: 84}],
    });
    await world(s, 'land-average', two(simplex({seed: 226, opacity: .4}, {zoom: .5})));
    await world(s, 'land-multiply', two(simplex({seed: 226, opacity: 1}, {zoom: .5}), {multiplicitive: true}));
  },

  // Terrain shapes on film

  'generators/noise-look': async s => {
    await load(s, amber({generators: {hills: generator(simplex({}, wide))}}));
    await s.roll();
    await s.say('Noise decides where the land is high and where it is low.');
    await list(s, 'Terrain shapes');
    await s.click(await row(s, 'Open Hills'));
    await s.click('Design');
    await settle(s, .5);
    await s.say('Grayscale shows the plain numbers: black is 0, white is 1.');
    await s.click('Grayscale');
    await s.wait(.6);
    const [light, dark] = await s.cut(async () => [await spot(s, picture, value => value), await spot(s, picture, value => -value)]);
    await s.say('Click a light place. The value stands under the picture.');
    await s.click(light);
    await s.zoom(app => app.getByText(/value 0\.\d+/).first(), 1.6);
    await s.wait(1);
    await s.whole();
    await s.say('Click a dark place. The value is smaller.');
    await s.click(dark);
    await s.wait(1.4);
    await s.say('3D lifts the light places. The gray picture becomes hills.');
    await s.click('3D');
    await settle(s, .4);
    await s.say('Drag with the right mouse button to look from another side.');
    await s.drag(relief, 170, 0, {button: 'right', seconds: 1.4});
    await s.wait(.8);
    await s.say('Terrain colors the same values from deep blue to cream.');
    await s.click('Terrain');
    await s.click('2D');
    await settle(s, 1.2);
  },
  'generators/noise-style': async s => {
    await load(s, amber({generators: {hills: generator(simplex())}}));
    await open(s, 'Terrain shapes', 'Hills');
    await s.roll();
    await s.say('The style is the pattern a layer starts with.');
    await s.mark('Choose noise style', 'Style of this layer');
    await s.click('Choose noise style');
    await s.wait(1);
    await s.say('The list has a picture for each of the 67 styles.');
    await s.wheel({x: 330, y: 140, width: 600, height: 520}, 900);
    await s.say('Type a part of the name to shorten the list.');
    await s.type('Search choices', 'vascular');
    await s.wait(.8);
    await s.say('VASCULAR draws bright veins around dark cells.');
    await s.click(app => app.getByRole('option').filter({hasText: /^VASCULAR/}).first());
    await settle(s);
    await s.say('Style zoom makes the pattern larger. Set it to 2.');
    await s.type(input('Style zoom'), '2', {enter: true});
    await settle(s, 1);
    await s.say('Undo at the top right brings the last state back.');
    await s.click('Undo');
    await settle(s, 1);
  },
  'generators/noise-templates': async s => {
    await load(s, amber({generators: {hills: generator(simplex())}}));
    await open(s, 'Terrain shapes', 'Hills');
    await s.roll();
    await s.say('Five templates below the picture replace the layers with a finished mix.');
    await s.mark('Continents', 'Templates');
    for (const [name, text] of [
      ['Continents', 'Continents: very wide, calm shapes.'],
      ['Ridges', 'Ridges: long crests between flat basins.'],
      ['Valleys', 'Valleys: low ground with rounded rises.'],
      ['Dunes', 'Dunes: many small, soft waves.'],
      ['Eroded cliffs', 'Eroded cliffs: plateaus that fall off at their edges.'],
    ]) {
      await s.say(text);
      await s.click(name);
      await settle(s, 1);
    }
  },
  'generators/noise-layers': async s => {
    await load(s, amber({generators: {hills: generator(simplex({}, wide))}}));
    await open(s, 'Terrain shapes', 'Hills');
    await s.click('Grayscale');
    await s.roll();
    await s.say('One layer gives wide, smooth hills. A second one can add small bumps.');
    await s.click('Add layer');
    await style(s, 'clouds');
    await settle(s);
    await s.say('Style zoom 0.4 makes the pattern of the second layer small.');
    await s.type(input('Style zoom'), '0.4', {enter: true});
    await settle(s, .6);
    await s.say('Both layers count the same, so the wide hills get lost.');
    await s.wait(.6);
    await s.say('Opacity sets the share of a layer. Set it to 0.2.');
    await s.type(input('Layer opacity'), '0.2', {enter: true});
    await settle(s);
    await s.say('Solo shows the selected layer alone.');
    await s.click('Solo');
    await settle(s, 1);
    await s.click('Solo');
    await settle(s, .5);
    await s.say('In 3D you see wide hills with a rough skin.');
    await s.click('3D');
    await settle(s, 1.4);
  },
  'generators/noise-warp': async s => {
    await load(s, amber({generators: {hills: generator({seed: 279, style: {style: 'VASCULAR', zoom: 1.5}})}}));
    await open(s, 'Terrain shapes', 'Hills');
    await s.click('Grayscale');
    await s.roll();
    await s.say('These veins are straight. A warp bends the pattern.');
    await s.click('Add style warp');
    await style(s, 'nowhere');
    await settle(s, 1);
    await s.say('Strength is the size of the bend in blocks. Try 60.');
    await s.type(input('Warp 1 multiplier'), '60', {enter: true});
    await settle(s, 1);
    await s.say('Zoom sets how wide each bend is. Try 1.5.');
    await s.type(input('Warp 1 zoom'), '1.5', {enter: true});
    await settle(s, 1.4);
  },
  'generators/noise-terrain': async s => {
    await load(s, amber({generators: {hills: generator(simplex({}, wide))}, links: []}));
    await view(s, '3D world');
    await s.roll();
    await s.say('Without a terrain shape the land is flat at sea level.');
    await s.wait(.6);
    await s.say('The terrain shape Hills exists, but no biome uses it yet.');
    await list(s, 'Terrain shapes');
    await s.click(await row(s, 'Open Hills'));
    await s.click('Design');
    await settle(s, .5);
    await s.click('Use in biome');
    await option(s, 'Amber Meadow');
    await s.say('Black becomes the minimum height. White becomes the maximum.');
    await s.type(input('Minimum offset'), '-6');
    await s.type(input('Maximum offset'), '70');
    await s.wait(.5);
    await s.click('Add terrain band');
    await settle(s, .4);
    await s.say('Look at the 3D world again: the picture is land.');
    await s.click('Views');
    await s.click('3D world');
    await settle(s, .6);
    await s.drag({x: 460, y: 160, width: 600, height: 400}, 120, -30, {button: 'right', seconds: 1.6});
    await s.wait(1.4);
  },
  'generators/noise-stills': async s => {
    await load(s, amber({generators: {
      hills: generator([simplex({}, wide), {seed: 40, style: {style: 'SIMPLEX', fracture: {style: 'NOWHERE', zoom: .3, multiplier: 18}}, opacity: .25}]),
      plains: generator(simplex({}, {zoom: 4})),
    }}));
    await open(s, 'Terrain shapes', 'Hills');
    await s.still('generators/noise', [
      [await row(s, 'Open Plains'), '', 'within'], [await around(s, 'Terrain', 'Grayscale'), '', 'below'], [await around(s, '2D', '3D'), '', 'below'],
      [await around(s, 'Fit range', 'Reset view'), '', 'below'], [await around(s, 'Create heightmap', 'Save noise image'), '', 'right'],
      [picture, '', 'within'], [await below(s), '', 'within'], ['Use in biome', '', 'below'],
      [await around(s, 'Layer', 'View'), '', 'right'], ['Add layer', '', 'left'], [await around(s, 'Noise output', 'Select noise 1'), '', 'left'],
    ]);
    await s.click('Select noise 1');
    await settle(s, .5);
    await s.still('generators/noise-layer', [], {crop: right(675), pad: 0});
    await s.wheel({x: 960, y: 400, width: 280, height: 200}, 1200);
    await s.still('generators/noise-layer-2', [], {crop: right(700), pad: 0});
    await s.click('Output');
    await s.wait(.5);
    await s.still('generators/noise-output', [], {crop: right(684), pad: 0});
    await s.wheel({x: 960, y: 400, width: 280, height: 200}, 1200);
    await s.still('generators/noise-output-2', [], {crop: right(702), pad: 0});
    await s.click('View');
    await s.wait(.5);
    await s.still('generators/noise-view', [], {crop: right(383), pad: 0});
    await s.click('Measure area');
    await s.drag(picture, 130, 110, {x: .4, y: .3, seconds: .5});
    await s.wait(.5);
    await s.still('generators/noise-measure', [], {crop: {x: 270, y: 77, width: 666, height: 468}, pad: 0});
  },

  // Image maps

  'generators/maps-a': s => images(s, {
    base: heights(), inverted: heights({inverted: true}), offset: heights({verticalOffset: 30}),
    curve: heights({curveExponent: 3}), lift: heights({curveExponent: .4}),
    noisy: heights({source: 'noisy'}), smooth: heights({source: 'noisy', smoothingRadius: 6}),
    nearest: heights({source: 'tiny', blocksPerPixel: 16, sourceOrigin: {x: 6, z: 6}, sampling: 'NEAREST'}),
    bilinear: heights({source: 'tiny', blocksPerPixel: 16, sourceOrigin: {x: 6, z: 6}}),
    bicubic: heights({source: 'tiny', blocksPerPixel: 16, sourceOrigin: {x: 6, z: 6}, sampling: 'BICUBIC'}),
  }),
  'generators/maps-b': s => images(s, {
    hard: {source: 'island', type: 'BINARY_MASK', ...at96, sampling: 'NEAREST'}, later: {source: 'island', type: 'BINARY_MASK', ...at96, sampling: 'NEAREST', threshold: .2},
    soft: {source: 'island', type: 'BINARY_MASK', ...at96, sampling: 'BILINEAR', threshold: .2, falloff: .5},
  }),
  'generators/maps-c': s => images(s, {
    arrow: heights({source: 'arrow', outOfBounds: 'FALLBACK'}), turned: heights({source: 'arrow', outOfBounds: 'FALLBACK', rotation: 'DEG_90'}), mirrored: heights({source: 'arrow', outOfBounds: 'FALLBACK', mirrorX: true}),
    large: heights({source: 'arrow', outOfBounds: 'FALLBACK', blocksPerPixel: 2}), moved: heights({source: 'arrow', outOfBounds: 'FALLBACK', origin: {x: 60, z: 0}}),
    fallback: heights({source: 'arrow', outOfBounds: 'FALLBACK'}), clamp: heights({source: 'arrow'}),
    repeat: heights({source: 'arrow', outOfBounds: 'REPEAT'}), mirror: heights({source: 'arrow', outOfBounds: 'MIRROR'}),
  }, {arrow: [3], turned: [3], mirrored: [3], large: [], moved: [3, 60], fallback: [5], clamp: [5], repeat: [5], mirror: [5]}),
  'generators/map-lines': async s => {
    await load(s, amber({dimension: {worldBoundary: {size: 160}}, files: {'images/island.png': await png(192, island), 'image-maps/island.json': heights()}}));
    await open(s, 'Image maps', mapped('Island'));
    await s.click('Chunks');
    await s.page.mouse.move(5, 5);
    await settle(s, .5);
    await s.still('generators/map-overlays', [], {crop: drawing, pad: 0});
  },
  'generators/map-stills': async s => {
    const files = {
      ...biomes(), 'images/island.png': await png(192, island), 'images/zones.png': await png(192, zones, 3),
      'images/inlet.png': await png(192, (x, y) => 255 * Math.max(0, Math.min(1, 1.5 - Math.hypot(x - .3, y + .3) * 1.8))),
      'image-maps/island.json': heights(),
      'image-maps/zones.json': {source: 'zones', type: 'COLOR_MAP', ...at96, colors: {'#1D4ED8': 'sea', '#DDB892': 'beach', '#2D6A4F': 'forest', '#D8A23A': 'steppe'}},
      'image-maps/inlet.json': {source: 'inlet', type: 'GRAYSCALE_MASK', ...at96, sampling: 'BILINEAR'},
    };
    const pack = (application, more = []) => amber({region: places, files, dimension: {imageMaps: [
      {key: 'coast', map: 'island', application, masks: [{map: 'inlet'}]}, {key: 'inlet', map: 'inlet', application: 'MASK'}, ...more,
    ], worldBoundary: {size: 160}}});
    // The browser refuses the land of a height map, and its message would stay on the picture of the editor.
    await load(s, pack('CUSTOM'));
    await open(s, 'Image maps', mapped('Island'));
    await s.still('generators/image-map', [
      [await row(s, 'Open ' + mapped('Zones'))], [await around(s, 'Import image', 'Replace image')], ['Create image map', '', 'corner'],
      [await around(s, 'Save source', 'Save interpretation')], [app => app.getByLabel('Source pixels', {exact: true}).first(), '', 'inside'],
      [drawing, '', 'inside'], [await around(s, 'Chunks', 'World boundary')], [await around(s, 'Map', 'Bindings')],
    ]);
    await open(s, '', mapped('Zones'), 'Legend');
    await s.click('Choose legend targets');
    await option(s, 'BIOME');
    await s.wait(.5);
    await s.still('generators/image-legend', [['Choose legend targets'], ['Add color'], ['Assign #2D6A4F']]);
    await load(s, pack('TERRAIN_HEIGHT', [{key: 'biomes', map: 'zones', application: 'BIOME'}]));
    await open(s, 'Image maps', mapped('Island'));
    await s.still('generators/image-map-tab', [], {crop: side, pad: 0});
    for (const [tab, name] of [['Position', 'image-position'], ['Bindings', 'image-bindings']]) {
      await s.click(tab);
      await s.wait(.5);
      await s.still('generators/' + name, [], {crop: side, pad: 0});
    }
  },
  'generators/map-land': async s => {
    const files = {'images/island.png': await png(192, island), 'image-maps/island.json': heights({blocksPerPixel: 2.6, origin: {x: 256, z: 256}})};
    await world(s, 'map-land', amber({generators: {hills: generator({seed: 1, style: {imageMap: 'island'}})}, links: [{generator: 'hills', min: -24, max: 90}], files}));
  },
  'generators/image-create': async s => {
    await load(s, amber());
    const file = join(tmpdir(), 'coast.png');
    fs.writeFileSync(file, await png(192, island));
    await s.roll();
    await s.say('An image map puts your own drawing into the world.');
    await list(s);
    await s.click('New');
    await s.wait(.4);
    await s.say('First comes the picture. Click New and choose Image.');
    await s.click('Image map');
    await s.click('Image');
    await s.type(inDialog('Name'), 'Coast');
    await s.wait(.3);
    await s.choose('Import image', file);
    await s.wait(1);
    await s.say('This is the picture alone. Create image map gives it a meaning.');
    await s.click('Create image map');
    await s.wait(.6);
    await s.say('GRAYSCALE_HEIGHT reads black as low land and white as high land.');
    await s.mark('GRAYSCALE_HEIGHT', 'Gray means height');
    await s.wait(1.2);
    await s.clear();
    await s.click('Create map');
    await settle(s, .6);
    await s.say('Set the lowest and the highest point: 40 and 130.');
    await s.type(input('minimumHeight'), '40', {enter: true});
    await s.type(input('maximumHeight'), '130', {enter: true});
    await s.wait(.6);
    await s.say('World sampling shows the result. Click a place to read its height.');
    await s.click(drawing, {x: .6, y: .4});
    await s.wait(1.8);
  },
  'generators/heightmap': async s => {
    await load(s, amber({generators: {hills: generator(simplex({}, wide))}}));
    await open(s, 'Terrain shapes', 'Hills');
    await s.roll();
    await s.say('Create heightmap turns the noise on screen into a picture and an image map.');
    await s.click('Create heightmap');
    await s.type(inDialog('Name'), 'Hills');
    await s.wait(.4);
    await s.click('Create map');
    await settle(s, .4);
    await s.say('The picture covers the same blocks as the noise did.');
    await s.wait(1);
  },
  'generators/image-place': async s => {
    await load(s, amber({files: {'images/island.png': await png(192, island), 'image-maps/island.json': heights()}, dimension: {worldBoundary: {size: 200}}}));
    await open(s, 'Image maps', mapped('Island'), 'Position');
    await s.roll();
    await s.say('Position decides where the picture lies. The yellow frame is the world border.');
    await s.wait(.6);
    await s.say('Blocks per pixel 2 makes the island twice as wide as before.');
    await s.type(input('Blocks per pixel'), '2', {enter: true});
    await s.wait(1);
    await s.say('The view follows the picture. The border looks smaller, and the island reaches past it.');
    await s.wait(.8);
    await s.say('Rotation turns it clockwise around the source pixel.');
    await s.click('Choose rotation');
    await option(s, 'DEG_90');
    await s.wait(1);
    await s.say('World origin moves it. X 100 is 100 blocks to the east.');
    await s.type(input('origin x'), '100', {enter: true});
    await s.wait(1.4);
  },
  'generators/image-bind': async s => {
    await load(s, {
      ...await bound([bind('inlet', 'MASK')]),
      'amber-hills/images/inlet.png': await png(192, (x, y) => 255 * Math.max(0, Math.min(1, 2.4 - Math.hypot(x - .1, y + .1) * 3.6))),
    });
    await open(s, 'Image maps', mapped('Island'));
    await s.roll();
    await s.say('A map does nothing until a dimension uses it. That link is a binding.');
    await s.click('Bindings');
    await s.click('Bind to dimension');
    await s.wait(.5);
    await s.say('TERRAIN_HEIGHT makes the picture the height of the land.');
    await s.click('TERRAIN_HEIGHT');
    await s.click('Add binding');
    await s.wait(1);
    await s.say('A mask limits the map. White keeps it, black gives back the noise.');
    await s.click('Add mask');
    await s.wait(.4);
    await s.click(app => app.getByRole('option').first());
    await s.wait(1);
    await s.say('World sampling is dark where the noise makes the land again.');
    await s.move(drawing);
    await s.wait(2);
  },
  'generators/image-bound': async s => {
    const height = bind('island', 'TERRAIN_HEIGHT'), mask = bind('inlet', 'MASK');
    await world(s, 'bound-height', await bound([height]));
    await world(s, 'bound-none', await bound([]));
    await world(s, 'bound-biome', await bound([bind('zones', 'BIOME')]));
    await world(s, 'bound-both', await bound([height, bind('zones', 'BIOME')]));
    await world(s, 'bound-block', await bound([bind('arrow', 'SURFACE_BLOCK')]));
    await world(s, 'bound-mask', await bound([mask, {...height, masks: [{map: 'inlet'}]}]));
  },
  'generators/image-legend': async s => {
    await load(s, amber({region: places, files: {
      ...biomes(), 'images/zones.png': await png(192, zones, 3),
      'image-maps/zones.json': {source: 'zones', type: 'COLOR_MAP', ...at96, unknownColor: 'IGNORE', colors: {'#1D4ED8': 'sea', '#DDB892': 'beach'}},
    }}));
    await open(s, 'Image maps', mapped('Zones'));
    await s.roll();
    await s.say('In a color map every color stands for a biome, a region or a block.');
    await s.click('Legend');
    await s.wait(.5);
    await s.say('Choose BIOME as legend target.');
    await s.click('Choose legend targets');
    await option(s, 'BIOME');
    await s.wait(.5);
    await s.say('Green has no target yet. Click it and choose a biome.');
    await s.click('Assign #2D6A4F');
    await option(s, 'Forest');
    await s.wait(.6);
    await s.say('Do the same for the yellow land.');
    await s.click('Assign #D8A23A');
    await option(s, 'Steppe');
    await s.wait(.6);
    await s.say('Click the picture to see which biome a place gets.');
    await s.click(drawing, {x: .62, y: .4});
    await s.wait(1.8);
  },

  // Creatures

  'generators/people-stills': async s => {
    await load(s, amber({files: people(), dimension: {entitySpawners: ['hills/guard']}}));
    await open(s, 'Spawns', 'Guard');
    const hours = {...await around(s, app => app.getByText(/^Active from/).first(), 'Add spawns'), height: 56};
    await s.still('generators/spawner', [
      [await row(s, 'Open Guard')], ['Create spawn group'], [hours], ['Add spawns'], ['Add initialSpawns'], ['Choose group', '', 'end'], [input('maxEntitiesPerChunk')],
      [await around(s, 'Day', 'Any time')], [await around(s, input('Light min'), input('Light max'))], ['Add maximum rate per chunk'],
    ]);
    await open(s, 'Creatures', 'Guard');
    await s.still('generators/entity');
    await open(s, 'Loot', 'Hill Guard');
    await s.still('generators/loot');
    await open(s, 'Markers', 'Guard');
    await s.still('generators/marker');
    await open(s, 'Loot', 'Hill Guard');
    await s.click('Edit drop 1');
    await s.wait(.8);
    await s.still('generators/loot-item');
  },
  'generators/people-group': async s => {
    await load(s, amber({region: places, files: biomes()}));
    await s.roll();
    await s.say('A creature needs two things: what it is and when it appears.');
    await list(s);
    await s.click('New');
    await s.click('Spawn group');
    await s.click('Spawn templates');
    await s.wait(.5);
    await s.say('This panel makes both. Night patrol brings skeletons after dark.');
    await s.click('Night patrol');
    await s.wait(.8);
    await s.say('The name is for your pack. The name tag floats over the head.');
    await s.type(inDialog('Name'), 'Hill guard');
    await s.type(inDialog('Name tag'), 'Hill Guard');
    await s.say('Spawn in decides where: the whole dimension, a region or one biome.');
    await s.click(app => app.getByRole('button', {name: /Spawn in/}).first());
    await option(s, 'Forest');
    await s.wait(.5);
    await s.say('Replace vanilla drops also makes a loot table.');
    await s.click('Replace vanilla drops');
    await s.wait(.8);
    await s.click('Create linked resources');
    await s.wait(1);
    await s.say('Three things are ready: the spawn group, the creature and its loot.');
    await s.wait(1.4);
  },
  'generators/people-spawner': async s => {
    await load(s, amber({files: people(), dimension: {entitySpawners: ['hills/guard']}}));
    await open(s, 'Spawns', 'Guard');
    await s.roll();
    await s.say('The strip shows the hours in which this group may appear.');
    await s.click('Night');
    await s.wait(.7);
    await s.say('Light max 7 keeps the skeletons away from torches.');
    await s.type(input('Light max'), '7', {enter: true});
    await s.wait(.5);
    await s.say('Chunk limit is the most creatures of this kind in one chunk.');
    await s.type(input('maxEntitiesPerChunk'), '3', {enter: true});
    await s.wait(.5);
    await s.say('Min and Max set the size of a group. Rarity 1 is the most common.');
    await s.type(input('spawns 1 maxSpawns'), '3', {enter: true});
    await s.wait(.6);
    await s.say('Add a second creature to the same group with the plus.');
    await s.click('Add spawns');
    await option(s, /sheep/i);
    await s.wait(1.4);
  },
  'generators/people-entity': async s => {
    await load(s, amber({files: people(), dimension: {entitySpawners: ['hills/guard']}}));
    await open(s, 'Creatures', 'Guard');
    await s.roll();
    await s.say('This is one creature: its kind, its gear and its behavior.');
    await s.wait(.4);
    await s.say('Give it an iron sword. Click Main hand and search.');
    await s.click(app => app.getByRole('button', {name: /Main hand/i}).first());
    await s.type('Search choices', 'iron_sword');
    await s.click(app => app.getByRole('option').first());
    await s.wait(.8);
    await s.say('1 in 3 means one of three guards carries it.');
    await s.type(input('mainHand rarity'), '3', {enter: true});
    await s.wait(.6);
    await s.say('Glowing draws a bright outline that players see through walls.');
    await s.click('Glowing');
    await s.wait(1.4);
  },
  'generators/people-loot': async s => {
    await load(s, amber({files: people(), dimension: {entitySpawners: ['hills/guard']}}));
    await open(s, 'Loot', 'Hill Guard');
    await s.roll();
    await s.say('A loot table is a list of items and the rules for drawing from it.');
    await s.click('Add item');
    await s.type('Search choices', 'emerald');
    await s.click(app => app.getByRole('option').first());
    await s.wait(.6);
    await s.say('1 in 8 makes the emerald a rare find.');
    await s.type(input('Drop 3 rarity'), '8', {enter: true});
    await s.wait(.5);
    await s.say('Picks are how many items come out. Attempts are how often Iris draws.');
    await s.type(input('maxPicked'), '3', {enter: true});
    await s.type(input('maxTries'), '16', {enter: true});
    await s.wait(.6);
    await s.say('Every failed roll costs an attempt. Leave more attempts than picks.');
    await s.wait(1.2);
  },
  'generators/people-chest': async s => {
    const item = (name, rarity, maxAmount) => ({type: 'minecraft:' + name, rarity, minAmount: 1, maxAmount});
    await load(s, amber({files: {...people(), 'loot/hills/guard.json': {name: 'Hill Guard', minPicked: 1, maxPicked: 3, maxTries: 16, loot: [
      item('bone', 1, 3), item('arrow', 1, 12), item('hay_block', 2, 4), item('iron_ingot', 3, 2), item('carved_pumpkin', 6, 1),
    ]}}, dimension: {entitySpawners: ['hills/guard']}}));
    await open(s, 'Loot', 'Hill Guard');
    await s.roll();
    await s.say('The chest above the list is filled as Iris fills it in a world.');
    await s.wait(.6);
    await s.say('Roll shows the next one.');
    for (let i = 0; i < 4; i++) await s.click('Roll', {after: .7});
    await s.say('With more picks, the same chest gets more.');
    await s.type(input('maxPicked'), '10', {enter: true});
    await s.type(input('minPicked'), '8', {enter: true});
    await s.wait(.8);
    await s.say('Each item says in how many chests it is.');
    await s.wait(1.4);
  },
  'generators/people-marker': async s => {
    await load(s, amber({files: people(), dimension: {entitySpawners: ['hills/guard']}, biome: {objects: [{place: ['ruins/shrine'], chance: .02}]}}));
    await open(s, 'Markers', 'Guard');
    await s.roll();
    await s.say('A marker ties a spawn group to a block inside an object, such as a ruin.');
    await s.click('Tag placement block');
    await s.wait(.6);
    await s.say('Choose the place where the object is planted.');
    await s.click(app => app.getByRole('option').first());
    await s.wait(1);
    await s.say('Then choose the block. The guards appear on the chiseled stone.');
    await s.click('Mark minecraft:chiseled_stone_bricks');
    await s.wait(1);
    await s.say('Used by lists the biome that carries the marker.');
    await s.wait(1.2);
  },

  // Uses

  'generators/refs-stills': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await open(s, 'Biomes', 'Temperate Flower Forest', '', 'Uses');
    await s.still('generators/references', [['Filter uses', '', 'within'], [heading('Used by'), '', 'right'], [heading('Uses'), '', 'right']]);
  },
  'generators/refs-missing': async s => {
    await load(s, amber({
      biome: {objects: [{place: ['ruins/shrine', 'trees/pine'], chance: .02}], loot: {tables: ['hills/chest']}}, files: {'objects/ruins/shrine.iob': shrine()},
    }));
    await open(s, 'Biomes', 'Amber Meadow', '', 'Uses');
    await s.still('generators/references-missing');
  },
  'generators/refs-find': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await list(s, 'Biomes');
    await s.roll();
    await s.say('Which region uses this biome? Open it and click Uses.');
    await s.click(await row(s, 'Open Temperate Flower Forest'));
    await s.click('Uses');
    await s.wait(.6);
    await s.say('Used by lists everything that names this biome.');
    await s.mark(heading('Used by'), 'Needs this biome');
    await s.wait(1);
    await s.say('Uses lists what the biome itself needs.');
    await s.mark(heading('Uses'), 'This biome needs');
    await s.wait(1);
    await s.say('Type a word to shorten both lists.');
    await s.type('Filter uses', 'biomes');
    await s.wait(.8);
    await s.say('Click the region. It opens at the setting that makes the link.');
    await s.click(app => app.getByRole('button', {name: /^Edit Region /}).first());
    await s.quiet();
    await s.wait(1.8);
    await s.say('Back closes the setting. A second click leads to the biome again.');
    await s.click('Back');
    await s.wait(.8);
    await s.click('Back');
    await s.quiet();
    await s.wait(1.6);
  },

  // Load layers

  'generators/load-stills': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Map');
    await place(s, 0, 0, 8);
    await tab(s, 'Decorator load');
    await s.still('generators/load', [
      [await around(s, 'Object load', 'Layer load')], [{x: 276, y: 82, width: 750, height: 612}, '', 'inside'], [{x: 1038, y: 82, width: 236, height: 364}, '', 'below'],
    ]);
    for (const name of ['Object load', 'Decorator load', 'Layer load']) {
      await tab(s, name);
      await s.still('generators/load-' + name.split(' ')[0].toLowerCase(), [], {crop: {x: 480, y: 130, width: 520, height: 420}, pad: 0});
    }
  },
  'generators/load-pair': async s => {
    const plants = (count, chance) => ['short_grass', 'fern', 'dandelion', 'poppy', 'azure_bluet', 'oxeye_daisy', 'cornflower', 'allium', 'red_mushroom', 'brown_mushroom', 'lily_of_the_valley', 'sweet_berry_bush']
      .slice(0, count).map(name => ({palette: [block(name)], chance}));
    let labels;
    for (const [name, chance] of [['before', .05], ['after', .01]]) {
      const files = biomes();
      files['biomes/forest.json'].decorators = plants(12, chance);
      files['biomes/steppe.json'].decorators = plants(5, .05);
      await load(s, amber({region: {...places, seaBiomes: ['meadow'], shoreBiomes: ['meadow']}, dimension: {landChance: 1, biomeZoom: 4}, files, biome: {decorators: plants(2, .05)}}));
      await view(s, 'Map');
      await tab(s, 'Decorator load');
      // The forest is red, the steppe green and the meadow almost black.
      labels ??= [await spot(s, field, (red, green) => red - green), await spot(s, field, (red, green) => green - red), await spot(s, field, (red, green) => -red - green)];
      await s.still('generators/load-' + name, labels.map(box => [box, '', 'inside']), {crop: {x: 270, y: 76, width: 1010, height: 460}, pad: 0});
    }
  },
  'generators/load-clip': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Map');
    await place(s, 0, 0, 8);
    await s.roll();
    await s.say('Three layers of the map show which biome asks for the most work.');
    await tab(s, 'Object load');
    await s.wait(.6);
    await s.say('Red is the heaviest biome. Green has about a third of its load.');
    await s.wait(.8);
    await s.say('Click a red place. The panel on the right names the biome.');
    await s.click(await s.cut(() => spot(s, {...field, width: 740}, (red, green) => red - green, 48)));
    await settle(s, 1);
    await s.say('Edit in Pack opens this biome.');
    await s.click('Edit in Pack');
    await settle(s, .6);
    await s.say('Vegetation and objects says what the biome places, and how often.');
    await s.wheel({x: 970, y: 260, width: 260, height: 240}, 120);
    await s.wait(1.8);
  },
};
