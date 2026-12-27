// Lessons 17 to 21 of the course: plants, structures, creatures, checks and the first walk in Minecraft.
const {join} = require('node:path');

/** Clicks through a list of controls quickly, for the parts of a scene that nobody films. */
async function go(s, ...targets) {
  for (const target of targets) {
    await (await s.find(target)).click();
    await s.wait(.25);
  }
  await s.quiet();
}

/** Puts a value into a field quickly. */
async function put(s, target, value) {
  const field = await s.find(target);
  await field.fill(value);
  await field.press('Enter');
  await s.wait(.4);
  await s.quiet();
}

/** The button with exactly this name. */
const button = name => app => app.getByRole('button', {name, exact: true}).first();

/** The topmost button with this name, for lists that lie over a page with the same words. */
const last = name => app => app.getByRole('button', {name, exact: true}).last();

/** The last field to type in with this name, which is the one in an open dialog. */
const typed = name => app => app.getByLabel(name, {exact: true}).last();

/** The topmost piece of text with exactly these words. */
const words = text => app => app.getByText(text, {exact: true}).last();

/** An entry in an open list of choices, and the search field above the list. */
const option = name => app => app.getByRole('option', {name}).first();
const search = app => app.getByRole('combobox').first();

/** Opens something in Pack by its name, and one of its tabs, off camera. */
async function entry(s, kind, name, ...tabs) {
  await go(s, 'Pack');
  if (await s.has(button('Back to Pack'))) await go(s, 'Back to Pack');
  await go(s, button(kind), ...(name ? [`Open ${name}`] : []), ...tabs.map(button));
}

/** Starts something new in Pack, off camera. */
async function fresh(s, kind) {
  await go(s, 'Pack');
  if (await s.has(button('Back to Pack'))) await go(s, 'Back to Pack');
  await go(s, 'New', last(kind));
}

/** Makes the dungeon of lesson 18 and places it, off camera. */
async function crypt(s) {
  await fresh(s, 'Dungeon');
  await (await s.find(typed('Name'))).fill('Old crypt');
  await go(s, 'Choose start', option(/^Crypt/), last('Create'), last('Placement'), 'Add placement', option('Pine Coast'));
  await put(s, 'Pine Coast 1 spacing', '24');
}

/** Opens something in Pack in front of the camera. */
async function show(s, kind, name, ...tabs) {
  await s.click('Pack');
  if (await s.has(button('Back to Pack'))) await s.click('Back to Pack');
  await s.click(button(kind));
  if (name) await s.click(`Open ${name}`);
  await s.quiet();
  for (const tab of tabs) await s.click(button(tab));
  await s.quiet();
}

/** Searches an open list of choices and takes one. */
async function take(s, text, name = text) {
  await s.type(search, text);
  await s.wait(.4);
  await s.click(option(name));
}

/** The drawing of the land beside the settings of a biome, and the larger one in Object placement. */
const sketch = {x: 330, y: 170, width: 540, height: 430}, trial = {x: 168, y: 150, width: 640, height: 408};

/** What you see while you walk around in that drawing. */
const view = {x: 304, y: 152, width: 592, height: 490};

/** Opens a biome where its land is designed. */
const biome = (s, name) => entry(s, 'Biomes', name, 'Design', 'Geography');

/** Stands in the land of the open biome and takes a picture of what is seen. */
async function stand(s, name) {
  await go(s, 'Walk around');
  await s.wait(1.5);
  await s.quiet();
  for (let turn = 0; turn < 6; turn++) await s.drag(view, 150, 0, {x: .3, seconds: .5});
  await s.wait(.7);
  await s.still(name, [], {crop: {...view, y: view.y + 74, height: view.height - 74}, pad: 0});
  await s.page.keyboard.press('Escape');
  await s.wait(.5);
}

/** Makes the slim pine that lesson 17 builds. */
async function makePine(s) {
  await fresh(s, 'Tree');
  await (await s.find('Name')).fill('Pine');
  await go(s, 'Choose start', option('Tall spruce'), last('Create'), 'Select parts.0.children.0', 'Remove part');
  await s.wait(.5);
}

/** Makes the foxes that lesson 19 puts into the forest. */
async function foxes(s) {
  await fresh(s, 'Spawn group');
  await go(s, 'Spawn templates', 'Woodland foxes');
  await (await s.find(typed('Name'))).fill('Foxes');
  await go(s, 'Spawn in', option('Pine Forest'), 'Create linked resources');
  await s.wait(.5);
}

/** The file with the wooden tower of lesson 18. The scene that builds the plants saves it. */
const lookout = join(process.env.IRIS_FILM_PACKS || join(process.env.IRIS_FILM_CACHE || '.cache/film', 'packs'), 'lookout.schem');

