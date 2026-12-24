// The first pages of the section: what Studio is, the words, opening it and a tour of the screen.
const fs = require('node:fs'), {dirname, join} = require('node:path');

const first = name => app => app.getByRole('button', {name, exact: true}).first();
const last = name => app => app.getByRole('button', {name, exact: true}).last();

/** Clicks without the film's pointer, for what happens off camera. */
async function tap(s, ...targets) {
  for (const target of targets) await (await s.find(target)).click();
  await s.wait(.35);
  await s.quiet();
}

async function put(s, name, value) {
  const field = await s.find(name);
  await field.fill(String(value));
  await field.press('Enter');
  await s.wait(.35);
  await s.quiet();
}

/** Opens a view and one of the files in its list. */
async function view(s, name, search, file) {
  await tap(s, name);
  if (!search) return;
  await (await s.find('Search ' + name)).fill(search);
  await s.wait(.5);
  await tap(s, app => app.getByRole('button', {name: file, exact: true}).first());
  await s.wait(.6);
  await s.quiet();
}

/** Moves the map to a place. */
async function place(s, x, z, scale, seed) {
  await tap(s, 'Position');
  if (seed !== undefined) await (await s.find('World seed')).fill(String(seed));
  await (await s.find('Block X')).fill(String(x));
  await (await s.find('Block Z')).fill(String(z));
  await (await s.find('Blocks per pixel')).fill(String(scale));
  await tap(s, 'Go to position');
  await s.wait(1.4);
  await s.quiet();
  await s.wait(.5);
}

/** Turns and pulls a 3D picture off camera. */
async function camera(s, box, {turn = 0, tilt = 0, wheel = 0} = {}) {
  const v = await s.onFilm({x: box.x + box.width / 2, y: box.y + box.height / 2, width: 0, height: 0});
  const mouse = s.page.mouse;
  await mouse.move(v.x, v.y);
  if (turn || tilt) {
    await mouse.down({button: 'right'});
    await mouse.move(v.x + turn, v.y + tilt, {steps: 12});
    await mouse.up({button: 'right'});
  }
  if (wheel) await mouse.wheel(0, wheel);
  await s.wait(.9);
  await s.quiet();
}

/** A design with a name, open at one of its steps. */
async function design(s, template, step) {
  await s.open();
  await tap(s, 'Create dimension');
  await (await s.find('Dimension name')).fill('Amber Hills');
  await tap(s, 'Foundation', template);
  if (step) await tap(s, first(step));
  await s.wait(.5);
}

/** Presses a spot of the screen, for switches that lie under their own words. */
async function poke(s, x, y) {
  const at = await s.onFilm({x, y, width: 0, height: 0});
  await s.page.mouse.click(at.x, at.y);
  await s.wait(1);
  await s.quiet();
}

// Figures made of several pictures

/** A part of the screen, for a figure. */
async function piece(s, target) {
  await s.page.evaluate(() => { film.clear(); film.plain(true); });
  await s.wait(.35);
  const shot = await s.page.screenshot({clip: await s.onFilm(await s.area(target)), type: 'png'});
  await s.page.evaluate(() => film.plain(false));
  return 'data:image/png;base64,' + shot.toString('base64');
}

const font = weight => `@font-face { font-family: Inter; font-weight: ${weight}; src: url(data:font/ttf;base64,${fs.readFileSync(join(__dirname, '..', `Inter-${weight}.ttf`)).toString('base64')}); }`;
const looks = () => `${font(400)}${font(600)}
* { box-sizing: border-box; margin: 0; }
body { background: #17181b; color: #f2f3f5; font: 400 19px/1.35 Inter; padding: 28px; }
b { font-weight: 600; font-size: 22px; display: block; }
p { color: #a4a8b0; }
img { display: block; width: 100%; border-radius: 6px; object-fit: cover; }
.row { display: flex; gap: 28px; align-items: flex-start; }
.row > div { flex: 1; min-width: 0; }
.row img { margin-bottom: 12px; }
.next { flex: 0 0 26px !important; align-self: center; color: #f4b63f; }
i { display: inline-grid; place-items: center; width: 30px; height: 30px; margin-right: 10px; border-radius: 50%; background: #f4b63f; color: #17181b; font: 600 17px Inter; }
svg text { font: 600 19px Inter; fill: #fff; paint-order: stroke; stroke: #17181b; stroke-width: 5px; stroke-linejoin: round; }`;
const arrow = '<svg width="26" height="40" viewBox="0 0 26 40"><path d="M5 6l15 14L5 34" fill="none" stroke="#f4b63f" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/></svg>';

