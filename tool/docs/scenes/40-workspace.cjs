// The workspace pages: files, settings, blocks, search, history, projects and export.
const meadows = 'biomes/temperate/meadows.json', starter = 'biomes/starter.json', dimension = 'dimensions/amber-hills.json';
const form = {x: 268, y: 80, width: 722, height: 420};
const key = app => app.getByRole('textbox', {name: 'Resource key', exact: true});
const blockField = app => app.getByText('Find a block', {exact: true}).locator('xpath=following::input[1]');
const searchField = app => app.locator('input[name="Search files, settings and actions"]');
const newKey = app => app.getByRole('textbox', {name: 'New key', exact: true});
const panel = {x: 300, y: 60, width: 682, height: 440}; // where dialogs open
const rows = {x: 268, y: 330, width: 722, height: 380}; // the lower half of a settings list
const side = {x: 988, y: 76, width: 290, height: 640};

/** Off camera: clicks without a pointer that travels. */
const tap = async (s, target) => { await (await s.find(target)).click(); await s.wait(.3); };
const fill = async (s, target, text) => {
  await tap(s, target);
  await s.page.keyboard.press('ControlOrMeta+A');
  await s.page.keyboard.type(text);
  await s.wait(.4);
};
/** The pointer waits on an empty spot of the toolbar, where no help text opens. */
const park = async s => { s.at = [640, 40]; await s.move({x: 700, y: 14, width: 4, height: 4}); await s.wait(.3); };
const escape = async s => { await s.page.keyboard.press('Escape'); await s.wait(.4); };

