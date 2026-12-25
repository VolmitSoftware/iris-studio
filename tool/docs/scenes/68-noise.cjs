// The noise atlas and the noise designer.
const fs = require('node:fs'), {crc32} = require('node:zlib'), {tmpdir} = require('node:os'), {dirname, join} = require('node:path');

function zip(files) {
  const parts = [], list = [];
  let at = 0;
  for (const [name, content] of Object.entries(files)) {
    const data = Buffer.from(JSON.stringify(content, null, 2)), path = Buffer.from(name);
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

const layer = (palette, height) => ({palette: [{block: 'minecraft:' + palette}], minHeight: height, maxHeight: height});
const shape = (style, zoom, seed = 279) => ({seed: 310, composite: [{seed, style: {style, zoom}}]});
const noise = (name, style, more = {}) => ({name, styleValue: {style, ...more}});
/** Amber Hills with one biome that has no terrain shape yet, and these files. */
async function load(s, files = {}) {
  const pack = {
    'dimensions/amber-hills.json': {
      name: 'Amber Hills', version: 1, mode: {type: 'OVERWORLD'}, regions: ['meadows'],
      logicalHeight: 384, dimensionHeight: {min: -64, max: 320},
    },
    'regions/meadows.json': {name: 'Meadows', landBiomes: ['meadow'], seaBiomes: ['meadow'], shoreBiomes: ['meadow']},
    'biomes/meadow.json': {
      name: 'Amber Meadow', derivative: 'minecraft:plains', vanillaDerivative: 'minecraft:plains',
      layers: [layer('grass_block', 1), layer('dirt', 4), layer('stone', 60)], generators: [],
    },
    ...files,
  };
  const file = join(fs.mkdtempSync(join(tmpdir(), 'pack-')), 'amber-hills.zip');
  fs.writeFileSync(file, zip(Object.fromEntries(Object.entries(pack).map(([path, value]) => ['amber-hills/' + path, value]))));
  try { await s.load(file); } finally { fs.rmSync(dirname(file), {recursive: true, force: true}); }
}
/** Own pictures for the wall of the atlas. */
const own = {
  'generators/hills.json': shape('SIMPLEX', 2),
  'generators/highlands.json': shape('ALPINE', 1.5),
  'generators/canyons.json': shape('RAVINE', 1.5),
  'expressions/islands.json': {
    expression: '(0.5 - 0.5 * cos(pi * min(max((coast - 0.45) / (0.65 - 0.45), 0), 1))) * (0.3 + peaks * 0.65)',
    variables: [noise('coast', 'SIMPLEX', {zoom: 3, octaves: 3, seed: 1}), noise('peaks', 'ALPINE', {zoom: 2, seed: 2})],
  },
  'expressions/mesas.json': {
    expression: 'max(mesas * 0.95, slopes * 0.45)',
    variables: [noise('mesas', 'PLATEAU', {seed: 1}), noise('slopes', 'ERODED', {zoom: 1.5, seed: 2})],
  },
};

/** Two biomes that use the shapes, one of them all three. */
const lands = {
  'regions/meadows.json': {name: 'Meadows', landBiomes: ['meadow', 'canyon'], seaBiomes: ['meadow'], shoreBiomes: ['meadow']},
  ...Object.fromEntries([['meadow', 'Amber Meadow', ['hills']], ['canyon', 'Amber Canyon', ['hills', 'highlands', 'canyons']]].map(([key, name, shapes]) => [`biomes/${key}.json`, {
    name, derivative: 'minecraft:plains', vanillaDerivative: 'minecraft:plains',
    layers: [layer('grass_block', 1), layer('dirt', 4), layer('stone', 60)],
    generators: shapes.map(generator => ({generator, min: 4, max: 54})),
  }])),
};
/** Waits off camera until every noise has its cost. */
const measured = s => s.cut(async () => { for (let i = 0; i < 600 && await s.has('Cancel'); i++) await s.wait(.2); });

const number = label => app => app.getByRole('textbox', {name: label, exact: true}).first();
const nameField = app => app.getByLabel('Name', {exact: true}).last();
const searchField = app => app.locator('input[name="Search pack, settings and actions"]');
const option = (s, text) => s.click(app => app.getByRole('option').filter({hasText: text}).first());
/** Chooses from an open list. */
const pick = async (s, text, name = text.toUpperCase()) => {
  await s.type('Search choices', text);
  await s.wait(.5);
  await option(s, new RegExp('^' + name));
};
/** Waits for the picture. The film shows the first second of it. */
const settle = async (s, seconds = .8) => {
  const busy = () => s.frame.evaluate(() => /Drawing |Refining…|Sampling…|Preparing terrain/.test(document.body.innerText));
  await s.wait(.3);
  for (let i = 0; i < 4 && await busy(); i++) await s.wait(.2);
  if (await busy()) await s.cut(async () => { for (let i = 0; i < 200 && await busy(); i++) await s.wait(.2); });
  await s.quiet();
  await s.wait(seconds);
};
/** Waits off camera until no small picture in the box changes any more. */
const drawn = (s, box) => s.cut(async () => {
  const clip = await s.onFilm(box);
  for (let last, same = 0, i = 0; same < 3 && i < 80; i++, await s.wait(.4)) {
    const now = (await s.page.screenshot({clip})).toString('base64');
    same = now === last ? same + 1 : 0;
    last = now;
  }
});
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
/** The space that several things take up together. */
const around = async (s, ...targets) => {
  const boxes = [];
  for (const target of targets) boxes.push(await s.area(target));
  const x = Math.min(...boxes.map(b => b.x)), y = Math.min(...boxes.map(b => b.y));
  return {x, y, width: Math.max(...boxes.map(b => b.x + b.width)) - x, height: Math.max(...boxes.map(b => b.y + b.height)) - y};
};
const park = s => s.move({x: 1000, y: 712, width: 8, height: 8}, {seconds: .2});
/** Drags a slider between two of its values and lets go when its field shows the second one. */
const slide = async (s, name, from, to, [low, high], seconds = 1.6) => {
  const bar = await s.area(app => app.getByRole('slider', {name, exact: true}).first());
  const at = value => bar.width * (value - low) / (high - low);
  await s.move(bar, {x: at(from) / bar.width, y: .5});
  await s.page.mouse.down();
  await s.glide(s.at[0] + at(to) - at(from), s.at[1], seconds);
  for (let i = 0; i < 8; i++) {
    await s.wait(.12);
    const off = at(to) - at(Number(await number(name)(s.app).inputValue()));
    if (Math.abs(off) < .5) break;
    await s.glide(s.at[0] + Math.sign(off) * Math.max(1, Math.round(Math.abs(off))), s.at[1], .1);
  }
  await s.page.mouse.up();
  await s.wait(.3);
};

// The atlas

const wall = {x: 482, y: 90, width: 780, height: 600};
const atlas = async s => {
  await s.click('Views', {after: .3});
  await s.click(await row(s, 'Noise atlas'), {after: .3});
  await drawn(s, wall);
};
const last = name => app => app.getByRole('button', {name, exact: true}).last();
const relief = app => app.getByLabel('Noise terrain', {exact: true}).first();

// The designer

const design = async (s, name) => {
  await s.click('Pack', {after: .3});
  await s.click(await row(s, 'Noise designs'), {after: .3});
  await s.click(await row(s, 'Open ' + name), {after: .3});
  await s.click('Close Dimension Amber Hills', {after: .3});
  await s.click('Design', {after: .3});
  await settle(s);
};
/** A box on the canvas and its scale. The canvas above the boxes takes the pointer. */
const node = async (s, title) => {
  const item = s.app.getByRole('button', {name: 'Select ' + title, exact: true}).first();
  await item.waitFor();
  const box = await s.box(item), scale = box.width / 170;
  return {...box, scale, at: (x, y) => ({x: box.x + (x - 1) * scale - .5, y: box.y + (y - 1) * scale - .5, width: 1, height: 1})};
};
const outlet = async (s, title) => (await node(s, title)).at(172, 12);
const inlet = async (s, title, port) => (await node(s, title)).at(0, 41 + 20 * port);
const pull = (s, from, to, seconds = 1.3) => s.drag(from, to.x - from.x, to.y - from.y, {seconds});

module.exports = {
  'generators/atlas-pictures': async s => {
    await load(s, own);
    await atlas(s);
    await s.wheel(wall, 3500, {turns: 20});
    await s.wait(.5);
    await s.click('VORTEX');
    await settle(s);
    await drawn(s, wall);
    await park(s);
    const colors = await around(s, 'Terrain', 'Grayscale'), sizes = await around(s, 'Smaller pictures', 'Larger pictures');
    const close = await s.area('Close'), middle = sizes.x + sizes.width, costs = await s.area('Measure cost'), below = costs.y + costs.height + 4;
    await s.still('generators/atlas', [
      ['Search noise', '', 'within'], [await around(s, 'All', 'Land shapes'), '', 'below'], [colors, '', 'above'],
      [await around(s, '2D', '3D'), '', 'above'], [sizes, '', 'above'],
      [{x: colors.x, y: below, width: middle - colors.x, height: 696 - below}, '', 'inside'],
      [{x: middle + 18, y: 42, width: close.x + close.width - middle - 18, height: 654}, '', 'above'],
    ]);
    await s.click('Land shapes');
    await s.click('RAVINE');
    await settle(s);
    await park(s);
    await s.still('generators/atlas-style', [], {crop: {x: middle + 14, y: 38, width: 1280 - middle - 14, height: 650}, pad: 0});
  },
  'generators/atlas-find': async s => {
    await load(s, own);
    await s.roll();
    await s.say('Press N to open the Noise atlas.');
    await s.press('n', {shown: 'N'});
    await s.wait(1);
    await drawn(s, wall);
    await s.say('The shapes and designs of your pack come first, then the styles of Iris.');
    await s.wait(.6);
    await s.say('Every picture shows 512 by 512 blocks.');
    await s.wheel(wall, 1500, {turns: 14});
    await s.wait(.8);
    await drawn(s, wall);
    await s.wait(.8);
    await s.say('The families on the left keep only patterns of one kind.');
    await s.click('Hexagons');
    await s.wait(1);
    await s.say('3D turns the wall into small landscapes. Light places are high.');
    await s.click('3D');
    await s.wait(.6);
    await drawn(s, wall);
    await s.wait(1.2);
    await s.say('Search looks through all names and descriptions.');
    await s.click('All');
    await s.wait(.6);
    await s.type('Search noise', 'smoke');
    await s.wait(.6);
    await drawn(s, wall);
    await s.wait(1.4);
  },
  'generators/atlas-cost': async s => {
    await load(s, {...own, ...lands});
    await atlas(s);
    await s.click('Terrain shapes');
    await drawn(s, wall);
    await s.roll();
    await s.say('Measure cost finds out how long Iris needs for each noise.');
    await s.click('Measure cost');
    await s.wait(1);
    await measured(s);
    await s.say('The number under a name compares it with one layer of simplex.');
    await s.wait(.8);
    await s.say('Sort by cost puts the most expensive noise first.');
    await s.click('Sort by cost');
    await drawn(s, wall);
    await s.wait(.8);
    await s.cut(async () => { await park(s); await s.still('generators/atlas-cost'); });
    await s.say('Biomes adds up the terrain shapes that each biome uses.');
    await s.click('Biomes');
    await s.wait(1.8);
  },
  'generators/atlas-style': async s => {
    await load(s, own);
    await atlas(s);
    await s.click('Cells');
    await drawn(s, wall);
    await s.roll();
    await s.say('Click a style. It opens large beside the wall.');
    await s.click('CELLULAR');
    await settle(s);
    await s.say('Drag Zoom to the right. The cells become larger.');
    await slide(s, 'Zoom', 1, 3.5, [.1, 8]);
    await settle(s);
    await s.say('Octaves add fine detail on top.');
    await slide(s, 'Octaves', 1, 4, [1, 8]);
    await settle(s);
    await s.say('An exponent above 1 makes the dark areas grow.');
    await slide(s, 'Exponent', 1, 2.5, [.25, 4]);
    await settle(s);
    await s.say('3D shows the pattern as land. Turn it with the right mouse button.');
    await s.click(last('3D'));
    await settle(s, .5);
    await s.drag(relief, 170, 0, {button: 'right', seconds: 1.4});
    await s.wait(.8);
    await s.say('Next noise opens the neighbor with its own values.');
    await s.click('Next noise');
    await settle(s);
    await s.say('Escape closes the large picture.');
    await s.press('Escape', {shown: 'Esc'});
    await s.wait(1);
  },
  'generators/atlas-new': async s => {
    await load(s, own);
    await atlas(s);
    await s.click('Land shapes');
    await drawn(s, wall);
    await s.roll();
    await s.say('Look for a pattern that you like.');
    await s.wheel(wall, 1200, {turns: 12});
    await s.wait(.8);
    await drawn(s, wall);
    await s.say('RANGES makes mountain chains. Click it.');
    await s.click('RANGES');
    await settle(s);
    await s.say('Zoom 2 makes the chains twice as wide.');
    await s.type(number('Zoom'), '2', {enter: true});
    await settle(s);
    await s.say('New terrain shape takes the pattern into your pack.');
    await s.click('New terrain shape');
    await s.wait(.6);
    await s.type(nameField, 'Mountain chains');
    await s.click('Create');
    await settle(s);
    await s.say('It opens with your settings. Zoom is 2 here as well.');
    await s.mark(number('Style zoom'), 'From the atlas', {side: 'left'});
    await s.wait(1.4);
    await s.say('Use in biome turns the noise into land.');
    await s.mark('Use in biome', 'Next step');
    await s.wait(1.4);
  },

  'generators/designer-pictures': async s => {
    await load(s);
    await s.click('Toggle sidebar');
    await s.press('ControlOrMeta+K');
    await s.type(searchField, 'New noise design');
    await s.press('Enter');
    await s.type(nameField, 'Mountains');
    await s.click('Create');
    await s.quiet();
    await park(s);
    const mixes = await around(s, 'Hills with detail', 'Mountain ranges', 'Karst towers');
    await drawn(s, mixes);
    await s.still('generators/designer-mixes', [], {crop: mixes, pad: 10});
    await s.click('Mountain ranges');
    await settle(s);
    await s.click('3D');
    await s.click(await node(s, 'Warp'));
    await settle(s, 1.5);
    await park(s);
    await s.still('generators/designer');
  },
  'generators/designer-first': async s => {
    await load(s);
    await s.roll();
    await s.say('Press Control and K, on a Mac Command and K.');
    await s.press('ControlOrMeta+K');
    await s.say('Type New noise design and press Enter.');
    await s.type(searchField, 'New noise design', {pace: .045});
    await s.press('Enter');
    await s.type(nameField, 'Hills');
    await s.click('Create');
    await s.quiet();
    await s.say('The canvas is empty. Add noise puts the first pattern on it.');
    await s.click('Add noise');
    await pick(s, 'simplex');
    await settle(s, .5);
    await s.say('Zoom 5 makes the hills five times as wide.');
    await s.type(number('Zoom'), '5', {enter: true});
    await settle(s, .5);
    await s.say('Add a second noise. CLOUDS has finer detail.');
    await s.click('Add noise');
    await pick(s, 'clouds');
    await settle(s, .5);
    await s.say('A Blend now mixes both. Amount is the share of the second one.');
    await slide(s, 'Amount', .5, .2, [0, 1]);
    await settle(s, .5);
    await s.say('Open clouds and set its Zoom to 0.6. The rough ground gets finer.');
    await s.click('Edit clouds');
    await s.type(number('Zoom'), '0.6', {enter: true});
    await settle(s, .5);
    await s.say('In 3D you see wide hills with small bumps.');
    await s.click('3D');
    await settle(s, 1.4);
    await s.say('An operation changes the values. Click Blend, then Add operation.');
    await s.click(await node(s, 'Blend'));
    await s.click('Add operation');
    await s.wait(.8);
    await s.say('Every entry shows what it makes of your hills.');
    await s.wheel({x: 330, y: 140, width: 600, height: 480}, 420);
    await s.wait(1);
    await s.say('Steps cuts the slopes into terraces. Set Count to 8.');
    await pick(s, 'steps', 'Steps');
    await settle(s, .5);
    await s.type(number('Count'), '8', {enter: true});
    await settle(s, 1.2);
    await s.say('Click Undo twice to have the soft hills back.');
    await s.click('Undo');
    await settle(s, .3);
    await s.click('Undo');
    await settle(s, 1.2);
  },
  'generators/designer-biome': async s => {
    await load(s, {'expressions/hills.json': {
      expression: 'simplex * (1 - 0.2) + clouds * 0.2',
      variables: [noise('simplex', 'SIMPLEX', {zoom: 5, seed: 1}), noise('clouds', 'CLOUDS', {zoom: .6, seed: 2})],
    }});
    await design(s, 'Hills');
    await s.click('3D');
    await settle(s);
    await s.roll();
    await s.say('The hills are finished. Use as terrain shape takes them to the next step.');
    await s.click('Use as terrain shape');
    await s.wait(.8);
    await s.say('The name is there already. Click Create.');
    await s.click('Create');
    await settle(s);
    await s.say('Use in biome asks which biome gets this ground.');
    await s.click('Use in biome');
    await s.wait(.6);
    await option(s, 'Amber Meadow');
    await s.say('Set how low and how high the land may be, from 4 to 70 blocks above the sea.');
    await s.type(number('Minimum offset'), '4');
    await s.type(number('Maximum offset'), '70');
    await s.wait(.6);
    await s.click('Add terrain band');
    await settle(s, .4);
    await s.say('Open the 3D world to see your land.');
    await s.click('Views');
    await s.click(await row(s, '3D world'));
    await settle(s, .6);
    // Around the middle of the land, or its corners leave the frame.
    await s.drag({x: 775, y: 309, width: 1, height: 1}, 130, 0, {button: 'right', seconds: 1.8});
    await settle(s, 1.4);
  },
  'generators/designer-connect': async s => {
    await load(s, {'expressions/land.json': {
      expression: 'plain * (1 - where) + mountains * where',
      variables: [
        noise('plain', 'SIMPLEX', {zoom: 3, exponent: 3, seed: 1}), noise('mountains', 'ALPINE', {zoom: 2, seed: 2}),
        noise('where', 'PATCHES', {zoom: 3, seed: 3}),
      ],
    }});
    await design(s, 'Land');
    await s.click('Toggle sidebar');
    await s.click(await node(s, 'Blend'));
    await s.click('Disconnect Amount');
    await settle(s);
    // Room for a new box between the noises and Blend.
    for (const title of ['Result', 'Blend']) {
      const {scale, ...box} = await node(s, title);
      await s.drag(box, 230 * scale, 0, {seconds: .4});
    }
    const above = await node(s, 'mountains'), loose = await node(s, 'where');
    await s.drag(loose, above.x - loose.x, above.y + above.height + 20 * above.scale - loose.y, {seconds: .5});
    await s.click('Show all nodes');
    await settle(s);
    const close = {x: 60, y: 80, width: 850, height: 480};
    await s.roll();
    await s.zoom(close, 1.5);
    await s.say('The dot on the right gives a value out. The dots on the left take one in.');
    const out = await outlet(s, 'where'), amount = await inlet(s, 'Blend', 2);
    await s.mark({x: out.x - 2, y: out.y - 2, width: 5, height: 5}, 'Out', {side: 'above'});
    await s.mark({x: amount.x - 2, y: amount.y - 2, width: 5, height: 5}, 'In', {side: 'left'});
    await s.wait(1);
    await s.say('Drag from where to Amount. It decides which land you get in each place.');
    await pull(s, out, amount);
    await settle(s, 1.2);
    await s.say('A line dropped on the empty canvas adds an operation.');
    const from = await node(s, 'mountains');
    await pull(s, await outlet(s, 'mountains'), from.at(222, 60));
    await s.whole();
    await pick(s, 'steps', 'Steps');
    await settle(s, .3);
    await s.zoom(close, 1.5);
    await s.say('Pull a line from Steps to B. The mountains get terraces.');
    await pull(s, await outlet(s, 'Steps'), await inlet(s, 'Blend', 1));
    await settle(s, 1.2);
    await s.say('To take a line off, drag its end away and drop it on the empty canvas.');
    const end = await inlet(s, 'Blend', 2);
    await pull(s, end, {x: end.x - 10, y: end.y + 90});
    await settle(s, 1.4);
  },
  'generators/designer-fit': async s => {
    await load(s, {'expressions/highlands.json': {
      expression: 'hills * (1 - 0.5) + peaks * 0.5',
      variables: [noise('hills', 'SIMPLEX', {zoom: 5, seed: 1}), noise('peaks', 'ALPINE', {zoom: 3, seed: 2})],
    }});
    await design(s, 'Highlands');
    await s.click(await node(s, 'Blend'));
    await settle(s);
    await s.roll();
    await s.say('This Blend mixes hills and peaks. The result stays between 0 and 1.');
    await s.wait(.8);
    await s.say('Now put the peaks on top of the hills: Operation, then Add.');
    await s.click('Choose operation');
    await s.wait(.6);
    await pick(s, 'add', 'Add');
    await settle(s, 1);
    await s.say('The sum goes above 1, and Studio warns you.');
    await s.mark(app => app.getByText('Outside 0 to 1', {exact: true}).first(), 'Too high', {side: 'above'});
    await s.wait(1.4);
    await s.clear();
    await s.say('Fit to 0-1 adds a box that brings the result back.');
    await s.click('Fit to 0-1');
    await settle(s, 1);
    await s.say('The form of the land stays. Only its height changed.');
    await s.wait(1.4);
  },
  'generators/noise-expression': async s => {
    await load(s);
    await s.click('Pack', {after: .3});
    await s.roll();
    await s.say('Make a new noise design and call it Island.');
    await s.click('New');
    await s.wait(.5);
    await s.click(app => app.getByRole('button', {name: 'Noise design', exact: true}).last());
    await s.type(nameField, 'Island');
    await s.click('Create');
    await s.quiet();
    await s.say('This time type a formula instead of placing boxes.');
    await s.type(app => app.locator('textarea').first(), 'max(0, 1 - sqrt(x*x + y*y) / 240)', {pace: .05});
    await s.click('Apply formula');
    await settle(s, 1);
    await s.say('The boxes appear. The picture shows a round island.');
    await s.wait(1);
    await s.say('Click Divide and type 400 in B. The island grows.');
    await s.click(await node(s, 'Divide'));
    await s.type(number('B'), '400', {enter: true});
    await settle(s, 1.6);
  },
};
