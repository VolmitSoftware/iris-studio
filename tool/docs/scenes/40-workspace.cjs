// The workspace pages: the tree, settings, blocks, search, history, projects and export.
const kit = require('../kit.cjs');
const {row, list, view, around} = kit;
const form = {x: 268, y: 80, width: 720, height: 420}; // the settings of an entry
const lower = {x: 268, y: 330, width: 720, height: 370}; // the lower half of them
const side = {x: 990, y: 380, width: 288, height: 320}; // the details of a setting, below its preview
const tree = {x: 0, y: 36, width: 266, height: 664};
const panel = {x: 300, y: 110, width: 682, height: 400}; // where small dialogs open
const canopy = {x: 340, y: 600, width: 12, height: 12}; // a place in the cherry forest on the first map
const nameField = app => app.getByLabel('Name', {exact: true}).last();
const blockField = app => app.getByText('Find a block', {exact: true}).locator('xpath=following::input[1]');
const versionField = app => app.getByPlaceholder('Before changing the coast');
const number = name => app => app.getByRole('textbox', {name, exact: true});

/** Off camera: clicks without a pointer that travels. */
const tap = async (s, target, options) => {
  if (target.width) await s.cut(() => s.click(target, options));
  else await (await s.find(target)).click(options);
  await s.wait(.3);
};
const fill = async (s, target, text) => {
  await tap(s, target);
  await s.page.keyboard.press('ControlOrMeta+A');
  await s.page.keyboard.type(text);
  await s.wait(.4);
};
/** The pointer waits on an empty spot of the toolbar, where no help text opens. */
const park = async s => { s.at = [640, 40]; await s.move({x: 700, y: 14, width: 4, height: 4}); await s.wait(.3); };
const escape = async s => { await s.page.keyboard.press('Escape'); await s.wait(.4); };
/** Off camera: opens something of the tree on one of its tabs. */
const open = (s, kind, name, tab = 'Settings') => s.cut(async () => { await kit.open(s, kind, name, undefined, tab); await park(s); });
const dimension = s => open(s, 'Dimension');
const meadows = (s, tab) => open(s, 'Biomes', 'Meadows', tab);
/** Off camera: opens a page of the tree. */
const page = (s, name) => s.cut(async () => { await view(s, name); await park(s); });
/** Off camera: takes a biome out of the pack that a region needs. */
const lose = async s => {
  await meadows(s);
  await tap(s, 'More'); await tap(s, 'Delete');
  await tap(s, app => app.getByRole('button', {name: 'Delete', exact: true}).last());
  await s.quiet();
};
/** Off camera: a block that Minecraft does not have, which gives a warning. */
const wrongBlock = async s => {
  await open(s, 'Biomes', 'Rolling hills');
  for (const step of ['layers', '#1', 'palette', 'minecraft:grass_block', 'Edit block']) await tap(s, step);
  await s.quiet();
  await fill(s, blockField, 'minecraft:marble');
  await tap(s, 'Select minecraft:marble');
  await tap(s, 'Use block');
  await s.quiet();
};
const hills = async s => {
  await s.create('Rolling hills', 'Amber Hills');
  await s.find(app => app.getByText(/^\d+ in view$/), {limit: 60}); // the map is drawn
};
/** Lets a number stand in the middle of a large box or above its right end, where nothing is written. */
const middle = s => s.page.evaluate(() => {
  const mark = film.mark;
  if (mark.middle) return;
  film.mark = order => {
    const own = ['middle', 'end'].includes(order.side);
    mark({...order, side: own ? 'above' : order.side});
    if (!own) return;
    const tag = document.getElementById('marks').lastElementChild, {x, y, width, height} = order.box;
    tag.style.left = x + (width - tag.offsetWidth) / (order.side === 'middle' ? 2 : 1) + 'px';
    if (order.side === 'middle') tag.style.top = y + (height - tag.offsetHeight) / 2 + 'px';
  };
  film.mark.middle = true;
});
/** A picture whose numbers sit where the page wants them. */
const picture = async (s, name, marks = [], {crop, zoom} = {}) => {
  await middle(s);
  if (zoom) await s.zoom(crop, zoom);
  await s.still('workspace/' + name, marks.map(([target, side]) => [target, '', side]), crop ? {crop, pad: 0} : {});
  if (zoom) await s.whole();
};
/** The upper part of the open dialog, down to a height. */
const dialog = async (s, height) => ({x: 300, y: (await s.area(app => app.getByRole('button', {name: 'Close', exact: true}).first())).y - 6, width: 682, height});
/** Where the words of a line stand, without the empty rest of the line. */
const words = async (s, target) => (await s.find(target)).evaluate(e => {
  const range = document.createRange();
  range.selectNodeContents(e);
  const {x, y, width, height} = range.getBoundingClientRect();
  return {x, y, width, height};
});
/** The button in a row of a list that opens what the row points at. */
const linked = async (s, line) => {
  for (const item of await s.app.getByRole('button', {name: /^Open /}).all()) if (Math.abs((await s.box(item)).y - line.y) < 2) return item;
};
/** An item of an open menu. */
const item = name => app => app.getByRole(/^By |^All$/.test(name) ? 'menuitemradio' : 'menuitem', {name, exact: true});

