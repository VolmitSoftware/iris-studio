// Structures from jigsaw pieces.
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

module.exports = {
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
};