/** Brings the wooden tower into the pack. */
async function importLookout(s) {
  await go(s, 'Pack', 'New');
  await s.choose(last('Object'), lookout);
  await s.quiet();
  await go(s, 'Import 1 object');
  await s.wait(.5);
}

/** Copies a structure from the library into the pack and gives it to a biome. */
async function addStructure(s, name, home) {
  await go(s, 'Overview', 'My templates', 'Browse Iris templates', button('Structures'));
  await (await s.find('Find an Iris template')).fill(name);
  await s.wait(.5);
  await go(s, `Use ${name}`, 'Choose placement', option(home), 'Add to project');
  await s.wait(.5);
}

/** Makes the sheep with their own drop, from lesson 19. */
async function sheep(s) {
  await go(s, 'Create spawn group', 'Grazing sheep');
  await (await s.find(typed('Name'))).fill('Sheep');
  await go(s, 'Spawn in', option('Meadow'), 'Replace vanilla drops', 'Create linked resources');
  await entry(s, 'Loot', 'Sheep drops', 'Design');
  await go(s, 'Add item');
  await (await s.find(search)).fill('mutton');
  await s.wait(.6);
  await go(s, option('mutton'));
  await put(s, 'maxPicked', '2');
}

/** The line under Object placement that appears when both regions are compared. */
const changed = app => app.getByText(/changed block/);

/** Makes the loot table for the chest in the lookout, from lesson 19. */
async function lookoutLoot(s) {
  await entry(s, 'Loot');
  await go(s, 'New loot table');
  await (await s.find('Name')).fill('Lookout chest');
  await go(s, last('Create'), button('Design'), 'Add supplies');
  await put(s, 'maxPicked', '4');
  await put(s, 'minPicked', '2');
  await put(s, 'maxTries', '8');
}

/** Where the middle of the fixed lookout goes, from lesson 18. */
const spot = [['x', '567'], ['y', '102'], ['z', '288']];

/** Puts one lookout at a fixed spot of the dimension, from lesson 18. */
async function fixedLookout(s) {
  await entry(s, 'Dimension', '', 'Settings');
  await (await s.find('Find a setting')).fill('static'); await s.wait(.5);
  await go(s, 'Add staticObjects', 'Add item');
  await s.wait(.7);
  await go(s, 'Edit object', option('Lookout'), 'Edit position');
  for (const [axis, value] of spot) {
    await go(s, `Add ${axis}`);
    await put(s, app => app.locator(`input[aria-label="${axis}"]`), value);
  }
}

/** Puts the loot table of the lookout into the settings of the dimension, from lesson 19. */
async function dimensionLoot(s) {
  await entry(s, 'Dimension', '', 'Settings');
  await (await s.find('Find a setting')).fill('loot'); await s.wait(.5);
  await go(s, 'Add loot', 'Add tables'); await s.wait(.7);
}