/** Puts pieces together and keeps the result as one picture. */
async function figure(s, name, html, {width = 1280, scale} = {}) {
  const page = await s.page.context().newPage();
  await page.setViewportSize({width, height: 200});
  await page.setContent(`<style>${looks()}</style>${html}`);
  await page.evaluate(() => Promise.all([document.fonts.ready, ...[...document.images].map(i => i.decode())]));
  const shot = await page.screenshot({type: 'png', fullPage: true});
  const file = join(s.out, name + '.webp');
  fs.mkdirSync(dirname(file), {recursive: true});
  await require('sharp')(shot).webp({quality: 88, effort: 6}).toFile(file);
  s.stills.push({name, labels: []});
  await page.close();
}

const card = (image, title, words = '') => `<div><img src="${image}"><b>${title}</b>${words && `<p>${words}</p>`}</div>`;
/** The screen with frames, where each number has a place of its own. */
async function labelled(s, name, marks) {
  const image = await piece(s, {x: 0, y: 0, width: 1280, height: 728});
  await figure(s, name, `<style>body { padding: 0 } i { position: absolute; margin: 0; transform: translate(-50%, -50%); border-radius: 5px }</style>
    <div style="position:relative;width:1280px;height:728px"><img src="${image}" style="border-radius:0">${marks.map(([box, x, y], i) =>
    `<div style="position:absolute;left:${box.x + 2}px;top:${box.y + 2}px;width:${box.width - 4}px;height:${box.height - 4}px;border:3px solid #f4b63f;border-radius:6px"></div><i style="left:${x}px;top:${y}px">${i + 1}</i>`).join('')}</div>`);
}

/** Small bars, enlarged, with a number under each part. A part is where it begins and ends. */
async function strips(s, name, rows, width = 1280) {
  let html = '', count = 0;
  for (const [box, ...parts] of rows) {
    await s.zoom({...box, y: box.y > 300 ? 690 : 0, height: 38}, 2.2);
    const image = await piece(s, box);
    await s.whole();
    const grow = (width - 56) / box.width;
    const numbers = parts.map(([from, to]) => {
      const left = (from - box.x) * grow, wide = (to - from) * grow;
      return `<div style="position:absolute;left:${left}px;width:${wide}px;top:8px;border-top:3px solid #f4b63f;text-align:center;padding-top:8px"><i style="margin:0">${++count}</i></div>`;
    }).join('');
    html += `<div style="position:relative;margin-bottom:18px"><img src="${image}" style="border-radius:4px"><div style="position:relative;height:56px">${numbers}</div></div>`;
  }
  await figure(s, name, html, {width});
}
/** The same place twice. */
const pair = (s, name, ...cards) => figure(s, name, `<div class="row">${cards.map(([image, title, words]) => card(image, title, words)).join('')}</div>`);

const land = {x: 809, y: 117, width: 419, height: 369};
const world = {x: 330, y: 96, width: 890, height: 484};
const map = {x: 323, y: 76, width: 580, height: 580};

/** The 3D world at a region, once that region is on screen. */
async function region(s, x, z) {
  await put(s, 'Region X', x);
  await put(s, 'Region Z', z);
  await s.find(app => app.getByText(new RegExp(`^r\\.${x}\\.${z} `)).first(), {limit: 60});
  await s.wait(.8);
  await s.quiet();
}

