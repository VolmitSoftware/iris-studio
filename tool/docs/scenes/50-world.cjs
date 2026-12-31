// The map, the 3D world and the caves, and the editors of land, water and caves.
const kit = require('../kit.cjs');
const {canvas, input, inDialog, row, open} = kit;
const map = {x: 270, y: 76, width: 680, height: 626};
const mapCrop = {x: 290, y: 116, width: 640, height: 542};
const wideCrop = {x: 455, y: 110, width: 640, height: 548};
const land = {x: 330, y: 128, width: 890, height: 486};

/** Fills a field at once, off camera. */
async function set(s, name, value) {
  const box = await s.find(input(name)).catch(() => s.find(name));
  await box.fill(String(value));
  await box.press('Enter');
  await s.wait(.5);
  await s.quiet();
}
/** Moves the map to a place, off camera. */
async function go(s, x, z, scale, seed) {
  await s.click('Position', {after: .3});
  for (const [name, value] of [['World seed', seed], ['Block X', x], ['Block Z', z], ['Blocks per pixel', scale]])
    if (value !== undefined) await inDialog(name)(s.app).fill(String(value));
  await s.click('Go to position', {after: .4});
  await settle(s);
}
/** Waits for the picture, water included. The film shows the first second of it. */
async function settle(s, seconds = .8) {
  const busy = () => s.frame.evaluate(() => /Drawing |Planning water|Partial coverage|so far|Updating…|Refining…|Sampling[a-z ]*…|Loading terrain|\/ 1,024 chunks/.test(document.body.innerText));
  await s.wait(.3);
  for (let i = 0; i < 4 && await busy(); i++) await s.wait(.2);
  if (await busy()) await s.cut(async () => { for (let i = 0; i < 500 && await busy(); i++) await s.wait(.2); });
  await s.quiet();
  await s.wait(seconds);
}
async function region(s, x, z) {
  await set(s, 'Region X', x);
  await set(s, 'Region Z', z);
  await settle(s);
}
/** Opens a page of the tree. */
async function view(s, name) {
  await kit.view(s, name);
  await settle(s, .4);
}
/** The control of a name that is in the line over the map or the 3D world. */
async function above(s, name) {
  for (const item of await s.app.getByRole('button', {name, exact: typeof name === 'string'}).all()) {
    const box = await s.box(item);
    if (box.x > 270 && box.y < 60 && box.width > 1) return box;
  }
  throw new Error(`Nothing over the picture is called ${name}`);
}
/** Switches the open map to one of its layers, or the 3D world to its caves. */
async function tab(s, name) {
  await s.click(await above(s, name), {after: .3});
  await settle(s, .4);
}
/** Opens the map on one of its layers. */
async function layer(s, name) {
  if (!await s.has('Decorator load')) await view(s, 'Map');
  await tab(s, name);
}
/** Clicks the plus of a list. */
async function plus(s, kind, name) {
  const {y} = await row(s, kind);
  await s.click({x: 239, y: y + 1, width: 24, height: 28}, {after: .5});
  await s.find(inDialog('Name'));
}
/** The map beside the settings of a dimension or region. */
const mapOf = (s, file) => s.box(s.app.getByRole('img', {name: `Preview of ${file} field`, exact: true}).first());
/** The middle of the picture in the editor. */
async function middle(s, width, height) {
  const box = await s.area(canvas);
  const w = Math.min(width, box.width), h = Math.min(height, box.height);
  return {x: box.x + (box.width - w) / 2, y: box.y + (box.height - h) / 2, width: w, height: h};
}
/** One end of the ruler of an axis. */
async function handle(s, axis, end) {
  const box = await s.area(app => app.getByRole('slider', {name: axis === 'Y' ? 'Region slice' : axis + ' range'}).first());
  const texts = await s.app.getByText(/^-?\d+$/).all();
  const near = [];
  for (const text of texts) {
    const at = await s.box(text);
    if (at.x >= box.x - 2 && at.x + at.width <= box.x + box.width + 2 && at.y >= box.y - 2 && at.y + at.height <= box.y + box.height + 4) near.push(at);
  }
  near.sort((a, b) => axis === 'X' ? a.x - b.x : b.y - a.y);
  return near.at(end === 'high' ? -1 : 0);
}
/** Sets a True or False switch, off camera or on. */
async function flip(s, name, on) {
  const switched = s.app.getByRole('switch', {name, exact: true}).first();
  await switched.scrollIntoViewIfNeeded();
  await s.click(await s.box(switched), {x: on ? .25 : .75});
  await s.quiet();
}
/** Turns the water off, so that only the caves of the pack show. */
async function dry(s) {
  await view(s, 'Water');
  await s.click('Climate');
  await flip(s, 'Enable hydrology', false);
}
/** Opens a list of choices and takes one. */
async function pick(s, button, choice) {
  await s.click(button, {after: .4});
  await s.app.getByRole('combobox').last().fill(choice);
  await s.wait(.5);
  await s.click(app => app.getByRole('option', {name: new RegExp('^' + choice)}).first());
  await s.quiet();
}
/** Takes the same picture for every value of a list and puts the value back. */
async function values(s, crop, rows, back) {
  for (const [name, change, undo] of rows) {
    await change();
    await settle(s, 1);
    await shot(s, name, crop);
    if (undo) await undo();
    else await back();
  }
}
const undo = s => s.press('ControlOrMeta+z');
/** Makes a cave from a template. */
async function cave(s, name, template) {
  await plus(s, 'Caves', 'New cave');
  await s.type(inDialog('Name'), name, {pace: .01});
  await pick(s, 'Choose start', template);
  await s.click('Create');
  await s.quiet();
  await s.click('Design');
  await settle(s, 1);
}
/** Puts a cave everywhere below the dimension. */
async function assign(s, name) {
  await view(s, 'Dimension');
  await s.click('Design');
  await s.click('Geography');
  await pick(s, 'Add caves', name);
  await settle(s, .4);
}
/** The caves of a region in 3D. */
async function regionCaves(s) {
  await view(s, '3D world');
  await tab(s, 'Caves');
}
/** The box around two controls. */
async function both(s, first, last) {
  const a = await s.area(first), b = await s.area(last);
  return {x: a.x, y: a.y, width: b.x + b.width - a.x, height: a.height};
}
/** Rests the pointer where it covers nothing. */
const park = s => s.move({x: 1000, y: 712, width: 8, height: 8}, {seconds: .2});
async function shot(s, name, crop, labels = []) {
  await park(s);
  await s.still('world/' + name, labels, crop ? {crop, pad: 0} : {});
}

