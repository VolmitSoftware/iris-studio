// The generator and inspection views: noise, image maps, creatures, jigsaw, references and load.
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

async function open(s, files) {
  const file = join(fs.mkdtempSync(join(tmpdir(), 'pack-')), 'amber-hills.zip');
  fs.writeFileSync(file, zip(files));
  try { await s.load(file); } finally { fs.rmSync(dirname(file), {recursive: true, force: true}); }
}

/** Clicks without the film's pointer, for what happens off camera. */
const tap = async (s, ...names) => { for (const name of names) await (await s.find(name)).click(); };
const put = async (s, name, value) => {
  const input = await s.find(name);
  await input.fill(String(value));
  await input.press('Enter');
};
const view = async (s, name) => {
  await tap(s, 'Views', name);
  await s.quiet();
};

// Noise

const field = {x: 500, y: 152, width: 430, height: 358};
const square = {x: 540, y: 156, width: 350, height: 350};
const land = {x: 400, y: 90, width: 750, height: 480};

/** One picture of the noise field for each generator, all from the same place. */
async function noises(s, prefix, generators, {crop = field, span = 256, colors = 'Grayscale', relief = false, files} = {}) {
  await open(s, amber({generators, files}));
  await view(s, 'Noise');
  await tap(s, colors, 'View');
  await put(s, 'Span in blocks', span);
  if (relief) await tap(s, '3D');
  for (const name of Object.keys(generators)) {
    await tap(s, `generators/${name}.json`);
    await s.wait(.4);
    await s.quiet();
    await s.wait(.5);
    await s.still(`generators/${prefix}-${name}`, [], {crop, pad: 0});
  }
}

/** The 3D world of a pack. */
async function world(s, name, files, {tilt = -28, labels = []} = {}) {
  await open(s, files);
  await view(s, '3D world');
  await s.wait(1);
  await s.quiet();
  await s.drag({x: 420, y: 100, width: 700, height: 470}, 0, tilt, {button: 'right', seconds: .3});
  await s.wait(.6);
  await s.quiet();
  await s.still('generators/' + name, labels, {crop: land, pad: 0});
}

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