module.exports = {
  // The start page of the section

  'learn/intro': async s => {
    const whole = {x: 340, y: 130, width: 600, height: 420};
    await design(s, 'Continental', 'Geography');
    await (await s.find('World seed')).fill('28');
    await tap(s, first('Vegetation'), 'Regional vegetation and objects', first('Water'), 'Rivers, ponds and lakes', '3D');
    // A wider preview: the line between the settings and the picture moves to the left.
    const from = await s.onFilm({x: 757, y: 400, width: 0, height: 0});
    await s.page.mouse.move(from.x, from.y);
    await s.page.mouse.down();
    await s.page.mouse.move(from.x - 260, from.y, {steps: 10});
    await s.page.mouse.up();
    await s.wait(1.5);
    await s.quiet();
    await s.roll();
    await s.say('This land is dry and bare.');
    await s.wait(.4);
    await s.say('One switch brings rivers, ponds and lakes.');
    await s.click('Rivers, ponds and lakes', {after: .1});
    await s.cut(() => s.quiet());
    await s.wait(1);
    await s.say('Another one lets the forest grow.');
    await s.click(first('Vegetation'));
    await s.click('Regional vegetation and objects', {after: .1});
    await s.cut(() => s.quiet());
    await s.wait(1.2);
    await s.cut(async () => {
      await tap(s, first('Review'), 'Create project');
      await s.find('Search everywhere', {limit: 60});
      await s.quiet();
      await tap(s, '3D world', 'Toggle sidebar');
      await s.wait(1);
      await camera(s, whole, {wheel: -130});
      await s.move(whole);
    });
    await s.say('3D world shows the whole design.');
    await s.drag(whole, 195, 0, {button: 'right', seconds: 4.5});
    await s.wait(.4);
  },

  // 00-overview

  'learn/worlds': async s => {
    await s.open();
    const found = [];
    for (const [name, wheel] of [['Standard Overworld', 10], ['Archipelago', 50], ['Skylands', 90], ['Underworld', 10]]) {
      await tap(s, app => app.getByRole('button', {name: new RegExp('^' + name)}).first());
      const cut = await s.area('X range');
      const box = {x: 572, y: cut.y - 328, width: 652, height: 322};
      await camera(s, box, {wheel: 1}); // The first touch turns the picture into a 3D view.
      await s.wait(1);
      await s.quiet();
      await camera(s, box, {wheel});
      found.push([await piece(s, box), name]);
    }
    const row = pictures => `<div class="row" style="margin-bottom:24px">${pictures.map(([image, title]) => card(image, title)).join('')}</div>`;
    await figure(s, 'learn/worlds', row(found.slice(0, 2)) + row(found.slice(2)));
  },
  'learn/together': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await place(s, 1280, 256, 2);
    const studio = await piece(s, {x: 0, y: 0, width: 1280, height: 728});
    await tap(s, 'Pack');
    const pack = await piece(s, {x: 0, y: 78, width: 270, height: 616});
    await tap(s, 'Views', '3D world');
    await region(s, 2, 0);
    await camera(s, world, {wheel: -200});
    const server = await piece(s, {x: 440, y: 100, width: 690, height: 468});
    await figure(s, 'learn/together', `<div class="row" style="align-items:center">
      <div style="flex:2.2"><img src="${studio}"><b>Iris Studio</b><p>You design the dimension</p></div><div class="next">${arrow}</div>
      <div style="flex:.8"><img src="${pack}" style="height:300px;object-position:top"><b>Pack</b><p>The files of the design</p></div><div class="next">${arrow}</div>
      <div style="flex:1.7"><img src="${server}"><b>Iris on your server</b><p>Builds the world from the pack</p></div></div>`);
  },
  'learn/idea': async s => {
    await design(s, 'Blank', 'Geography');
    await tap(s, '3D');
    await s.roll();
    await s.say('A blank dimension is one flat field.');
    await s.wait(1);
    await s.say('High offset sets how high the land may rise.');
    await s.type('High offset', '200');
    await s.cut(() => s.quiet());
    await s.say('One number, and the field is full of mountains.');
    await s.wait(1.6);
    await s.say('Materials decides which blocks the ground is made of.');
    await s.click(first('Materials'));
    await s.wait(.6);
    await s.click(app => app.getByRole('button', {name: /^Starter surface/}).first());
    await s.say('Search for a block and take it. Here it is snow.');
    await s.type('Find a block', 'snow_block');
    await s.click(first('snow_block'));
    await s.click('Use block');
    await s.click('3D');
    await s.cut(() => s.quiet());
    await s.say('One other block, and the mountains are white.');
    await s.wait(2);
  },

  // 01-concepts

  'learn/nest': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await tap(s, 'Regions');
    await place(s, 1280, 256, 2);
    const dimension = await piece(s, map);
    await tap(s, app => app.getByRole('button', {name: /^Golden orchards/}).first());
    await s.wait(.6);
    const region = await piece(s, map);
    await tap(s, 'Biomes');
    await s.wait(.6);
    const biomes = await piece(s, map);
    await tap(s, app => app.getByRole('button', {name: /^Golden Poplar Grove/}).first());
    await s.wait(.6);
    const biome = await piece(s, map);
    await view(s, 'Noise', 'highplains', 'generators/highplains.json');
    const shape = await piece(s, {x: 494, y: 152, width: 442, height: 358});
    await view(s, 'Palettes', 'golden-poplar', 'biomes/temperate/golden-poplar-grove.json');
    const layers = await piece(s, {x: 536, y: 118, width: 356, height: 288});
    await view(s, 'Palettes', 'meadows', 'biomes/temperate/meadows.json');
    await s.still('learn/layers', [
      [{x: 498, y: 112, width: 436, height: 336}, 'The ground', 'inside'], [{x: 498, y: 528, width: 436, height: 166}, 'Layers', 'end'], [{x: 956, y: 256, width: 312, height: 148}, 'Palette', 'end'],
    ], {crop: {x: 490, y: 40, width: 786, height: 658}, pad: 0});
    await view(s, 'Objects', 'young-yellow', 'objects/trees/poplar/young-yellow.iob');
    const tree = await piece(s, {x: 554, y: 164, width: 350, height: 280});
    await figure(s, 'learn/nest', `<style>.next { align-self: flex-start; margin-top: 150px } .made img { aspect-ratio: 5/4 }</style><div class="row">
      ${card(dimension, 'Dimension', 'The whole world. Each color is a region')}<div class="next">${arrow}</div>
      ${card(region, 'Region', 'One of its areas: Golden orchards')}<div class="next">${arrow}</div>
      ${card(biome, 'Biome', 'One landscape inside the region: Golden Poplar Grove')}</div>
      <p style="margin:26px 0 14px;padding-top:22px;border-top:2px solid #34373d;color:#f2f3f5">What the Golden Poplar Grove is made of</p>
      <div class="row made">${card(shape, 'Generator', 'The shape of the ground')}${card(layers, 'Layers', 'The blocks of the ground')}${card(tree, 'Objects', 'Trees, rocks and camps')}</div>`);
    await pair(s, 'learn/region-biome', [dimension, 'Regions view', 'Five regions'], [biomes, 'Biomes view', 'The same place: the biomes inside those regions']);
  },
  'learn/seed': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await place(s, 1280, 256, 3);
    const one = await piece(s, map);
    await place(s, 1280, 256, 3, 42);
    await pair(s, 'learn/seed', [one, 'Seed 1337'], [await piece(s, map), 'Seed 42']);
  },
  'learn/files': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await tap(s, 'Hide legend');
    // Studio draws 448 samples over 1.35 times the width of the map, which is 1010 pixels here.
    await place(s, 256, 256, 3 * 512 / 614 * 1010 * 1.35 / 448);
    const ground = await piece(s, {x: 468, y: 63, width: 614, height: 614}), side = 614, region = 614 / 3, lines = [];
    for (let i = 0; i <= 3; i++) lines.push(`<path d="M${i * region} 0V${side}M0 ${i * region}H${side}" stroke="#fff" stroke-width="3"/>`);
    for (let i = 1; i < 32; i++) lines.push(`<path d="M${region + i * region / 32} ${region}v${region}M${region} ${region + i * region / 32}h${region}" stroke="#fff" stroke-opacity=".55" stroke-width=".7"/>`);
    for (let z = -1; z < 2; z++) for (let x = -1; x < 2; x++) lines.push(`<text x="${(x + 1) * region + 12}" y="${(z + 1) * region + 28}">r.${x}.${z}</text>`);
    await figure(s, 'learn/files', `<div style="position:relative;width:100%"><img src="${ground}" style="border-radius:0"><svg viewBox="0 0 614 614" style="position:absolute;inset:0;width:100%">${lines.join('')}</svg></div>`, {width: 760});
  },
  'learn/noise': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    const field = {x: 494, y: 152, width: 442, height: 358};
    await view(s, 'Noise', 'terrain', 'generators/terrain.json');
    await tap(s, 'Grayscale', '2D');
    const flat = await piece(s, field);
    await tap(s, '3D');
    await s.wait(1);
    await pair(s, 'learn/noise', [flat, 'Noise from above', 'Bright spots are high, dark spots are low'], [await piece(s, field), 'The same noise as land']);
  },
  'learn/plants': async s => {
    await design(s, 'Standard Overworld', 'Vegetation');
    await camera(s, land, {wheel: -260});
    const planted = await piece(s, land);
    await poke(s, 322, 114);
    await s.wait(1);
    await s.quiet();
    await pair(s, 'learn/plants', [await piece(s, land), 'Without plants and objects'], [planted, 'With plants and objects']);
    await tap(s, first('World settings'));
    await s.wait(.6);
    await s.still('learn/height', [], {crop: {x: 768, y: 82, width: 494, height: 292}, pad: 0});
  },
  'learn/inside': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await tap(s, '3D world');
    await region(s, 2, 0);
    const v = await s.onFilm(await s.area('Z range'));
    await s.page.mouse.move(v.x + v.width / 2, v.y + 4);
    await s.page.mouse.down();
    await s.page.mouse.move(v.x + v.width / 2, v.y + v.height / 2, {steps: 8});
    await s.page.mouse.up();
    await camera(s, world, {wheel: -90});
    await s.still('learn/inside', [], {crop: {x: 500, y: 86, width: 720, height: 462}, pad: 0});
  },
  'learn/build': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await view(s, 'Jigsaw replay', 'hamlet/plains', 'structures/generated/hamlet/plains.json');
    await s.still('learn/hamlet', [], {crop: {x: 492, y: 120, width: 444, height: 394}, pad: 0});
    await view(s, 'Entities and loot', 'buildings', 'spawners/buildings/livestock.json');
    await s.still('learn/spawner', [], {crop: {x: 498, y: 302, width: 438, height: 328}, pad: 0});
    await tap(s, 'Pack');
    await (await s.find('Search pack')).fill('temperate/golden-poplar-grove');
    await s.wait(.6);
    await tap(s, app => app.getByRole('button', {name: /golden-poplar-grove\.json$/}).first());
    await tap(s, 'Preview');
    await s.wait(1.5);
    await s.quiet();
    await camera(s, {x: 345, y: 136, width: 860, height: 510}, {wheel: -70});
    await s.still('learn/biome', [], {crop: {x: 345, y: 152, width: 860, height: 494}, pad: 0});
  },

  // 02-open-studio

  'learn/version': async s => {
    await s.open();
    await s.still('learn/version', [], {crop: {x: 0, y: 698, width: 420, height: 30}, pad: 0});
  },
  'learn/private': async s => {
    await s.page.addInitScript(() => { IDBFactory.prototype.open = () => { throw new DOMException('The user denied permission to access the database.', 'SecurityError'); }; });
    await s.create('Rolling hills', 'Amber Hills');
    await s.wait(1.5);
    await s.still('learn/private', [[app => app.getByText(/^Draft save failed/).first(), 'Message'], ['Unsaved', 'Unsaved']], {crop: {x: 700, y: 600, width: 580, height: 128}, pad: 0});
  },
  'learn/move': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await place(s, 1280, 256, 2);
    await s.roll();
    await s.say('On the first computer: open Export at the bottom right.');
    await s.click('Export dimension');
    await s.say('Save ZIP puts the whole project into one file.');
    await s.mark('Save ZIP', 'Download');
    const [saved] = await Promise.all([s.page.waitForEvent('download'), s.click('Save ZIP')]);
    const zip = join(s.temp, 'amber-hills.zip');
    await saved.saveAs(zip);
    await s.say('Copy amber-hills.zip to the other computer, for example with a USB stick.');
    await s.wait(1);
    await s.cut(async () => {
      await s.frame.evaluate(async () => { for (const {name} of await indexedDB.databases()) indexedDB.deleteDatabase(name); });
      await s.open();
    });
    await s.say('On the other computer: open Studio and click Open ZIP.');
    await s.choose('Open ZIP', zip);
    await s.cut(async () => { await s.find('Search everywhere', {limit: 60}); await s.quiet(); });
    await s.say('The project opens with everything in it.');
    await s.wait(1.5);
  },

  // 03-screen-tour

  'learn/start': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await tap(s, 'Projects');
    await s.wait(1);
    await s.still('learn/start', [
      [{x: 10, y: 54, width: 212, height: 142}, 'Project'],
      [{x: 10, y: 207, width: 212, height: 82}, 'Library'],
      [{x: 10, y: 300, width: 212, height: 70}, 'Recent projects'],
      [{x: 240, y: 54, width: 268, height: 640}, 'Templates'],
      [{x: 526, y: 54, width: 742, height: 640}, 'Preview', 'end'],
      ['Theme', 'Theme'],
    ]);
    await s.still('learn/start-preview', [
      ['Use Standard Overworld', 'Use template', 'right'], [{x: 534, y: 112, width: 720, height: 60}, 'Pictures'], ['X range', 'Cut'],
      [{x: 1158, y: 520, width: 104, height: 28}, 'Tools', 'above'], [{x: 530, y: 628, width: 600, height: 60}, 'Places'],
    ], {crop: {x: 526, y: 44, width: 742, height: 656}, pad: 0});
  },
  'learn/design': async s => {
    await design(s, 'Standard Overworld', 'Geography');
    const back = await s.area('Back');
    await s.still('learn/design', [
      [{x: 10, y: 78, width: 212, height: 408}, 'Steps'],
      [{x: 250, y: back.y - 127, width: 360, height: 119}, 'Fields'],
      [{x: 250, y: back.y, width: 172, height: 28}, 'Buttons'],
      [{x: 775, y: 82, width: 170, height: 28}, 'Looks'],
      [{x: 820, y: 117, width: 397, height: 397}, 'Preview'],
      ['Cancel', 'Cancel'],
    ]);
  },
  'learn/work': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await place(s, 1280, 256, 2);
    await labelled(s, 'learn/workspace', [
      [{x: 0, y: 0, width: 1280, height: 38}, 760, 19], [{x: 0, y: 40, width: 270, height: 660}, 250, 660], [{x: 272, y: 40, width: 682, height: 660}, 934, 60],
      [{x: 956, y: 40, width: 322, height: 660}, 1180, 340], [{x: 0, y: 702, width: 1280, height: 26}, 640, 714],
    ]);
    await s.still('learn/views', [], {crop: {x: 0, y: 38, width: 270, height: 664}, pad: 0});
    await s.still('learn/map-tools', [], {crop: {x: 270, y: 640, width: 330, height: 62}, pad: 0});
    await s.move({x: 600, y: 300, width: 4, height: 4});
    await s.wait(.5);
    const words = await s.frame.evaluate(() => {
      const found = [], walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), range = document.createRange();
      while (walk.nextNode()) {
        range.selectNodeContents(walk.currentNode);
        const box = range.getBoundingClientRect();
        if (box.width && box.y > 703) found.push([walk.currentNode.data, box.x - 2, box.right + 2]);
      }
      return found;
    });
    const bar = words.slice(words.findIndex(w => w[0].startsWith('amber-hills'))).map(w => w.slice(1));
    await strips(s, 'learn/status-bar', [
      [{x: 0, y: 702, width: 560, height: 26}, bar[0], bar[1]],
      [{x: 720, y: 702, width: 560, height: 26}, bar[2], bar[3], [1204, 1232], [1242, 1270]],
    ]);
    await tap(s, 'Search everywhere');
    await s.app.getByPlaceholder('Search files, settings and actions').fill('meadow');
    await s.wait(1);
    await s.still('learn/panel');
    await s.press('Escape');
    await tap(s, 'Export dimension');
    await Promise.all([s.page.waitForEvent('download'), s.find('Save ZIP').then(b => b.click())]);
    await s.wait(.8);
    await s.still('learn/message', [], {crop: {x: 700, y: 630, width: 580, height: 98}, pad: 0});
    // A list that names a deleted file brings the sign for issues.
    await tap(s, 'Pack');
    await (await s.find('Search pack')).fill('global-clutter');
    await s.wait(.6);
    await tap(s, 'loot/global-clutter.json', 'Manage resource', 'Delete', 'Delete resource', 'Views', 'Biomes');
    await s.find('Project issues');
    await strips(s, 'learn/top-bar', [
      [{x: 0, y: 0, width: 470, height: 36}, [8, 36], [40, 68], [76, 160], [168, 374], [392, 420], [424, 452]],
      [{x: 810, y: 0, width: 470, height: 36}, [1086, 1114], [1118, 1146], [1165, 1225], [1244, 1272]],
    ]);
  },
  'learn/files-tab': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await tap(s, 'Pack');
    await tap(s, 'dimensions/amber-hills.json').catch(() => {});
    await s.wait(1);
    await labelled(s, 'learn/editor', [
      [{x: 6, y: 80, width: 260, height: 32}, 164, 96], [{x: 2, y: 116, width: 266, height: 584}, 134, 600], [{x: 812, y: 42, width: 382, height: 30}, 800, 57],
      [{x: 274, y: 76, width: 712, height: 624}, 740, 390], [{x: 990, y: 78, width: 288, height: 352}, 1134, 370],
    ]);
  },
  'learn/light': {look: 'light', play: async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await place(s, 1280, 256, 2);
    await tap(s, 'Theme');
    await tap(s, 'Light');
    await s.wait(.6);
    const light = await piece(s, {x: 0, y: 0, width: 700, height: 440});
    await tap(s, 'Theme');
    await tap(s, 'Dark');
    await s.wait(.6);
    await pair(s, 'learn/light', [await piece(s, {x: 0, y: 0, width: 700, height: 440}), 'Dark'], [light, 'Light']);
  }},
  'learn/phone': async s => {
    const phone = {x: 0, y: 0, width: 390, height: 728}, shots = [];
    const narrow = width => s.page.evaluate(w => { document.getElementById('app').style.width = w; }, width);
    await s.create('Standard Overworld', 'Amber Hills');
    await place(s, 1280, 256, 2);
    await narrow('390px');
    await s.wait(1);
    await s.quiet();
    const work = await piece(s, phone);
    await tap(s, 'Toggle sidebar');
    const menu = await piece(s, phone);
    await tap(s, 'Projects');
    await s.wait(1);
    const start = await piece(s, phone);
    await tap(s, 'Create dimension');
    await (await s.find('Dimension name')).fill('Amber Hills');
    await s.page.mouse.move(2, 2);
    await s.wait(1);
    const steps = await piece(s, phone);
    const items = [[start, 'Start page'], [steps, 'Design steps'], [work, 'Workspace'], [menu, 'Sidebar open']];
    await figure(s, 'learn/phone', `<div class="row" style="gap:22px">${items.map(([image, title], i) => `<div><img src="${image}" style="border:2px solid #34373d;border-radius:14px"><b><i>${i + 1}</i>${title}</b></div>`).join('')}</div>`);
  },
  'learn/tour': async s => {
    await s.create('Standard Overworld', 'Amber Hills');
    await place(s, 1280, 256, 2);
    await s.roll();
    await s.say('The workspace has a sidebar, a work area and two bars.');
    await s.mark({x: 0, y: 40, width: 270, height: 660}, 'Sidebar');
    await s.wait(.8);
    await s.say('Views lists ways to look at your dimension. This map shows its biomes.');
    await s.mark({x: 274, y: 42, width: 680, height: 656}, 'Work area', {side: 'inside'});
    await s.wait(1);
    await s.say('Click another view and the work area changes.');
    await s.click('3D world', {after: .1});
    await s.cut(() => s.quiet());
    await s.drag({x: 480, y: 160, width: 600, height: 400}, 160, 10, {button: 'right', seconds: 1.6});
    await s.wait(.6);
    await s.say('Pack lists the files behind the dimension.');
    await s.click('Pack');
    await s.cut(() => s.quiet());
    await s.say('A file opens with its settings. Here you change values.');
    await s.mark({x: 274, y: 76, width: 712, height: 624}, 'Settings', {side: 'within'});
    await s.wait(1.2);
    await s.clear();
    await s.zoom({x: 960, y: 0, width: 320, height: 182}, 2.2);
    await s.say('The top bar has search, undo and redo.');
    await s.mark('Search everywhere', 'Search', {side: 'below'});
    await s.wait(1);
    await s.clear();
    await s.mark({x: 1165, y: 4, width: 60, height: 30}, 'Undo and redo', {side: 'below'});
    await s.wait(1);
    await s.clear();
    await s.zoom({x: 960, y: 546, width: 320, height: 182}, 2.2);
    await s.say('The bottom bar shows that your draft is saved.');
    await s.mark('Draft saved', 'Saved', {side: 'above'});
    await s.wait(1);
    await s.say('The arrow beside it exports the pack.');
    await s.mark('Export dimension', 'Export', {side: 'above'});
    await s.wait(1);
    await s.clear();
    await s.whole();
    await s.say('Projects brings you back to the start page.');
    await s.click('Projects');
    await s.quiet();
    await s.mark({x: 10, y: 300, width: 212, height: 70}, 'Your project', {side: 'below'});
    await s.wait(1.4);
  },
};