module.exports = {
  // 50 Maps
  'world/map-move': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.click(map, {x: .62, y: .62});
    await settle(s);
    const tools = await s.area('Zoom in'), readout = await s.area(app => app.getByText(/^\D+X\s+-?\d+\s+Z\s+-?\d+$/).last());
    await s.still('world/map-screen', [
      [{x: 280, y: 41, width: 658, height: 32}, '', 'foot'], [await above(s, /^Open /), '', 'left'], [{...await both(s, 'Grid', 'Borders'), width: 130}, '', 'above'],
      [app => app.getByText(/^Estimate/), '', 'right'], [{x: tools.x - 2, y: tools.y - 2, width: 303, height: 32}, '', 'right'],
      [readout, '', 'right'], [app => app.getByText(/^X\s+1100\s+Z\s+200$/), '', 'left'],
      [{x: 958, y: 80, width: 318, height: 298}, '', 'left'], [{x: 958, y: 384, width: 318, height: 290}, '', 'left'],
    ]);
    await s.click('Clear place');
    await go(s, 256, 256, 1);
    await s.roll();
    await s.say('The map looks straight down on your world.');
    await s.move(map, {x: .25, y: .3});
    await s.say('Rest the pointer on a spot. Its name and position show at the bottom.');
    await s.mark({x: 350, y: 703, width: 188, height: 24}, 'What is under the pointer');
    await s.wait(.6);
    await s.say('Scroll down to see more land, scroll up to come closer.');
    await s.wheel(map, 420);
    await settle(s, .6);
    await s.say('Hold the middle mouse button and drag to move the map.');
    await s.drag(map, -230, 20, {button: 'middle'});
    await settle(s, .6);
    await s.say('Position takes you to exact coordinates.');
    await s.click('Position');
    await s.type(inDialog('Block X'), '1100');
    await s.type(inDialog('Block Z'), '200');
    await s.type(inDialog('Blocks per pixel'), '4');
    await s.click('Go to position');
    await settle(s, .4);
    await s.say('Seas, lakes, streams and forests, 1,300 blocks from side to side.');
    await s.wait(1);
  },
  'world/map-layers': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.click('Legend');
    await settle(s);
    for (const [name, file] of [['Biomes', 'biomes'], ['Regions', 'regions'], ['Height', 'height'], ['Land', 'land-biomes'], ['Sea', 'sea-biomes'], ['Caves', 'cave-land']]) {
      await tab(s, name);
      await shot(s, 'layer-' + file, wideCrop);
    }
    await s.click('Legend');
    await tab(s, 'Biomes');
    await s.roll();
    await s.say('All layers share one position, so you can compare them.');
    await tab(s, 'Regions');
    await s.say('Regions: the large areas that decide which biomes can grow there.');
    await s.wait(.5);
    await tab(s, 'Height');
    await s.say('Height: deep water is dark blue, lowland green, peaks pale.');
    await s.wait(.5);
    await tab(s, 'Land');
    await s.say('Land: the biome of dry ground at each spot, also under the sea.');
    await s.wait(.5);
    await tab(s, 'Sea');
    await s.say('Sea: the same for water, also where there is land.');
    await s.wait(.5);
    await tab(s, 'Caves');
    await s.say('Caves: the cave biome under each spot.');
    await s.wait(1);
  },
  'world/map-overlays': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.still('world/map-toolbar', ['Grid', 'Shading', 'Borders'].map(name => [name, '', 'below']).concat([[await above(s, 'Water'), '', 'below']]),
      {crop: {x: 950, y: 38, width: 330, height: 76}, pad: 0});
    // The rings are drawn inside the buttons, or they cover each other and the scale.
    const tools = [];
    for (const name of ['Zoom in', 'Zoom out', 'Reset zoom', 'Position', 'Legend', 'Objects in view', 'Refresh', 'Download']) {
      const {x, y, width, height} = await s.area(name);
      tools.push([{x: x + 4, y: y + 4, width: width - 8, height: height - 8}, '', 'above']);
    }
    await s.still('world/map-tools', tools, {crop: {x: 270, y: tools[0][0].y - 52, width: 420, height: 84}, pad: 0});
    await shot(s, 'map-all', mapCrop);
    for (const [key, name] of [['Shading', 'shading'], ['Borders', 'borders'], ['Water', 'water']]) {
      await tab(s, key);
      await shot(s, 'map-no-' + name, mapCrop);
      await tab(s, key);
    }
  },
  'world/map-place': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.roll();
    await s.say('You do not like a place on the map? Click it.');
    await s.click(map, {x: .62, y: .62});
    await settle(s, .3);
    await s.say('The panel lists everything that makes this place.');
    await s.mark({x: 956, y: 80, width: 320, height: 298}, 'What is here');
    await s.wait(1);
    await s.say('Click a row to open it. This one is the biome.');
    await s.wait(.5);
    await s.click({x: 966, y: 338, width: 260, height: 40});
    await settle(s, 1);
    await s.say('Its settings stand beside a picture of the land.');
    await s.wait(1.4);
    await s.say('M brings back the map, at the same place.');
    await s.press('m', {shown: 'M'});
    await settle(s, 1.4);
  },
  'world/map-measure': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.roll();
    await s.say('Drag with the left button to measure a piece of the map.');
    await s.drag(map, 260, 230, {x: .32, y: .3, seconds: 1.6});
    await s.wait(.5);
    await s.say('The panel now counts only what is inside the frame.');
    await s.mark({x: 956, y: 78, width: 322, height: 380}, 'Share of each biome');
    await s.wait(1.2);
    await s.say('Height works the same way and shows how high the land is.');
    await tab(s, 'Height');
    await s.drag(map, 260, 230, {x: .32, y: .3, seconds: 1.4});
    await s.wait(1);
    await s.cut(async () => { await shot(s, 'map-measure'); });
    await s.say('Right-click the map to remove the frame.');
    await s.click({x: 460, y: 300, width: 10, height: 10}, {button: 'right'});
    await s.wait(1);
  },
  'world/map-objects': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.roll();
    await s.say('The tree below the map lists the objects of this area.');
    await s.click('Objects in view');
    await settle(s, .6);
    await s.say('Every row is one object and the biome or region that places it.');
    await s.wait(.8);
    await s.say('Chance puts the most frequent objects first.');
    await s.click('Chance');
    await settle(s, .8);
    await s.say('A search keeps the rows with that word.');
    await s.type('Search objects', 'fallen');
    await settle(s, .8);
    await s.say('The sliders at the end of a row open its placement.');
    await s.click(app => app.getByRole('button', {name: /^Edit .*[0-9]/}).first());
    await settle(s, 1.4);
  },
  'world/map-highlight': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.roll();
    await s.say('The list on the right names every biome in view.');
    await s.click('Golden Poplar Grove');
    await settle(s, .3);
    await s.say('Click a name and only its places stay bright.');
    await s.wait(.6);
    await s.cut(async () => { await shot(s, 'map-highlight'); });
    await s.say('The button with its name opens this biome.');
    await s.click(await above(s, 'Open Golden Poplar Grove'));
    await settle(s, 1.4);
    await s.say('M leads back to the map.');
    await s.press('m', {shown: 'M'});
    await settle(s, .6);
    await s.say('A second click on the name brings the colors back. Escape does it, too.');
    await s.click('Golden Poplar Grove');
    await settle(s, 1.2);
  },
  'world/map-rivers': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await layer(s, 'Rivers');
    await go(s, 256, 1280, 1);
    await s.still('world/map-rivers', [
      [{x: 276, y: 82, width: 748, height: 614}, '', 'inside'], ['Water features', '', 'left'], ['Surface materials', '', 'left'], ['Edit water', '', 'left'],
    ]);
    await s.roll();
    await s.say('Rivers shows the water of one square, 512 blocks wide.');
    await s.wait(.8);
    await s.say('The list explains the colors. Click one to find it on the map.');
    await s.click('Pond');
    await settle(s, .8);
    await s.click('Pond');
    await settle(s, .3);
    await s.say('Click a pond. View in 3D opens this exact piece of land.');
    await s.click({x: 423, y: 283, width: 4, height: 4});
    await s.wait(.6);
    await s.click('View in 3D');
    await settle(s, .8);
    await s.say('The same ponds and rivers, now as blocks.');
    const room = {x: 480, y: 180, width: 600, height: 360};
    await s.drag(room, -160, 30, {button: 'right', seconds: 2});
    await s.wheel(room, -300);
    await s.wait(1);
  },
  'world/map-seed': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.roll();
    await s.say('The seed is the number a world grows from. This one is 1337.');
    await s.click('Position');
    await s.type(inDialog('World seed'), '2024');
    await s.click('Go to position');
    await settle(s, .3);
    await s.say('Same rules, another world: the land lies somewhere else.');
    await s.wait(1.4);
    await s.cut(async () => { await shot(s, 'map-seed-2024', mapCrop); });
    await s.say('Look at a few seeds before you trust a setting.');
    await s.click('Position');
    await s.type(inDialog('World seed'), '77');
    await s.click('Go to position');
    await settle(s, 1.2);
  },
  'world/map-panels': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.click('Position');
    const fields = [];
    for (const name of ['World seed', 'Block X', 'Block Z', 'Blocks per pixel']) {
      const box = await s.area(inDialog(name));
      fields.push([{x: box.x + 1, y: box.y - 20, width: box.width - 2, height: box.height + 19}, '', 'inside']);
    }
    const title = await s.area('Map position'), button = await s.area('Go to position');
    await s.still('world/map-position', [...fields, [button, '', 'right']],
      {crop: {x: title.x - 24, y: title.y - 18, width: 700, height: button.y + button.height - title.y + 34}, pad: 0});
    await s.press('Escape');
    await tab(s, 'Regions');
    await shot(s, 'map-region-all', mapCrop);
    await s.click('Whole dimension');
    await s.click(app => app.getByRole('option', {name: /^Golden orchards/}).first());
    await settle(s);
    await shot(s, 'map-region-one', mapCrop);
  },

  // 51 3D world
  'world/3d-camera': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, '3D world');
    await region(s, 1, -1);
    const ruler = name => app => app.getByRole('slider', {name}).first(), first = await s.area(input('Region X')), seed = await s.area(input('World seed')), slice = await s.area(input('Slice at Y'));
    await s.still('world/3d-screen', [
      [{...await above(s, 'World'), width: 107}, '', 'right'], ['Pop out 3D world', '', 'left'], [{x: first.x - 6, y: first.y - 5, width: seed.x + seed.width - first.x + 12, height: 28}, '', 'below'],
      [await both(s, 'West region', 'East region'), '', 'above'], ['Rivers in this region', ''], ['Refresh region', ''], ['Live region', '', 'right'],
      [ruler('Z range'), ''], [ruler('Region slice'), '', 'left'], [ruler('X range'), '', 'above'],
      [await both(s, 'Walk around', 'Pick starting block'), '', 'above'], [await both(s, 'Frame selection', 'Surface'), '', 'above'], ['Fit view', '', 'below'],
      [app => app.getByText(/^r\.1\.-1/), '', 'right'], [{x: slice.x - 24, y: slice.y - 5, width: slice.width + 30, height: slice.height + 10}, '', 'left'], ['Download', '', 'below'],
    ]);
    await s.roll();
    await s.say('3D world builds one region: 512 by 512 blocks.');
    await s.say('Hold the right mouse button and drag to turn it.');
    await s.drag(land, 260, 20, {button: 'right', seconds: 2});
    await s.drag(land, -260, 0, {button: 'right', seconds: 2});
    await s.say('Scroll to come closer. Drag with the left button to move.');
    await s.wheel(land, -520, {x: .5, y: .45});
    await s.drag(land, 90, -70, {seconds: 1.3});
    await s.wait(.8);
    await s.say('Fit view brings the whole region back.');
    await s.click('Fit view');
    await s.wait(1);
  },
  'world/3d-regions': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, '3D world');
    await s.roll();
    await s.say('The numbers at the top say which region you see.');
    await s.mark({x: 338, y: 84, width: 240, height: 30}, 'Region X and Z');
    await s.wait(.8);
    await s.say('The arrows step to the next region: here one to the east.');
    await s.click('East region');
    await settle(s, .8);
    await s.say('Type numbers to jump further.');
    await s.type(input('Region X'), '-3', {enter: true});
    await settle(s, .2);
    await s.type(input('Region Z'), '-3', {enter: true});
    await settle(s, .8);
    await s.say('Another seed gives another world from the same settings.');
    await s.type(input('World seed'), '2024', {enter: true});
    await settle(s, 1.2);
  },
  'world/3d-cut': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, '3D world');
    await region(s, 1, -1);
    await shot(s, '3d-cut-none', land);
    await s.roll();
    await s.say('The three rulers cut the land open.');
    await s.mark(app => app.getByRole('slider', {name: 'Region slice'}).first(), 'Height', {side: 'left'});
    await s.say('Drag the top number of Y down and the land is cut level.');
    await s.drag(await handle(s, 'Y', 'high'), 0, 370, {seconds: 2.8});
    await s.wait(1);
    await s.cut(async () => { await shot(s, '3d-cut-y', land); });
    await s.say('These are the caves below. Each cave biome has its own colors.');
    await s.wait(1);
    await s.say('Surface takes every cut away again.');
    await s.click('Surface');
    await s.wait(.6);
    await s.say('X and Z cut from the sides, like a slice of cake.');
    await s.drag(await handle(s, 'X', 'high'), -420, 0, {seconds: 2});
    await s.wait(1.2);
    await s.cut(async () => { await shot(s, '3d-cut-x', land); });
    await s.say('Frame selection centers what is left.');
    await s.click('Frame selection');
    await s.wait(1.2);
  },
  'world/3d-walk': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, '3D world');
    await region(s, 3, 3);
    await s.roll();
    await s.say('You can also walk through the land like a player.');
    await s.click('Pick starting block');
    await s.say('Click the block you want to stand on.');
    await s.click(land, {x: .5, y: .55});
    await s.quiet();
    await s.wait(.8);
    await s.say('Drag with the mouse to look around.');
    await s.drag(land, -130, 0, {seconds: 1.8});
    await s.cut(async () => shot(s, '3d-walk'));
    await s.say('W walks forward. Shift runs, Space jumps.');
    await s.press('w', {shown: 'W', hold: 2});
    await s.page.keyboard.down('Shift');
    await s.press('w', {shown: 'Shift + W', hold: 1.4});
    await s.page.keyboard.up('Shift');
    await s.press('Space');
    await s.drag(land, -160, 0, {seconds: 1.6});
    await s.say('Escape brings the whole region back.');
    await s.press('Escape');
    await s.wait(1);
  },
  'world/3d-live': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, '3D world');
    await region(s, 1, -1);
    await s.click('Live region');
    await settle(s);
    await view(s, 'Water');
    await s.click('Climate');
    await settle(s);
    const panel = {x: 884, y: 160, width: 360, height: 400};
    await s.wheel(panel, -260);
    await s.wheel({x: 480, y: 400, width: 200, height: 200}, 330);
    await settle(s, 1);
    await shot(s, '3d-live');
    await shot(s, '3d-live-before', panel);
    await s.roll();
    await s.say('Live region keeps the land open beside the settings.');
    await s.mark({x: 848, y: 118, width: 424, height: 475}, 'Your land');
    await s.wait(.8);
    await s.say('Water density is 0.5. Type 0.');
    await s.type(input('density'), '0', {enter: true});
    await settle(s, 1);
    await s.say('The land is built again from the same angle, without rivers.');
    await s.wait(1.6);
    await s.cut(async () => { await shot(s, '3d-live-after', panel); });
    await s.say('Undo brings the old land back.');
    await s.click('Undo');
    await settle(s, 1.6);
  },

  // 52 Geography
  'world/geo-map-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 0, 0, 8);
    await shot(s, 'geo-dim-start', mapCrop);
    await tab(s, 'Regions');
    await shot(s, 'geo-dim-start-regions', mapCrop);
    const field = async change => {
      await open(s, 'Dimension', undefined, 'Geography');
      await change();
    };
    for (const [name, key, value, back, on] of [
      ['geo-land-chance', 'landChance', .35, .68], ['geo-land-chance-high', 'landChance', .95, .68], ['geo-continent-zoom', 'continentZoom', 18, 6],
      ['geo-region-zoom', 'regionZoom', 2.5, 8, 'Regions'], ['geo-biome-zoom', 'biomeZoom', .4, 1], ['geo-land-zoom', 'landZoom', 3, 1],
    ]) {
      await field(() => set(s, key, value));
      await layer(s, on ?? 'Biomes');
      await shot(s, name, mapCrop);
      await field(() => set(s, key, back));
    }
    for (const [name, key, on] of [['geo-coast-style', 'continentalStyle', 'Biomes'], ['geo-region-style', 'regionStyle', 'Regions']]) {
      await field(() => pick(s, 'Choose ' + key, 'SIMPLEX'));
      await layer(s, on);
      await shot(s, name, mapCrop);
      await undo(s);
    }
  },
  'world/geo-land': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 0, 0, 8);
    await open(s, 'Dimension', undefined, 'Geography');
    await s.click('Preview Biome map');
    await settle(s, .6);
    await s.wheel(await mapOf(s, 'dimensions/amber-hills.json'), 760);
    await settle(s, .6);
    await s.roll();
    await s.say('Geography decides where land, sea, regions and biomes lie.');
    await s.wait(.6);
    await s.say('Land chance is the share of the world that is land.');
    await s.wheel({x: 1000, y: 400, width: 200, height: 200}, 300);
    await s.type(input('landChance'), '0.35', {enter: true});
    await settle(s, .4);
    await s.say('The map beside it follows. The seas join and the land breaks into islands.');
    await s.wait(1.6);
    await s.say('Undo takes the change back.');
    await s.click('Undo');
    await settle(s, .6);
    await s.wait(1.2);
  },

  'world/geo-screen': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await open(s, 'Dimension', undefined, 'Geography');
    await settle(s, 1);
    const name = await s.area(input('name')), regions = await s.area('Add regions'), listed = await s.area('By rarity');
    const world = await s.area('World settings'), shares = app => app.getByRole('button', {name: /^Locate /});
    const first = await s.area(app => shares(app).first()), last = await s.area(app => shares(app).last()), pages = await s.area('Settings');
    const column = (top, bottom) => ({x: 942, y: top, width: 332, height: bottom - top});
    await s.still('world/geo-screen', [
      [await both(s, 'Geography', 'Materials'), '', 'right'], [{...await both(s, 'Design', 'Uses'), y: pages.y + 3, height: pages.height - 6}, '', 'left'],
      [await both(s, 'Preview Region map', 'Preview 3D terrain'), '', 'left'], [await both(s, 'Measure preview', 'Save preview PNG'), '', 'above'],
      [await mapOf(s, 'dimensions/amber-hills.json'), '', 'inside'], [column(name.y - 6, name.y + name.height + 6), '', 'inside'], [column(first.y - 1, last.y + last.height + 1), '', 'inside'],
      [column(regions.y - 3, listed.y + listed.height + 3), '', 'left'], [column(world.y - 3, 698), '', 'left'],
    ]);
    await open(s, 'Regions', 'Golden orchards', 'Geography');
    await settle(s, 1);
    await shot(s, 'geo-region-screen');
    await open(s, 'Biomes', 'Temperate Flower Forest', 'Geography');
    await settle(s, 1.5);
    await shot(s, 'geo-biome-screen');
    await open(s, 'Dimension', undefined, 'Geography');
    await s.click('Edit build limits');
    await s.wait(.6);
    const top = await s.area('Build limits'), apply = await s.area('Apply limits');
    await shot(s, 'geo-limits', {x: top.x - 16, y: top.y - 14, width: 680, height: apply.y + apply.height - top.y + 28});
  },
  'world/geo-shares': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await open(s, 'Dimension', undefined, 'Geography');
    await settle(s, 1);
    const field = await mapOf(s, 'dimensions/amber-hills.json');
    await shot(s, 'share-start', field);
    await set(s, 'regions 1 weight', 4);
    await settle(s, 1);
    await shot(s, 'share-weight', field);
    await undo(s);
    await settle(s, .6);
    await s.click('Move up regions 3');
    await s.click('Move up regions 2');
    await settle(s, 1);
    await shot(s, 'share-order', field);
    await undo(s);
    await undo(s);
    await open(s, 'Regions', 'Golden orchards', 'Geography');
    await s.click('Preview Land biome map');
    await settle(s, 1);
    const inner = await mapOf(s, 'regions/wild/orchards.json');
    for (const [name, value] of [['region-start', 3], ['region-land-small', 1], ['region-land-large', 9]]) {
      await set(s, 'landBiomeZoom', value);
      await settle(s, 1);
      await shot(s, name, inner);
    }
    await set(s, 'landBiomeZoom', 3.5);
    await layer(s, 'Biomes');
    await go(s, -240, 640, 2);
    await shot(s, 'shore-start', mapCrop);
    for (const name of ['Starter', 'Golden orchards', 'Redwood foothills']) {
      await open(s, 'Regions', name, 'Geography');
      await set(s, 'shoreMinimumWidth', 24);
    }
    await layer(s, 'Biomes');
    await shot(s, 'shore-wide', mapCrop);
  },
  'world/geo-region': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await open(s, 'Dimension', undefined, 'Geography');
    await settle(s, 1);
    await s.roll();
    await s.say('This world has three regions. The plus beside Regions adds a fourth.');
    await s.click('New region', {after: .5});
    await s.type(inDialog('Name'), 'Pine Coast');
    await s.wait(.4);
    await s.say('It starts with one land biome of the project.');
    await s.click('Choose first land biome', {after: .5});
    await s.click(app => app.getByRole('option', {name: /^Tundra Taiga/}).first());
    await s.wait(.3);
    await s.say('Rainfall and ponds says how wet it is.');
    await s.click('Choose rainfall and ponds', {after: .5});
    await s.click(app => app.getByRole('option', {name: /^Polar/}).first());
    await s.wait(.4);
    await s.click('Create');
    await settle(s, .8);
    await s.say('The region is in the tree, with its own page of settings.');
    await s.wait(1);
    await s.click(await row(s, 'Dimension'), {after: .3});
    await settle(s, .4);
    await s.say('Raise its number and it takes a larger share of the world.');
    await s.type(input('regions 4 weight'), '3', {enter: true});
    await settle(s, 1.4);
  },
  'world/land-dimension': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await open(s, 'Regions', 'Golden orchards', 'Geography');
    await settle(s, 1);
    await s.roll();
    await s.say('Land says where the ground of a region comes from.');
    await s.click('Choose land', {after: .5});
    await s.app.getByRole('combobox').last().fill('Overworld');
    await s.wait(.7);
    await s.say('Take a dimension of Minecraft, a datapack or a mod.');
    await s.click(app => app.getByRole('option', {name: /^Overworld/}).first());
    await settle(s, 1.4);
    await s.say('The region is a piece of the overworld now, with its own biomes.');
    await s.wait(1);
    await s.say('Bend says which side gives way at the border.');
    const slider = await s.box(s.app.getByRole('slider', {name: 'Bend'}).first());
    await s.drag({x: slider.x + slider.width / 2 - 8, y: slider.y + slider.height / 2 - 8, width: 16, height: 16}, -slider.width * .3, 0, {seconds: 1.4});
    await settle(s, .8);
    await s.say('Border says over how many blocks.');
    await s.type(input('land border'), '160', {enter: true});
    await settle(s, 1.4);
    await s.cut(async () => {
      await park(s);
      const choice = await s.area('Choose land'), number = await s.area(input('land border'));
      const row = (y, height) => ({x: choice.x, y, width: choice.width, height});
      await s.still('world/land-dimension', [
        ['Choose land', '', 'left'], [row(choice.y + choice.height + 1, number.y - choice.y - choice.height - 5), '', 'left'],
        [row(number.y - 3, number.height + 6), '', 'left'],
      ]);
    });
  },
  'world/land-border-3d': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await open(s, 'Regions', 'Golden orchards', 'Geography');
    await s.click('Choose land', {after: .5});
    await s.app.getByRole('combobox').last().fill('Overworld');
    await s.wait(.5);
    await s.click(app => app.getByRole('option', {name: /^Overworld/}).first());
    await settle(s, 1);
    await view(s, '3D world');
    await region(s, 0, 0);
    await shot(s, 'land-border-3d', land);
  },
  'world/geo-biome': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await open(s, 'Regions', 'Starter', 'Geography');
    await settle(s, 1);
    await s.roll();
    await s.say('The plus beside Biomes makes a biome for the open region.');
    await s.click('New biome');
    await settle(s, .6);
    await s.type(inDialog('Name'), 'Amber Mesa');
    await s.say('Start with offers ready land. The picture follows.');
    await s.click('Start with', {after: .6});
    await s.click(app => app.getByRole('option', {name: /^Badlands/}).first());
    await settle(s, 1);
    await s.say('In region shows it beside its neighbors.');
    await s.click('In region');
    await settle(s, 1.2);
    await s.cut(async () => { await shot(s, 'geo-new-biome'); });
    await s.click('Create');
    await settle(s, 1.2);
    await s.say('The biome and its terrain are now part of the pack.');
    await s.wait(1.4);
  },
  'world/geo-terrain-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await open(s, 'Biomes', 'Rolling hills', 'Geography');
    await settle(s, 1.5);
    const sample = await middle(s, 420, 420);
    await shot(s, 'offset-start', sample);
    for (const [name, low, high] of [['offset-max', 3, 90], ['offset-min', 28, 32]]) {
      await set(s, 'Terrain 1 min', low);
      await set(s, 'Terrain 1 max', high);
      await settle(s, 1.5);
      await shot(s, name, sample);
    }
  },

  // 60 Water
  'world/water-screen': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Water');
    await s.click('Channels');
    await s.click('river');
    await settle(s);
    await s.still('world/water-screen', [
      ['Water templates', '', 'left'], ['Rivers map', '', 'right'], [await both(s, 'Channel', 'Region caves'), '', 'right'], [await both(s, 'stream', 'major'), '', 'right'],
      [{x: 946, y: 87, width: 326, height: 58}, '', 'left'], [{x: 946, y: 150, width: 326, height: 548}, '', 'left'], [{x: 280, y: 567, width: 640, height: 80}, '', 'inside'],
    ]);
  },
  'world/water-channel-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Water');
    await s.click('Channels');
    await s.click('river');
    await settle(s);
    const crop = await middle(s, 346, 283);
    await s.wheel(crop, -180);
    await settle(s);
    await shot(s, 'channel-start', crop);
    await values(s, crop, [
      ['channel-narrow', async () => { await set(s, 'Tier halfWidth min', 2); await set(s, 'Tier halfWidth max', 5); }, async () => { await set(s, 'Tier halfWidth max', 12); await set(s, 'Tier halfWidth min', 4); }],
      ['channel-deep', () => set(s, 'Tier depthRatio', 1.4), () => set(s, 'Tier depthRatio', .45)],
    ]);
    await pick(s, 'Choose Tier edge', 'LINE');
    await set(s, 'Tier bankBand', 10);
    await settle(s);
    await shot(s, 'channel-line', crop);
    await set(s, 'Tier inset', 10);
    await settle(s);
    await shot(s, 'channel-inset', crop);
    await set(s, 'Tier inset', 2);
    await pick(s, 'Choose Tier fluid', 'lava');
    await settle(s);
    await shot(s, 'channel-lava', crop);
  },
  'world/water-pond-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Water');
    await s.click('Ponds');
    await settle(s);
    const crop = await middle(s, 346, 283);
    // Half of the pond, so that its floor shows.
    const half = async () => {
      const track = await s.area(app => app.getByRole('slider', {name: 'X range'}).first());
      await s.drag({x: track.x + track.width - 27, y: track.y + 3, width: 18, height: 18}, -(track.width - 40) / 2, 0, {seconds: .4});
      await settle(s);
    };
    const show = async name => { await s.click('Surface').catch(() => {}); await half(); await shot(s, name, crop); };
    await show('pond-start');
    const rows = [
      ['pond-small', async () => { await set(s, 'Seeded radius min', 4); await set(s, 'Seeded radius max', 10); }, async () => { await set(s, 'Seeded radius max', 24); await set(s, 'Seeded radius min', 6); }],
      ['pond-deep', async () => { await set(s, 'Seeded depth max', 20); await set(s, 'Seeded depth min', 16); await set(s, 'maxDepth', 20); }, async () => { await set(s, 'Seeded depth min', 3); await set(s, 'Seeded depth max', 8); await set(s, 'maxDepth', 8); }],
    ];
    for (const [name, change, back] of rows) {
      await change();
      await settle(s, .8);
      await show(name);
      await back();
    }
  },
  'world/water-land-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, '3D world');
    await region(s, 1, -1);
    const show = async name => {
      await view(s, '3D world');
      await s.wait(.6);
      await shot(s, name, land);
    };
    const tab = async (name, work) => { await view(s, 'Water'); await s.click(name); await work(); };
    await show('water-start');
    const rows = [
      ['water-density-low', 'Climate', () => set(s, 'density', .1), () => set(s, 'density', .5)],
      ['water-density-high', 'Climate', () => set(s, 'density', 1), () => set(s, 'density', .5)],
      ['water-lava', 'Policy', () => pick(s, 'Choose fluid', 'lava'), async () => {}],
    ];
    for (const [name, page, change, back] of rows) {
      await tab(page, change);
      await show(name);
      await tab(page, back);
    }
  },
  'world/water-zones': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 6);
    await shot(s, 'zones-start', mapCrop);
    const rows = [
      ['zones-off', () => flip(s, 'Climate zones', false), () => flip(s, 'Climate zones', true)],
      ['zones-dry', () => set(s, 'Climate dryness', .75), () => set(s, 'Climate dryness', .5)],
    ];
    for (const [name, change, back] of rows) {
      await view(s, 'Water');
      await s.click('Climate');
      await change();
      await layer(s, 'Biomes');
      await shot(s, name, mapCrop);
      await view(s, 'Water');
      await s.click('Climate');
      await back();
    }
  },
  'world/water-template': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Water');
    await s.click('Channels');
    await s.click('stream');
    await settle(s);
    const crop = await middle(s, 346, 283);
    await s.wheel(crop, -180);
    await settle(s);
    await shot(s, 'template-start', crop);
    await s.roll();
    await s.say('Water holds every setting of rivers and ponds. This is a cut through a stream.');
    await s.wait(.6);
    await s.say('Water templates change a group of settings in one go.');
    await s.click('Water templates');
    await s.wait(.8);
    await s.say('Mountain stream is for narrow streams with many falls and stony banks.');
    await s.click(app => app.getByRole('option', {name: /^Mountain stream/}).first());
    await settle(s, 1.2);
    await s.cut(async () => { await shot(s, 'template-mountain', crop); });
    await s.say('The sand turns into cobblestone. The tab shows the values of the template.');
    await s.mark({x: 948, y: 190, width: 322, height: 504}, 'Values of the template', {side: 'left'});
    await s.wait(1.5);
    await s.say('Undo takes the whole template back.');
    await s.click('Undo');
    await settle(s, 1.4);
  },
  'world/water-seeded-ponds': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    const square = {x: 345, y: 118, width: 610, height: 520};
    await open(s, 'Biomes', 'Rolling hills', 'Geography');
    await set(s, 'Terrain 1 min', 6);
    await set(s, 'Terrain 1 max', 12);
    await view(s, 'Water');
    await s.click('Climate');
    await flip(s, 'Climate zones', false);
    await layer(s, 'Rivers');
    await go(s, 200, -300, 1.5);
    await shot(s, 'ponds-few', square);
    await view(s, 'Water');
    await s.click('Ponds');
    await set(s, 'Seeded density', 24);
    await layer(s, 'Rivers');
    await shot(s, 'ponds-many', square);
  },
  'world/water-channel': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Water');
    await s.click('Channels');
    await s.click('stream');
    await settle(s);
    await s.roll();
    await s.say('Channels holds one tier per size: stream, river and major river.');
    await s.mark({x: 280, y: 199, width: 176, height: 30}, 'Three sizes');
    await s.wait(.8);
    await s.click('river');
    await settle(s, .3);
    await s.say('The preview is a cut through one river of that size.');
    await s.wait(.6);
    await s.say('Half width is the water from the middle to the bank.');
    await s.type(input('Tier halfWidth max'), '30', {enter: true});
    await settle(s, 1);
    await s.say('Depth ratio makes it deeper: half as deep as it is half wide.');
    await s.type(input('Tier depthRatio'), '0.5', {enter: true});
    await settle(s, 1.4);
    await s.say('Map shows where such rivers run.');
    await s.click('Map');
    await settle(s, 1.4);
  },
  'world/water-policy': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Rivers');
    await go(s, 680, 760, 1.25);
    await s.click(await above(s, 'Edit water'));
    await open(s, 'Regions', 'Starter', 'Water');
    await s.click('Map');
    await settle(s, 1);
    const crop = {x: 456, y: 202, width: 290, height: 290};
    await shot(s, 'policy-start', crop);
    await s.roll();
    await s.say('A region or a biome can have its own water rules.');
    await s.wait(.8);
    await s.say('Policy lists what this region does differently.');
    await s.click('Policy templates');
    await s.wait(.6);
    await s.say('Wetlands brings more rain, more ponds and no dry zones.');
    await s.click(app => app.getByRole('option', {name: /^Wetlands/}).first());
    await settle(s, 1.6);
    await s.say('An arrow marks a value that comes from the dimension.');
    await s.wait(1.4);
    await s.cut(async () => { await shot(s, 'water-policy'); await shot(s, 'policy-wetlands', crop); });
  },
  'world/water-find': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await layer(s, 'Rivers');
    await go(s, 900, -420, .5);
    await s.roll();
    await s.say('Looking for falling water? Open Rivers and click Cascade in the list.');
    await s.click('Cascade');
    await settle(s, 1);
    await s.say('Everything else fades. The bright lines are steps in a river.');
    await s.mark({x: 560, y: 215, width: 270, height: 300}, 'Cascades');
    await s.wait(1);
    await s.say('Click one of them. View in 3D shows the same place as blocks.');
    await s.click({x: 690, y: 360, width: 4, height: 4});
    await settle(s, .6);
    await s.click('View in 3D');
    await settle(s, .6);
    await s.wheel(land, -620, {x: .48, y: .37});
    await s.drag({x: 640, y: 340, width: 2, height: 2}, -120, 10, {seconds: 1.4});
    await s.wait(1.4);
  },
  'world/water-room-pairs': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Water');
    await s.click('Cave pools');
    await settle(s);
    await pick(s, 'Choose Room biome', 'Overgrowth');
    await settle(s, 1);
    const crop = await middle(s, 300, 283);
    await shot(s, 'room-start', crop);
    await set(s, 'Pool cut', 3);
    await settle(s, 1);
    await shot(s, 'room-cut', crop);
    await pick(s, 'Choose fluid', 'lava');
    await settle(s, 1);
    await shot(s, 'room-lava', crop);
  },
  'world/lava-caves': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Water');
    await s.click('Caves');
    await settle(s);
    await flip(s, 'Generate lava caves', true);
    await s.wheel({x: 960, y: 300, width: 300, height: 300}, 3000, {turns: 12});
    await settle(s, 1);
    const {y} = await s.area(app => app.getByText('Lava caves', {exact: true}).last()), last = await s.area(input('Lava crustCover'));
    await shot(s, 'lava-caves', {x: 938, y: y - 12, width: 342, height: last.y + last.height + 24 - y});
  },
  'world/water-crevasse-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Water');
    await s.click('Crevasses');
    await settle(s);
    await s.click('Add crevasses');
    await set(s, 'Crevasse chance', 1);
    await settle(s, 1);
    const crop = await middle(s, 300, 283);
    await shot(s, 'crevasse-start', crop);
    await set(s, 'Crevasse width max', 8);
    await set(s, 'Crevasse width min', 7);
    await settle(s, 1);
    await shot(s, 'crevasse-wide', crop);
  },

  // 62 Caves
  'world/cave-region': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await dry(s);
    await cave(s, 'Amber chambers', 'Flooded chambers');
    await assign(s, 'Amber chambers');
    await regionCaves(s);
    await region(s, 1, 1);
    await settle(s, 1.5);
    const room = {x: 490, y: 132, width: 560, height: 440};
    const last = await s.box(s.app.getByText('Lava', {exact: true}).last());
    await shot(s, 'cave-region-screen', null, [
      [{x: 278, y: 40, width: 108, height: 34}, '', 'right'], [{x: 334, y: 84, width: 430, height: 30}, '', 'below'], [await both(s, 'West region', 'Refresh region'), '', 'above'],
      [{x: 1237, y: 132, width: 31, height: 454}, '', 'left'], [await both(s, 'Fit view', 'Section'), '', 'above'], [await both(s, 'Frame selection', 'All'), '', 'above'], [{x: 280, y: last.y - 4, width: last.x + last.width - 276, height: last.height + 8}, '', 'right'], ['Save picture', '', 'below'],
    ]);
    await s.roll();
    await s.say('Caves turns the land inside out: rock is gone, caves are solid.');
    await s.drag(room, 240, 10, {button: 'right', seconds: 2});
    await s.say('Mint is air and blue is water. Lava would be orange.');
    await s.wait(.6);
    await s.say('Pull the top number of Y down to look deeper.');
    await s.drag(await handle(s, 'Y', 'high'), 0, 345, {seconds: 2.6});
    await settle(s, 1.4);
    await s.cut(async () => { await shot(s, 'cave-region-cut', room); });
    await s.say('Section shows a flat cut instead.');
    await s.click('Section');
    await settle(s, .6);
    await s.cut(async () => { await shot(s, 'cave-section', room); });
    await s.wait(1);
    await s.say('All takes the cuts away.');
    await s.click('3D');
    await s.click('All');
    await settle(s, 1);
  },
  'world/cave-design': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await open(s, 'Caves', 'Halls');
    await settle(s, 1);
    await shot(s, 'cave-design-screen', null, [
      [{x: 4, y: 471, width: 262, height: 226}, '', 'inside'], [{x: 241, y: 444, width: 20, height: 20}, '', 'above'], [await both(s, 'Across X', '3D cutaway'), '', 'right'],
      [{...await both(s, 'Blocks', 'Biome'), width: 264}, '', 'right'], [{x: 838, y: 160, width: 84, height: 26}, '', 'left'], [{...await both(s, 'Previous slice', 'Next slice'), width: 642}, '', 'foot'],
      [await both(s, 'Shape', 'Position'), '', 'right'], [{x: 946, y: 124, width: 326, height: 574}, '', 'corner'],
    ]);
    const crop = async () => { const box = await s.area(canvas); return {x: box.x + (box.width - 400) / 2, y: box.y, width: 400, height: box.height}; };
    await s.roll();
    await s.say('Design shows one kind of cave, cut open.');
    await s.drag(await middle(s, 300, 200), 190, 10, {button: 'right', seconds: 1.8});
    await s.say('Across X and Across Z show a wall of the cut.');
    await s.click('Across X');
    await settle(s, 1);
    await s.say('The slider moves the cut through the rock.');
    await s.drag(app => app.getByRole('slider', {name: 'Cave slice'}), 186, 0, {x: .508, y: .5, seconds: 2.2});
    await settle(s, .8);
    await s.cut(async () => { await shot(s, 'cave-across', await crop()); });
    await s.say('Geometry paints rock, openings, pillars and fluids in plain colors.');
    await s.click('Geometry');
    await settle(s, 1.2);
    await s.cut(async () => { await shot(s, 'cave-geometry', await crop()); });
    await s.say('From above cuts level and shows the floor plan.');
    await s.click('From above');
    await settle(s, .6);
    await s.drag(app => app.getByRole('slider', {name: 'Cave slice'}), 96, 0, {x: .22, y: .5, seconds: 1.8});
    await settle(s, 1);
    await s.cut(async () => { await shot(s, 'cave-above', await crop()); });
    await s.say('3D cutaway brings the block view back.');
    await s.click('Blocks');
    await s.click('3D cutaway');
    await settle(s, 1);
  },
  'world/cave-new': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await dry(s);
    await regionCaves(s);
    await region(s, 1, 1);
    await s.roll();
    await s.say('This land has hardly any caves yet.');
    await s.wait(.6);
    await s.say('Click the plus beside Caves and name the new one.');
    await plus(s, 'Caves', 'New cave');
    await s.type(inDialog('Name'), 'Amber halls');
    await s.say('Start with offers ready shapes.');
    await s.click('Choose start');
    await s.wait(.8);
    await s.click(app => app.getByRole('option', {name: /^Pillar halls/}).first());
    await s.click('Create');
    await s.quiet();
    await s.click('Design');
    await settle(s, 1.2);
    await s.say('Dimension decides where it is used. Its caves are under Geography.');
    await view(s, 'Dimension');
    await s.click('Design');
    await (await s.find('Add caves')).scrollIntoViewIfNeeded();
    await s.wait(.4);
    await s.click('Add caves');
    await s.wait(.4);
    await s.click(app => app.getByRole('option', {name: /^Amber halls/}).first());
    await settle(s, .8);
    await s.say('Caves in the 3D world shows the new halls under the land.');
    await regionCaves(s);
    await settle(s, 1.4);
  },
  'world/cave-pairs': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await cave(s, 'Amber halls', 'Pillar halls');
    const crop = await middle(s, 360, 330), wall = await middle(s, 400, 330);
    const back = () => undo(s);
    const place = async (x, y, z) => {
      await s.click('Position');
      for (const [name, value] of [['Cave X', x], ['Cave Y', y], ['Cave Z', z]]) await set(s, name, value);
      await s.click('Shape');
      await settle(s, 1);
    };
    await place(16, -9, -72);
    await shot(s, 'halls-start', crop);
    await values(s, crop, [
      ['halls-spacing', () => set(s, 'Pillars spacing', 12)],
      ['halls-thin', async () => { await set(s, 'Pillars thickness min', 2); await set(s, 'Pillars thickness max', 3); }, async () => { await set(s, 'Pillars thickness max', 8); await set(s, 'Pillars thickness min', 5); }],
      ['halls-no-pillars', () => s.click('Remove pillars')],
    ], back);
    await s.click('Geometry');
    await s.click('Across X');
    await place(20, 10, -48);
    await shot(s, 'wall-start', wall);
    await values(s, wall, [
      ['wall-roughness', () => set(s, 'Cavern roughness', 1)], ['wall-terraces', () => set(s, 'Cavern terraces', 8)],
    ], back);
    await place(16, -9, -72);
    await s.click('Fluids');
    await flip(s, 'Allow fluid', true);
    await set(s, 'fluidLevel', 0);
    await settle(s, 1);
    await flip(s, 'Fluid requires floor', false);
    await settle(s, 1);
    await shot(s, 'cave-fluids', {x: 938, y: 118, width: 338, height: 400});
    await s.click('Blocks');
    await s.click('3D cutaway');
    await settle(s, 1);
    await shot(s, 'halls-water', crop);
    for (let i = 0; i < 3; i++) await undo(s);
    await s.click('Shape');
    await s.click('Add pillar form');
    await s.wait(1);
    await shot(s, 'cave-forms');
    await s.press('Escape');
    await s.click('Settings of form 1');
    await s.wait(.6);
    await (await s.find('Settings of form 1')).evaluate(e => e.scrollIntoView({block: 'start'}));
    await s.wait(.4);
    await shot(s, 'cave-form-settings', {x: 938, y: 118, width: 338, height: 580});
    await s.click('Limits');
    await s.wait(.4);
    await s.click('Limit depth').catch(() => {});
    await s.wait(.6);
    await shot(s, 'cave-limits', {x: 938, y: 118, width: 338, height: 480});
  },
  'world/cave-region-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await dry(s);
    const crop = {x: 400, y: 130, width: 760, height: 458};
    const show = async name => { await regionCaves(s); await settle(s, 1.5); await shot(s, name, crop); };
    const pairs = async (name, layout, file, rows) => {
      await cave(s, name, layout);
      await assign(s, name);
      await regionCaves(s);
      await region(s, 1, 1);
      await show(file);
      for (const [part, field, value] of rows) {
        await open(s, 'Caves', name);
        await set(s, field, value);
        await show(file + '-' + part);
        await undo(s);
        await settle(s, .3);
      }
    };
    await pairs('Amber halls', 'Pillar halls', 'region-halls', [['size', 'Cavern size', 36], ['height', 'Cavern height', 80], ['coverage', 'Cavern coverage', .4]]);
    for (let i = 0; i < 2; i++) await undo(s);
    await settle(s, .5);
    await pairs('Amber passages', 'Winding passages', 'region-passages', [['gap', 'Spacing horizontal', 110]]);
  },
};