/** The world side of several image maps, one picture each. A camera is how many steps to zoom out and how far the picture lies to the east. */
async function images(s, maps, cameras = {}) {
  await open(s, amber({
    dimension: {worldBoundary: {size: 192}},
    files: {
      'images/island.png': await png(192, island), 'images/zones.png': await png(192, zones, 3), 'images/tiny.png': await png(12, island),
      'images/noisy.png': await png(192, (x, y) => island(x, y) * (.75 + .5 * (Math.abs(Math.sin(x * 9973 + y * 7919) * 43758.5453) % 1))),
      'images/arrow.png': await png(192, (x, y) => (Math.abs(x) < .16 && y > -.3 && y < .75) || (y <= -.3 && y > -.8 && Math.abs(x) < (y + .8) * 1.1) || (x > 0 && x < .55 && y > .45 && y < .62) ? 255 : 40),
      ...Object.fromEntries(Object.entries(maps).map(([key, value]) => ['image-maps/' + key + '.json', value])),
    },
  }));
  await view(s, 'Image maps');
  for (const name of Object.keys(maps)) {
    await tap(s, `image-maps/${name}.json`);
    await s.wait(.8);
    if (name === Object.keys(maps)[0]) {
      await tap(s, 'Toggle sidebar'); await s.wait(.8);
      if (!Object.keys(cameras).length) await tap(s, 'World boundary');
    }
    const [steps = 0, east = 0] = cameras[name] ?? [], world = app => app.locator('canvas').nth(1);
    if (steps) await s.move(world);
    for (let i = 0; i < steps; i++) { await s.page.mouse.wheel(0, 100); await s.wait(.2); }
    if (east) await s.drag(world, east * (await s.area(world)).width / (215 / .8 ** steps), 0, {seconds: .3});
    await s.page.mouse.move(5, 5);
    await s.quiet();
    await s.still('generators/map-' + name, [], {crop: app => app.locator('canvas').nth(1), pad: 0});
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

// Jigsaw

const plan = {x: 505, y: 205, width: 410, height: 372}, model = {x: 535, y: 212, width: 345, height: 325};
/** A structure kit in Amber Hills, open in the replay. */
async function kit(s, name, key) {
  await open(s, amber());
  await view(s, 'Jigsaw replay');
  await tap(s, 'Structure templates');
  await s.wait(1);
  await tap(s, name);
  await (await s.find('Structure key')).fill(key);
  await tap(s, 'Create structure');
  await s.quiet();
  await s.wait(.6);
}
const openPiece = async (s, name) => {
  await view(s, 'Jigsaw connections');
  await tap(s, `jigsaw-pieces/hills/village/${name}.json`);
  await s.wait(.6);
};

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
const styles = (s, names) => noises(s, 'style', Object.fromEntries(names.map(style =>
  [style.toLowerCase().replaceAll('_', '-'), generator({seed: 279, style: {style}})])), {crop: square, span: 300});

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
  }),
  'generators/mixes-b': s => noises(s, 'mix', {
    cliffs: cliffs(20, 20.01),
    'cliffs-tall': cliffs(48, 48.01),
    'cliffs-mixed': cliffs(8, 60, {cliffHeightGenerator: {seed: 279, style: {style: 'CELLULAR'}}}),
    cracks: generator(simplex({}, wide), {cellFractureHeight: .3, cellPercentSize: .3}),
    'cracks-less': generator(simplex({}, wide), {cellFractureHeight: .3, cellPercentSize: .6}),
    'cracks-zoom': generator(simplex({}, wide), {cellFractureHeight: .3, cellPercentSize: .3, cellFractureZoom: .5}),
    'cracks-even': generator(simplex({}, wide), {cellFractureHeight: .3, cellPercentSize: .3, cellFractureShuffle: 0}),
  }),
  'generators/reliefs': s => noises(s, 'relief', {
    hills: generator(simplex({}, wide)),
    exponent: generator(simplex({exponent: 3}, wide)),
    lift: generator(simplex({exponent: .35}, wide)),
    cliffs: cliffs(20, 20.01),
    'cliffs-tall': cliffs(48, 48.01),
  }, {relief: true, colors: 'Terrain'}),
  'generators/templates': s => noises(s, 'template', {
    continents: generator([{seed: 411, style: {style: 'IRIS', zoom: 5.5}}, {seed: 897, style: {style: 'PERLIN'}, opacity: .23}]),
    ridges: generator({seed: 351, style: {style: 'SIMPLEX', zoom: 2}, sinCentered: true, exponent: 3}),
    valleys: generator({seed: 513, style: {style: 'FRACTAL_FBM_SIMPLEX'}, negative: true, exponent: 1.7}),
    dunes: generator({seed: 147, style: {style: 'SIMPLEX', zoom: .7}, bezier: true, sinCentered: true}),
    cliffs: generator([{seed: 39, style: {style: 'CELLULAR_HEIGHT', zoom: 2}, fracture: [{seed: 86, style: {style: 'PERLIN'}, zoom: .6}]}, {seed: 202, style: {style: 'SIMPLEX'}, opacity: .17}]),
  }, {crop: square, span: 400}),
  'generators/styles-a': s => styles(s, ['IRIS', 'IRIS_THICK', 'SIMPLEX', 'PERLIN', 'CUBIC', 'FRACTAL_FBM_SIMPLEX', 'FRACTAL_BILLOW_SIMPLEX', 'FRACTAL_RM_SIMPLEX', 'FRACTAL_SMOKE', 'FRACTAL_WATER', 'NOWHERE', 'GLOB']),
  'generators/styles-b': s => styles(s, ['CELLULAR', 'CELLULAR_HEIGHT', 'CELLULAR_IRIS', 'VASCULAR', 'VASCULAR_THIN', 'HEXAGON', 'HEX_JAMES', 'CLOVER', 'SIERPINSKI_TRIANGLE', 'STATIC', 'FLAT']),
  'generators/styles-c': s => styles(s, ['CRATER', 'DUNE', 'GYROID', 'VORTEX', 'TRUCHET', 'MARBLE', 'SCALES', 'STRATA']),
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

  // Noise on film

  'generators/noise-look': async s => {
    await open(s, amber({generators: {hills: generator(simplex({}, wide))}}));
    await tap(s, 'Views');
    await s.roll();
    await s.say('Noise decides where the land is high and where it is low.');
    await s.click('Noise');
    await s.quiet();
    await s.say('Grayscale shows the plain numbers: black is 0, white is 1.');
    await s.click('Grayscale');
    await s.wait(.6);
    await s.say('Click a light place. The value stands under the picture.');
    await s.click({x: 732, y: 317, width: 10, height: 10});
    await s.zoom({x: 494, y: 260, width: 446, height: 400}, 1.7);
    await s.wait(1);
    await s.say('Click a dark place. The value is smaller.');
    await s.click({x: 598, y: 332, width: 10, height: 10});
    await s.wait(1.2);
    await s.whole();
    await s.say('3D lifts the light places. The gray picture becomes hills.');
    await s.click('3D');
    await s.quiet();
    await s.say('Drag with the right mouse button to look from another side.');
    await s.drag(field, 170, 0, {button: 'right', seconds: 1.4});
    await s.wait(.8);
    await s.say('Terrain colors the same values from deep blue to cream.');
    await s.click('Terrain');
    await s.click('2D');
    await s.quiet();
    await s.wait(1.2);
  },
  'generators/noise-style': async s => {
    await open(s, amber({generators: {hills: generator(simplex())}}));
    await view(s, 'Noise');
    await s.roll();
    await s.say('The style is the pattern a layer starts with.');
    await s.mark('Choose noise style', 'Style of this layer');
    await s.click('Choose noise style');
    await s.wait(1);
    await s.say('The list has a picture for each of the 186 styles.');
    await s.wheel({x: 330, y: 140, width: 600, height: 560}, 900);
    await s.say('Type a part of the name to shorten the list.');
    await s.type('Search choices', 'vascular');
    await s.wait(.8);
    await s.say('VASCULAR draws bright veins around dark cells.');
    await s.click(app => app.getByRole('option').filter({hasText: /^VASCULAR/}).first());
    await s.quiet();
    await s.wait(.8);
    await s.say('Style zoom makes the pattern larger. Set it to 2.');
    await s.type('Style zoom', '2', {enter: true});
    await s.quiet();
    await s.wait(1);
    await s.say('Undo at the top right brings the last state back.');
    await s.click('Undo');
    await s.quiet();
    await s.wait(1);
  },
  'generators/noise-templates': async s => {
    await open(s, amber({generators: {hills: generator(simplex())}}));
    await view(s, 'Noise');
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
      await s.quiet();
      await s.wait(1);
    }
  },
  'generators/noise-layers': async s => {
    await open(s, amber({generators: {hills: generator(simplex({}, wide))}}));
    await view(s, 'Noise');
    await tap(s, 'Grayscale');
    await s.roll();
    await s.say('One layer gives wide, smooth hills. A second one can add small bumps.');
    await s.click('Add layer');
    await s.type('Search choices', 'perlin');
    await s.click(app => app.getByRole('option').filter({hasText: /^PERLIN/}).first());
    await s.quiet();
    await s.say('Style zoom 0.4 makes the pattern of the second layer small.');
    await s.type('Style zoom', '0.4', {enter: true});
    await s.quiet();
    await s.wait(.6);
    await s.say('Both layers count the same, so the wide hills get lost.');
    await s.wait(.6);
    await s.say('Opacity sets the share of a layer. Set it to 0.2.');
    await s.type('Layer opacity', '0.2', {enter: true});
    await s.quiet();
    await s.wait(.8);
    await s.say('Solo shows the selected layer alone.');
    await s.click('Solo');
    await s.quiet();
    await s.wait(1);
    await s.click('Solo');
    await s.quiet();
    await s.say('In 3D you see wide hills with a rough skin.');
    await s.click('3D');
    await s.quiet();
    await s.wait(1.4);
  },
  'generators/noise-warp': async s => {
    await open(s, amber({generators: {hills: generator({seed: 279, style: {style: 'VASCULAR', zoom: 1.5}})}}));
    await view(s, 'Noise');
    await tap(s, 'Grayscale');
    await s.roll();
    await s.say('These veins are straight. A warp bends the pattern.');
    await s.click('Add style warp');
    await s.type('Search choices', 'nowhere');
    await s.click(app => app.getByRole('option').filter({hasText: /^NOWHERE/}).first());
    await s.app.locator(':focus').evaluate(e => e.blur());
    await s.quiet();
    await s.wait(1);
    await s.say('Strength is the size of the bend in blocks. Try 60.');
    await s.type('Warp 1 multiplier', '60', {enter: true});
    await s.quiet();
    await s.wait(1);
    await s.say('Zoom sets how wide each bend is. Try 1.5.');
    await s.type('Warp 1 zoom', '1.5', {enter: true});
    await s.quiet();
    await s.wait(1.4);
  },
  'generators/noise-terrain': async s => {
    await open(s, amber({generators: {hills: generator(simplex({}, wide))}, links: []}));
    await view(s, '3D world');
    await s.roll();
    await s.say('Without a generator the land is flat at sea level.');
    await s.wait(.6);
    await s.say('Open Noise. The generator hills exists, but no biome uses it yet.');
    await s.click('Noise');
    await s.quiet();
    await s.click('Use in biome');
    await s.click(app => app.getByRole('option').filter({hasText: 'biomes/meadow.json'}).first());
    await s.say('Black becomes the minimum height. White becomes the maximum.');
    await s.type('Minimum offset', '-6');
    await s.type('Maximum offset', '70');
    await s.wait(.5);
    await s.click('Add terrain band');
    await s.quiet();
    await s.say('Look at the 3D world again: the picture is land.');
    await s.click('3D world');
    await s.quiet();
    await s.drag({x: 420, y: 100, width: 700, height: 470}, 120, -30, {button: 'right', seconds: 1.6});
    await s.wait(1.4);
  },
  'generators/noise-expression': async s => {
    await open(s, amber({generators: {hills: generator(simplex())}, links: [{generator: 'hills', min: -12, max: 60}]}));
    await view(s, 'Noise');
    await s.roll();
    await s.say('An expression is a formula that makes the noise.');
    await s.click('New expression');
    await s.type('Resource key', 'island');
    await s.click('Create expression');
    await s.quiet();
    await s.wait(.6);
    await s.say('Templates give you a start. Island is high in the middle.');
    await s.click('Island');
    await s.quiet();
    await s.wait(1);
    await s.say('A variable gives a number a name. Add one called radius.');
    await s.click('Add variables');
    await s.type('Variable name', 'radius');
    await s.click('Add constant');
    await s.type('Constant radius', '240', {enter: true});
    await s.say('Use the name in the formula. The island grows to 240 blocks.');
    await s.type('Formula', 'max(0, 1 - sqrt(x*x + y*y) / radius)', {enter: true, pace: .04});
    await s.quiet();
    await s.wait(1.2);
    await s.say('In a generator, Expression replaces the style of a layer.');
    await s.cut(async () => { await view(s, 'Noise'); await tap(s, 'generators/hills.json'); await s.quiet(); });
    await s.click('Expression');
    await s.click(app => app.getByRole('option').filter({hasText: 'island'}).first());
    await s.quiet();
    await s.wait(1.4);
  },
  'generators/expression-still': async s => {
    await open(s, amber({files: {'expressions/island.json': {expression: 'max(0, 1 - sqrt(x*x + y*y) / radius)', variables: [{name: 'radius', staticValue: 240}]}}}));
    await view(s, 'Noise');
    await tap(s, 'expressions/island.json'); await s.quiet(); await s.wait(.6);
    await s.still('generators/expression');
  },
  'generators/noise-stills': async s => {
    await open(s, amber({generators: {hills: generator([simplex({}, wide), {seed: 40, style: {style: 'PERLIN', zoom: .6, fracture: {style: 'NOWHERE', zoom: .3, multiplier: 18}}, opacity: .25}]), plains: generator(simplex({}, {zoom: 4}))}}));
    await view(s, 'Noise');
    await tap(s, 'generators/hills.json'); await s.quiet(); await s.wait(.6);
    await s.still('generators/noise', [
      ['generators/plains.json', 'List'], ['Terrain', 'Colors'], ['2D', '2D and 3D'], ['Fit range', 'Tools'], ['Create heightmap', 'Files'],
      [{x: 560, y: 200, width: 300, height: 250}, 'Picture'], [{x: 502, y: 512, width: 424, height: 126}, 'Values'], ['Use in biome', 'Use in biome'],
      ['Layer', 'Tabs'], ['Add layer', 'Layers'], ['Noise output', 'Tree'],
    ]);
    await tap(s, 'Select noise 1'); await s.wait(.6); await s.quiet();
    await s.still('generators/noise-layer', [], {crop: {x: 946, y: 40, width: 334, height: 652}, pad: 0});
    await s.wheel({x: 960, y: 400, width: 280, height: 250}, 1200); await s.wait(.5);
    await s.still('generators/noise-layer-2', [], {crop: {x: 946, y: 40, width: 334, height: 652}, pad: 0});
    await tap(s, 'Output'); await s.wait(.5);
    await s.still('generators/noise-output', [], {crop: {x: 946, y: 40, width: 334, height: 652}, pad: 0});
    await s.wheel({x: 960, y: 400, width: 280, height: 250}, 1200); await s.wait(.5);
    await s.still('generators/noise-output-2', [], {crop: {x: 946, y: 40, width: 334, height: 652}, pad: 0});
    await tap(s, 'View'); await s.wait(.5);
    await s.still('generators/noise-view', [], {crop: {x: 946, y: 40, width: 334, height: 320}, pad: 0});
    await tap(s, 'Measure area'); await s.wait(.4);
    await s.drag(field, 130, 110, {x: .3, y: .3, seconds: .5}); await s.wait(.5);
    await s.still('generators/noise-measure', [], {crop: {x: 494, y: 40, width: 446, height: 600}, pad: 0});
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
    await open(s, amber({dimension: {worldBoundary: {size: 160}}, files: {'images/island.png': await png(192, island), 'image-maps/island.json': heights()}}));
    await view(s, 'Image maps');
    await tap(s, 'image-maps/island.json'); await s.wait(.5); await tap(s, 'Toggle sidebar', 'Chunks'); await s.wait(1);
    await s.page.mouse.move(5, 5); await s.wait(.3);
    await s.still('generators/map-overlays', [], {crop: app => app.locator('canvas').nth(1), pad: 0});
  },
  'generators/map-stills': async s => {
    await open(s, amber({
      region: places,
      files: {
        ...biomes(), 'images/island.png': await png(192, island), 'images/zones.png': await png(192, zones, 3),
        'images/inlet.png': await png(192, (x, y) => 255 * Math.max(0, Math.min(1, 1.5 - Math.hypot(x - .3, y + .3) * 1.8))),
        'image-maps/island.json': heights(),
        'image-maps/zones.json': {source: 'zones', type: 'COLOR_MAP', ...at96, colors: {'#1D4ED8': 'sea', '#DDB892': 'beach', '#2D6A4F': 'forest', '#D8A23A': 'steppe'}},
        'image-maps/inlet.json': {source: 'inlet', type: 'GRAYSCALE_MASK', ...at96, sampling: 'BILINEAR'},
      },
      dimension: {imageMaps: [
        {key: 'coast', map: 'island', application: 'TERRAIN_HEIGHT', masks: [{map: 'inlet'}]}, {key: 'inlet', map: 'inlet', application: 'MASK'},
        {key: 'biomes', map: 'zones', application: 'BIOME'},
      ], worldBoundary: {size: 160}},
    }));
    await view(s, 'Image maps');
    await tap(s, 'image-maps/island.json'); await s.wait(.5); await tap(s, 'Toggle sidebar'); await s.wait(1);
    await s.still('generators/image-map', [
      ['image-maps/zones.json', 'List'], ['Import PNG', 'Import'], ['Create image map', 'Create'], ['Save interpretation', 'Save'],
      [app => app.locator('canvas').nth(0), 'Source pixels'], [app => app.locator('canvas').nth(1), 'World sampling'], ['Chunks', 'Overlays'], ['Map', 'Tabs'],
    ]);
    const side = {x: 916, y: 40, width: 364, height: 600};
    await s.still('generators/image-map-tab', [], {crop: side, pad: 0});
    for (const [tab, name] of [['Position', 'image-position'], ['Bindings', 'image-bindings']]) {
      await tap(s, tab); await s.wait(.5); await s.still('generators/' + name, [], {crop: side, pad: 0});
    }
    await tap(s, 'image-maps/zones.json'); await s.wait(1); await tap(s, 'Legend'); await s.wait(.5);
    await s.still('generators/image-legend', [['Choose legend targets', 'Targets'], ['Add color', 'Add'], ['Assign #2D6A4F', 'Color']]);
  },
  'generators/map-land': async s => {
    const files = {'images/island.png': await png(192, island), 'image-maps/island.json': heights({blocksPerPixel: 2.6, origin: {x: 256, z: 256}})};
    await world(s, 'map-land', amber({generators: {hills: generator({seed: 1, style: {imageMap: 'island'}})}, links: [{generator: 'hills', min: -24, max: 90}], files}));
  },
  'generators/image-create': async s => {
    await open(s, amber());
    await tap(s, 'Views');
    const file = join(tmpdir(), 'coast.png');
    fs.writeFileSync(file, await png(192, island));
    await s.roll();
    await s.say('An image map puts your own drawing into the world. Open Image maps.');
    await s.click('Image maps');
    await s.wait(.4);
    await s.say('Import a PNG. The resource key is its name in the pack.');
    await s.click('Import PNG');
    await s.type('Resource key', 'coast');
    await s.wait(.3);
    await s.choose('Import PNG', file);
    await s.wait(1);
    await s.say('This is the picture alone. Create image map gives it a meaning.');
    await s.click('Create image map');
    await s.wait(.6);
    await s.say('GRAYSCALE_HEIGHT reads black as low land and white as high land.');
    await s.mark('GRAYSCALE_HEIGHT', 'Gray means height');
    await s.wait(1.2);
    await s.clear();
    await s.click('Create map');
    await s.wait(1);
    await s.say('Set the lowest and the highest point: 40 and 130.');
    await s.type('minimumHeight', '40', {enter: true});
    await s.type('maximumHeight', '130', {enter: true});
    await s.wait(.6);
    await s.cut(async () => { await tap(s, 'Toggle sidebar'); await s.wait(1); });
    await s.say('World sampling shows the result. Click a place to read its height.');
    await s.click(app => app.locator('canvas').nth(1), {x: .6, y: .4});
    await s.wait(1.8);
  },
  'generators/image-place': async s => {
    await open(s, amber({files: {'images/island.png': await png(192, island), 'image-maps/island.json': heights()}, dimension: {worldBoundary: {size: 200}}}));
    await view(s, 'Image maps');
    await tap(s, 'image-maps/island.json'); await s.wait(.5); await tap(s, 'Toggle sidebar', 'Position'); await s.wait(1);
    await s.roll();
    await s.say('Position decides where the picture lies. The yellow frame is the world border.');
    await s.wait(.6);
    await s.say('Blocks per pixel 2 makes the island twice as wide as before.');
    await s.type('Blocks per pixel', '2', {enter: true});
    await s.wait(1);
    await s.say('The view follows the picture. The border looks smaller, and the island reaches past it.');
    await s.wait(.8);
    await s.say('Rotation turns it clockwise around the source pixel.');
    await s.click('Choose rotation');
    await s.click('DEG_90');
    await s.wait(1);
    await s.say('World origin moves it. X 100 is 100 blocks to the east.');
    await s.type('origin x', '100', {enter: true});
    await s.wait(1.4);
  },
  'generators/image-bind': async s => {
    await open(s, await bound([bind('inlet', 'MASK')]));
    await view(s, 'Image maps');
    await tap(s, 'image-maps/island.json'); await s.quiet(); await s.wait(.5);
    await s.roll();
    await s.say('A map does nothing until a dimension uses it. That link is a binding.');
    await s.click('Bindings');
    await s.click('Bind to dimension');
    await s.wait(.5);
    await s.say('TERRAIN_HEIGHT makes the picture the height of the land.');
    await s.click('TERRAIN_HEIGHT');
    await s.click('Add binding');
    await s.wait(.8);
    await s.click('3D world');
    await s.quiet();
    await s.say('The land has the shape of the drawing, with sea around it.');
    await s.wait(1.4);
    await s.cut(async () => { await view(s, 'Image maps'); await tap(s, 'image-maps/island.json', 'Bindings'); await s.quiet(); });
    await s.say('A mask limits the map. White keeps it, black gives back the noise.');
    await s.click('Add mask');
    await s.click(app => app.getByRole('option').first());
    await s.wait(.8);
    await s.click('3D world');
    await s.quiet();
    await s.say('Outside the mask the hills of the noise are back.');
    await s.wait(1.8);
  },
  'generators/image-bound': async s => {
    const height = bind('island', 'TERRAIN_HEIGHT'), mask = bind('inlet', 'MASK');
    await world(s, 'bound-none', await bound([]));
    await world(s, 'bound-height', await bound([height]));
    await world(s, 'bound-biome', await bound([bind('zones', 'BIOME')]));
    await world(s, 'bound-both', await bound([height, bind('zones', 'BIOME')]));
    await world(s, 'bound-block', await bound([bind('arrow', 'SURFACE_BLOCK')]));
    await world(s, 'bound-mask', await bound([mask, {...height, masks: [{map: 'inlet'}]}]));
  },
  'generators/image-legend': async s => {
    await open(s, amber({region: places, files: {
      ...biomes(), 'images/zones.png': await png(192, zones, 3),
      'image-maps/zones.json': {source: 'zones', type: 'COLOR_MAP', ...at96, unknownColor: 'IGNORE', colors: {'#1D4ED8': 'sea', '#DDB892': 'beach'}},
    }}));
    await view(s, 'Image maps');
    await tap(s, 'image-maps/zones.json'); await s.wait(.5); await tap(s, 'Toggle sidebar'); await s.wait(1);
    await s.roll();
    await s.say('In a color map every color stands for a biome, a region or a block.');
    await s.click('Legend');
    await s.wait(.5);
    await s.say('Choose BIOME as legend target.');
    await s.click('Choose legend targets');
    await s.click('BIOME');
    await s.wait(.5);
    await s.say('Green has no target yet. Click it and choose a biome.');
    await s.click('Assign #2D6A4F');
    await s.click(app => app.getByRole('option').filter({hasText: 'biomes/forest.json'}).first());
    await s.wait(.6);
    await s.say('Do the same for the yellow land.');
    await s.click('Assign #D8A23A');
    await s.click(app => app.getByRole('option').filter({hasText: 'biomes/steppe.json'}).first());
    await s.wait(.6);
    await s.say('Click the picture to see which biome a place gets.');
    await s.click(app => app.locator('canvas').nth(1), {x: .62, y: .4});
    await s.wait(1.8);
  },
  'generators/image-noise': async s => {
    await open(s, amber({
      generators: {hills: generator(layer('FLAT'))}, links: [{generator: 'hills', min: -24, max: 90}],
      files: {'images/island.png': await png(192, island), 'image-maps/island.json': heights({blocksPerPixel: 2.6, origin: {x: 256, z: 256}})},
    }));
    await view(s, 'Noise');
    await tap(s, 'View'); await put(s, 'Center X', 256); await put(s, 'Center Z', 256); await tap(s, 'Layer'); await s.quiet();
    await s.roll();
    await s.say('A noise layer can read an image map instead of a style.');
    await s.mark('Image map', 'Picture as noise');
    await s.click('Image map');
    await s.click(app => app.getByRole('option').filter({hasText: 'island'}).first());
    await s.quiet();
    await s.wait(.8);
    await s.say('Black is the minimum of the terrain band, white is the maximum.');
    await s.click('3D world');
    await s.quiet();
    await s.wait(.6);
    await s.say('Your drawing is an island in the 3D world.');
    await s.drag({x: 420, y: 100, width: 700, height: 470}, 130, -20, {button: 'right', seconds: 1.8});
    await s.wait(1.4);
  },
  'generators/heightmap': async s => {
    await open(s, amber({generators: {hills: generator(simplex({}, wide))}}));
    await view(s, 'Noise');
    await s.roll();
    await s.say('Create heightmap turns the noise on screen into a PNG and an image map.');
    await s.click('Create heightmap');
    await s.type('Map key', 'hills');
    await s.wait(.4);
    await s.click('Create map');
    await s.quiet();
    await s.say('The picture covers the same blocks as the noise did.');
  },
  // Creatures

  'generators/people-stills': async s => {
    await open(s, amber({files: people(), dimension: {entitySpawners: ['hills/guard']}}));
    await view(s, 'Entities and loot');
    const side = {x: 950, y: 40, width: 330, height: 640};
    await tap(s, 'spawners/hills/guard.json'); await s.wait(.8);
    await s.still('generators/spawner', [
      ['entities/hills/guard.json', 'List'], ['Create spawn group', 'Group'], [{x: 506, y: 150, width: 422, height: 58}, 'Hours'],
      ['Add spawns', 'Ongoing'], ['Add initialSpawns', 'Initial'], ['Choose group', 'Position'], ['maxEntitiesPerChunk', 'Limit'], ['Night', 'Time'], ['Light min', 'Light'], ['Add maximum rate per chunk', 'Rate'],
    ]);
    await tap(s, 'entities/hills/guard.json'); await s.wait(.8);
    await s.still('generators/entity');
    await tap(s, 'loot/hills/guard.json'); await s.wait(.8);
    await s.still('generators/loot');
    await tap(s, 'markers/hills/guard.json'); await s.wait(.8);
    await s.still('generators/marker');
    await tap(s, 'loot/hills/guard.json', 'Edit drop 1'); await s.wait(.8);
    await s.still('generators/loot-item');
  },
  'generators/people-group': async s => {
    await open(s, amber({region: places, files: biomes()}));
    await tap(s, 'Views');
    await s.roll();
    await s.say('A creature needs two files: what it is and when it appears.');
    await s.click('Entities and loot');
    await s.click('Create spawn group');
    await s.wait(.5);
    await s.say('Create spawn group makes both. Night patrol brings skeletons after dark.');
    await s.click('Night patrol');
    await s.wait(.8);
    await s.say('The key is the name of the files. The name tag floats over the head.');
    await s.type('Spawn key', 'hills/guard');
    await s.type('Name tag', 'Hill Guard');
    await s.say('Spawn in decides where: the whole dimension, a region or one biome.');
    await s.click(app => app.getByRole('button', {name: /Spawn in/}).first());
    await s.click(app => app.getByRole('option').filter({hasText: 'biomes/forest.json'}).first());
    await s.wait(.5);
    await s.say('Replace vanilla drops also makes a loot table.');
    await s.click('Replace vanilla drops');
    await s.wait(.8);
    await s.click('Create linked resources');
    await s.wait(1);
    await s.say('Three files are ready: spawner, entity and loot.');
    await s.wait(1.4);
  },
  'generators/people-spawner': async s => {
    await open(s, amber({files: people(), dimension: {entitySpawners: ['hills/guard']}}));
    await view(s, 'Entities and loot');
    await tap(s, 'spawners/hills/guard.json');
    await s.roll();
    await s.say('The strip shows the hours in which this group may appear.');
    await s.click('Night');
    await s.wait(.7);
    await s.say('Light max 7 keeps the skeletons away from torches.');
    await s.type('Light max', '7', {enter: true});
    await s.wait(.5);
    await s.say('Chunk limit is the most creatures of this kind in one chunk.');
    await s.type('maxEntitiesPerChunk', '3', {enter: true});
    await s.wait(.5);
    await s.say('Min and Max set the size of a group. Rarity 1 is the most common.');
    await s.type('spawns 1 maxSpawns', '3', {enter: true});
    await s.wait(.6);
    await s.say('Add a second creature to the same group with the plus.');
    await s.click('Add spawns');
    await s.click(app => app.getByRole('option').filter({hasText: 'sheep'}).first());
    await s.wait(1.4);
  },
  'generators/people-entity': async s => {
    await open(s, amber({files: people(), dimension: {entitySpawners: ['hills/guard']}}));
    await view(s, 'Entities and loot');
    await tap(s, 'entities/hills/guard.json');
    await s.roll();
    await s.say('An entity is one creature: its kind, its gear and its behavior.');
    await s.wait(.4);
    await s.say('Give it an iron sword. Click Main hand and search.');
    await s.click(app => app.getByRole('button', {name: /Main hand/i}).first());
    await s.type('Search choices', 'iron_sword');
    await s.click(app => app.getByRole('option').first());
    await s.wait(.8);
    await s.say('1 in 3 means one of three guards carries it.');
    await s.type('mainHand rarity', '3', {enter: true});
    await s.wait(.6);
    await s.say('Glowing draws a bright outline that players see through walls.');
    await s.click('Glowing');
    await s.wait(1.4);
  },
  'generators/people-loot': async s => {
    await open(s, amber({files: people(), dimension: {entitySpawners: ['hills/guard']}}));
    await view(s, 'Entities and loot');
    await tap(s, 'loot/hills/guard.json');
    await s.roll();
    await s.say('A loot table is a list of items and the rules for drawing from it.');
    await s.click('Add item');
    await s.type('Search choices', 'emerald');
    await s.click(app => app.getByRole('option').first());
    await s.wait(.6);
    await s.say('1 in 8 makes the emerald a rare find.');
    await s.type('Drop 3 rarity', '8', {enter: true});
    await s.wait(.5);
    await s.say('Picks are how many items come out. Attempts are how often Iris draws.');
    await s.type('maxPicked', '3', {enter: true});
    await s.type('maxTries', '16', {enter: true});
    await s.wait(.6);
    await s.say('Every failed roll costs an attempt. Leave more attempts than picks.');
    await s.wait(1.2);
  },
  'generators/people-marker': async s => {
    await open(s, amber({files: people(), dimension: {entitySpawners: ['hills/guard']}, biome: {objects: [{place: ['ruins/shrine'], chance: .02}]}}));
    await view(s, 'Entities and loot');
    await tap(s, 'markers/hills/guard.json');
    await s.roll();
    await s.say('A marker ties a spawner to a block inside an object, such as a ruin.');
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

  // Jigsaw

  'generators/jig-create': async s => {
    await open(s, amber());
    await tap(s, 'Views');
    await s.roll();
    await s.say('A jigsaw structure grows out of pieces that fit together.');
    await s.click('Jigsaw replay');
    await s.click('Structure templates');
    await s.wait(1);
    await s.say('Three kits come with all their pieces. This one is a village.');
    await s.click('Modular settlement');
    await s.type('Structure key', 'hills/village');
    await s.say('Place on the surface also adds it to your dimension.');
    await s.click('Create structure');
    await s.quiet();
    await s.say('You see one village from above. Every box is a piece.');
    await s.wait(.8);
    await s.say('Textured model shows the same village in blocks.');
    await s.click('Textured model');
    await s.quiet();
    await s.wait(.6);
    await s.drag(plan, 160, 0, {button: 'right', seconds: 1.6});
    await s.wait(1.4);
  },
  'generators/jig-replay': async s => {
    await kit(s, 'Modular settlement', 'hills/village');
    await s.roll();
    await s.say('The replay shows how a village is put together. Go to the start.');
    await s.click('Start');
    await s.wait(.6);
    await s.say('First comes one piece from the start pool: the village square.');
    await s.wait(.4);
    await s.say('Next piece jumps to the next one that found its place.');
    for (let i = 0; i < 4; i++) { await s.click('Next piece'); await s.wait(.5); }
    await s.say('Next rejection stops where a piece did not fit.');
    await s.click('Next rejection');
    await s.wait(.5);
    await s.mark(app => app.getByText('Collision', {exact: true}).first(), 'Why');
    await s.say('Collision: something else already stands there.');
    await s.wait(1);
    await s.say('Final layout shows the finished village.');
    await s.click('Final layout');
    await s.wait(1);
    await s.say('The plus gives another seed: another village from the same pieces.');
    await s.click('Next seed');
    await s.wait(1);
    await s.click('Next seed');
    await s.wait(1.4);
  },
  'generators/jig-pool': async s => {
    await kit(s, 'Modular settlement', 'hills/village');
    await s.roll();
    await s.say('A pool is a bag of pieces. Iris draws the next piece from it.');
    await s.click('Graph');
    await s.click('Inspect jigsaw-pools/hills/village/paths.json');
    await s.quiet();
    await s.wait(.6);
    await s.say('Four pieces are in this bag. The number behind each is its weight.');
    await s.click('Select member 4');
    await s.wait(.5);
    await s.say('The cottage has weight 2. Give it 12 to draw it much more often.');
    await s.type(app => app.getByRole('textbox', {name: /weight/i}).last(), '12', {enter: true});
    await s.wait(.6);
    await s.say('Look at the village again. Most paths end in a cottage early.');
    await s.click(app => app.getByRole('button', {name: /^Replay /}).first());
    await s.quiet();
    await s.wait(1.8);
  },
  'generators/jig-connect': async s => {
    await kit(s, 'Modular settlement', 'hills/village');
    await openPiece(s, 'end');
    await put(s, 'Connector 1 name', 'iris:dor');
    await openPiece(s, 'hall');
    await s.wait(.6);
    await s.roll();
    await s.say('This is a path from above. The arrows are its connectors.');
    await s.click('Connector 1');
    await s.wait(.5);
    await s.say('Matches lists what can be attached here, and what cannot.');
    await s.click('Matches');
    await s.wait(.8);
    await s.say('The cottage does not fit: its connector has another name.');
    await s.mark(app => app.getByText('Target name mismatch').first(), 'The reason');
    await s.wait(1);
    await s.say('Click the cottage to go to its connector.');
    await s.click('Candidate 4');
    await s.quiet();
    await s.wait(.5);
    await s.say('The name has a typing mistake. It has to be iris:door.');
    await s.type('Connector 1 name', 'iris:door', {enter: true});
    await s.wait(.5);
    await s.cut(async () => { await openPiece(s, 'hall'); await tap(s, 'Connector 1', 'Matches'); await s.wait(.6); });
    await s.say('Back at the path, the cottage fits.');
    await s.wait(1.6);
  },
  'generators/jig-place': async s => {
    await kit(s, 'Modular settlement', 'hills/village');
    await s.roll();
    await s.say('Placement decides how often the village stands in your world.');
    await s.click('Placement');
    await s.quiet();
    await s.wait(1);
    await s.say('The land is divided into squares. Each one gets a single village.');
    await s.wait(.8);
    await s.say('Spacing is the width of a square in chunks. Try 16.');
    await s.type(app => app.getByRole('textbox', {name: /spacing$/i}).first(), '16', {enter: true});
    await s.quiet();
    await s.wait(1.2);
    await s.say('Separation keeps two villages apart. It has to be smaller.');
    await s.type(app => app.getByRole('textbox', {name: /separation$/i}).first(), '4', {enter: true});
    await s.quiet();
    await s.wait(1.6);
  },
  'generators/jig-stills': async s => {
    await kit(s, 'Modular settlement', 'hills/village');
    await s.still('generators/jig-replay', [
      ['Assemble', 'Build'], ['Assembly seed', 'Seed'], ['Structure templates', 'Kits'], ['Footprint', 'Look'],
      ['Assembly timeline', 'Timeline'], ['Next piece', 'Jumps'], ['Structure', 'Tabs'], ['maxDepth', 'Limits'],
    ]);
    await s.wheel({x: 960, y: 300, width: 280, height: 250}, 1400); await s.wait(.5);
    await s.still('generators/jig-structure', [], {crop: {x: 916, y: 40, width: 364, height: 652}, pad: 0});
    await tap(s, 'Placement'); await s.wait(1); await s.quiet();
    await s.still('generators/jig-placement');
    await tap(s, 'Graph'); await s.wait(.6);
    await s.still('generators/jig-graph', [], {crop: {x: 916, y: 40, width: 364, height: 400}, pad: 0});
    await tap(s, 'Inspect jigsaw-pools/hills/village/paths.json'); await s.wait(1);
    await s.still('generators/jig-pool', [
      [app => app.getByRole('button', {name: /^Replay /}).first(), 'Way back'], ['Add piece', 'Add'], ['Empty end', 'Empty'], ['Select member 1', 'Entry'], [{x: 974, y: 80, width: 294, height: 90}, 'Fallback'], [{x: 974, y: 285, width: 294, height: 66}, 'Weight'],
    ]);
    await openPiece(s, 'fork'); await s.wait(1);
    await s.still('generators/jig-piece', [
      ['Connections', 'Look'], ['Move on grid', 'Move'], [app => app.locator('canvas').first(), 'From above'], ['Add connector', 'Add'], ['Connector 1', 'List'],
      ['Matches', 'Tabs'],
    ]);
    await tap(s, 'Matches'); await s.wait(.6);
    await s.still('generators/jig-matches', [], {crop: {x: 906, y: 40, width: 374, height: 652}, pad: 0});
    await tap(s, 'Rules'); await s.wait(.4);
    await s.still('generators/jig-rules', [], {crop: {x: 906, y: 40, width: 374, height: 400}, pad: 0});
  },
  'generators/jig-pairs': async s => {
    await kit(s, 'Modular settlement', 'hills/village');
    await put(s, 'Assembly seed', 1338);
    for (const [name, field, value, back] of [
      ['base'], ['depth-1', 'maxDepth', 1, 4], ['depth-2', 'maxDepth', 2, 4], ['depth-7', 'maxDepth', 7, 4], ['seed-1', 'Assembly seed', 1331, 1338], ['seed-2', 'Assembly seed', 1333, 1338],
    ]) {
      if (field) await put(s, field, value);
      await s.quiet(); await s.wait(.6);
      await s.still('generators/jig-' + name, [], {crop: plan, pad: 0});
      if (field) await put(s, field, back);
    }
    const near = async (name, amount = -300) => { await s.wheel(model, amount); await s.page.mouse.move(5, 5); await s.quiet(); await s.wait(1); await s.still('generators/jig-' + name, [], {crop: model, pad: 0}); };
    await tap(s, 'Textured model'); await s.wait(1); await s.quiet(); await near('model', -45);
    for (const [name, key] of [['Basic dungeon', 'dungeon'], ['Branching tunnels', 'tunnels']]) {
      await kit(s, name, 'hills/' + key);
      await put(s, 'Assembly seed', key === 'dungeon' ? 1334 : 1341);
      await tap(s, 'Textured model'); await s.wait(1); await s.quiet(); await near(key);
      await tap(s, 'Cutaway'); await s.wait(.6); await s.quiet(); await s.wait(1); await s.still(`generators/jig-${key}-cut`, [], {crop: model, pad: 0});
    }
  },

  // Pack references

  'generators/refs-stills': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Pack references'); await s.wait(.6);
    await put(s, 'Filter references', 'flower-forest'); await s.wait(.6);
    await s.still('generators/references', [
      ['Filter references', 'Filter'], [app => app.getByRole('button', {name: /^Edit /}).first(), 'Uses'], [{x: 789, y: 144, width: 479, height: 28}, 'Is used'],
    ]);
  },
  'generators/refs-missing': async s => {
    await open(s, amber({
      region: {landBiomes: ['meadow', 'pine-coast']},
      biome: {objects: [{place: ['ruins/shrine', 'trees/pine'], chance: .02}]}, files: {'objects/ruins/shrine.iob': shrine()},
    }));
    await view(s, 'Pack references'); await s.wait(.6);
    await s.still('generators/references-missing');
  },
  'generators/refs-find': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await tap(s, 'Views');
    await s.roll();
    await s.say('Pack references shows which file uses which.');
    await s.click('Pack references');
    await s.quiet();
    await s.wait(.6);
    await s.say('Type a part of a name to keep only the links that matter.');
    await s.type('Filter references', 'meadows');
    await s.wait(.8);
    await s.say('The file on the left uses the file on the right.');
    await s.wait(1);
    await s.say('Click the left side to go to the setting that makes the link.');
    await s.click(app => app.getByRole('button', {name: /^Edit regions\//}).first());
    await s.quiet();
    await s.wait(1.8);
  },

  // Load views

  'generators/load-stills': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await tap(s, 'Views');
    await view(s, 'Decorator Load'); await tap(s, 'Zoom out'); await s.wait(1); await s.quiet();
    await s.still('generators/load', [
      ['Decorator Load', 'Views'], [{x: 290, y: 84, width: 726, height: 560}, 'Map'], ['Local sketch', 'Source'], [{x: 1038, y: 46, width: 238, height: 324}, 'In view'],
    ]);
    for (const name of ['Object Load', 'Decorator Load', 'Layer Load']) {
      await view(s, name); await s.wait(1); await s.quiet();
      await s.still('generators/load-' + name.split(' ')[0].toLowerCase(), [], {crop: {x: 400, y: 80, width: 520, height: 420}, pad: 0});
    }
  },
  'generators/load-pair': async s => {
    const plants = (count, chance) => ['short_grass', 'fern', 'dandelion', 'poppy', 'azure_bluet', 'oxeye_daisy', 'cornflower', 'allium', 'red_mushroom', 'brown_mushroom', 'lily_of_the_valley', 'sweet_berry_bush']
      .slice(0, count).map(name => ({palette: [block(name)], chance}));
    for (const [name, chance] of [['before', .05], ['after', .01]]) {
      const files = biomes();
      files['biomes/forest.json'].decorators = plants(12, chance);
      files['biomes/steppe.json'].decorators = plants(5, .05);
      await open(s, amber({region: {...places, seaBiomes: ['meadow'], shoreBiomes: ['meadow']}, dimension: {landChance: 1, biomeZoom: 4}, files, biome: {decorators: plants(2, .05)}}));
      await view(s, 'Decorator Load'); await s.wait(1); await s.quiet();
      await s.still('generators/load-' + name, [[{x: 458, y: 100, width: 60, height: 50}, 'Forest'], [{x: 385, y: 250, width: 60, height: 50}, 'Steppe'], [{x: 620, y: 230, width: 60, height: 50}, 'Meadow']], {crop: {x: 270, y: 40, width: 1010, height: 460}, pad: 0});
    }
  },
  'generators/load-clip': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await tap(s, 'Views');
    await tap(s, 'Biomes'); await tap(s, 'Zoom out'); await s.wait(1); await s.quiet();
    await s.roll();
    await s.say('The load views show which biome asks for the most work.');
    await s.click('Object Load');
    await s.quiet();
    await s.wait(.6);
    await s.say('Red is the heaviest biome. Green has about a third of its load.');
    await s.wait(.8);
    await s.say('Point at a red place. The line at the bottom names the biome.');
    await s.move({x: 510, y: 400, width: 20, height: 20});
    await s.wait(1.6);
    await s.say('The pencil in the list opens this biome.');
    await s.click('Edit biomes/tundra/amber-poplar-forest.json');
    await s.quiet();
    await s.wait(.6);
    await s.move({x: 1005, y: 118, width: 16, height: 14});
    await s.type('Find a setting', 'objects');
    await s.say('The list objects says what the biome places, and how often.');
    await s.click('Edit objects');
    await s.wait(1.8);
  },
};