module.exports = {
  'course2/ferns': async s => {
    await s.load('course-6');
    await s.roll();
    await s.say('The pine forest is still bare. Open its design in Pack.');
    await show(s, 'Biomes', 'Pine Forest', 'Design', 'Geography');
    await s.say('Ground cover is a small set of plants that belong together.');
    await s.click('Add ground cover');
    await s.click(option('Forest ferns'));
    await s.quiet();
    await s.say('Ferns and grass now stand on the land in the picture.');
    await s.mark('Cover 1 chance', 'How much ground gets a plant');
    await s.say('0.24 fills 24 of 100 blocks. Make the forest floor thicker.');
    await s.type('Cover 1 chance', '0.4', {enter: true});
    await s.quiet();
    await s.say('Walk around puts you on the ground to look at it.');
    await s.click('Walk around');
    await s.quiet();
    await s.wait(.5);
    await s.drag(view, 680, 0, {x: .08, seconds: 2.2});
    await s.press('w', {hold: 1.5});
    await s.wait(1);
  },
  'course2/ferns-pictures': async s => {
    await s.load('course-6');
    await biome(s, 'Pine Forest');
    await go(s, 'Add ground cover', option('Forest ferns'));
    await s.page.mouse.move(400, 520); await s.wait(.6);
    await s.still('course2/cover-panel', [
      ['Add ground cover', 'Adds one more set of plants'],
      ['Choose Cover 1 partOf', 'Where the plants stand'],
      ['Cover 1 chance', 'How much ground gets a plant'],
      ['Add Cover 1 palette block', 'Adds a plant to the mix'],
      ['Cover 1 stackMin', 'How many blocks high'],
      ['Choose Cover 1 style', 'How the plants spread'],
      ['Remove cover 1', 'Takes the whole set away'],
    ]);
    for (const [value, name] of [['0.05', 'ferns-few'], ['0.6', 'ferns-many']]) {
      await put(s, 'Cover 1 chance', value); await s.wait(1); await s.quiet();
      await stand(s, `course2/${name}`);
    }
  },
  'course2/flowers': async s => {
    await s.load('course-6');
    await biome(s, 'Meadow');
    await s.wheel(sketch, -1500, {turns: 16});
    await s.quiet();
    await s.roll();
    await s.say('A meadow needs grass first. Add Meadow grass.');
    await s.click('Add ground cover');
    await s.click(option('Meadow grass'));
    await s.quiet();
    await s.say('Add Wildflowers as a second set.');
    await s.click('Add ground cover');
    await s.click(option('Wildflowers'));
    await s.quiet();
    await s.wait(1);
    await s.quiet();
    await s.say('The flowers are spread evenly. Real meadows have patches.');
    await s.wait(1);
    await s.click('Choose Cover 2 style');
    await take(s, 'SIMPLEX', /^SIMPLEX(?!_)/);
    await s.wait(1);
    await s.quiet();
    await s.say('SIMPLEX makes patches, but 0.15 is too low. The flowers are gone.');
    await s.wait(1.5);
    await s.type('Cover 2 chance', '0.3', {enter: true});
    await s.wait(1);
    await s.quiet();
    await s.say('With chance 0.3 the patches appear.');
    await s.wait(2);
    await s.say('Spread zoom 0.7 makes them smaller, about ten blocks wide.');
    await s.type('Cover 2 style zoom', '0.7', {enter: true});
    await s.wait(1);
    await s.quiet();
    await s.wait(1.5);
    await s.say('Patch fill 0.9 packs the middle of the patches.');
    await s.type('Cover 2 patchFill', '0.9', {enter: true});
    await s.wait(1);
    await s.quiet();
    await s.wait(2.5);
  },
  'course2/patch-fill-pictures': async s => {
    const land = {x: 330, y: 194, width: 540, height: 430};
    await s.create('Rolling hills', 'Amber Hills');
    await biome(s, 'Rolling hills');
    await go(s, 'Add ground cover', option('Wildflowers'), 'Choose Cover 1 style');
    await (await s.find(search)).fill('SIMPLEX'); await s.wait(.5);
    await go(s, option(/^SIMPLEX(?!_)/)); await put(s, 'Cover 1 style zoom', '0.7'); await put(s, 'Cover 1 chance', '0.3');
    await s.wheel(land, -1100, {turns: 12});
    for (const [value, name] of [['0.05', 'patch-fill-low'], ['1', 'patch-fill-high']]) {
      await put(s, 'Cover 1 patchFill', value); await s.wait(1); await s.quiet();
      await s.still(`course2/${name}`, [], {crop: land, pad: 0});
    }
  },
  'course2/pine': async s => {
    await s.load('course-6');
    await s.roll();
    await s.say('A tree is something new in the pack. New is the plus beside the search.');
    await s.click('Pack');
    await s.click('New');
    await s.click(last('Tree'));
    await s.say('Give it a name.');
    await s.type('Name', 'Pine');
    await s.say('Tall spruce is a good start for a pine.');
    await s.click('Choose start');
    await s.click(option('Tall spruce'));
    await s.click(last('Create'));
    await s.quiet();
    await s.say('Hierarchy shows the parts: a stem, branches and a crown.');
    await s.click('Select parts.0.children.0');
    await s.say('A pine is slim. Take the branches away.');
    await s.click('Remove part');
    await s.quiet();
    await s.say('One recipe makes six different trees, so the forest looks natural.');
    await s.click('Variant 2');
    await s.quiet();
    await s.wait(1);
  },
  'course2/forest': async s => {
    await s.load('course-6');
    await makePine(s);
    await s.page.mouse.move(700, 660); await s.wait(.5);
    await s.still('course2/pine-designer', [
      ['New template', 'Starts another recipe'],
      ['Select parts.0', 'The parts of the tree'],
      ['Variant 0', 'The different trees it makes'],
      [last('Placement'), 'Puts the tree into the world'],
    ]);
    await s.roll();
    await s.say('The tree exists, but nothing uses it yet. Open Placement.');
    await s.click(last('Placement'));
    await s.click('Place object');
    await s.say('Choose the biome where it grows.');
    await s.click(option('Pine Forest'));
    await s.quiet();
    await s.say('The picture follows every number you type.');
    await s.wait(1);
    await s.say('Chance per chunk 1 means that every chunk gets trees.');
    await s.type('Chance per chunk', '1', {enter: true});
    await s.quiet();
    await s.say('Density per chunk is how many it tries to plant there.');
    await s.type('Density per chunk', '3', {enter: true});
    await s.quiet();
    await s.wait(1);
    await s.say('Add placement writes it into the pine forest.');
    await s.click('Add placement');
    await s.quiet();
    await s.wait(1);
  },
  'course2/forest-pictures': async s => {
    await s.load('course-6');
    await makePine(s);
    await go(s, last('Placement'), 'Place object', option('Pine Forest')); await s.wait(1.5); await s.quiet();
    await put(s, 'Chance per chunk', '1'); await s.wait(1); await s.quiet();
    await s.still('course2/forest-thin', [], {crop: trial, pad: 0});
    await put(s, 'Density per chunk', '3'); await s.wait(1.5); await s.quiet();
    await s.still('course2/placement-panel', [
      ['Chance per chunk', 'How many chunks get this object'],
      ['Spacing', 'Smallest distance between two'],
      ['Density per chunk', 'Tries inside one chunk'],
      [last('Ground'), 'What it stands on'],
      ['CENTER_HEIGHT', 'How it meets a slope'],
      ['Add placement', 'Writes it into the biome'],
    ]);
    await put(s, 'Density per chunk', '6'); await s.wait(1.5); await s.quiet();
    await s.still('course2/forest-thick', [], {crop: trial, pad: 0});
    await put(s, 'Spacing', '24'); await s.wait(1.5); await s.quiet();
    await s.still('course2/forest-spaced', [], {crop: trial, pad: 0});
  },
  'course2/rocks': async s => {
    await s.load('course-6');
    await s.roll();
    await s.say('Studio brings hundreds of finished recipes. They are under My templates.');
    await s.click('Overview');
    await s.click('My templates');
    await s.click('Browse Iris templates');
    await s.click(button('Recipes'));
    await s.type('Find an Iris template', 'boulder');
    await s.wait(.5);
    await s.click('Use Boulder nest · Frost');
    await s.quiet();
    await s.say('Place in puts it straight into a biome. Choose the highlands.');
    await s.click('Choose placement');
    await s.click(option('Highlands'));
    await s.click('Add to project');
    await s.quiet();
    await s.say('The boulder is in your pack now, and the highlands use it.');
    await s.wait(1);
  },
  'course2/kelp': async s => {
    await s.load('course-6');
    await s.roll();
    await s.say('The sea floor is bare. Open the design of the sea.');
    await show(s, 'Biomes', 'Sea', 'Design', 'Geography');
    await s.say('Add a set of plants and change it.');
    await s.click('Add ground cover');
    await s.click(option('Meadow grass'));
    await s.quiet();
    await s.say('Place decides where the plant stands. Choose SEA_FLOOR.');
    await s.click('Choose Cover 1 partOf');
    await s.click(option('SEA_FLOOR'));
    await s.quiet();
    await s.say('Grass does not grow under water. Change the block to kelp.');
    await s.click('Choose Cover 1 palette 1 block');
    await s.type('Find a block', 'kelp');
    await s.wait(.6);
    await s.click(words('kelp plant'));
    await s.click('Use block');
    await s.quiet();
    await s.say('Stack makes it tall: from 3 to 12 blocks.');
    await s.type('Cover 1 stackMin', '3', {enter: true});
    await s.type('Cover 1 stackMax', '12', {enter: true});
    await s.type('Cover 1 chance', '0.1', {enter: true});
    await s.quiet();
    await s.say('The sketch leaves out plants under water. Minecraft shows them.');
    await s.wait(1);
  },
  'course2/remove': async s => {
    await s.load('course-6');
    await biome(s, 'Meadow');
    await go(s, 'Add ground cover', option('Meadow grass'), 'Add ground cover', option('Mushrooms'));
    await s.wheel(sketch, -1500, {turns: 16}); await s.quiet();
    await s.roll();
    await s.say('Mushrooms do not belong in a meadow. The X takes the set away.');
    await s.click('Remove cover 2');
    await s.quiet();
    await s.wait(1);
    await s.say('Undo at the top brings it back if you change your mind.');
    await s.click('Undo');
    await s.quiet();
    await s.wait(1);
    await s.say('Redo repeats the change.');
    await s.click('Redo');
    await s.quiet();
    await s.wait(1);
  },
  'course2/lookout-import': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await s.roll();
    await s.say('A building of your own comes in as a schematic.');
    await s.click('Pack');
    await s.click('New');
    await s.say('Choose Object, then the file on your computer.');
    await s.choose(last('Object'), lookout);
    await s.quiet(); await s.wait(.8);
    await s.say('This tower is 15 blocks tall. Its name comes from the file.');
    await s.click('Import 1 object');
    await s.quiet(); await s.wait(.6);
    await s.say('Turn it with the right mouse button to look at every side.');
    await s.drag({x: 560, y: 180, width: 280, height: 260}, 160, 10, {button: 'right', seconds: 1.6});
    await s.wait(1);
  }},
  'course2/lookout-place': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await importLookout(s);
    await go(s, 'Views');
    await s.roll();
    await s.say('Open your lookout in Pack.');
    await show(s, 'Objects', 'Lookout', 'Design');
    await s.say('Place object spreads it over a biome, like the pines.');
    await s.click('Place object');
    await s.click(option('Highlands'));
    await s.quiet();
    await s.say('One chunk in ten is far too many. Take one in two hundred.');
    await s.type('Chance per chunk', '0.005', {enter: true});
    await s.quiet();
    await s.say('Spacing 128 keeps them at least 128 blocks apart.');
    await s.type('Spacing', '128', {enter: true});
    await s.quiet();
    await s.say('Focus changed blocks jumps to one lookout.');
    await s.click('Focus changed blocks');
    await s.cut(async () => { await s.find(changed, {limit: 240}); await s.wait(2); await s.quiet(); });
    await s.wait(.5);
    await s.say('Drag with the right mouse button to see it from the side.');
    await s.drag(trial, -300, -80, {button: 'right', x: .7, y: .6, seconds: 2.2});
    await s.quiet(); await s.wait(1);
    await s.say('One side sinks into the slope. VACUUM shapes the land to fit.');
    await s.click(words('VACUUM'));
    await s.quiet(); await s.wait(1);
    await s.say('The sketch leaves that out. Minecraft shows it.');
    await s.wait(1);
    await s.click('Add placement');
    await s.quiet(); await s.wait(1);
  }},
  'course2/lookout-fixed': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await importLookout(s);
    await s.roll();
    await s.say('One building at an exact spot belongs to the dimension itself.');
    await show(s, 'Dimension', '', 'Settings');
    await s.say('Look for static. staticObjects holds everything with a fixed place.');
    await s.type('Find a setting', 'static');
    await s.click('Add staticObjects');
    await s.quiet();
    await s.click('Add item');
    await s.quiet();
    await s.wait(1.2);
    await s.say('Choose the lookout as the object.');
    await s.click('Edit object');
    await s.click(option('Lookout'));
    await s.quiet();
    await s.say('Open position and type where the middle of the lookout goes.');
    await s.click('Edit position');
    await s.wait(.7);
    for (const [axis, value] of spot) {
      await s.click(`Add ${axis}`);
      await s.type(app => app.locator(`input[aria-label="${axis}"]`), value, {enter: true});
    }
    await s.wait(1);
  }},
  'course2/henge': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await s.roll();
    await s.say('Structures are built from several parts. Take a ready-made one.');
    await s.click('Overview');
    await s.click('My templates');
    await s.click('Browse Iris templates');
    await s.click(button('Structures'));
    await s.type('Find an Iris template', 'henge');
    await s.wait(.5);
    await s.click('Use Northern henge');
    await s.quiet();
    await s.say('The list names everything this stone circle brings with it.');
    await s.wait(.8);
    await s.click('Choose placement');
    await s.click(option('Meadow'));
    await s.click('Add to project');
    await s.quiet();
    await s.say('The structure is in your pack. Preview shows it large.');
    await s.click(button('Preview'));
    await s.quiet();
    await s.wait(1);
    await s.drag(sketch, 60, 4, {button: 'right', seconds: 1.4});
    await s.wait(1);
  }},
  'course2/henge-map': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await addStructure(s, 'Northern henge', 'Meadow');
    await go(s, 'Views');
    await s.roll();
    await s.say('How often it stands in the world is part of its design. Open Placement.');
    await show(s, 'Structures', 'Northern henge', 'Design');
    await s.click(last('Placement'));
    await s.quiet();
    await s.zoom({x: 500, y: 50, width: 780, height: 500}, 1.5);
    await s.say('The meadows are light green. Two orange dots lie in them.');
    await s.wait(1.5);
    await s.say('Spacing 32 is one try in 32 by 32 chunks. Smaller gives more.');
    await s.type('Meadow 1 spacing', '12', {enter: true});
    await s.quiet();
    await s.wait(1);
    await s.say('Every orange dot is a place where a stone circle may stand.');
    await s.wait(1.5);
    await s.whole();
    await s.say('View in 3D shows the land in that place.');
    await s.click('View in 3D');
    await s.quiet();
    await s.wait(1.5);
  }},
  'course2/henge-pictures': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await addStructure(s, 'Northern henge', 'Meadow');
    await entry(s, 'Structures', 'Northern henge', 'Design'); await go(s, last('Placement')); await s.wait(1.5); await s.quiet();
    const map = app => app.getByRole('img', {name: /Structure distribution/});
    await s.still('course2/henge-32', [], {crop: map, pad: 0});
    await put(s, 'Meadow 1 spacing', '12'); await s.wait(1.5); await s.quiet();
    await s.page.mouse.move(700, 660); await s.wait(.5);
    await s.still('course2/structure-panel', [
      [map, 'Where one may stand'],
      ['Add placement', 'Uses the structure in one more place'],
      ['Meadow 1 spacing', 'How far apart, in chunks'],
      ['Meadow 1 separation', 'Smallest distance, in chunks'],
      ['Choose Meadow 1 anchor', 'On the ground or below'],
      ['Remove from Meadow', 'Takes it out of this biome'],
    ]);
    await s.still('course2/henge-12', [], {crop: map, pad: 0});
  }},
  'course2/dungeon': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await go(s, 'Pack');
    await s.roll();
    await s.say('New makes a dungeon from a template.');
    await s.click('New');
    await s.click(last('Dungeon'));
    await s.type(typed('Name'), 'Old crypt');
    await s.click('Choose start');
    await s.wait(.4);
    await s.click(option(/^Crypt/));
    await s.click(last('Create'));
    await s.quiet();
    await s.say('These are the kinds of rooms that Iris builds for a crypt.');
    await s.wait(1.5);
    await s.say('Place it in the whole dimension.');
    await s.click(last('Placement'));
    await s.quiet();
    await s.click('Add placement');
    await s.wait(.4);
    await s.click(option('Pine Coast'));
    await s.quiet();
    await s.say('Every orange dot is a place where Iris may dig a crypt.');
    await s.type('Pine Coast 1 spacing', '24', {enter: true});
    await s.quiet();
    await s.wait(2);
  }},
  'course2/foxes': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await s.roll();
    await s.say('Animals come from a spawn group. Make one in Pack.');
    await s.click('Pack');
    await s.click('New');
    await s.click(last('Spawn group'));
    await s.click('Spawn templates');
    await s.quiet();
    await s.say('A preset fills in everything. Woodland foxes suit a pine forest.');
    await s.click('Woodland foxes');
    await s.type(typed('Name'), 'Foxes');
    await s.say('Spawn in decides where they live.');
    await s.click('Spawn in');
    await s.click(option('Pine Forest'));
    await s.quiet();
    await s.say('The blue strip shows the hours when foxes may appear.');
    await s.wait(.6);
    await s.click('Create linked resources');
    await s.quiet();
    await s.say('Studio made the fox and the spawner that brings it.');
    await s.wait(1.5);
  }},
  'course2/foxes-pictures': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await foxes(s);
    await s.page.mouse.move(700, 660); await s.wait(.5);
    await s.still('course2/spawner', []);
    await s.still('course2/spawner-panel', [
      [{x: 954, y: 314, width: 184, height: 32}, 'The hours'],
      ['Entity 1', 'Which creature, and how many'],
      [{x: 1089, y: 197, width: 178, height: 26}, 'How many a chunk may hold'],
      ['Light min', 'How bright it may be'],
      ['Add maximum rate', 'How often it may happen'],
      ['Assign spawner', 'Adds it to another biome'],
    ]);
  }},
  'course2/sheep': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await foxes(s);
    await s.roll();
    await s.say('These sheep get a drop of their own. Start with Grazing sheep.');
    await s.click('Create spawn group');
    await s.click('Grazing sheep');
    await s.type(typed('Name'), 'Sheep');
    await s.click('Spawn in');
    await s.click(option('Meadow'));
    await s.quiet();
    await s.say('Replace vanilla drops swaps the normal drops for a loot table.');
    await s.click('Replace vanilla drops');
    await s.click('Create linked resources');
    await s.quiet();
    await s.say('The loot table is a part of its own. Open it.');
    await show(s, 'Loot', 'Sheep drops', 'Design');
    await s.say('Add item puts one more thing into it.');
    await s.click('Add item');
    await take(s, 'mutton');
    await s.quiet();
    await s.say('Two picks, so that one sheep can drop both.');
    await s.type('maxPicked', '2', {enter: true});
    await s.quiet();
    await s.wait(1);
  }},
  'course2/chest': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await foxes(s);
    await sheep(s);
    await go(s, 'Views');
    await s.roll();
    await s.say('The chest in the lookout is empty. Make a loot table for it.');
    await show(s, 'Loot');
    await s.click('New loot table');
    await s.type('Name', 'Lookout chest');
    await s.click(last('Create'));
    await s.quiet();
    await s.click(button('Design'));
    await s.quiet();
    await s.say('Add supplies fills in bread, torches and iron.');
    await s.click('Add supplies');
    await s.quiet();
    await s.say('Two to four picks make a well-filled chest.');
    await s.type('maxPicked', '4', {enter: true});
    await s.type('minPicked', '2', {enter: true});
    await s.type('maxTries', '8', {enter: true});
    await s.quiet();
    await s.say('Every chest in the dimension looks into the dimension for its loot.');
    await show(s, 'Dimension', '', 'Settings');
    await s.type('Find a setting', 'loot');
    await s.wait(.5);
    await s.click('Add loot');
    await s.wait(.7);
    await s.say('Add tables. Studio fills in the table for the lookout.');
    await s.click('Add tables');
    await s.quiet();
    await s.move({x: 1000, y: 600, width: 200, height: 60});
    await s.wait(1.5);
  }},
  'course2/chest-pictures': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await foxes(s);
    await sheep(s);
    await lookoutLoot(s);
    await s.page.mouse.move(700, 660); await s.wait(.5);
    await s.still('course2/loot-table', [
      ['Add item', 'One more item'],
      ['Add supplies', 'Bread, torches and iron at once'],
      ['Drop 1 minAmount', 'How many you get'],
      ['Drop 1 rarity', 'How rare it is'],
      ['maxPicked', 'How many entries are picked'],
      ['maxTries', 'How often Iris rolls'],
    ]);
  }},
  'course2/issues': {after: 'course2/creatures-pack', play: async s => {
    await s.load('course-9');
    await entry(s, 'Terrain shapes', 'Hills');
    await s.roll();
    await s.say('This terrain shape makes the forest hills. See what happens without it.');
    await s.click('Delete resource');
    await s.wait(.5);
    await s.click('Delete');
    await s.quiet();
    await s.say('The sign at the top turns red: something in the pack is broken.');
    await s.click('Project issues');
    await s.wait(1);
    await s.say('The line names what is missing and how many biomes need it. Repair helps to fix it.');
    await s.click('Repair');
    await s.wait(1);
    await s.press('Escape');
    await s.say('Here Undo is quicker. The shape is back and the sign is gone.');
    await s.click('Undo');
    await s.quiet();
    await s.wait(1);
  }},
  'course2/issues-pictures': {after: 'course2/creatures-pack', play: async s => {
    await s.load('course-9');
    await entry(s, 'Terrain shapes', 'Hills'); await go(s, 'Delete resource', 'Delete', 'Project issues'); await s.wait(.5);
    await s.still('course2/issues', [
      [app => app.getByText(/errors? ·/), 'Errors stop the pack, warnings are advice'],
      [{x: 342, y: 146, width: 556, height: 37}, 'Shows the biomes that need it', 'end'],
      ['Repair', 'Chooses another shape or makes a new one'],
    ]);
    await s.press('Escape'); await go(s, 'Undo');
    await go(s, 'Export dimension'); await s.wait(.5);
    await s.still('course2/export', [
      ['Save ZIP', 'The pack for your server'],
      ['Save as template', 'A starting point for other dimensions'],
      ['Git handoff', 'For people who use Git'],
      ['Region screenshot', 'A picture of the land'],
      [app => app.getByText('Local reference checks passed.'), 'The result of the check'],
    ]);
  }},
  'course2/export-zip': {after: 'course2/creatures-pack', play: async s => {
    await s.load('course-9');
    await s.roll();
    await s.say('Open Export at the bottom right, or press Ctrl and S.');
    await s.click('Export dimension');
    await s.quiet();
    await s.say('Green means that everything the pack names is there.');
    await s.mark(app => app.getByText('Local reference checks passed.'), 'Ready to save');
    await s.say('Save ZIP downloads the whole pack.');
    const [zip] = await Promise.all([s.page.waitForEvent('download'), s.click('Save ZIP')]);
    await zip.cancel();
    await s.wait(1.5);
  }},
  'course2/history': {after: 'course2/creatures-pack', play: async s => {
    await s.load('course-9');
    await go(s, 'History', 'Name version');
    await (await s.find('Version name')).fill('Before the storm hills');
    await go(s, 'Save version');
    await biome(s, 'Highlands');
    await put(s, 'Terrain 1 max', '272');
    await go(s, 'History', app => app.getByText('Before the storm hills', {exact: true}).first());
    await s.page.mouse.move(700, 660); await s.wait(1);
    await s.still('course2/history', []);
  }},
  'course2/versions': {after: 'course2/creatures-pack', play: async s => {
    await s.load('course-9');
    await go(s, 'History');
    await s.roll();
    await s.say('History remembers your steps. Give a good state a name.');
    await s.click('Name version');
    await s.type('Version name', 'Before the storm hills');
    await s.click('Save version');
    await s.quiet();
    await s.say('Now try something wild: highlands twice as high.');
    await show(s, 'Biomes', 'Highlands', 'Design', 'Geography');
    await s.type('Terrain 1 max', '272', {enter: true});
    await s.quiet(); await s.wait(1);
    await s.say('Too much. Open History and choose the version you named.');
    await s.click('History');
    await s.quiet();
    await s.click(app => app.getByText('Before the storm hills', {exact: true}).first());
    await s.wait(1);
    await s.say('It lists what is different. Restore version brings the old state back.');
    await s.click('Restore version');
    await s.quiet();
    await s.wait(1);
  }},
  'course2/plants-pack': async s => {
    await s.load('course-6');
    await biome(s, 'Pine Forest');
    await go(s, 'Add ground cover', option('Forest ferns')); await put(s, 'Cover 1 chance', '0.4');
    await biome(s, 'Meadow');
    await go(s, 'Add ground cover', option('Meadow grass'), 'Add ground cover', option('Wildflowers'));
    await go(s, 'Choose Cover 2 style'); await (await s.find(search)).fill('SIMPLEX'); await s.wait(.5);
    await go(s, option(/^SIMPLEX(?!_)/)); await put(s, 'Cover 2 style zoom', '0.7'); await put(s, 'Cover 2 chance', '0.3');
    await biome(s, 'Sea');
    for (const [n, block, low, high, chance] of [[1, 'kelp_plant', '3', '12', '0.1'], [2, 'seagrass', '1', '1', '0.3']]) {
      await go(s, 'Add ground cover', option('Meadow grass'), `Choose Cover ${n} partOf`, option('SEA_FLOOR'), `Choose Cover ${n} palette 1 block`);
      await (await s.find('Find a block')).fill(block.split('_')[0]); await s.wait(.6);
      await go(s, words(block.replace('_', ' ')), 'Use block');
      await put(s, `Cover ${n} stackMin`, low); await put(s, `Cover ${n} stackMax`, high); await put(s, `Cover ${n} chance`, chance);
    }
    await makePine(s);
    for (const [home, chance, density] of [['Pine Forest', '1', '3'], ['Highlands', '0.3', '1']]) {
      await entry(s, 'Trees', 'Pine', 'Design');
      await go(s, last('Placement'), 'Place object', option(home));
      await put(s, 'Chance per chunk', chance); await put(s, 'Density per chunk', density);
      await go(s, 'Add placement'); await s.wait(1);
    }
    await go(s, 'Overview', 'My templates', 'Browse Iris templates', button('Recipes'));
    await (await s.find('Find an Iris template')).fill('boulder'); await s.wait(.5);
    await go(s, 'Use Boulder nest · Frost', 'Choose placement', option('Highlands'), 'Add to project');
    await s.save('course-7');
    // The tower that lesson 18 imports is one of the library, saved as a file.
    await go(s, 'Overview', 'My templates', 'Browse Iris templates', button('Objects'));
    await (await s.find('Find an Iris template')).fill('tower'); await s.wait(.5);
    await go(s, button('Use Tower'), 'Add to project');
    await go(s, 'Download');
    const [tower] = await Promise.all([s.page.waitForEvent('download'), s.click(app => app.getByRole('menuitem', {name: 'Schematic', exact: true}))]);
    await tower.saveAs(lookout);
  },
  'course2/structures-pack': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await importLookout(s);
    await go(s, 'Place object', option('Highlands')); await s.wait(1);
    await put(s, 'Chance per chunk', '0.005'); await put(s, 'Spacing', '128');
    await go(s, words('VACUUM'), 'Add placement'); await s.wait(1);
    await addStructure(s, 'Northern henge', 'Meadow');
    await entry(s, 'Structures', 'Northern henge', 'Design'); await go(s, last('Placement')); await s.wait(1);
    await put(s, 'Meadow 1 spacing', '12'); await s.wait(1);
    await crypt(s);
    await fixedLookout(s);
    await s.save('course-8');
  }},
  'course2/creatures-pack': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await foxes(s);
    await sheep(s);
    await lookoutLoot(s);
    await dimensionLoot(s);
    await s.save('course-9');
  }},
};
