// The map, the 3D world and the caves, and the editors of land, water and caves.
const map = {x: 270, y: 76, width: 680, height: 626};
const mapCrop = {x: 290, y: 116, width: 640, height: 542};
const wideCrop = {x: 455, y: 110, width: 640, height: 548};
const land = {x: 330, y: 132, width: 890, height: 456};
const canvas = app => app.locator('canvas').first();

const input = name => app => app.locator(`input[name="${name}"], input[aria-label="${name}"]`).first();
/** Fills a field at once, off camera. */
async function set(s, name, value) {
  const box = await s.find(input(name)).catch(() => s.find(name));
  await box.fill(String(value));
  await box.press('Enter');
  await s.wait(.5);
  await s.quiet();
}
const inDialog = name => app => app.getByLabel(name, {exact: true}).last();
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
/** Where an entry of the list on the left is. */
async function row(s, name) {
  for (let i = 0; i < 80; i++, await s.wait(.1)) {
    for (const item of await s.app.getByRole('button', {name, exact: true}).all()) {
      const box = await s.box(item).catch(() => undefined);
      if (!box || box.width < 2 || box.x > 200) continue;
      await item.scrollIntoViewIfNeeded().catch(() => {});
      return s.box(item);
    }
  }
  throw new Error(`The list has no ${name}`);
}
/** Opens one of the views. */
async function view(s, name) {
  await s.click('Views', {after: .3});
  await s.click(await row(s, name), {after: .3});
  await settle(s);
}
/** Switches the open map to one of its layers. */
async function mapTab(s, name) {
  for (const item of await s.app.getByRole('button', {name, exact: true}).all()) {
    const box = await s.box(item);
    if (box.x < 270 || box.y > 60) continue;
    await s.click(box, {after: .3});
    return settle(s, .4);
  }
  throw new Error(`The map has no layer ${name}`);
}
/** Opens the map on one of its layers. */
async function layer(s, name) {
  if (!await s.has('Decorator load')) await view(s, 'Map');
  await mapTab(s, name);
}
/** Opens an entry of the pack, on one of its editors. */
async function pack(s, kind, entry, tab) {
  await s.click('Pack', {after: .3});
  while (await s.has('Back to Pack')) await s.click('Back to Pack', {after: .3});
  await s.click(await row(s, kind), {after: .3});
  if (entry) await s.click(await row(s, 'Open ' + entry), {after: .3});
  await s.quiet();
  if (kind === 'Water') return;
  await s.click('Design', {after: .3});
  await s.quiet();
  if (tab) await s.click(tab, {after: .3});
  await settle(s, .4);
}
/** Closes the other open entries, so that the row of tabs goes away. */
async function alone(s) {
  for (;;) {
    const open = await s.app.getByRole('button', {name: /^Close (Dimension|Region|Biome|Cave) /}).all();
    if (open.length < 2) break;
    await open[0].click();
    await s.wait(.3);
  }
  await settle(s, .4);
}
/** The middle of the picture in the editor. */
async function middle(s, width, height) {
  const box = await s.area(canvas);
  const w = Math.min(width, box.width), h = Math.min(height, box.height);
  return {x: box.x + (box.width - w) / 2, y: box.y + (box.height - h) / 2, width: w, height: h};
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
  await pack(s, 'Water');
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
/** Makes the first cave of a pack from a layout. */
async function cave(s, name, layout) {
  await s.click('Pack', {after: .3});
  while (await s.has('Back to Pack')) await s.click('Back to Pack', {after: .3});
  await s.click('New', {after: .4});
  await s.click(app => app.getByRole('option', {name: 'Cave', exact: true}).or(app.getByRole('button', {name: 'Cave', exact: true})).last());
  await s.type(inDialog('Name'), name, {pace: .01});
  await pick(s, 'Choose start', layout);
  await s.click('Create');
  await s.quiet();
  await s.click('Design');
  await settle(s, 1);
}
/** Puts the open cave everywhere below the dimension. */
async function assign(s) {
  await s.click('Assign cave');
  await s.click(app => app.getByRole('option', {name: /^Amber Hills/}).first());
  await s.wait(.5);
  await s.click(app => app.getByRole('button', {name: 'Assign cave', exact: true}).last());
  await settle(s, .4);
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
    await s.still('world/map-screen', [
      [{x: 168, y: 3, width: 207, height: 30}, '', 'right'], [{x: 276, y: 41, width: 666, height: 32}, '', 'right'], ['Edit in Pack', '', 'below'],
      [{x: 278, y: 84, width: 126, height: 28}, '', 'right'], [{x: 278, y: 662, width: 224, height: 32}, '', 'right'],
      [{x: 354, y: 706, width: 160, height: 19}, '', 'right'], [{x: 1110, y: 706, width: 88, height: 19}, '', 'left'],
      [{x: 958, y: 80, width: 318, height: 294}, '', 'left'], [{x: 958, y: 382, width: 318, height: 292}, '', 'left'],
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
      await mapTab(s, name);
      await shot(s, 'layer-' + file, wideCrop);
    }
    await s.click('Legend');
    await mapTab(s, 'Biomes');
    await s.roll();
    await s.say('All layers share one position, so you can compare them.');
    await mapTab(s, 'Regions');
    await s.say('Regions: the large areas that decide which biomes can grow there.');
    await s.wait(.5);
    await mapTab(s, 'Height');
    await s.say('Height: deep water is dark blue, lowland green, peaks pale.');
    await s.wait(.5);
    await mapTab(s, 'Land');
    await s.say('Land: the biome of dry ground at each spot, also under the sea.');
    await s.wait(.5);
    await mapTab(s, 'Sea');
    await s.say('Sea: the same for water, also where there is land.');
    await s.wait(.5);
    await mapTab(s, 'Caves');
    await s.say('Caves: the cave biome under each spot.');
    await s.wait(1);
  },
  'world/map-overlays': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await layer(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.still('world/map-toolbar', ['Refresh', 'Reset zoom', 'Grid', 'Shading', 'Borders', 'Water', 'Overview'].map(name => [name, '', 'below']),
      {crop: {x: 60, y: 0, width: 420, height: 72}, pad: 0});
    await shot(s, 'map-all', mapCrop);
    for (const [key, name] of [['Shading', 'shading'], ['Borders', 'borders'], ['Water', 'water']]) {
      await s.click(key);
      await settle(s);
      await shot(s, 'map-no-' + name, mapCrop);
      await s.click(key);
      await settle(s);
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
    await s.mark({x: 956, y: 80, width: 320, height: 256}, 'What is here');
    await s.wait(1);
    await s.wheel({x: 1000, y: 200, width: 200, height: 100}, 150);
    await s.say('The biome is already chosen. Edit in Pack opens it.');
    await s.wait(.5);
    await s.click('Edit in Pack');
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
    await mapTab(s, 'Height');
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
    await s.cut(async () => { await park(s); await s.still('world/map-objects'); });
    await s.say('The sliders at the end of a row open its placement in Pack.');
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
    await s.say('Edit in Pack opens this biome.');
    await s.click('Edit in Pack');
    await settle(s, 1.4);
    await s.say('M leads back to the map.');
    await s.press('m', {shown: 'M'});
    await settle(s, .6);
    await s.say('Clear highlight, or Escape, brings the colors back.');
    await s.click('Clear highlight');
    await settle(s, 1.2);
  },
  'world/map-rivers': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await layer(s, 'Rivers');
    await go(s, 256, 1280, 1);
    await s.still('world/map-rivers', [
      [{x: 340, y: 79, width: 621, height: 621}, '', 'inside'], ['Water features', '', 'left'], ['Surface materials', '', 'left'], ['View in 3D', '', 'right'],
    ]);
    await s.roll();
    await s.say('Rivers shows the water of one square, 512 blocks wide.');
    await s.wait(.8);
    await s.say('The list explains the colors. Click one to find it on the map.');
    await s.click('Pond');
    await settle(s, .8);
    await s.click('Pond');
    await settle(s, .3);
    await s.say('View in 3D opens this exact piece of land.');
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
    await s.still('world/map-position', [
      [{x: 311, y: 272, width: 176, height: 50}, '', 'inside'], [{x: 491, y: 272, width: 176, height: 50}, '', 'inside'], [{x: 671, y: 272, width: 176, height: 50}, '', 'inside'], [{x: 311, y: 330, width: 176, height: 50}, '', 'inside'],
      [{x: 311, y: 393, width: 134, height: 32}, '', 'right'], ['Go to position', '', 'below'], ['Save map', '', 'right'],
    ], {crop: {x: 286, y: 222, width: 700, height: 292}, pad: 0});
    await s.press('Escape');
    await mapTab(s, 'Regions');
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
    await s.still('world/3d-screen', [
      ['Edit in Pack', '', 'left'], ['Pop out 3D world', '', 'below'], [{x: 364, y: 85, width: 428, height: 29}, '', 'below'],
      [await both(s, 'West region', 'East region'), '', 'above'], ['Rivers in this region', ''], ['Refresh region', ''], ['Live region', '', 'right'],
      [{x: 282, y: 130, width: 34, height: 459}, ''], [{x: 1237, y: 130, width: 31, height: 459}, '', 'left'], [{x: 282, y: 591, width: 878, height: 26}, '', 'above'],
      [await both(s, 'Walk around', 'Pick starting block'), '', 'above'], [await both(s, 'Frame selection', 'Surface'), '', 'above'], ['Fit view', '', 'right'], ['Download', '', 'below'],
      [{x: 280, y: 662, width: 500, height: 22}, '', 'right'],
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
    await s.mark({x: 364, y: 85, width: 240, height: 29}, 'Region X and Z');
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
    await s.mark({x: 1237, y: 130, width: 31, height: 459}, 'Height');
    await s.say('Drag the top number of Y down and the land is cut level.');
    await s.drag({x: 1240, y: 152, width: 26, height: 18}, 0, 355, {seconds: 2.8});
    await s.wait(1);
    await s.cut(async () => { await shot(s, '3d-cut-y', land); });
    await s.say('These are the caves below. Each cave biome has its own colors.');
    await s.wait(1);
    await s.say('Surface takes every cut away again.');
    await s.click('Surface');
    await s.wait(.6);
    await s.say('X and Z cut from the sides, like a slice of cake.');
    await s.drag({x: 1110, y: 592, width: 18, height: 18}, -420, 0, {seconds: 2});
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
    await pack(s, 'Water');
    await s.click('Climate');
    await settle(s);
    const panel = {x: 884, y: 160, width: 360, height: 400};
    await s.wheel(panel, -260);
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
    await mapTab(s, 'Regions');
    await shot(s, 'geo-dim-start-regions', mapCrop);
    const field = async change => {
      await pack(s, 'Dimension', undefined, 'Geography');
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
    await pack(s, 'Dimension', undefined, 'Geography');
    await s.roll();
    await s.say('Geography decides where land, sea, regions and biomes lie.');
    await s.move({x: 1000, y: 500, width: 200, height: 100});
    await s.wheel({x: 1000, y: 400, width: 200, height: 200}, 420);
    await s.say('Land chance is the share of the world that is land.');
    await s.type(input('landChance'), '0.35', {enter: true});
    await s.say('Show in Views opens the map.');
    await s.click('Show in Views');
    await settle(s, 1);
    await s.say('The seas now join and the land breaks into islands.');
    await s.wait(1.2);
    await s.press('ControlOrMeta+z', {shown: 'Ctrl + Z'});
    await settle(s, .3);
    await s.say('Undo takes the change back.');
    await s.wait(1.2);
  },

  'world/geo-screen': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await pack(s, 'Dimension', undefined, 'Geography');
    await settle(s, 1);
    await s.still('world/geo-screen', [
      [{x: 4, y: 116, width: 261, height: 580}, '', 'inside'], [{x: 276, y: 80, width: 228, height: 32}, '', 'right'],
      ['Create region', '', 'left'], ['Fit map', '', 'above'], ['Save as template', '', 'above'],
      [{x: 284, y: 168, width: 632, height: 485}, '', 'inside'], [{x: 948, y: 124, width: 320, height: 50}, '', 'inside'], [{x: 948, y: 178, width: 320, height: 66}, '', 'inside'],
      [{x: 948, y: 254, width: 320, height: 142}, '', 'left'], [{x: 948, y: 402, width: 320, height: 292}, '', 'left'], ['Show in Views', '', 'above'],
    ]);
    await pack(s, 'Regions', 'Golden orchards', 'Geography');
    await alone(s);
    await settle(s, 1);
    await shot(s, 'geo-region-screen');
    await pack(s, 'Biomes', 'Temperate Flower Forest', 'Geography');
    await alone(s);
    await settle(s, 1.5);
    await shot(s, 'geo-biome-screen');
    await pack(s, 'Dimension', undefined, 'Geography');
    await alone(s);
    await s.click('Edit build limits');
    await s.wait(.6);
    await shot(s, 'geo-limits', {x: 303, y: 33, width: 676, height: 455});
  },
  'world/geo-shares': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await pack(s, 'Dimension', undefined, 'Geography');
    await settle(s, 1);
    const field = {x: 320, y: 168, width: 560, height: 484};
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
    await pack(s, 'Regions', 'Golden orchards', 'Geography');
    await alone(s);
    const inner = {x: 320, y: 204, width: 560, height: 442};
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
      await pack(s, 'Regions', name, 'Geography');
      await set(s, 'shoreMinimumWidth', 24);
    }
    await layer(s, 'Biomes');
    await shot(s, 'shore-wide', mapCrop);
  },
  'world/geo-region': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await pack(s, 'Dimension', undefined, 'Geography');
    await settle(s, 1);
    await s.roll();
    await s.say('This world has three regions. Create region adds a fourth.');
    await s.click('Create region');
    await s.type(inDialog('Name'), 'Pine Coast');
    await s.wait(.4);
    await s.say('It starts with one land biome of the project.');
    await s.click('Choose land biome');
    await s.wait(.5);
    await s.click(app => app.getByRole('option', {name: /^Tundra Taiga/}).first());
    await s.click('Polar');
    await s.wait(.4);
    await s.click(app => app.getByRole('button', {name: 'Create region', exact: true}).last());
    await settle(s, .8);
    await s.say('The region is in the pack, with its own page of settings.');
    await s.wait(1);
    await pack(s, 'Dimension', undefined, 'Geography');
    await s.say('Raise its number and it takes a larger share of the world.');
    await s.type(input('regions 4 weight'), '3', {enter: true});
    await settle(s, 1.4);
  },
  'world/land-dimension': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await pack(s, 'Regions', 'Golden orchards', 'Geography');
    await alone(s);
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
    await pack(s, 'Regions', 'Golden orchards', 'Geography');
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
    await pack(s, 'Regions', 'Starter', 'Geography');
    await settle(s, 1);
    await s.roll();
    await s.say('Create biome builds a biome for this region.');
    await s.click('Create biome');
    await settle(s, .6);
    await s.say('Pick a start. The land on the right follows.');
    await s.click('Badlands');
    await settle(s, 1);
    await s.type(inDialog('Name'), 'Amber Mesa');
    await s.say('In region shows it beside its neighbors.');
    await s.click('In region');
    await settle(s, 1.2);
    await s.cut(async () => { await shot(s, 'geo-new-biome'); });
    await s.click(app => app.getByRole('button', {name: 'Create biome', exact: true}).last());
    await settle(s, 1.2);
    await s.say('The biome and its terrain are now part of the pack.');
    await s.wait(1.4);
  },
  'world/geo-terrain-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await pack(s, 'Biomes', 'Rolling hills', 'Geography');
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
    await pack(s, 'Water');
    await s.click('Channels');
    await s.click('river');
    await settle(s);
    await s.still('world/water-screen', [
      [{x: 276, y: 80, width: 228, height: 32}, '', 'right'], ['Water templates', '', 'left'], ['Rivers map', '', 'right'], [{x: 280, y: 164, width: 404, height: 30}, '', 'right'],
      [{x: 280, y: 199, width: 176, height: 30}, '', 'right'], [{x: 946, y: 122, width: 324, height: 64}, '', 'left'], [{x: 946, y: 190, width: 324, height: 506}, '', 'left'],
      [{x: 280, y: 584, width: 640, height: 84}, '', 'inside'],
    ]);
  },
  'world/water-channel-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await pack(s, 'Water');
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
    await pack(s, 'Water');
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
    const tab = async (name, work) => { await pack(s, 'Water'); await s.click(name); await work(); };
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
      await pack(s, 'Water');
      await s.click('Climate');
      await change();
      await layer(s, 'Biomes');
      await shot(s, name, mapCrop);
      await pack(s, 'Water');
      await s.click('Climate');
      await back();
    }
  },
  'world/water-template': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await pack(s, 'Water');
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
    await pack(s, 'Biomes', 'Rolling hills', 'Geography');
    await set(s, 'Terrain 1 min', 6);
    await set(s, 'Terrain 1 max', 12);
    await pack(s, 'Water');
    await s.click('Climate');
    await flip(s, 'Climate zones', false);
    await layer(s, 'Rivers');
    await go(s, 200, -300, 1.5);
    await shot(s, 'ponds-few', square);
    await pack(s, 'Water');
    await s.click('Ponds');
    await set(s, 'Seeded density', 24);
    await layer(s, 'Rivers');
    await shot(s, 'ponds-many', square);
  },
  'world/water-channel': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await pack(s, 'Water');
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
    await s.click('Edit in Pack');
    await pack(s, 'Regions', 'Starter', 'Water');
    await s.click('Map');
    await settle(s, 1);
    const crop = {x: 456, y: 240, width: 290, height: 290};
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
    await s.say('View in 3D shows the same place as blocks.');
    await s.click('View in 3D');
    await settle(s, .6);
    await s.wheel(land, -620, {x: .643, y: .454});
    await s.drag({x: 902, y: 339, width: 2, height: 2}, -170, 10, {seconds: 1.4});
    await s.wait(1.4);
  },
  'world/water-room-pairs': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await pack(s, 'Water');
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
    await pack(s, 'Water');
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
    await pack(s, 'Water');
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
    await assign(s);
    await view(s, 'Caves');
    await s.click('Region caves');
    await region(s, 1, 1);
    await settle(s, 1.5);
    const room = {x: 586, y: 164, width: 640, height: 390};
    await shot(s, 'cave-region-screen', null, [
      [{x: 272, y: 80, width: 258, height: 600}, '', 'inside'], [{x: 640, y: 85, width: 412, height: 29}, '', 'above'], [{x: 1070, y: 85, width: 188, height: 29}, '', 'below'],
      [{x: 1237, y: 162, width: 31, height: 398}, '', 'left'], [await both(s, 'Fit view', 'Section'), '', 'right'], [await both(s, 'Frame selection', 'All'), '', 'above'], [{x: 546, y: 632, width: 190, height: 22}, '', 'right'], ['Save picture', '', 'below'],
    ]);
    await s.roll();
    await s.say('Region caves turns the land inside out: rock is gone, caves are solid.');
    await s.drag(room, 240, 10, {button: 'right', seconds: 2});
    await s.say('Mint is air and blue is water. Lava would be orange.');
    await s.wait(.6);
    await s.say('Pull the top number of Y down to look deeper.');
    await s.drag({x: 1240, y: 185, width: 26, height: 18}, 0, 283, {seconds: 2.6});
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
    await pack(s, 'Caves', 'Halls');
    await settle(s, 1);
    await shot(s, 'cave-design-screen', null, [
      [{x: 4, y: 190, width: 261, height: 506}, '', 'inside'], ['Cave templates', '', 'left'], ['Assign cave', '', 'right'], [await both(s, 'Across X', '3D cutaway'), '', 'right'],
      [{...await both(s, 'Blocks', 'Biome'), width: 262}, '', 'right'], [{x: 834, y: 231, width: 88, height: 28}, '', 'left'], [{...await both(s, 'Previous slice', 'Next slice'), width: 640}, '', 'foot'],
      [await both(s, 'Shape', 'Position'), '', 'right'], [{x: 946, y: 158, width: 324, height: 536}, '', 'left'],
    ]);
    const crop = async () => { const box = await s.area(canvas); return {x: 402, y: box.y, width: 400, height: box.height}; };
    await s.roll();
    await s.say('The tab Design shows one kind of cave, cut open.');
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
    await view(s, 'Caves');
    await s.click('Region caves');
    await region(s, 1, 1);
    await s.roll();
    await s.say('This land has no caves yet.');
    await s.wait(.6);
    await s.say('The plus in Pack makes something new. Take Cave.');
    await s.click('Pack');
    await s.click('New');
    await s.wait(.5);
    await s.click(app => app.getByRole('option', {name: 'Cave', exact: true}).or(app.getByRole('button', {name: 'Cave', exact: true})).last());
    await s.type(inDialog('Name'), 'Amber halls');
    await s.say('Start with offers ready shapes.');
    await s.click('Choose start');
    await s.wait(.8);
    await s.click(app => app.getByRole('option', {name: /^Pillar halls/}).first());
    await s.click('Create');
    await s.quiet();
    await s.click('Design');
    await settle(s, 1.2);
    await s.say('Assign cave says where it is used. Choose the whole dimension.');
    await s.click('Assign cave');
    await s.wait(.4);
    await s.click(app => app.getByRole('option', {name: /^Amber Hills/}).first());
    await s.wait(.6);
    await s.say('ADD puts it beside the caves that are already there.');
    await s.click(app => app.getByRole('button', {name: 'Assign cave', exact: true}).last());
    await settle(s, .4);
    await s.say('Region caves shows the new halls under the land.');
    await s.press('c', {shown: 'C'});
    await s.click('Region caves');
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
    const crop = {x: 586, y: 140, width: 640, height: 388};
    const show = async name => { await view(s, 'Caves'); await s.click('Region caves'); await settle(s, 1.5); await shot(s, name, crop); };
    const pairs = async (name, layout, file, rows) => {
      await cave(s, name, layout);
      await assign(s);
      await view(s, 'Caves');
      await s.click('Region caves');
      await region(s, 1, 1);
      await show(file);
      for (const [part, field, value] of rows) {
        await pack(s, 'Caves', name);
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