module.exports = {
  // 40 The workspace

  'workspace/layout': async s => {
    await hills(s);
    await picture(s, 'layout', [
      [{x: 4, y: 3, width: 1272, height: 30}, 'middle'],
      [{x: 4, y: 42, width: 258, height: 654}, 'middle'],
      [{x: 275, y: 42, width: 674, height: 654}, 'middle'],
      [{x: 960, y: 81, width: 315, height: 615}, 'middle'],
      [{x: 4, y: 703, width: 1272, height: 21}, 'middle'],
    ]);
    await picture(s, 'toolbar-left', [['Toggle sidebar', 'below'], ['Projects', 'below'], [await words(s, app => app.getByText('amber-hills', {exact: true}).first()), 'below']],
      {crop: {x: 0, y: 0, width: 260, height: 50}, zoom: 2.2});
    await s.move({x: 640, y: 360, width: 4, height: 4});
    await s.wait(.6);
    const text = name => app => app.getByText(name).last();
    await picture(s, 'status-bar-left', [[await words(s, text(/^amber-hills\s+\/\s+\d+ files$/)), 'right'], [await words(s, text(/^\S.* X -?\d+\s+Z -?\d+$/)), 'right']],
      {crop: {x: 0, y: 700, width: 640, height: 28}, zoom: 2});
    await picture(s, 'status-bar', [['Draft saved', 'above'], [text(/^X -?\d+\s+Z -?\d+$/), 'above'], ['Shortcuts', 'above']],
      {crop: {x: 1020, y: 676, width: 260, height: 52}, zoom: 2.2});
    await wrongBlock(s);
    await picture(s, 'toolbar-right', [['Project issues', 'below'], [{x: 1165, y: 4, width: 28, height: 28}, 'below'], [{x: 1197, y: 4, width: 28, height: 28}, 'below'], ['Theme', 'below']],
      {crop: {x: 1020, y: 0, width: 260, height: 50}, zoom: 2.2});
  },
  'workspace/files': async s => {
    await hills(s);
    await s.roll();
    await s.say('The map shows the biomes of your world. Click a color.');
    await s.click(canopy);
    await s.quiet();
    await s.wait(.5);
    await s.say('This is a cherry forest. Click its name to open it.');
    await s.click(app => app.getByRole('button', {name: 'Cherry Forest', exact: true}).first());
    await s.quiet();
    await s.wait(.8);
    await s.say('The tree on the left shows where it is in your pack.');
    await s.mark(await row(s, 'Open Cherry Forest'), 'The open biome', {side: 'right'});
    await s.wait(1);
    await s.clear();
    await s.say('Search finds things by any part of their name.');
    await s.type(app => app.getByPlaceholder('Search', {exact: true}).first(), 'oak');
    await s.wait(.6);
    await s.click('Open Temperate Oak Beach');
    await s.quiet();
    await s.wait(.6);
    await s.say('Two open entries have a tab each. Click a tab to go back.');
    await s.click('Switch to Biome Cherry Forest');
    await s.quiet();
    await s.wait(.6);
    await s.say('The cross closes a tab. Your edits stay.');
    await s.click('Close Biome Temperate Oak Beach');
    await s.wait(1);
  },
  'workspace/tree': async s => {
    await hills(s);
    await park(s);
    const biomes = await row(s, 'Biomes');
    await picture(s, 'tree', [
      [{x: 8, y: 44, width: 250, height: 28}, 'within'], [{x: 4, y: 87, width: 258, height: 20}, 'middle'], [{x: 4, y: biomes.y + 2, width: 230, height: 26}, 'middle'], [{x: 243, y: biomes.y + 2, width: 18, height: 26}, 'right'],
    ], {crop: {...tree, width: 304}});
    await list(s, 'Trees');
    await s.wheel({x: 20, y: 200, width: 220, height: 300}, 330);
    await s.quiet();
    const pear = await row(s, 'Open Bee tree');
    await picture(s, 'kind-list', [
      ['Sort and filter', 'above'], ['New tree', 'above'], [pear, 'middle'], [{x: 274, y: 80, width: 330, height: 398}, 'middle'],
    ], {crop: {x: 0, y: 36, width: 610, height: 444}, zoom: 1.6});
    await tap(s, 'New tree');
    await fill(s, nameField, 'Wild Pear');
    const type = await around(s, 'Procedural', 'Import'), choice = await s.area('Choose start');
    await picture(s, 'new-resource', [
      [type, 'right'], [nameField, 'within'], [{x: 312, y: choice.y, width: 656, height: 28}, 'middle'], ['Create', 'below'], ['My templates', 'below'],
    ], {crop: {x: 300, y: type.y - 46, width: 682, height: choice.y - type.y + 158}});
  },
  'workspace/editor': async s => {
    await hills(s);
    await dimension(s);
    await tap(s, await row(s, 'Biomes'));
    for (const name of ['Cherry Forest', 'Meadows']) await tap(s, await row(s, 'Open ' + name));
    await tap(s, 'Settings');
    await s.quiet();
    await s.move({x: 640, y: 712, width: 4, height: 4});
    await s.wait(.8);
    await picture(s, 'editor-tabs', [['Switch to Biome Meadows', 'below'], ['Close Biome Meadows', 'right'], [{x: 278, y: 86, width: 24, height: 20}, 'below'], [{x: 308, y: 86, width: 88, height: 20}, 'right']],
      {crop: {x: 266, y: 36, width: 500, height: 110}, zoom: 1.8});
    await tap(s, 'Design');
    await s.quiet();
    await s.move({x: 640, y: 712, width: 4, height: 4});
    await picture(s, 'editor-tools', ['Design', 'Settings', 'Source', 'Uses', 'Pop out Preview', 'More'].map(name => [name, 'below']), {crop: {x: 940, y: 75, width: 340, height: 58}, zoom: 2.2});
    await s.click('Switch to Biome Cherry Forest', {button: 'right'});
    await picture(s, 'tab-menu', [], {crop: {x: 268, y: 36, width: 560, height: 220}});
    await escape(s);
    const hill = await row(s, 'Open Meadows');
    await s.move(hill);
    await tap(s, 'More for Meadows');
    await s.wait(.5);
    const last = await s.area(item('Delete'));
    await picture(s, 'manage', ['Rename', 'Duplicate', 'Save as template', 'Download', 'Delete'].map(name => [item(name), 'right']),
      {crop: {x: 0, y: hill.y - 100, width: 480, height: Math.max(300, last.y + last.height + 24 - hill.y + 100)}, zoom: 1.6});
    await escape(s);
    await tap(s, 'Uses');
    await s.move({x: 700, y: 712, width: 4, height: 4});
    await picture(s, 'references');
  },
  'workspace/overview': async s => {
    await hills(s);
    await wrongBlock(s);
    await lose(s);
    await page(s, 'Overview');
    await s.wait(.6);
    await picture(s, 'overview', [
      ...['Issues', 'Design observations', 'Block compatibility', 'Unused files'].map(name => [app => app.getByRole('button', {name: new RegExp('^' + name)}), 'below']),
    ], {crop: {x: 266, y: 36, width: 674, height: 220}, zoom: 1.9});
  },
  'workspace/rename': async s => {
    await hills(s);
    await s.cut(async () => { await list(s, 'Biomes'); await park(s); });
    await s.roll();
    await s.say('One biome is called Rolling hills. Right-click it to change that.');
    await s.click(await row(s, 'Open Rolling hills'), {button: 'right'});
    await s.wait(.6);
    await s.click(item('Rename'));
    await s.zoom(panel, 1.5);
    await s.say('Type the new name and click Rename.');
    await s.type(nameField, 'Quiet Hills');
    await s.wait(.6);
    await s.click(app => app.getByRole('button', {name: 'Rename', exact: true}).last());
    await s.quiet();
    await s.whole();
    await s.wait(.6);
    await s.say('Open it. Uses shows the region that has this biome. Click it.');
    await s.click(await row(s, 'Open Quiet Hills'));
    await s.quiet();
    await s.click('Uses');
    await s.wait(.6);
    await s.click(app => app.getByRole('button', {name: /^Edit Region Starter/}).first());
    await s.quiet();
    await s.say('The region already uses the new name.');
    await s.mark(app => app.getByRole('button', {name: 'Edit #1', exact: true}).getByText('Quiet Hills', {exact: true}), 'Changed with it', {side: 'below'});
    await s.wait(1.5);
  },
  'workspace/new-file': async s => {
    await hills(s);
    await s.cut(() => park(s));
    await s.roll();
    await s.say('Every list has a plus. This one makes a new biome.');
    await s.click('New biome');
    await s.wait(.8);
    await s.zoom({x: 120, y: 10, width: 700, height: 420}, 1.5);
    await s.say('Give it a name. Studio makes the file name from it.');
    await s.type(nameField, 'Pine Coast');
    await s.say('Start with lists finished examples. This one is a forest.');
    await s.click('Choose Start with', {after: .5});
    await s.click(app => app.getByRole('option').filter({hasText: /^Forest/}).first());
    await s.wait(1);
    await s.whole();
    await s.wait(.8);
    await s.click('Create');
    await s.quiet();
    await s.say('The biome opens at once.');
    await s.wait(.8);
    await s.click('Uses');
    await s.say('The region Starter has it already, so it grows in the world.');
    await s.wait(1.2);
  },
  'workspace/popout': async s => {
    await hills(s);
    await meadows(s);
    await s.move({x: 700, y: 712, width: 4, height: 4});
    const fit = await s.area('Fit preview');
    await picture(s, 'popout-button', ['Fit preview', 'Expand preview', 'Pop out Preview'].map((name, i) => [name, i === 2 ? 'above' : 'below']), {crop: {x: 990, y: fit.y - 48, width: 290, height: 154}, zoom: 2.2});
  },

  // 41 Settings

  'workspace/settings': async s => {
    await hills(s);
    await meadows(s);
    await s.roll();
    await s.say('Every line is one setting: the name on the left, the value on the right.');
    await s.zoom(form, 1.5);
    await s.say('Click a value, type a new one and press Enter.');
    await s.type(number('rarity'), '2', {enter: true});
    await s.quiet();
    await s.say('A value outside the limits stays red and is not saved.');
    await s.type(number('rarity'), '0', {enter: true});
    await s.wait(1);
    await s.say('The small arrow brings the last good value back.');
    await s.click('Reset');
    await s.whole();
    await s.say('Settings nobody has set are listed below, with their default.');
    await s.wheel(form, 420);
    await s.wait(.6);
    await s.click('Add lockLayers');
    await s.quiet();
    await s.say('Add writes the setting into the file. The cross takes it out again.');
    await s.click('Remove lockLayers');
    await s.wait(1.2);
  },
  'workspace/slider': async s => {
    await hills(s);
    await dimension(s);
    await s.roll();
    await s.say('Click the name of a setting to see more about it on the right.');
    await s.click('landChance');
    await s.quiet();
    await s.cut(async () => { await s.wheel(side, 500); await s.quiet(); });
    await s.zoom({x: 990, y: 300, width: 288, height: 420}, 1.7);
    await s.say('This one sets how much of the world is land.');
    await s.say('Drag the slider. Two small maps compare before and after.');
    await s.drag('Adjust value', -100, 0, {x: .68});
    await s.quiet();
    await s.wait(1.2);
    await s.say('Nothing has changed yet. Apply value writes the number.');
    await s.click('Apply value');
    await s.quiet();
    await s.whole();
    await s.say('The preview draws your world again with less land.');
    await s.wheel(side, -600);
    await s.wait(1.4);
  },
  'workspace/list': async s => {
    await hills(s);
    await meadows(s);
    await s.roll();
    await s.say('A list holds several entries. Click its name to open it.');
    await s.click('layers');
    await s.wheel(form, 260);
    await s.zoom(lower, 1.5);
    await s.say('The arrows change the order. Here the first layer is the top one.');
    await s.click('Move #1 down');
    await s.wait(.8);
    await s.click('Move #2 up');
    await s.say('This button makes a copy below the entry.');
    await s.click('Duplicate #1');
    await s.wait(.8);
    await s.say('The cross removes an entry.');
    await s.click('Remove #2');
    await s.wait(.6);
    await s.whole();
    await s.say('Add item puts a new entry at the end.');
    await s.click('Add item');
    await s.wait(1.4);
  },
  'workspace/nested': async s => {
    await hills(s);
    await meadows(s);
    await s.roll();
    await s.say('Some settings sit deep inside others. Find a setting finds them all.');
    await s.type('Find a setting', 'chance');
    await s.zoom(form, 1.5);
    await s.say('A line with an arrow leads to a setting. A plus makes one that is missing.');
    await s.wait(1);
    await s.say('Set leaves out everything the file does not mention.');
    await s.click(app => app.getByRole('button', {name: /^Set \d+$/}));
    await s.wait(.8);
    await s.click(app => app.getByRole('button', {name: /^Locate decorators/}).first());
    await s.quiet();
    await s.whole();
    await s.say('Studio goes to the setting and marks it.');
    await s.wait(1.4);
  },
  'workspace/snippet': async s => {
    await hills(s);
    await meadows(s);
    await s.roll();
    await s.say('This biome has a ground layer written into it. Other biomes could use it too.');
    await s.click('layers');
    await s.zoom({x: 640, y: 330, width: 640, height: 370}, 1.5);
    await s.click('Details #1');
    await s.say('Make shared setting moves these settings into a file of their own.');
    await s.click('Make shared setting');
    await s.zoom(panel, 1.5);
    await s.type(nameField, 'Amber grass');
    await s.wait(.4);
    await s.click('Create');
    await s.quiet();
    await s.zoom(lower, 1.5);
    await s.wait(.8);
    await s.say('The biome points at the shared setting now.');
    await s.wait(1.6);
  },
  'workspace/controls-a': async s => {
    await hills(s);
    await meadows(s);
    await s.move({x: 700, y: 712, width: 4, height: 4});
    const find = await s.area('Find a setting'), sets = app => app.getByRole('button', {name: /^Set \d+$/}), all = app => app.getByRole('button', {name: /^All \d+$/});
    const color = await s.area('color'), add = await s.area('Add lockLayers').catch(() => null);
    await picture(s, 'form', [
      [{x: 281, y: find.y - 4, width: 582, height: 26}, 'within'], [await around(s, all, sets), 'right'], ['Add property', 'left'], [color, 'within'], ['Edit color', 'within'], ['Remove color', 'right'],
    ], {crop: {x: 266, y: 76, width: 762, height: 440}});
    await s.type(number('rarity'), '2');
    await s.wait(.4);
    const near = async (target, above, height) => ({x: 268, y: (await s.area(target)).y - above, width: 720, height});
    const rarity = await near('rarity', 40, 120);
    await picture(s, 'control-number', [], {crop: rarity, zoom: 1.6});
    await s.type(number('rarity'), '0', {enter: true});
    await picture(s, 'control-error', [], {crop: rarity, zoom: 1.6});
    await tap(s, app => app.getByRole('button', {name: /^Reset/}));
    await tap(s, 'biomeStyle');
    await s.move({x: 700, y: 60, width: 4, height: 4});
    const inner = await s.area('Add cellularFrequency'), outer = await s.area('biomeStyle');
    await picture(s, 'control-object', [['biomeStyle', 'within'], ['Edit style', 'within'], [{x: 270, y: inner.y, width: 265, height: inner.height}, 'within']], {crop: {x: 268, y: outer.y - 40, width: 720, height: 270}});
    await tap(s, 'Edit style'); await s.wait(1.2); await s.quiet();
    await picture(s, 'control-noise', [], {crop: await dialog(s, 420)});
    await escape(s);
    await tap(s, 'biomeStyle');
    await tap(s, 'Edit color');
    await picture(s, 'control-color', [], {crop: await dialog(s, 486)});
    await escape(s);
    await tap(s, 'Edit derivative');
    await fill(s, app => app.getByRole('combobox'), 'forest');
    await picture(s, 'control-choice', [], {crop: await dialog(s, 400)});
    await escape(s);
    await tap(s, 'layers'); await s.wheel(form, 300);
    await s.move({x: 700, y: 14, width: 4, height: 4});
    await picture(s, 'control-list', [], {crop: await near('#1', 62, 246)});
    const line = await s.area('Format #3');
    await picture(s, 'list-buttons', [await linked(s, line), 'Format #3', 'Move #3 up', 'Move #3 down', 'Duplicate #3', 'Details #3', 'Remove #3'].map(name => [name, 'below']),
      {crop: {x: 790, y: line.y - 6, width: 200, height: 56}, zoom: 3});
    await open(s, 'Biomes', 'Rolling hills');
    await tap(s, 'layers'); await tap(s, '#1'); await tap(s, 'palette'); await tap(s, 'minecraft:grass_block');
    await s.move({x: 640, y: 712, width: 4, height: 4});
    await s.wait(.8);
    await picture(s, 'control-block', [], {crop: {x: 268, y: 76, width: 720, height: 368}});
  },
  'workspace/controls-b': async s => {
    await hills(s);
    await meadows(s);
    await s.wheel(form, 420);
    await tap(s, 'Add lockLayers');
    await s.quiet();
    await s.move({x: 700, y: 14, width: 4, height: 4});
    await s.wait(.8);
    const near = async (target, above, height) => ({x: 268, y: (await s.area(target)).y - above, width: 720, height});
    await picture(s, 'control-switch', [], {crop: await near('lockLayers', 40, 150)});
    await tap(s, 'Source');
    await s.quiet();
    await s.move({x: 700, y: 14, width: 4, height: 4});
    await picture(s, 'source', [], {crop: {x: 266, y: 36, width: 1014, height: 530}});
    await dimension(s);
    await tap(s, 'dimensionHeight');
    await s.move({x: 700, y: 14, width: 4, height: 4});
    await s.wait(.8);
    await picture(s, 'control-range', [], {crop: await near('dimensionHeight', 6, 120)});
    await tap(s, 'dimensionHeight');
    await tap(s, 'regions');
    await s.move({x: 700, y: 14, width: 4, height: 4});
    await s.wait(.8);
    await picture(s, 'control-reference', [], {crop: await near('regions', 6, 156)});
    await tap(s, 'regions');
    await tap(s, 'landChance');
    await s.quiet();
    await tap(s, 'Archipelago');
    await s.quiet();
    await s.wheel(side, 600);
    await s.wait(1);
    await picture(s, 'details');
    await tap(s, 'Expand comparison');
    await s.quiet();
    await s.wait(1);
    await picture(s, 'comparison', [], {crop: await dialog(s, 580)});
  },
  'workspace/controls-c': async s => {
    await hills(s);
    await open(s, 'Building parts', 'Watchtower', 'Design');
    await tap(s, 'Select parts.0.choose.0.part');
    await s.wait(1);
    await s.move({x: 700, y: 14, width: 4, height: 4});
    await picture(s, 'design-form', [], {crop: {x: 900, y: 77, width: 380, height: 623}});
    await tap(s, 'Value of Storeys');
    await tap(s, 'Curve');
    await fill(s, number('from'), '3');
    await fill(s, number('to'), '6');
    await s.wait(.6);
    await picture(s, 'control-curve', [], {crop: await dialog(s, 460)});
    await escape(s);
    await row(s, 'Noise designs');
    await tap(s, 'New noise design');
    await fill(s, nameField, 'Quiet land');
    await tap(s, 'Create');
    await s.quiet();
    await tap(s, 'Hills with detail');
    await s.quiet();
    await s.wait(1);
    await picture(s, 'control-expression');
  },

  // 42 Blocks and references

  'workspace/pick-block': async s => {
    await hills(s);
    await open(s, 'Biomes', 'Rolling hills');
    await s.cut(async () => { await tap(s, 'layers'); await tap(s, '#1'); await tap(s, 'palette'); await park(s); });
    await s.roll();
    await s.say('The ground of this biome is made of one block: grass.');
    await s.zoom(form, 1.5);
    await s.mark('minecraft:grass_block', 'The ground');
    await s.wait(.6);
    await s.click('minecraft:grass_block');
    await s.say('Click the block to see all the others.');
    await s.click('Edit block');
    await s.quiet();
    await s.whole();
    await s.say('Every Minecraft block is in this list. Type a part of its name.');
    await s.type(blockField, 'podzol');
    await s.wait(.6);
    await s.click('podzol');
    await s.zoom({x: 880, y: 40, width: 400, height: 300}, 1.7);
    await s.say('Some blocks have states, such as a snowy top. Default suits most.');
    await s.wait(.8);
    await s.click('Use block');
    await s.quiet();
    await s.whole();
    await s.say('The preview shows the biome with its new ground.');
    await s.wait(1.6);
  },
  'workspace/blocks': async s => {
    await hills(s);
    await open(s, 'Biomes', 'Rolling hills');
    await tap(s, 'layers'); await tap(s, '#1'); await tap(s, 'palette'); await tap(s, 'minecraft:grass_block');
    await tap(s, 'Edit block');
    await s.quiet();
    await fill(s, blockField, 'oak_log');
    await tap(s, 'oak_log');
    await s.wait(.6);
    await s.move({x: 640, y: 712, width: 4, height: 4});
    const back = await s.area('Back');
    await picture(s, 'block-picker', [
      [{...back, x: back.x - 6, width: back.width + 6}, 'above'], [blockField, 'within'], [{x: 18, y: 147, width: 694, height: 99}, 'right'], [{x: 994, y: 56, width: 264, height: 70}, 'left'],
      ['Use block', 'right'], [{x: 991, y: 214, width: 200, height: 54}, 'right'], ['Set state', 'right'],
    ], {crop: {x: 0, y: 0, width: 1280, height: 330}});
    await fill(s, blockField, 'somemod:marble');
    await s.wait(.6);
    await picture(s, 'block-mod', [], {crop: {x: 0, y: 36, width: 976, height: 176}});
  },
  'workspace/reference': async s => {
    await hills(s);
    await open(s, 'Regions', 'Starter');
    await s.roll();
    await s.say('A region lists the biomes that can grow in it.');
    await s.zoom(form, 1.5);
    await s.click('landBiomes');
    await s.say('Click a name to see every biome of your pack.');
    await s.click('Edit #1');
    await s.wait(.8);
    await s.type(app => app.getByRole('combobox'), 'flower');
    await s.click(app => app.getByText('Temperate Flower Forest', {exact: true}).last());
    await s.quiet();
    await s.say('The region uses the other biome now. The arrow opens it.');
    await s.mark('Open Biome Temperate Flower Forest', 'Open the biome', {side: 'below'});
    await s.wait(1);
    await s.clear();
    await s.click('Open Biome Temperate Flower Forest');
    await s.quiet();
    await s.wait(.8);
    await s.say('Back returns to the setting you came from.');
    await s.click('Back');
    await s.quiet();
    await s.whole();
    await s.wait(1.2);
  },
  'workspace/create-reference': async s => {
    await hills(s);
    await open(s, 'Regions', 'Starter');
    await s.cut(async () => { await tap(s, 'landBiomes'); await park(s); });
    await s.roll();
    await s.say('This region has one land biome. Add item adds a second one.');
    await s.zoom(form, 1.5);
    await s.click('Add item');
    await s.wait(.6);
    await s.say('Reference points at a biome.');
    await s.click('Reference');
    await s.quiet();
    await s.wait(.6);
    await s.zoom({x: 300, y: 240, width: 682, height: 400}, 1.5);
    await s.say('The biome you need is missing. Create biome makes it right here.');
    await s.click('Create biome');
    await s.zoom({...panel, x: 120}, 1.5);
    await s.type(nameField, 'Pine Coast');
    await s.wait(.4);
    await s.click('Create');
    await s.quiet();
    await s.whole();
    await s.say('The biome exists, and the region already uses it.');
    await s.wait(1.6);
  },
  'workspace/reference-picker': async s => {
    await hills(s);
    await open(s, 'Regions', 'Golden orchards');
    await tap(s, 'landBiomes');
    await tap(s, 'Edit #1');
    await s.wait(.5);
    await s.move({x: 1100, y: 640, width: 4, height: 4});
    await picture(s, 'reference-picker', [], {crop: await dialog(s, 531)});
  },

  // 43 Search and history

  'workspace/search': async s => {
    await hills(s);
    await s.roll();
    await s.say('Press Control and K, on a Mac Command and K.');
    await s.press('ControlOrMeta+K');
    await s.zoom({x: 0, y: 36, width: 640, height: 360}, 1.8);
    await s.say('Type what you are looking for. A part of the name is enough.');
    await s.page.keyboard.type('flower', {delay: 90});
    await s.wait(1.4);
    await s.say('The search finds settings too. Type the name of one.');
    await s.type(app => app.getByPlaceholder('Search', {exact: true}).first(), 'landChance');
    await s.wait(1);
    await s.say('Enter opens the first line.');
    await s.press('Enter');
    await s.quiet();
    await s.whole();
    await s.say('The dimension opens, and the setting is marked.');
    await s.wait(1.4);
  },
  'workspace/history': async s => {
    await hills(s);
    await dimension(s);
    await s.roll();
    await s.say('Every change you make becomes a revision.');
    await s.zoom({...lower, y: 291}, 1.5);
    await s.type(number('landChance'), '0.3', {enter: true});
    await s.quiet();
    await s.type(number('fluidHeight'), '80', {enter: true});
    await s.quiet();
    await s.say('Undo takes the last one back. Redo makes it again.');
    await s.whole();
    await s.click('Undo');
    await s.quiet();
    await s.click('Redo');
    await s.quiet();
    await s.say('History in the tree lists all of them.');
    await s.click(await row(s, 'History'));
    await s.quiet();
    await s.wait(.6);
    await s.say('The pencil gives an important one a name.');
    await s.click(app => app.getByRole('button', {name: /^Name Revision/}).first());
    await s.zoom(panel, 1.5);
    await s.type(versionField, 'High sea level');
    await s.click('Save version');
    await s.wait(.6);
    await s.whole();
    await s.say('Click an older revision to see what is different.');
    await s.click('Compare Revision 1');
    await s.quiet();
    await s.zoom({x: 300, y: 20, width: 680, height: 320}, 1.5);
    await s.wait(1.6);
    await s.say('Restore version goes back to it. Even that can be undone.');
    await s.click('Restore version');
    await s.quiet();
    await s.whole();
    await s.wait(1.4);
  },
  'workspace/history-pictures': async s => {
    await hills(s);
    await dimension(s);
    await fill(s, number('landChance'), '0.3'); await s.page.keyboard.press('Enter'); await s.quiet();
    await fill(s, number('fluidHeight'), '80'); await s.page.keyboard.press('Enter'); await s.quiet();
    await page(s, 'Map');
    await fill(s, app => app.getByPlaceholder('Search', {exact: true}).first(), 'meadow');
    await s.wait(.6);
    const settings = await s.area(app => app.getByText('Settings', {exact: true}).first());
    await picture(s, 'search-panel', [
      [{x: 8, y: 44, width: 250, height: 28}, 'right'], [{x: 4, y: 116, width: 258, height: settings.y - 126}, 'right'], [{x: 4, y: settings.y + 18, width: 258, height: 676 - settings.y}, 'right'],
    ], {crop: {...tree, width: 330}});
    await escape(s);
    await page(s, 'History');
    await tap(s, app => app.getByRole('button', {name: /^Name Revision/}).first());
    await fill(s, versionField, 'High sea level');
    await tap(s, 'Save version');
    await s.wait(.5);
    await picture(s, 'history-panel', [], {crop: {x: 266, y: 36, width: 1014, height: 384}});
    await tap(s, 'Compare Revision 1');
    await s.quiet();
    await picture(s, 'history-compare', [], {crop: await dialog(s, 290)});
  },

  // 44 Projects and templates

  'workspace/projects': async s => {
    await hills(s);
    await s.create('Desert', 'Red Dunes');
    await tap(s, 'Projects');
    await s.quiet();
    await s.wait(1);
    await s.roll();
    await s.say('Recent projects holds everything you have worked on here.');
    await s.zoom({x: 0, y: 300, width: 420, height: 420}, 1.8);
    await s.wait(.6);
    await s.say('The copy button makes a second project to try things out in.');
    await s.click('Duplicate amber-hills');
    await s.quiet();
    await s.whole();
    await s.wait(1);
    await s.say('The copy is open. The original stays as it was.');
    await s.wait(.5);
    await s.click('Projects');
    await s.quiet();
    await s.zoom({x: 0, y: 300, width: 420, height: 420}, 1.8);
    await s.say('The number tells you which one is the copy.');
    await s.mark(await words(s, app => app.getByText('amber-hills (2)', {exact: true})), 'The copy', {side: 'right'});
    await s.wait(1.2);
  },
  'workspace/start-page': async s => {
    await hills(s);
    await s.create('Desert', 'Red Dunes');
    await tap(s, 'Projects');
    await s.quiet();
    await s.move({x: 700, y: 712, width: 4, height: 4});
    await s.wait(1);
    await picture(s, 'start-page', [
      ...['Create dimension', 'Open folder', 'Open ZIP', 'Pair a server', 'Open Overworld from GitHub', 'Open Underworld from GitHub', 'Open End from GitHub', 'My templates', 'Browse blocks'].map(name => [name, 'within']),
      [{x: 14, y: 454, width: 204, height: 128}, 'foot'], [{x: 244, y: 80, width: 262, height: 612}, 'inside'], [app => app.getByRole('button', {name: /^Use /}).first(), 'right'], [{x: 534, y: 118, width: 372, height: 28}, 'right'], [{x: 534, y: 576, width: 592, height: 52}, 'right'],
    ]);
  },
  'workspace/template': async s => {
    await hills(s);
    await meadows(s, 'Design');
    await s.roll();
    await s.say('This biome is worth keeping for other projects.');
    await s.click('More');
    await s.wait(.4);
    await s.click(item('Save as template'));
    await s.wait(.6);
    await s.zoom({x: 300, y: 20, width: 682, height: 400}, 1.5);
    await s.say('Give it a name you will recognize later.');
    await s.type(app => app.getByLabel('Template name', {exact: true}), 'Flower meadow');
    await s.whole();
    await s.quiet();
    await s.click('Save template');
    await s.find(app => app.getByText(/^Saved Flower meadow/).first());
    await s.wait(1);
    await s.cut(async () => { await s.create('Desert', 'Red Dunes'); await park(s); });
    await s.say('This is another project, a desert. Make a new biome.');
    await s.wait(.6);
    await s.click('New biome');
    await s.wait(.6);
    await s.click('My templates');
    await s.zoom({x: 300, y: 20, width: 682, height: 400}, 1.5);
    await s.click(app => app.getByText('Flower meadow', {exact: true}).first());
    await s.quiet();
    await s.wait(.6);
    await s.say('Choose the region that gets the biome.');
    await s.click('Choose placement');
    await s.wait(.6);
    await s.click(app => app.getByRole('option').nth(1));
    await s.wait(.6);
    await s.say('Add to project copies the biome and all it needs.');
    await s.wait(.6);
    await s.click('Add to project');
    await s.quiet();
    await s.whole();
    await s.wait(1.6);
  },
  'workspace/template-pictures': async s => {
    await hills(s);
    await meadows(s);
    await tap(s, 'More');
    await tap(s, item('Save as template'));
    await s.wait(.5);
    await picture(s, 'template-save', [], {crop: await dialog(s, 570)});
    await tap(s, 'Save template');
    await s.wait(1);
    await escape(s);
    await s.create('Desert', 'Red Dunes');
    await tap(s, 'New biome');
    await tap(s, 'My templates');
    await s.wait(.5);
    await s.move({x: 700, y: 712, width: 4, height: 4});
    await picture(s, 'template-list', [], {crop: await dialog(s, 220)});
    await tap(s, app => app.getByText('Meadows', {exact: true}).first());
    await s.quiet();
    await s.wait(1);
    await s.move({x: 700, y: 712, width: 4, height: 4});
    await picture(s, 'template-open', [], {crop: await dialog(s, 440)});
    await tap(s, app => app.getByRole('button', {name: 'Back', exact: true}).last());
    await tap(s, 'Browse Iris templates');
    await s.wait(1);
    await s.move({x: 700, y: 712, width: 4, height: 4});
    await picture(s, 'iris-templates', [], {crop: await dialog(s, 520)});
  },

  // 45 Check and export

  'workspace/repair': async s => {
    await hills(s);
    await lose(s);
    await page(s, 'Map');
    await s.wait(.8);
    await s.roll();
    await s.say('A red sign means the pack has a mistake that must be fixed.');
    await s.mark('Project issues', 'Mistake', {side: 'left'});
    await s.wait(.6);
    await s.clear();
    await s.click('Project issues');
    await s.quiet();
    await s.say('A region needs a biome that somebody deleted.');
    await s.wait(1);
    await s.say('Repair helps you choose another biome.');
    await s.click('Repair');
    await s.zoom({x: 300, y: 20, width: 680, height: 420}, 1.5);
    await s.click('Choose replacement');
    await s.wait(.6);
    await s.click(app => app.getByText('Temperate Flower Forest', {exact: true}).last());
    await s.wait(1);
    await s.click('Apply replacement');
    await s.quiet();
    await s.whole();
    await s.say('The sign is gone. The pack is ready to export.');
    await s.wait(1.6);
  },
  'workspace/export-pictures': async s => {
    await hills(s);
    await page(s, 'Export');
    /** A switch with its name. */
    const choice = async name => {
      const {x, y, width, height} = await words(s, app => app.getByText(name, {exact: true}).last());
      return {x: 286, y: y - 2, width: x + width - 286, height: height + 4};
    };
    await picture(s, 'export-page', [['Save ZIP', 'above'], ['Git handoff', 'right'], [await choice('VSCode and Zed files'), 'right'], [await choice('Remove unused files'), 'right']],
      {crop: {x: 266, y: 36, width: 560, height: 190}, zoom: 1.6});
    await tap(s, 'Git handoff');
    await s.wait(.8);
    await picture(s, 'export-git', [], {crop: await dialog(s, 136)});
    await escape(s);
    await wrongBlock(s);
    await lose(s);
    await tap(s, 'Project issues');
    await s.wait(.5);
    await s.move({x: 1100, y: 640, width: 4, height: 4});
    await picture(s, 'issues', [], {crop: {x: 266, y: 36, width: 1014, height: 230}});
    await tap(s, 'Repair');
    await s.wait(.5);
    await picture(s, 'repair-panel', [], {crop: await dialog(s, 210)});
  },

  // 46 Shortcuts

  'workspace/keys': async s => {
    await hills(s);
    await s.roll();
    await s.say('One key opens one layer of the map. 3 is the height of the land.');
    await s.press('3');
    await s.quiet();
    await s.wait(.6);
    await s.say('S turns the shading off and on.');
    await s.press('s', {shown: 'S'});
    await s.press('s', {shown: 'S'});
    await s.say('5 opens the 3D world.');
    await s.press('5');
    await s.cut(() => s.quiet());
    await s.wait(1);
    await s.say('M brings the map back.');
    await s.press('m', {shown: 'M'});
    await s.quiet();
    await s.wait(.8);
    await s.say('Control and K goes to the search, on a Mac Command and K.');
    await s.press('ControlOrMeta+K');
    await s.page.keyboard.type('meadows', {delay: 90});
    await s.wait(.5);
    await s.press('Enter');
    await s.quiet();
    await s.wait(1.4);
  },
  'workspace/keys-picture': async s => {
    await hills(s);
    await s.page.keyboard.press('/');
    await s.wait(.6);
    await picture(s, 'shortcut-list', [], {crop: {x: 386, y: 30, width: 508, height: 672}});
  },
};