/** Off camera: opens a file of the pack and leaves the tree as it was. */
const open = (s, path) => s.cut(async () => {
  await tap(s, 'Pack');
  await fill(s, 'Search pack', path);
  await tap(s, path);
  await tap(s, 'Clear Search pack');
  await s.quiet();
  await park(s);
});
/** Lets a number stand in the middle of a large box, where nothing is written. */
const middle = s => s.page.evaluate(() => {
  const mark = film.mark;
  if (mark.middle) return;
  film.mark = order => {
    mark({...order, side: order.side === 'middle' ? 'above' : order.side});
    if (order.side !== 'middle') return;
    const tag = document.getElementById('marks').lastElementChild, {x, y, width, height} = order.box;
    tag.style.left = x + (width - tag.offsetWidth) / 2 + 'px';
    tag.style.top = y + (height - tag.offsetHeight) / 2 + 'px';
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
const number = name => app => app.getByRole('textbox', {name, exact: true});
/** Where the words of a line stand, without the empty rest of the line. */
const words = async (s, target) => (await s.find(target)).evaluate(e => {
  const range = document.createRange();
  range.selectNodeContents(e);
  const {x, y, width, height} = range.getBoundingClientRect();
  return {x, y, width, height};
});
/** One box around the first and the last of several controls. */
const around = async (s, first, last) => {
  const a = await s.area(first), b = await s.area(last);
  return {x: a.x, y: a.y, width: b.x + b.width - a.x, height: b.y + b.height - a.y};
};
/** Off camera: a block that Minecraft does not have, which gives a warning. */
const wrongBlock = async s => {
  await open(s, starter);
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

module.exports = {
  // 40 The workspace

  'workspace/layout': async s => {
    await hills(s);
    await picture(s, 'layout', [
      [{x: 4, y: 3, width: 1272, height: 30}, 'below'],
      [{x: 4, y: 42, width: 260, height: 654}, 'inside'],
      [{x: 275, y: 42, width: 674, height: 654}, 'inside'],
      [{x: 960, y: 42, width: 315, height: 654}, 'within'],
      [{x: 4, y: 703, width: 1272, height: 21}, 'middle'],
    ]);
    await picture(s, 'toolbar-left', ['Toggle sidebar', 'Projects', 'Refresh', 'Reset zoom', 'Grid', 'Shading', 'Borders', 'Water', 'Overview', 'History'].map(name => [name, 'below']),
      {crop: {x: 0, y: 0, width: 470, height: 60}, zoom: 2.2});
    await s.move({x: 640, y: 360, width: 4, height: 4});
    await s.wait(.6);
    const bar = {y: 672, height: 56}, text = name => app => app.getByText(name).last();
    await picture(s, 'status-bar-left', [[await words(s, text(/^amber-hills\s+\/\s+\d+ files$/)), 'right'], [await words(s, text(/^\S.* X -?\d+\s+Z -?\d+$/)), 'right']],
      {crop: {x: 0, width: 640, ...bar}, zoom: 2});
    await picture(s, 'status-bar', [['Draft saved', 'above'], [text(/^X -?\d+\s+Z -?\d+$/), 'above'], ['Export dimension', 'above'], ['Shortcuts', 'above']],
      {crop: {x: 960, width: 320, ...bar}, zoom: 2.2});
    await wrongBlock(s);
    await picture(s, 'toolbar-right', [['Project issues', 'below'], ['Search everywhere', 'below'], [{x: 1165, y: 4, width: 28, height: 28}, 'below'], [{x: 1197, y: 4, width: 28, height: 28}, 'below'], ['Theme', 'below']],
      {crop: {x: 1020, y: 0, width: 260, height: 60}, zoom: 2.2});
  },
  'workspace/files': async s => {
    await hills(s);
    await s.roll();
    await s.say('The sidebar has two sides. Views shows your world in different ways.');
    await s.zoom({x: 0, y: 0, width: 800, height: 455}, 1.6);
    await s.click('Height');
    await s.quiet();
    await s.wait(.8);
    await s.say('Pack shows the files behind it.');
    await s.click('Pack');
    await s.say('Folders sort the files by type. The number counts what is inside.');
    await s.click('biomes');
    await s.click('biomes/temperate');
    await s.say('Click a file to open its settings.');
    await s.click(meadows);
    await s.quiet();
    await s.say('Search pack finds files by any part of their name.');
    await s.type('Search pack', 'oak');
    await s.wait(.6);
    await s.click('biomes/temperate/shore/oak-beach.json');
    await s.quiet();
    await s.say('Each open file gets a tab. Click a tab to go back.');
    await s.click('Switch to ' + meadows);
    await s.quiet();
    await s.wait(.6);
    await s.whole();
    await s.say('The cross closes a tab. Your edits stay.');
    await s.click('Close biomes/temperate/shore/oak-beach.json');
    await s.wait(1);
  },
  'workspace/tree': async s => {
    await hills(s);
    await tap(s, 'Pack');
    await tap(s, 'biomes');
    await tap(s, 'biomes/temperate');
    await s.quiet();
    await s.move({x: 700, y: 640, width: 4, height: 4});
    await picture(s, 'tree', [
      ['Views', 'within'], ['Pack', 'within'], [{x: 8, y: 85, width: 192, height: 28}, 'within'], ['Collapse folders', 'below'], ['New resource', 'end'], ['biomes', 'right'], [meadows, 'right'],
    ], {crop: {x: 0, y: 36, width: 308, height: 420}, zoom: 1.6});
    await tap(s, 'New resource');
    await fill(s, key, 'amber/pine-coast');
    await picture(s, 'new-resource', [
      [{x: 312, y: 78, width: 656, height: 156}, 'right'], ['Choose snippet type', 'right'], [key, 'within'], ['biomes/amber/pine-coast.json', 'within'], ['Starter settings', 'left'], ['Required fields only', 'right'], ['Create biome', 'left'], ['My templates', 'below'],
    ], {crop: {x: 268, y: 36, width: 744, height: 444}});
  },
  'workspace/editor': async s => {
    await hills(s);
    await open(s, dimension);
    await open(s, meadows);
    await open(s, 'regions/wild/orchards.json');
    await tap(s, 'Switch to ' + meadows);
    await s.quiet();
    await tap(s, 'References');
    await s.move({x: 640, y: 712, width: 4, height: 4});
    await s.wait(.8);
    await picture(s, 'editor-tabs', [['Switch to ' + dimension, 'within'], ['Close ' + meadows, 'below'], ['Back', 'left'], [{x: 306, y: 84, width: 240, height: 24}, 'right']],
      {crop: {x: 240, y: 36, width: 500, height: 80}, zoom: 1.8});
    await picture(s, 'editor-tools', [
      ...['Settings', 'Preview', 'Design', 'Source', 'References', 'Find nested settings', 'Duplicate resource', 'Manage resource'].map(name => [name, 'below']), ['Open editors', 'left'],
    ], {crop: {x: 800, y: 36, width: 480, height: 112}, zoom: 1.8});
    await tap(s, 'Settings');
    await s.click('Switch to ' + meadows, {button: 'right'});
    await picture(s, 'tab-menu', [], {crop: {x: 268, y: 36, width: 560, height: 220}});
    await escape(s);
    await tap(s, 'Manage resource');
    await fill(s, newKey, 'temperate/flower-meadows');
    await picture(s, 'manage', [
      [newKey, 'within'], ['Rename', 'left'], ['Duplicate', 'below'], ['Save as template', 'below'], ['Save file', 'below'], ['Delete', 'below'], [app => app.getByRole('button', {name: /^Edit regions\/wild\/orchards\.json/}), 'within'],
    ], {crop: {x: 264, y: 30, width: 720, height: 330}});
    await tap(s, 'Close');
    await tap(s, 'References');
    await picture(s, 'references');
    await tap(s, 'Overview');
    await picture(s, 'overview', [['Geography', 'below'], ['My templates', 'below'], ['Pack references', 'below'], [{x: 288, y: 161, width: 974, height: 526}, 'middle']]);
  },
  'workspace/rename': async s => {
    await hills(s);
    await open(s, starter);
    await s.roll();
    await s.say('Every file has a key. Other files use the key to point at it.');
    await s.say('Manage resource changes the key.');
    await s.mark('Manage resource', 'Manage resource', {side: 'left'});
    await s.click('Manage resource');
    await s.zoom(panel, 1.5);
    await s.say('Used by lists every setting that points here.');
    await s.wait(.6);
    await s.say('Type a key with a slash, and the file moves into a folder.');
    await s.type(newKey, 'amber/rolling-hills');
    await s.mark(await words(s, 'Rename updates 3 references in this draft.'), 'Studio changes these for you', {side: 'right'});
    await s.wait(1);
    await s.clear();
    await s.click('Rename');
    await s.quiet();
    await s.whole();
    await s.say('The region that uses the biome already has the new key.');
    await open(s, 'regions/starter.json');
    await s.zoom(form, 1.5);
    await s.mark('Edit landBiomes', 'Changed with it');
    await s.wait(1.5);
  },
  'workspace/new-file': async s => {
    await hills(s);
    await s.cut(async () => { await tap(s, 'Pack'); await park(s); });
    await s.roll();
    await s.say('The plus sign adds a file to the pack.');
    await s.click('New resource');
    await s.zoom(panel, 1.5);
    await s.say('Choose what to make. This one is a biome.');
    await s.click(app => app.getByRole('button', {name: 'biomes', exact: true}).last());
    await s.say('The key is the file name. A slash puts it into a folder.');
    await s.type(key, 'amber/pine-coast');
    await s.say('Starter settings fills in values that already work.');
    await s.mark('Starter settings', 'Leave this on', {side: 'left'});
    await s.wait(1);
    await s.clear();
    await s.click('Create biome');
    await s.quiet();
    await s.whole();
    await s.say('The file opens at once. Nothing uses it yet.');
    await s.click('References');
    await s.wait(1.2);
  },
  'workspace/popout': async s => {
    await hills(s);
    await open(s, meadows);
    await s.move({x: 700, y: 640, width: 4, height: 4});
    await picture(s, 'popout-button', ['Fit preview', 'Expand preview', 'Pop out Preview'].map(name => [name, 'below']), {crop: {x: 988, y: 110, width: 292, height: 160}, zoom: 2.2});
  },

  // 41 Settings

  'workspace/settings': async s => {
    await hills(s);
    await open(s, meadows);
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
    await open(s, dimension);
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
    await open(s, meadows);
    await s.roll();
    await s.say('A list holds several entries. Click its name to open it.');
    await s.click('layers');
    await s.wheel(form, 260);
    await s.zoom({x: 268, y: 300, width: 722, height: 400}, 1.5);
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
    await open(s, meadows);
    await s.roll();
    await s.say('Some settings sit deep inside others. Search nested finds them all.');
    await s.click('Search nested');
    await s.type('Search keys, paths and values', 'chance');
    await s.zoom({x: 300, y: 36, width: 680, height: 420}, 1.5);
    await s.say('Locate jumps to a setting. Add path makes one that is missing.');
    await s.wait(1);
    await s.say('Set only leaves out everything the file does not mention.');
    await s.click('Set only');
    await s.wait(.6);
    await s.click(app => app.getByText('Locate', {exact: true}).first());
    await s.quiet();
    await s.whole();
    await s.say('Studio goes to the setting and marks it.');
    await s.wait(1.4);
  },
  'workspace/snippet': async s => {
    await hills(s);
    await open(s, meadows);
    await s.roll();
    await s.say('This biome has a palette written into it. Other biomes could use it too.');
    await s.click('layers');
    await s.zoom({x: 640, y: 330, width: 640, height: 380}, 1.5);
    await s.click('Details #1');
    await s.say('Extract snippet moves these settings into a file of their own.');
    await s.click('Extract snippet');
    await s.zoom(panel, 1.5);
    await s.type(key, 'soil/amber-grass');
    await s.click('Create biome palette');
    await s.quiet();
    await s.zoom(rows, 1.5);
    await s.wait(.8);
    await s.say('The biome holds a link to the file in its place.');
    await s.wait(1.6);
  },
  'workspace/controls-a': async s => {
    await hills(s);
    await open(s, meadows);
    await s.move({x: 700, y: 650, width: 4, height: 4});
    await picture(s, 'form', [
      [{x: 281, y: 156, width: 582, height: 26}, 'within'], [{x: 874, y: 156, width: 104, height: 26}, 'right'], ['Search nested', 'left'], ['Add property', 'right'], ['color', 'within'], ['Edit color', 'within'], ['Remove color', 'right'],
    ], {crop: {x: 268, y: 76, width: 760, height: 440}});
    await s.type(number('rarity'), '2');
    await s.wait(.4);
    const near = {x: 268, y: 185, width: 722, height: 120};
    await picture(s, 'control-number', [], {crop: near, zoom: 1.6});
    await s.type(number('rarity'), '0', {enter: true});
    await picture(s, 'control-error', [], {crop: near, zoom: 1.6});
    await tap(s, app => app.getByRole('button', {name: /^Reset/}));
    await tap(s, 'biomeStyle');
    const inner = await s.area('Add cellularFrequency');
    await picture(s, 'control-object', [['biomeStyle', 'within'], ['Edit style', 'within'], [{x: 270, y: inner.y, width: 265, height: inner.height}, 'within']], {crop: {x: 268, y: 430, width: 722, height: 270}});
    await tap(s, 'Edit style'); await s.wait(1.2); await s.quiet();
    await picture(s, 'control-noise', [], {crop: {x: 300, y: 36, width: 680, height: 420}});
    await escape(s);
    await tap(s, 'biomeStyle');
    await tap(s, 'Edit color');
    await picture(s, 'control-color', [], {crop: {x: 300, y: 30, width: 680, height: 470}});
    await escape(s);
    await tap(s, 'Edit derivative');
    await fill(s, app => app.getByRole('combobox'), 'forest');
    await picture(s, 'control-choice', [], {crop: {x: 300, y: 36, width: 680, height: 400}});
    await escape(s);
    await tap(s, 'layers'); await s.wheel(form, 300);
    await s.move({x: 700, y: 60, width: 4, height: 4});
    await picture(s, 'control-list', [], {crop: {x: 268, y: 380, width: 722, height: 240}});
    const row = await s.area('Format #3');
    await picture(s, 'list-buttons', ['Open snippet/biome-palette/soil/dirt-coarse-1-3.json', 'Format #3', 'Move #3 up', 'Move #3 down', 'Duplicate #3', 'Details #3', 'Remove #3'].map(name => [name, 'below']),
      {crop: {x: 790, y: row.y - 6, width: 200, height: 56}, zoom: 3});
    await open(s, starter);
    await tap(s, 'layers'); await tap(s, '#1'); await tap(s, 'palette'); await tap(s, 'minecraft:grass_block');
    await s.move({x: 640, y: 712, width: 4, height: 4});
    await s.wait(.8);
    await picture(s, 'control-block', [], {crop: {x: 268, y: 76, width: 722, height: 368}});
  },
  'workspace/controls-b': async s => {
    await hills(s);
    await open(s, meadows);
    await s.wheel(form, 420);
    await tap(s, 'Add lockLayers');
    await s.quiet();
    await s.move({x: 700, y: 60, width: 4, height: 4});
    await s.wait(.8);
    const near = async (target, above, height) => ({x: 268, y: (await s.area(target)).y - above, width: 722, height});
    await picture(s, 'control-switch', [], {crop: await near('lockLayers', 40, 150)});
    await open(s, dimension);
    await tap(s, 'dimensionHeight');
    await s.move({x: 700, y: 60, width: 4, height: 4});
    await s.wait(.8);
    await picture(s, 'control-range', [], {crop: await near('dimensionHeight', 6, 120)});
    await tap(s, 'dimensionHeight');
    await tap(s, 'regions');
    await s.move({x: 700, y: 60, width: 4, height: 4});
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
    await picture(s, 'comparison', [], {crop: {x: 300, y: 30, width: 682, height: 580}});
    await escape(s);
    await open(s, meadows);
    await tap(s, 'Source');
    await picture(s, 'source', [], {crop: {x: 268, y: 36, width: 1012, height: 530}});
  },
  'workspace/controls-c': async s => {
    await hills(s);
    await open(s, 'procedural/buildings/castle/watchtower.json');
    await tap(s, 'Design');
    await s.quiet();
    await s.wait(1);
    await s.move({x: 700, y: 60, width: 4, height: 4});
    await picture(s, 'design-form', [], {crop: {x: 900, y: 116, width: 380, height: 584}});
    await tap(s, 'Value of Storeys');
    await tap(s, 'Curve');
    await fill(s, number('from'), '3');
    await fill(s, number('to'), '6');
    await s.wait(.6);
    await picture(s, 'control-curve', [], {crop: {x: 300, y: 30, width: 682, height: 460}});
    await escape(s);
    await tap(s, 'New resource');
    await tap(s, 'expressions');
    await fill(s, key, 'rings');
    await tap(s, 'Create expression');
    await s.quiet();
    await tap(s, 'Design');
    await tap(s, 'Rings');
    await s.quiet();
    await s.wait(1);
    await picture(s, 'control-expression');
  },

  // 42 Blocks and references

  'workspace/pick-block': async s => {
    await hills(s);
    await open(s, starter);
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
    await open(s, starter);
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
    await open(s, 'regions/starter.json');
    await s.roll();
    await s.say('A region lists the biomes that can grow in it.');
    await s.zoom(form, 1.5);
    await s.click('landBiomes');
    await s.say('Click a name to see every biome of your pack.');
    await s.click('Edit #1');
    await s.wait(.8);
    await s.type(app => app.getByRole('combobox'), 'flower');
    await s.click('temperate/flower-forest');
    await s.quiet();
    await s.say('The region uses the other biome now. The arrow opens that file.');
    await s.mark('Open biomes/temperate/flower-forest.json', 'Open the file', {side: 'below'});
    await s.wait(1);
    await s.clear();
    await s.click('Open biomes/temperate/flower-forest.json');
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
    await open(s, 'regions/starter.json');
    await s.cut(async () => { await tap(s, 'landBiomes'); await park(s); });
    await s.roll();
    await s.say('This region has one land biome. Add item adds a second one.');
    await s.zoom(form, 1.5);
    await s.click('Add item');
    await s.wait(.6);
    await s.say('Reference points at a biome file.');
    await s.click('Reference');
    await s.quiet();
    await s.wait(.6);
    await s.zoom({x: 300, y: 240, width: 682, height: 400}, 1.5);
    await s.say('The biome you need is missing. Create biome makes it right here.');
    await s.click('Create biome');
    await s.zoom(panel, 1.5);
    await s.type(key, 'amber/pine-coast');
    await s.click('Create biome');
    await s.quiet();
    await s.whole();
    await s.say('The file exists, and the region already uses it.');
    await s.wait(1.6);
  },
  'workspace/reference-picker': async s => {
    await hills(s);
    await open(s, 'regions/wild/orchards.json');
    await tap(s, 'landBiomes');
    await tap(s, 'Edit #1');
    await s.wait(.5);
    await s.move({x: 1100, y: 640, width: 4, height: 4});
    await picture(s, 'reference-picker', [], {crop: {x: 300, y: 99, width: 682, height: 531}});
  },

  // 43 Search and history

  'workspace/search': async s => {
    await hills(s);
    await s.roll();
    await s.say('Press Control and K, on a Mac Command and K.');
    await s.press('ControlOrMeta+K');
    await s.zoom({x: 300, y: 20, width: 680, height: 420}, 1.5);
    await s.say('Type what you are looking for. A part of the name is enough.');
    await s.type(searchField, 'flower');
    await s.wait(1);
    await s.say('Settings looks inside the files as well.');
    await s.click('Settings');
    await s.type(searchField, 'landChance');
    await s.wait(1);
    await s.say('Enter opens the marked line.');
    await s.press('Enter');
    await s.quiet();
    await s.whole();
    await s.say('The file opens, and the setting is marked.');
    await s.wait(1.4);
  },
  'workspace/history': async s => {
    await hills(s);
    await open(s, dimension);
    await s.roll();
    await s.say('Every change you make becomes a revision.');
    await s.zoom(rows, 1.5);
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
    await s.say('History lists all of them. Give an important one a name.');
    await s.click('History');
    await s.zoom(panel, 1.5);
    await s.click('Name version');
    await s.type(app => app.getByPlaceholder('Before changing the coast'), 'High sea level');
    await s.click('Save version');
    await s.wait(.6);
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
    await open(s, dimension);
    await fill(s, number('landChance'), '0.3'); await s.page.keyboard.press('Enter'); await s.quiet();
    await fill(s, number('fluidHeight'), '80'); await s.page.keyboard.press('Enter'); await s.quiet();
    await tap(s, 'Search everywhere');
    await fill(s, searchField, 'meadow');
    await s.wait(.6);
    const field = await s.area(searchField), result = await s.area(app => app.getByRole('button', {name: /^Open .+ in /}).first());
    const count = app => app.getByText(/^\d+ match/), shown = Math.min(10, parseInt(await (await s.find(count)).innerText()));
    await picture(s, 'search-panel', [
      [{x: 314, y: field.y, width: 652, height: field.height}, 'right'], [await around(s, 'All', 'Actions'), 'right'], [{...result, height: 46 * shown - 2}, 'right'], [await words(s, count), 'right'],
    ], {crop: {x: 300, y: 46, width: 724, height: 632}});
    await escape(s);
    await tap(s, 'History');
    await tap(s, 'Name version');
    await fill(s, app => app.getByPlaceholder('Before changing the coast'), 'High sea level');
    await tap(s, 'Save version');
    await s.wait(.5);
    await picture(s, 'history-panel', [], {crop: {x: 268, y: 36, width: 1012, height: 384}});
    await tap(s, 'Compare Revision 1');
    await s.quiet();
    await picture(s, 'history-compare', [], {crop: {x: 300, y: 30, width: 682, height: 290}});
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
    await s.zoom({x: 0, y: 30, width: 420, height: 420}, 1.8);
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
    await s.zoom({x: 0, y: 30, width: 420, height: 420}, 1.8);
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
      ...['Create dimension', 'Open folder', 'Open ZIP', 'Connect to server', 'My templates', 'Browse blocks'].map(name => [name, 'within']),
      [{x: 14, y: 328, width: 204, height: 88}, 'foot'], [{x: 244, y: 80, width: 262, height: 612}, 'inside'], ['Use template', 'right'], [{x: 534, y: 118, width: 372, height: 28}, 'right'], [{x: 534, y: 598, width: 592, height: 52}, 'right'],
    ]);
  },
  'workspace/template': async s => {
    await hills(s);
    await open(s, meadows);
    await s.roll();
    await s.say('This biome is worth keeping for other projects.');
    await s.click('Manage resource');
    await s.zoom(panel, 1.5);
    await s.click('Save as template');
    await s.wait(.6);
    await s.say('Give it a name you will recognize later.');
    await s.type(app => app.getByLabel('Template name', {exact: true}), 'Flower meadow');
    await s.whole();
    await s.quiet();
    await s.click('Save template');
    await s.find(app => app.getByText(/^Saved Flower meadow/).first());
    await s.wait(1);
    await s.cut(async () => { await s.create('Desert', 'Red Dunes'); await tap(s, 'Overview'); await park(s); });
    await s.say('This is another project, a desert.');
    await s.wait(.6);
    await s.click('My templates');
    await s.zoom(panel, 1.5);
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
    const dialog = {x: 300, y: 30, width: 682};
    await hills(s);
    await open(s, meadows);
    await tap(s, 'Manage resource');
    await tap(s, 'Save as template');
    await s.wait(.5);
    await picture(s, 'template-save', [], {crop: {...dialog, height: 570}});
    await tap(s, 'Save template');
    await s.wait(1);
    await escape(s);
    await s.create('Desert', 'Red Dunes');
    await tap(s, 'Overview');
    await tap(s, 'My templates');
    await s.wait(.5);
    await s.move({x: 700, y: 640, width: 4, height: 4});
    await picture(s, 'template-list', [], {crop: {...dialog, height: 190}});
    await tap(s, app => app.getByText('Meadows', {exact: true}).first());
    await s.quiet();
    await s.wait(1);
    await s.move({x: 700, y: 640, width: 4, height: 4});
    await picture(s, 'template-open', [], {crop: {...dialog, height: 440}});
    await tap(s, 'Back');
    await tap(s, 'Browse Iris templates');
    await tap(s, app => app.getByRole('button', {name: 'Regions', exact: true}).last());
    await s.wait(1);
    await picture(s, 'iris-templates', [], {crop: {...dialog, height: 666}});
  },

  // 45 Check and export

  'workspace/repair': async s => {
    await hills(s);
    await open(s, meadows);
    await tap(s, 'Manage resource'); await tap(s, 'Delete'); await tap(s, 'Delete resource');
    await s.quiet();
    await park(s);
    await s.wait(.8);
    await s.roll();
    await s.say('A red sign means the pack has a mistake that must be fixed.');
    await s.mark('Project issues', 'Mistake', {side: 'left'});
    await s.wait(.6);
    await s.click('Project issues');
    await s.zoom({x: 300, y: 20, width: 680, height: 420}, 1.5);
    await s.say('A region needs a biome that somebody deleted.');
    await s.wait(1);
    await s.say('Repair helps you choose another biome.');
    await s.click('Repair');
    await s.click('Choose replacement');
    await s.wait(.6);
    await s.click('biomes/temperate/flower-forest.json');
    await s.wait(1);
    await s.click('Apply replacement');
    await s.quiet();
    await s.whole();
    await s.say('The sign is gone. The pack is ready to export.');
    await s.wait(1.6);
  },
  'workspace/export-pictures': async s => {
    const dialog = {x: 300, y: 30, width: 682};
    await hills(s);
    await tap(s, 'Export dimension');
    await s.quiet();
    await s.move({x: 700, y: 640, width: 4, height: 4});
    await picture(s, 'export-page', [
      [await around(s, 'Save ZIP', 'Region screenshot'), 'right'], [await words(s, 'Local reference checks passed.'), 'right'],
      [{...await s.area(app => app.getByRole('button', {name: /^Design observations/})), width: 200}, 'right'],
    ], {crop: {x: 250, y: 36, width: 760, height: 254}, zoom: 1.6});
    await tap(s, 'Git handoff');
    await s.wait(.8);
    await picture(s, 'export-git', [], {crop: {...dialog, height: 205}});
    await escape(s);
    await tap(s, 'Region screenshot');
    await s.quiet();
    await s.wait(2);
    await picture(s, 'export-screenshot', [], {crop: {...dialog, height: 670}});
    await escape(s);
    await wrongBlock(s);
    await open(s, meadows);
    await tap(s, 'Manage resource'); await tap(s, 'Delete'); await tap(s, 'Delete resource');
    await s.quiet();
    await tap(s, 'Project issues');
    await s.wait(.5);
    await s.move({x: 1100, y: 640, width: 4, height: 4});
    await picture(s, 'issues', [], {crop: {...dialog, height: 190}});
    await tap(s, 'Repair');
    await s.wait(.5);
    await picture(s, 'repair-panel', [], {crop: {...dialog, height: 236}});
  },

  // 46 Shortcuts

  'workspace/keys': async s => {
    await hills(s);
    await s.roll();
    await s.say('One key opens one view. 3 is the height of the land.');
    await s.press('3');
    await s.quiet();
    await s.wait(.6);
    await s.say('S turns the shading off and on.');
    await s.press('s', {shown: 'S'});
    await s.press('s', {shown: 'S'});
    await s.say('5 is the land in 3D.');
    await s.press('5');
    await s.cut(() => s.quiet());
    await s.wait(1);
    await s.say('Control and K opens the search, on a Mac Command and K.');
    await s.press('ControlOrMeta+K');
    await s.type(searchField, 'meadows');
    await s.press('Enter');
    await s.quiet();
    await s.say('1 brings the map back.');
    await s.press('1');
    await s.quiet();
    await s.wait(1.2);
  },
  'workspace/keys-picture': async s => {
    await hills(s);
    await s.page.keyboard.press('/');
    await s.wait(.6);
    await picture(s, 'shortcuts', [], {crop: {x: 386, y: 30, width: 508, height: 672}});
  },
};
