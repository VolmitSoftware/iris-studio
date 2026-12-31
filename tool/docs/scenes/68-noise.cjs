// The wall of noise and the noise designer.
const fs = require('node:fs'), {tmpdir} = require('node:os'), {dirname, join} = require('node:path');
const {around, canvas, inDialog, input, open, option, row, settle, start, view, zipOf} = require('../kit.cjs');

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
  fs.writeFileSync(file, zipOf(Object.fromEntries(Object.entries(pack).map(([path, value]) => ['amber-hills/' + path, Buffer.from(JSON.stringify(value, null, 2))]))));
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
const measured = s => s.cut(async () => { for (const end = Date.now() + 240000; Date.now() < end && await s.has('Cancel');) await s.wait(.5); });

const number = label => app => app.getByRole('textbox', {name: label, exact: true}).first();
/** Chooses from an open list. */
const pick = async (s, text, name = text.toUpperCase()) => {
  await s.type('Search choices', text);
  await s.wait(.5);
  await option(s, new RegExp('^' + name));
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

// The wall

const wall = {x: 278, y: 124, width: 990, height: 566};
/** Opens the wall from one of its rows in the tree. */
const atlas = async (s, name = 'Noise styles') => {
  await view(s, name);
  await drawn(s, wall);
};
/** Shows one family of the wall. */
const family = async (s, name) => {
  await s.click(families);
  await s.wait(.5);
  await option(s, new RegExp('^' + name));
  await s.wait(.3);
  await drawn(s, wall);
};
const families = app => app.getByRole('button', {name: /^(All noise|All styles|Terrain shapes|Noise designs|Utility|Smooth|Ridged|Cells|Hexagons|Patterns|Land shapes)$/}).first();
const last = name => app => app.getByRole('button', {name, exact: true}).last();
const relief = app => app.getByLabel('Noise terrain', {exact: true}).first();

// The designer

const design = (s, name) => open(s, 'Noise designs', name);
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
    await s.wheel(wall, 2600, {turns: 16});
    await s.wait(.5);
    await s.click('VORTEX');
    await settle(s);
    await drawn(s, wall);
    await park(s);
    const colors = await around(s, 'Terrain', 'Grayscale'), sizes = await around(s, 'Smaller pictures', 'Larger pictures');
    const close = await s.area('Close'), middle = sizes.x + sizes.width, costs = await s.area('Measure cost'), below = costs.y + costs.height + 4;
    await s.still('generators/atlas', [
      ['Filter noise', '', 'within'], [families], [colors], [await around(s, '2D', '3D'), '', 'right'], [sizes],
      [{x: 278, y: below, width: middle - 278, height: 696 - below}, '', 'inside'],
      [{x: middle + 18, y: 42, width: close.x + close.width - middle - 18, height: 654}, '', 'above'],
    ]);
    await s.type('Filter noise', 'ravine');
    await s.click('RAVINE');
    await settle(s);
    await park(s);
    await s.still('generators/atlas-style', [], {crop: {x: middle + 14, y: 38, width: 1280 - middle - 14, height: 662}, pad: 0});
  },
  'generators/atlas-find': async s => {
    await load(s, own);
    await s.roll();
    await s.say('Press N, or click Noise styles in the tree.');
    await s.press('n', {shown: 'N'});
    await s.wait(1);
    await drawn(s, wall);
    await s.say('Every picture shows 512 by 512 blocks of one style.');
    await s.wheel(wall, 1500, {turns: 14});
    await s.wait(.8);
    await drawn(s, wall);
    await s.wait(.8);
    await s.say('The button beside the search keeps only patterns of one kind.');
    await family(s, 'Hexagons');
    await s.wait(1);
    await s.say('3D turns the wall into small landscapes. Light places are high.');
    await s.click('3D');
    await s.wait(.6);
    await drawn(s, wall);
    await s.wait(1.2);
    await s.say('The search looks through names and descriptions.');
    await family(s, 'All styles');
    await s.type('Filter noise', 'smoke');
    await s.wait(.6);
    await drawn(s, wall);
    await s.wait(1.4);
  },
  'generators/atlas-cost': async s => {
    await load(s, {...own, ...lands});
    await atlas(s, 'Terrain shapes');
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
    await s.say('Biomes adds up the terrain shapes that each biome uses.');
    await s.click('Biomes');
    await s.wait(1.8);
  },
  'generators/atlas-style': async s => {
    await load(s, own);
    await atlas(s);
    await family(s, 'Cells');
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
    await family(s, 'Land shapes');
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
    await s.type(inDialog('Name'), 'Mountain chains');
    await s.click('Create');
    await settle(s);
    await s.say('It opens with your settings. Zoom is 2 here as well.');
    await s.mark(number('Style zoom'), 'From the wall', {side: 'left'});
    await s.wait(1.4);
    await s.clear();
    await s.say('To turn it into land, open a biome and click Add terrain shape.');
    await s.click(await row(s, 'Biomes'));
    await s.click(await row(s, 'Open Amber Meadow', 'Biomes'));
    await settle(s);
    await s.click('Add terrain shape');
    await option(s, 'Mountain chains');
    await settle(s);
    await s.say('Max 90 lets the chains rise 90 blocks above the sea.');
    await s.type(input('Terrain 1 max'), '90', {enter: true});
    await settle(s, 1.4);
  },

  'generators/designer-pictures': async s => {
    await load(s);
    await s.click('New noise design');
    await s.type(inDialog('Name'), 'Mountains');
    await s.click('Create');
    await s.quiet();
    await s.click('Toggle sidebar');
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
    await s.say('Click the plus beside Noise designs in the tree.');
    await s.click('New noise design');
    await s.type(inDialog('Name'), 'Hills');
    await s.click('Create');
    await s.quiet();
    await s.say('These pictures are finished mixes. To build your own, click Add noise.');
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
    await s.say('Open the biome that gets this ground. Click Add terrain shape and choose it.');
    await s.click(await row(s, 'Biomes'));
    await s.click(await row(s, 'Open Amber Meadow', 'Biomes'));
    await settle(s);
    await s.click('Add terrain shape');
    await option(s, 'Hills');
    await settle(s);
    await s.say('Set how low and how high the land may be, from 4 to 70 blocks above the sea.');
    await s.type(input('Terrain 1 min'), '4', {enter: true});
    await s.type(input('Terrain 1 max'), '70', {enter: true});
    await settle(s, .6);
    await s.say('The picture beside it is your land.');
    await s.drag(canvas, 130, 0, {button: 'right', seconds: 1.8});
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
    await s.roll();
    await s.say('Make a new noise design and call it Island.');
    await s.click('New noise design');
    await s.type(inDialog('Name'), 'Island');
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
