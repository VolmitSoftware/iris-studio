// The world views: maps, 3D world, Geography, Hydrology and Cave explorer.
const map = {x: 270, y: 38, width: 686, height: 664};
const mapCrop = {x: 290, y: 78, width: 640, height: 560};
const wideCrop = {x: 455, y: 62, width: 640, height: 580};
const land = {x: 330, y: 110, width: 890, height: 470};

const input = name => app => app.locator(`input[name="${name}"], input[aria-label="${name}"]`).first();
/** Fills a field at once, off camera. */
async function set(s, name, value) {
  const box = await s.find(input(name)).catch(() => s.find(name));
  await box.fill(String(value));
  await box.press('Enter');
  await s.wait(.5);
  await s.quiet();
}
async function dialogField(s, name, value) {
  const box = await s.app.getByLabel(name, {exact: true}).last();
  await box.fill(String(value));
}
/** Moves the map to a place, off camera. */
async function go(s, x, z, scale, seed) {
  await s.click('Position', {after: .3});
  if (seed !== undefined) await dialogField(s, 'World seed', seed);
  await dialogField(s, 'Block X', x);
  await dialogField(s, 'Block Z', z);
  await dialogField(s, 'Blocks per pixel', scale);
  await s.click('Go to position', {after: .4});
  await settle(s);
}
/** Waits for the picture, water included. The film shows the first second of it. */
async function settle(s, seconds = .8) {
  const busy = () => s.frame.evaluate(() => /Planning water|Partial coverage|so far|Updating…|Preparing terrain/.test(document.body.innerText));
  await s.wait(.3);
  for (let i = 0; i < 4 && await busy(); i++) await s.wait(.2);
  if (await busy()) await s.cut(async () => { for (let i = 0; i < 200 && await busy(); i++) await s.wait(.2); });
  await s.quiet();
  await s.wait(seconds);
}
async function region(s, x, z) {
  await set(s, 'Region X', x);
  await set(s, 'Region Z', z);
  await settle(s);
}
async function view(s, name) {
  await s.click(name, {after: .3});
  await settle(s);
}
/** Sets a True or False switch, off camera or on. */
async function flip(s, name, on) {
  const row = s.app.getByRole('switch', {name, exact: true}).first();
  await row.scrollIntoViewIfNeeded();
  await s.click(await s.box(row), {x: on ? .25 : .75});
  await s.quiet();
}
/** Turns Hydrology off, so that only the caves of cave files show. */
async function dry(s) {
  await view(s, 'Hydrology');
  await s.click('Climate');
  await flip(s, 'Enable hydrology', false);
}
/** Opens a list of choices and takes one. */
async function pick(s, button, choice) {
  await s.click(button, {after: .4});
  await s.click(app => app.getByText(choice, {exact: true}).last());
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
/** Makes a cave from a template. */
async function template(s, name, key) {
  await s.click('Cave templates', {after: .5});
  await s.click(app => app.getByRole('option', {name: new RegExp('^' + name)}).first());
  await s.type('Resource key', key, {pace: .01});
  await s.click('Create cave');
  await settle(s, 1.2);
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
    await view(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.move(map, {x: .25, y: .7});
    await s.still('world/map-screen', [
      [{x: 168, y: 4, width: 208, height: 28}, '', 'right'], ['Iris  ·  sketched rivers', '', 'right'], [{x: 278, y: 662, width: 190, height: 32}, '', 'right'],
      [{x: 350, y: 706, width: 150, height: 19}, '', 'right'], [{x: 1118, y: 706, width: 80, height: 19}, '', 'left'],
      [{x: 960, y: 98, width: 310, height: 180}, '', 'inside'], [{x: 956, y: 396, width: 322, height: 280}, '', 'above'],
    ]);
    await go(s, 256, 256, 1);
    await s.roll();
    await s.say('Every map looks straight down on your world.');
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
    await s.type(app => app.getByLabel('Block X', {exact: true}).last(), '1100');
    await s.type(app => app.getByLabel('Block Z', {exact: true}).last(), '200');
    await s.type(app => app.getByLabel('Blocks per pixel', {exact: true}).last(), '4');
    await s.click('Go to position');
    await settle(s, .4);
    await s.say('A long bay, lakes, streams and forests, 1,300 blocks from side to side.');
    await s.wait(1);
  },
  'world/map-layers': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.click('Legend');
    await settle(s);
    for (const name of ['Biomes', 'Regions', 'Height', 'Land biomes', 'Sea biomes', 'Cave land']) {
      await view(s, name);
      await shot(s, 'layer-' + name.toLowerCase().replace(' ', '-'), wideCrop);
    }
    await s.click('Legend');
    await view(s, 'Biomes');
    await s.roll();
    await s.say('All maps share one position, so you can compare them.');
    await s.click('Regions');
    await s.say('Regions: the large areas that decide which biomes can grow there.');
    await settle(s, .5);
    await s.click('Height');
    await s.say('Height: deep water is dark blue, lowland green, peaks pale.');
    await settle(s, .5);
    await s.click('Land biomes');
    await s.say('Land biomes: what would grow at each spot, also under the sea.');
    await settle(s, .5);
    await s.click('Sea biomes');
    await s.say('Sea biomes: the same for water, also where there is land.');
    await settle(s, .5);
    await s.click('Cave land');
    await s.say('Cave land: the cave biome under each spot.');
    await settle(s, 1);
  },
  'world/map-overlays': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Biomes');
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
  'world/map-measure': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.roll();
    await s.say('Drag with the left button to measure a piece of the map.');
    await s.drag(map, 260, 230, {x: .32, y: .3, seconds: 1.6});
    await s.wait(.5);
    await s.say('The panel now counts only what is inside the frame.');
    await s.mark({x: 954, y: 114, width: 322, height: 332}, 'Share of each biome');
    await s.wait(1.2);
    await s.say('Height works the same way and shows how high the land is.');
    await s.click('Height');
    await settle(s, .4);
    await s.drag(map, 260, 230, {x: .32, y: .3, seconds: 1.4});
    await s.wait(1);
    await s.cut(async () => { await shot(s, 'map-measure'); });
    await s.say('Right-click the map to remove the frame.');
    await s.click({x: 460, y: 300, width: 10, height: 10}, {button: 'right'});
    await s.wait(1);
  },
  'world/map-highlight': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.roll();
    await s.say('The list on the right names every biome in view.');
    await s.click('Golden Poplar Grove');
    await settle(s, .3);
    await s.say('Click a name and only its places stay bright.');
    await s.wait(.6);
    await s.cut(async () => { await shot(s, 'map-highlight'); });
    await s.say('Clear highlight, or Escape, brings the colors back.');
    await s.click('Clear highlight');
    await settle(s, .3);
    await s.say('The pencil opens the file that makes this biome.');
    await s.click('Edit biomes/temperate/golden-poplar-grove.json');
    await s.quiet();
    await s.wait(1.6);
    await s.say('Clicking the map itself does the same for the biome under the pointer.');
    await s.click('Views');
    await s.click('Biomes');
    await settle(s, .2);
    await s.click(map, {x: .42, y: .6});
    await s.quiet();
    await s.wait(1.6);
  },
  'world/map-rivers': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Rivers');
    await go(s, 1280, 256, 1);
    await s.still('world/map-rivers', [
      [{x: 316, y: 42, width: 662, height: 656}, '', 'inside'], ['Water features', ''], ['Surface materials', ''], ['View in 3D', '', 'below'], ['Edit hydrology', '', 'below'], ['Refresh water', '', 'below'],
    ]);
    await s.roll();
    await s.say('Rivers shows the water of one region, 512 blocks wide.');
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
    const view3 = {x: 480, y: 160, width: 600, height: 400};
    await s.drag(view3, -160, 30, {button: 'right', seconds: 2});
    await s.wheel(view3, -300);
    await s.wait(1);
  },
  'world/map-seed': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.roll();
    await s.say('The seed is the number a world grows from. This one is 1337.');
    await s.click('Position');
    await s.type(app => app.getByLabel('World seed', {exact: true}).last(), '2024');
    await s.click('Go to position');
    await settle(s, .3);
    await s.say('Same rules, another world: the land lies somewhere else.');
    await s.wait(1.4);
    await s.cut(async () => { await shot(s, 'map-seed-2024', mapCrop); });
    await s.say('Look at a few seeds before you trust a setting.');
    await s.click('Position');
    await s.type(app => app.getByLabel('World seed', {exact: true}).last(), '77');
    await s.click('Go to position');
    await settle(s, 1.2);
  },
  'world/map-panels': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Biomes');
    await go(s, 1100, 200, 4);
    await s.click('Position');
    await s.still('world/map-position', [
      ['World seed', ''], [app => app.getByLabel('Block X', {exact: true}).last(), '', 'within'], [app => app.getByLabel('Block Z', {exact: true}).last(), ''],
      [app => app.getByLabel('Blocks per pixel', {exact: true}).last(), ''], [{x: 311, y: 192, width: 134, height: 32}, ''],
      ['Go to position', ''], ['Save map', ''], ['Pair desktop preview', ''],
    ], {crop: {x: 262, y: 32, width: 640, height: 310}, pad: 0});
    await s.press('Escape');
    await view(s, 'Regions');
    await shot(s, 'map-region-all', mapCrop);
    await s.click('Preview region');
    await s.click('wild/orchards');
    await settle(s);
    await shot(s, 'map-region-one', mapCrop);
  },

  // 51 3D world
  'world/3d-camera': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, '3D world');
    await region(s, -2, 2);
    await s.still('world/3d-screen', [
      [{x: 280, y: 46, width: 492, height: 30}, ''], [{x: 780, y: 44, width: 128, height: 30}, ''], ['Rivers in this region', ''], ['Refresh region', ''],
      ['Pop out 3D world', ''], ['Pair desktop preview', ''], ['Live region', ''],
      [{x: 282, y: 90, width: 31, height: 500}, ''], [{x: 1237, y: 90, width: 31, height: 500}, '', 'left'], [{x: 282, y: 591, width: 872, height: 26}, '', 'above'],
      [await both(s, 'Walk around', 'Pick starting block'), '', 'above'], [await both(s, 'Frame selection', 'Surface'), '', 'above'], ['Fit view', '', 'right'], ['Download', '', 'below'],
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
    await s.mark({x: 280, y: 46, width: 312, height: 30}, 'Region X and Z');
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
    const top = {x: 1240, y: 112, width: 26, height: 18};
    await s.mark({x: 1237, y: 90, width: 31, height: 500}, 'Height');
    await s.say('Drag the top number of Y down and the land is cut level.');
    await s.drag(top, 0, 385, {seconds: 2.8});
    await s.wait(1);
    await s.cut(async () => { await shot(s, '3d-cut-y', land); });
    await s.say('These are the caves below. Each cave biome has its own colors.');
    await s.wait(1);
    await s.say('Surface takes every cut away again.');
    await s.click('Surface');
    await s.wait(.6);
    await s.say('X and Z cut from the sides, like a slice of cake.');
    await s.drag({x: 1143, y: 593, width: 18, height: 18}, -440, 0, {seconds: 2});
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
    await region(s, 2, -1);
    await s.click('Live region');
    await settle(s);
    await s.click('Hydrology');
    await settle(s);
    await s.click('Climate');
    await s.wheel({x: 300, y: 560, width: 500, height: 120}, 480);
    const panel = {x: 870, y: 160, width: 360, height: 400};
    await s.wheel(panel, -260);
    await settle(s, 1);
    await shot(s, '3d-live');
    await shot(s, '3d-live-before', panel);
    await s.roll();
    await s.say('Live region keeps the land open beside the settings.');
    await s.mark({x: 846, y: 118, width: 424, height: 475}, 'Your land');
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
    await view(s, 'Biomes');
    await go(s, 0, 0, 8);
    await shot(s, 'geo-dim-start', mapCrop);
    const field = async change => {
      await s.click('Geography');
      await s.quiet();
      await s.click('dimensions/amber-hills.json').catch(() => {});
      await change();
    };
    const style = async (name, value) => {
      await s.click('Choose ' + name);
      await s.app.getByRole('combobox').last().fill(value);
      await s.wait(.6);
      await s.click(app => app.getByRole('option', {name: new RegExp('^' + value + '\\b')}).first());
      await s.quiet();
    };
    await view(s, 'Regions');
    await shot(s, 'geo-dim-start-regions', mapCrop);
    for (const [name, key, value, back, layer] of [
      ['geo-land-chance', 'landChance', .35, .68], ['geo-land-chance-high', 'landChance', .95, .68], ['geo-continent-zoom', 'continentZoom', 18, 6],
      ['geo-region-zoom', 'regionZoom', 2.5, 8, 'Regions'], ['geo-biome-zoom', 'biomeZoom', .4, 1], ['geo-land-zoom', 'landZoom', 3, 1],
    ]) {
      await field(() => set(s, key, value));
      await view(s, layer ?? 'Biomes');
      await shot(s, name, mapCrop);
      await field(() => set(s, key, back));
    }
    for (const [name, key, value, layer] of [['geo-coast-style', 'continentalStyle', 'SIMPLEX', 'Biomes'], ['geo-region-style', 'regionStyle', 'SIMPLEX', 'Regions']]) {
      await field(() => style(key, value));
      await view(s, layer);
      await shot(s, name, mapCrop);
      await field(() => s.click('Clear ' + key).catch(() => {}));
    }
  },
  'world/geo-land': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Biomes');
    await go(s, 0, 0, 8);
    await s.click('Geography');
    await settle(s);
    await s.roll();
    await s.say('Geography decides where land, sea, regions and biomes lie.');
    await s.move({x: 1000, y: 500, width: 200, height: 100});
    await s.wheel({x: 1000, y: 400, width: 200, height: 200}, 420);
    await s.say('Land chance is the share of the world that is land.');
    await s.type(input('landChance'), '0.35', {enter: true});
    await s.say('Open Biomes to see what it does.');
    await s.click('Biomes');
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
    await s.click('Geography');
    await settle(s, 1);
    await s.still('world/geo-screen', [
      [{x: 276, y: 76, width: 206, height: 480}, '', 'inside'], ['Create region', '', 'below'], ['View map', '', 'above'], ['Fit map', '', 'below'], ['Save as template', '', 'above'],
      [{x: 506, y: 128, width: 412, height: 566}, '', 'inside'], [{x: 948, y: 70, width: 320, height: 48}, '', 'inside'], [{x: 948, y: 124, width: 320, height: 66}, '', 'left'],
      [await both(s, 'Edit material layers', 'Edit hydrology'), '', 'left'], [{x: 948, y: 238, width: 320, height: 122}, '', 'left'], [{x: 948, y: 404, width: 320, height: 290}, '', 'left'],
    ]);
    await s.click('regions/wild/orchards.json');
    await settle(s, 1);
    await shot(s, 'geo-region-screen');
    await s.click('biomes/temperate/flower-forest.json');
    await settle(s, 1.5);
    await shot(s, 'geo-biome-screen');
    await s.click('dimensions/amber-hills.json');
    await s.click('Edit build limits');
    await s.wait(.6);
    await shot(s, 'geo-limits', {x: 298, y: 30, width: 684, height: 460});
  },
  'world/geo-shares': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await s.click('Geography');
    await settle(s, 1);
    const field = {x: 506, y: 126, width: 412, height: 566};
    await shot(s, 'share-start', field);
    await set(s, 'regions 1 weight', 4);
    await settle(s, 1);
    await shot(s, 'share-weight', field);
    await s.press('ControlOrMeta+z');
    await settle(s, .6);
    await s.click('Move up regions 3');
    await s.click('Move up regions 2');
    await settle(s, 1);
    await shot(s, 'share-order', field);
    await s.press('ControlOrMeta+z');
    await s.press('ControlOrMeta+z');
    await s.click('regions/wild/orchards.json');
    await settle(s, 1);
    await shot(s, 'region-start', field);
    await set(s, 'landBiomeZoom', 1);
    await settle(s, 1);
    await shot(s, 'region-land-small', field);
    await set(s, 'landBiomeZoom', 9);
    await settle(s, 1);
    await shot(s, 'region-land-large', field);
    await set(s, 'landBiomeZoom', 3);
    await view(s, 'Biomes');
    await go(s, 650, 335, 2);
    await shot(s, 'shore-start', mapCrop);
    for (const file of ['starter', 'wild/orchards', 'wild/redwoods']) {
      await s.click('Geography');
      await s.click('regions/' + file + '.json');
      await set(s, 'shoreMinimumWidth', 24);
    }
    await view(s, 'Biomes');
    await shot(s, 'shore-wide', mapCrop);
  },
  'world/geo-region': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await s.click('Geography');
    await settle(s, 1);
    await s.roll();
    await s.say('This world has three regions. Create region adds a fourth.');
    await s.click('Create region');
    await s.type('Region name', 'Pine Coast');
    await s.wait(.4);
    await s.say('It starts with one land biome of the project.');
    await s.click(app => app.getByRole('button', {name: /First land biome/i}).last());
    await s.wait(.5);
    await s.click(app => app.getByRole('option', {name: 'tundra/taiga', exact: true}));
    await s.click('Polar');
    await s.wait(.4);
    await s.click('Add region');
    await settle(s, .8);
    await s.say('The region is in the list, with its own page of settings.');
    await s.wait(1);
    await s.click('dimensions/amber-hills.json');
    await settle(s, .8);
    await s.say('Raise its number and it takes a larger share of the world.');
    await s.type(input('regions 4 weight'), '3', {enter: true});
    await settle(s, 1.4);
  },
  'world/geo-biome': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await s.click('Geography');
    await s.click('regions/starter.json');
    await settle(s, 1);
    await s.roll();
    await s.say('Create biome builds a biome for this region.');
    await s.click('Create biome');
    await settle(s, .6);
    await s.say('Pick a start. The land on the right follows.');
    await s.click('Badlands');
    await settle(s, 1);
    await s.type('Biome name', 'Amber Mesa');
    await s.say('In region shows it beside its neighbors.');
    await s.click('In region');
    await settle(s, 1.2);
    await s.cut(async () => { await shot(s, 'geo-new-biome'); });
    await s.click(app => app.getByRole('button', {name: 'Create biome', exact: true}).last());
    await settle(s, 1.2);
    await s.say('The biome and its files are now part of the project.');
    await s.wait(1.4);
  },
  'world/geo-terrain-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    const sample = {x: 528, y: 170, width: 368, height: 420};
    await s.click('Geography');
    await s.click('biomes/starter.json');
    await settle(s, 1.5);
    await shot(s, 'offset-start', sample);
    for (const [name, low, high] of [['offset-max', 3, 90], ['offset-min', 28, 32]]) {
      await set(s, 'Terrain 1 min', low);
      await set(s, 'Terrain 1 max', high);
      await settle(s, 1.5);
      await shot(s, name, sample);
    }
  },

  // 60 Hydrology
  'world/water-screen': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Hydrology');
    await s.click('Channels');
    await s.click('river');
    await settle(s);
    await s.still('world/water-screen', [
      [{x: 276, y: 76, width: 206, height: 200}, '', 'inside'], ['Water templates', '', 'above'], ['Rivers map', '', 'right'], [{x: 504, y: 124, width: 404, height: 32}, '', 'right'],
      [{x: 504, y: 190, width: 180, height: 32}, '', 'right'], [{x: 948, y: 46, width: 306, height: 62}, '', 'left'], [{x: 948, y: 112, width: 322, height: 580}, '', 'left'],
      [{x: 504, y: 634, width: 420, height: 60}, '', 'right'],
    ]);
  },
  'world/water-channel-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Hydrology');
    await s.click('Channels');
    await s.click('river');
    await settle(s);
    const crop = {x: 540, y: 222, width: 346, height: 326}, inside = {x: 600, y: 300, width: 220, height: 180};
    await s.wheel(inside, -180);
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
    await view(s, 'Hydrology');
    await s.click('Ponds');
    await settle(s);
    const crop = {x: 540, y: 190, width: 346, height: 326};
    // Half of the pond, so that its floor shows.
    const half = async () => {
      const rows = (await s.look()).split('\n'), slider = rows.find(l => /X range/.test(l)).match(/@(\d+),(\d+) (\d+)x/).map(Number);
      const right = rows.filter(l => new RegExp('"\\d+"\\s+@\\d+,' + '(' + (slider[2] - 2) + '|' + (slider[2] + 2) + '|' + (slider[2] + 3) + '|' + (slider[2] + 4) + ')').test(l)).map(l => l.match(/@(\d+),(\d+) (\d+)x(\d+)/).map(Number)).sort((a, b) => b[1] - a[1])[0];
      await s.drag({x: right[1], y: right[2], width: right[3], height: right[4]}, -(slider[3] - 40) / 2, 0, {seconds: .4});
      await settle(s);
    };
    const show = async name => { await s.click('Surface').catch(() => {}); await half(); await shot(s, name, crop); };
    await show('pond-start');
    const rows = [
      ['pond-small', async () => { await set(s, 'Seeded radius min', 4); await set(s, 'Seeded radius max', 10); }, async () => { await set(s, 'Seeded radius max', 24); await set(s, 'Seeded radius min', 6); }],
      ['pond-deep', async () => { await set(s, 'Seeded depth max', 20); await set(s, 'Seeded depth min', 16); await set(s, 'maxDepth', 20); }, async () => { await set(s, 'Seeded depth min', 3); await set(s, 'Seeded depth max', 8); await set(s, 'maxDepth', 8); }],
    ];
    for (const [name, change, undo] of rows) {
      await change();
      await settle(s, .8);
      await show(name);
      await undo();
    }
  },
  'world/water-land-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, '3D world');
    await region(s, 1, -1);
    const both = async name => {
      await view(s, '3D world');
      await s.wait(.6);
      await shot(s, name, land);
    };
    const tab = async (name, work) => { await s.click('Hydrology'); await s.quiet(); await s.click(name); await work(); };
    await tab('Climate', async () => {});
    await both('water-start');
    const rows = [
      ['water-density-low', 'Climate', () => set(s, 'density', .1), () => set(s, 'density', .5)],
      ['water-density-high', 'Climate', () => set(s, 'density', 1), () => set(s, 'density', .5)],
      ['water-lava', 'Policy', () => pick(s, 'Choose fluid', 'lava'), async () => {}],
    ];
    for (const [name, page, change, back] of rows) {
      await tab(page, change);
      await both(name);
      await tab(page, back);
    }
  },
  'world/water-zones': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Biomes');
    await go(s, 1100, 200, 6);
    await shot(s, 'zones-start', mapCrop);
    const rows = [
      ['zones-off', () => flip(s, 'Climate zones', false), () => flip(s, 'Climate zones', true)],
      ['zones-dry', () => set(s, 'Climate dryness', .75), () => set(s, 'Climate dryness', .5)],
    ];
    for (const [name, change, undo] of rows) {
      await s.click('Hydrology');
      await s.quiet();
      await s.click('Climate');
      await change();
      await view(s, 'Biomes');
      await shot(s, name, mapCrop);
      await s.click('Hydrology');
      await undo();
    }
  },
  'world/water-template': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Hydrology');
    await s.click('Channels');
    await s.click('stream');
    await settle(s);
    await s.wheel({x: 600, y: 300, width: 220, height: 180}, -180);
    await settle(s);
    await shot(s, 'template-start', {x: 540, y: 222, width: 346, height: 326});
    await s.roll();
    await s.say('Hydrology holds every water setting. This is a cut through a stream.');
    await s.wait(.6);
    await s.say('Water templates change a group of settings in one go.');
    await s.click('Water templates');
    await s.wait(.8);
    await s.say('Mountain stream is for narrow streams with many falls and stony banks.');
    await s.click(app => app.getByText('Mountain stream', {exact: true}).last());
    await settle(s, 1.2);
    await s.cut(async () => { await shot(s, 'template-mountain', {x: 540, y: 222, width: 346, height: 326}); });
    await s.say('The sand turns into cobblestone. The tab shows the values of the template.');
    await s.mark({x: 948, y: 112, width: 322, height: 580}, 'Values of the template');
    await s.wait(1.5);
    await s.say('Undo takes the whole template back.');
    await s.click('Undo');
    await settle(s, 1.4);
  },
  'world/water-seeded-ponds': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    const square = {x: 318, y: 78, width: 662, height: 560};
    await view(s, 'Rivers');
    await go(s, 1792, -256, 1);
    await shot(s, 'ponds-few', square);
    await view(s, 'Hydrology');
    await s.click('Ponds');
    await set(s, 'Seeded density', 24);
    await view(s, 'Rivers');
    await shot(s, 'ponds-many', square);
  },
  'world/water-channel': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Hydrology');
    await s.click('Channels');
    await s.click('stream');
    await settle(s);
    await s.roll();
    await s.say('Channels holds one tier per size: stream, river and major river.');
    await s.mark({x: 504, y: 190, width: 180, height: 32}, 'Three sizes');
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
    await view(s, 'Rivers');
    await go(s, 1792, 256, 1);
    await s.click('Edit hydrology');
    await s.click('Map');
    await settle(s, 1);
    const crop = {x: 536, y: 192, width: 352, height: 352};
    await s.roll();
    await s.say('A region or a biome can have its own water rules.');
    await s.click('wild/orchards');
    await settle(s, .6);
    await s.cut(async () => { await shot(s, 'policy-start', crop); });
    await s.say('Policy lists what this region does differently.');
    await s.wait(.6);
    await s.click('Policy templates');
    await s.wait(.6);
    await s.say('Wetlands brings more rain, more ponds and no dry zones.');
    await s.click(app => app.getByText('Wetlands', {exact: true}).last());
    await settle(s, 1.6);
    await s.say('An arrow marks a value that comes from the dimension.');
    await s.wait(1.4);
    await s.cut(async () => { await shot(s, 'water-policy'); await shot(s, 'policy-wetlands', crop); });
  },
  'world/water-find': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Rivers');
    await go(s, 1280, 256, 1);
    await s.roll();
    await s.say('Looking for falling water? Open Rivers and click Cascade in the list.');
    await s.click('Cascade');
    await settle(s, 1);
    await s.say('Everything else fades. The bright lines are steps in a river.');
    await s.mark({x: 366, y: 256, width: 88, height: 164}, 'Cascades');
    await s.wait(1);
    await s.say('View in 3D shows the same place as blocks.');
    await s.click('View in 3D');
    await settle(s, .6);
    await s.wheel(land, -620, {x: .449, y: .349});
    await s.drag(land, 60, 20, {button: 'right', seconds: 1.6});
    await s.wait(1.4);
  },
  'world/water-room-pairs': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Hydrology');
    await s.click('Cave pools');
    await settle(s);
    const crop = {x: 556, y: 182, width: 310, height: 336};
    await s.click('Choose Room biome');
    await s.wait(.4);
    await s.app.getByRole('combobox').last().fill('carving/moss/overgrowth');
    await s.wait(.6);
    await s.click(app => app.getByRole('option').filter({hasText: 'carving/moss/overgrowth'}).first());
    await settle(s, 1);
    await s.click('Surface');
    await settle(s, .6);
    await shot(s, 'room-start', crop);
    await set(s, 'Pool cut', 3);
    await settle(s, 1);
    await shot(s, 'room-cut', crop);
    await pick(s, 'Choose fluid', 'lava');
    await settle(s, 1);
    await shot(s, 'room-lava', crop);
  },
  'world/water-crevasse-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await view(s, 'Hydrology');
    await s.click('Crevasses');
    await settle(s);
    const crop = {x: 562, y: 212, width: 300, height: 310};
    await s.click('Add crevasses');
    await set(s, 'Crevasse chance', 1);
    await settle(s, 1);
    await shot(s, 'crevasse-start', crop);
    await set(s, 'Crevasse width max', 8);
    await set(s, 'Crevasse width min', 7);
    await settle(s, 1);
    await shot(s, 'crevasse-wide', crop);
  },

  // 62 Cave explorer
  'world/cave-region': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await dry(s);
    await view(s, 'Cave explorer');
    await region(s, 1, 1);
    await template(s, 'Flooded chambers', 'amber-chambers');
    await s.click('Assign cave');
    await s.click('dimensions/amber-hills.json');
    await s.click(app => app.getByRole('button', {name: 'Assign cave', exact: true}).last());
    await settle(s, .4);
    await s.click('Region caves');
    await settle(s, 1.5);
    await shot(s, 'cave-region-screen', null, [
      [{x: 280, y: 42, width: 200, height: 30}, '', 'right'], [{x: 280, y: 86, width: 492, height: 30}, '', 'inside'], [{x: 780, y: 84, width: 285, height: 30}, '', 'right'],
      [{x: 1237, y: 128, width: 31, height: 434}, '', 'left'], [await both(s, '3D', 'Section'), '', 'right'], ['All', '', 'below'], [{x: 282, y: 636, width: 180, height: 20}, '', 'right'], ['Cave templates', '', 'left'],
    ]);
    await s.roll();
    await s.say('Region caves turns the land inside out: rock is gone, caves are solid.');
    await s.drag({x: 480, y: 180, width: 600, height: 340}, 240, 10, {button: 'right', seconds: 2});
    await s.say('Mint is air and blue is water. Lava would be orange.');
    await s.wait(.6);
    await s.say('Pull the top number of Y down to look deeper.');
    await s.drag({x: 1240, y: 151, width: 26, height: 18}, 0, 318, {seconds: 2.6});
    await settle(s, 1.4);
    await s.cut(async () => { await shot(s, 'cave-region-cut', {x: 330, y: 120, width: 890, height: 450}); });
    await s.say('Section shows a flat cut instead.');
    await s.click('Section');
    await settle(s, .6);
    await s.cut(async () => { await shot(s, 'cave-section', {x: 330, y: 120, width: 890, height: 450}); });
    await s.wait(1);
    await s.say('All takes the cuts away.');
    await s.click('3D');
    await s.click('All');
    await settle(s, 1);
  },
  'world/cave-design': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Cave explorer');
    await s.click('Cave design');
    await settle(s, 1);
    await shot(s, 'cave-design-screen', null, [
      [{x: 276, y: 114, width: 206, height: 200}, '', 'inside'], ['Cave templates', '', 'above'], ['Assign cave', '', 'right'], [{x: 504, y: 162, width: 340, height: 32}, '', 'right'],
      [{x: 504, y: 196, width: 206, height: 32}, '', 'right'], ['Choose Cave biome', '', 'left'], [{x: 504, y: 608, width: 422, height: 32}, '', 'left'],
      [{x: 952, y: 85, width: 226, height: 32}, '', 'right'], [{x: 952, y: 120, width: 318, height: 570}, '', 'left'],
    ]);
    await s.roll();
    await s.say('Cave design shows one kind of cave, cut open.');
    const room = {x: 560, y: 300, width: 310, height: 240};
    await s.drag(room, 190, 10, {button: 'right', seconds: 1.8});
    await s.say('Across X and Across Z show a wall of the cut.');
    await s.click('Across X');
    await settle(s, 1);
    await s.say('The slider moves the cut through the rock.');
    await s.drag(app => app.getByRole('slider', {name: 'Cave slice'}), -96, 0, {x: .508, y: .5, seconds: 2.2});
    await settle(s, .8);
    await s.cut(async () => { await shot(s, 'cave-across', {x: 500, y: 160, width: 430, height: 490}); });
    await s.say('Geometry paints rock, openings, pillars and fluids in plain colors.');
    await s.click('Geometry');
    await settle(s, 1.2);
    await s.cut(async () => { await shot(s, 'cave-geometry', {x: 500, y: 160, width: 430, height: 490}); });
    await s.say('From above cuts level and shows the floor plan.');
    await s.click('From above');
    await settle(s, .6);
    await s.drag(app => app.getByRole('slider', {name: 'Cave slice'}), 96, 0, {x: .22, y: .5, seconds: 1.8});
    await settle(s, 1);
    await s.cut(async () => { await shot(s, 'cave-above', {x: 500, y: 160, width: 430, height: 490}); });
    await s.say('3D cutaway brings the block view back.');
    await s.click('Blocks');
    await s.click('3D cutaway');
    await settle(s, 1);
  },
  'world/cave-new': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await dry(s);
    await view(s, 'Cave explorer');
    await region(s, 1, 1);
    await s.roll();
    await s.say('This land has no caves yet.');
    await s.wait(.6);
    await s.say('Cave templates offers ready shapes.');
    await s.click('Cave templates');
    await s.wait(.8);
    await s.click(app => app.getByText('Pillar halls', {exact: true}).last());
    await s.say('Give the cave a key. That is its file name.');
    await s.type('Resource key', 'amber-halls');
    await s.click('Create cave');
    await settle(s, 1.2);
    await s.say('Assign cave says where it is used. Choose the whole dimension.');
    await s.click('Assign cave');
    await s.click('dimensions/amber-hills.json');
    await s.wait(.6);
    await s.say('ADD puts it beside the caves that are already there.');
    await s.click(app => app.getByRole('button', {name: 'Assign cave', exact: true}).last());
    await settle(s, .4);
    await s.say('Region caves shows the new halls under the land.');
    await s.click('Region caves');
    await settle(s, 1.4);
  },
  'world/cave-pairs': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Cave explorer');
    await s.click('Cave design');
    await settle(s, 1);
    await template(s, 'Pillar halls', 'amber/halls');
    const crop = {x: 540, y: 264, width: 350, height: 312}, wall = {x: 534, y: 236, width: 362, height: 348};
    const undo = () => s.press('ControlOrMeta+z');
    await shot(s, 'halls-start', crop);
    await values(s, crop, [
      ['halls-spacing', () => set(s, 'Pillars spacing', 12)],
      ['halls-thin', async () => { await set(s, 'Pillars thickness min', 2); await set(s, 'Pillars thickness max', 3); }, async () => { await undo(); await undo(); }],
      ['halls-no-pillars', () => s.click('Remove pillars')],
    ], undo);
    await s.click('Geometry');
    await s.click('Across X');
    await settle(s, 1);
    await shot(s, 'wall-start', wall);
    await values(s, wall, [
      ['wall-roughness', () => set(s, 'Cavern roughness', 1)], ['wall-terraces', () => set(s, 'Cavern terraces', 8)],
    ], undo);
    await s.click('Fluids');
    await flip(s, 'Allow fluid', true);
    await set(s, 'fluidLevel', -18);
    await settle(s, 1);
    await flip(s, 'Fluid requires floor', false);
    await settle(s, 1);
    await shot(s, 'cave-fluids', {x: 940, y: 80, width: 336, height: 400});
    await s.click('Blocks');
    await s.click('3D cutaway');
    await settle(s, 1);
    await shot(s, 'halls-water', crop);
    for (let i = 0; i < 3; i++) await undo();
    await s.click('Shape');
    await s.click('Add pillar form');
    await s.wait(1);
    await shot(s, 'cave-forms');
    await s.press('Escape');
    await s.click('Settings of form 1');
    await s.wait(.6);
    await shot(s, 'cave-form-settings', {x: 940, y: 40, width: 336, height: 660});
    await s.click('Limits');
    await s.wait(.4);
    await s.click('Limit depth').catch(() => {});
    await s.wait(.6);
    await shot(s, 'cave-limits', {x: 940, y: 80, width: 336, height: 480});
  },
  'world/cave-region-pairs': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await dry(s);
    await view(s, 'Cave explorer');
    await region(s, 1, 1);
    const crop = {x: 330, y: 120, width: 890, height: 450};
    const assign = async () => {
      await s.click('Assign cave');
      await s.click('dimensions/amber-hills.json');
      await s.click(app => app.getByRole('button', {name: 'Assign cave', exact: true}).last());
      await settle(s, .4);
    };
    const show = async name => { await s.click('Region caves'); await settle(s, 1.5); await shot(s, name, crop); await s.click('Cave design'); await settle(s, .3); };
    const undo = () => s.press('ControlOrMeta+z');
    await template(s, 'Pillar halls', 'amber-halls');
    await assign();
    await show('region-halls');
    for (const [name, field, value] of [['region-halls-size', 'Cavern size', 36], ['region-halls-height', 'Cavern height', 80], ['region-halls-coverage', 'Cavern coverage', .4]]) {
      await set(s, field, value);
      await show(name);
      await undo();
      await settle(s, .3);
    }
    for (let i = 0; i < 2; i++) await undo();
    await settle(s, .5);
    await template(s, 'Winding passages', 'amber-passages');
    await assign();
    await show('region-passages');
    for (const [name, field, value] of [['region-passages-gap', 'Spacing horizontal', 110]]) {
      await set(s, field, value);
      await show(name);
      await undo();
      await settle(s, .3);
    }
  },
};
