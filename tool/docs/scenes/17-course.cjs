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
const file = name => app => app.getByRole('button', {name, exact: true});

/** The topmost button with this name, for lists that lie over a page with the same words. */
const last = name => app => app.getByRole('button', {name, exact: true}).last();

/** The topmost piece of text with exactly these words. */
const words = text => app => app.getByText(text, {exact: true}).last();

/** The drawing of the land beside the settings of a biome, and the larger one in Object placement. */
const sketch = {x: 528, y: 112, width: 368, height: 533}, trial = {x: 168, y: 150, width: 640, height: 408};

/** What you see while you walk around in that drawing. */
const view = {x: 496, y: 160, width: 432, height: 520};

/** Opens a biome in Geography. */
const biome = (s, name) => go(s, 'Geography', file(`biomes/${name}.json`));

/** Stands in the land of the open biome and takes a picture of what is seen. */
async function stand(s, name) {
  await go(s, 'Walk around');
  await s.wait(1.5);
  await s.quiet();
  for (let turn = 0; turn < 6; turn++) await s.drag(view, 150, 0, {x: .3, seconds: .5});
  await s.wait(.7);
  await s.still(name, [], {crop: view, pad: 0});
}

/** Makes the slim pine that lesson 17 builds. */
async function makePine(s) {
  await go(s, 'Procedural', 'New template', 'Tall spruce');
  await (await s.find('Resource key')).fill('trees/pine');
  await go(s, 'Create procedural object', 'Select parts.0.children.0', 'Remove part');
  await s.wait(.5);
}

/** Makes the foxes that lesson 19 puts into the forest. */
async function foxes(s) {
  await go(s, 'Entities and loot', 'Create spawn group', 'Woodland foxes');
  await (await s.find('Spawn key')).fill('forest/foxes');
  await go(s, words('Spawn in'), words('biomes/pine-forest.json'), 'Create linked resources');
  await s.wait(.5);
}

/** Brings the wooden tower of lesson 18 into the pack. */
async function importLookout(s) {
  await go(s, 'Objects', 'Import .iob');
  await (await s.find('Resource key')).fill('landmarks/lookout');
  await s.choose(last('Import .iob'), join(process.env.IRIS_FILM_PACKS, 'lookout.iob'));
  await s.quiet();
}

/** Copies a structure from the library into the pack and gives it to a biome. */
async function addStructure(s, key, home) {
  await go(s, 'Overview', 'My templates', 'Browse Iris templates', 'Structures');
  await (await s.find('Find an Iris template')).fill(key);
  await s.wait(.5);
  await go(s, `Use structures/${key}.json`, 'Leave unassigned', words(`biomes/${home}.json`), 'Add to project');
  await s.wait(.5);
}


/** Makes the sheep with their own drop, from lesson 19. */
async function sheep(s) {
  await go(s, 'Entities and loot', 'Create spawn group', 'Grazing sheep');
  await (await s.find('Spawn key')).fill('meadow/sheep');
  await go(s, words('Spawn in'), words('biomes/meadow.json'), app => app.getByText('True', {exact: true}).last(), 'Create linked resources');
  await go(s, file('loot/meadow/sheep.json'), 'Add item');
  await (await s.find('Search choices')).fill('mutton');
  await s.wait(.6);
  await go(s, words('mutton'));
  await put(s, 'maxPicked', '2');
}

/** The line under Object placement that appears when both regions are compared. */
const changed = app => app.getByText(/changed block/);

/** Makes the loot table for the chest in the lookout, from lesson 19. */
async function lookoutLoot(s) {
  await go(s, 'Entities and loot', 'New resource', last('loot'));
  await (await s.find('Resource key')).fill('chests/lookout');
  await go(s, 'Create loot table', 'Add supplies');
  await put(s, 'maxPicked', '4');
  await put(s, 'minPicked', '2');
  await put(s, 'maxTries', '8');
}

/** Puts one lookout at a fixed spot of the dimension, from lesson 18. */
async function fixedLookout(s) {
  await go(s, 'Pack');
  if (!await s.has(file('dimensions/pine-coast.json'))) await go(s, 'dimensions');
  await go(s, file('dimensions/pine-coast.json'));
  await (await s.find('Find a setting')).fill('static'); await s.wait(.5);
  await go(s, 'Add staticObjects', 'Add item', words('clutter/boulder1'), words('landmarks/lookout'), app => app.getByText('position', {exact: true}).last());
  await s.wheel({x: 300, y: 500, width: 600, height: 150}, 600, {turns: 4}); await s.wait(.7);
  for (const [axis, value] of [['x', '200'], ['y', '91'], ['z', '332']]) {
    await go(s, `Add ${axis}`);
    await put(s, app => app.locator(`input[aria-label="${axis}"]`), value);
  }
}
module.exports = {
  'course2/ferns': async s => {
    await s.load('course-6');
    await biome(s, 'pine-forest');
    await s.roll();
    await s.say('Geography lists every biome. The pine forest is still bare.');
    await s.click('Add ground cover');
    await s.say('Each choice is a small set of plants that belong together.');
    await s.click('Forest ferns');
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
    await biome(s, 'pine-forest');
    await go(s, 'Add ground cover', 'Forest ferns');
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
      await biome(s, 'meadow'); await biome(s, 'pine-forest');
      if (!await s.has('Cover 1 chance')) await go(s, 'Settings of cover 1');
    }
  },
  'course2/flowers': async s => {
    await s.load('course-6');
    await biome(s, 'meadow');
    await s.wheel(sketch, -1500, {turns: 16});
    await s.quiet();
    await s.roll();
    await s.say('A meadow needs grass first. Add Meadow grass.');
    await s.click('Add ground cover');
    await s.click('Meadow grass');
    await s.quiet();
    await s.say('Add Wildflowers as a second set.');
    await s.click('Add ground cover');
    await s.click('Wildflowers');
    await s.quiet();
    await s.wait(1);
    await s.quiet();
    await s.say('The flowers are spread evenly. Real meadows have patches.');
    await s.wait(1);
    await s.click('Choose Cover 2 style');
    await s.type('Search choices', 'SIMPLEX');
    await s.wait(.5);
    await s.click(words('SIMPLEX'));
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
    await s.wait(2.5);
  },
  'course2/pine': async s => {
    await s.load('course-6');
    await s.roll();
    await s.say('Procedural holds objects that Studio builds from a recipe.');
    await s.click('Procedural');
    await s.click('New template');
    await s.quiet();
    await s.say('Tall spruce is a good start for a pine.');
    await s.click('Tall spruce');
    await s.quiet();
    await s.say('The resource key is the file name. trees/ puts it in a folder.');
    await s.type('Resource key', 'trees/pine');
    await s.click('Create procedural object');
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
    await s.click(words('biomes/pine-forest.json'));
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
    await go(s, last('Placement'), 'Place object', words('biomes/pine-forest.json')); await s.wait(1.5); await s.quiet();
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
    await s.say('Studio brings many finished objects. They are in My templates.');
    await s.click('Overview');
    await s.click('My templates');
    await s.click('Browse Iris templates');
    await s.click('Objects');
    await s.type('Find an Iris template', 'boulder');
    await s.wait(.5);
    await s.click('Use objects/clutter/boulder1.iob');
    await s.quiet();
    await s.say('Place in puts it straight into a biome. Choose the highlands.');
    await s.click('Leave unassigned');
    await s.click(words('biomes/highlands.json'));
    await s.click('Add to project');
    await s.quiet();
    await s.say('The boulder is a file in your pack now, and the highlands use it.');
    await s.wait(1);
  },
  'course2/kelp': async s => {
    await s.load('course-6');
    await go(s, 'Biomes');
    await s.roll();
    await s.say('The sea floor is bare. Open the sea in Geography.');
    await s.click('Geography');
    await s.click(file('biomes/sea.json'));
    await s.quiet();
    await s.say('Add a set of plants and change it.');
    await s.click('Add ground cover');
    await s.click('Meadow grass');
    await s.quiet();
    await s.say('Place decides where the plant stands. Choose SEA_FLOOR.');
    await s.click('Choose Cover 1 partOf');
    await s.click(words('SEA_FLOOR'));
    await s.quiet();
    await s.say('Grass does not grow under water. Change the block to kelp.');
    await s.click('Choose Cover 1 palette 1 block');
    await s.type('Find a block', 'kelp');
    await s.wait(.6);
    await s.click(file('kelp_plant'));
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
    await biome(s, 'meadow');
    await go(s, 'Add ground cover', 'Meadow grass', 'Add ground cover', 'Mushrooms');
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
    await s.say('A building of your own comes in as an .iob file.');
    await s.click('Objects');
    await s.click('Import .iob');
    await s.say('Give it a key first. It becomes the file name in the pack.');
    await s.type('Resource key', 'landmarks/lookout');
    await s.say('Now choose the file on your computer.');
    await s.choose(last('Import .iob'), join(process.env.IRIS_FILM_PACKS, 'lookout.iob'));
    await s.quiet();
    await s.say('Turn it with the right mouse button to look at every side.');
    await s.drag({x: 560, y: 180, width: 280, height: 260}, 160, 10, {button: 'right', seconds: 1.6});
    await s.wait(1);
  }},
  'course2/lookout-place': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await importLookout(s);
    await go(s, 'Biomes');
    await s.roll();
    await s.say('Your lookout is in Objects.');
    await s.click('Objects');
    await s.click(file('objects/landmarks/lookout.iob'));
    await s.quiet();
    await s.say('Place object spreads it over a biome, like the pines.');
    await s.click('Place object');
    await s.click(words('biomes/highlands.json'));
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
    await s.click('Pack');
    if (!await s.has('dimensions/pine-coast.json')) await s.click('dimensions');
    await s.click('dimensions/pine-coast.json');
    await s.say('Look for static. staticObjects holds everything with a fixed place.');
    await s.type('Find a setting', 'static');
    await s.click('Add staticObjects');
    await s.quiet();
    await s.click('Add item');
    await s.quiet();
    await s.wait(.5);
    await s.say('Choose the lookout as the object.');
    await s.wheel({x: 300, y: 500, width: 600, height: 150}, 600, {turns: 3});
    await s.wait(.5);
    await s.click(words('clutter/boulder1'));
    await s.click(words('landmarks/lookout'));
    await s.quiet();
    await s.say('Open position and type where the middle of the lookout goes.');
    await s.click(app => app.getByText('position', {exact: true}).last());
    await s.wait(.5);
    await s.wheel({x: 300, y: 500, width: 600, height: 150}, 600, {turns: 4});
    await s.wait(.7);
    for (const [axis, value] of [['x', '200'], ['y', '91'], ['z', '332']]) {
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
    await s.click('Structures');
    await s.type('Find an Iris template', 'henge');
    await s.wait(.5);
    await s.click('Use structures/generated/henge/north.json');
    await s.quiet();
    await s.say('This stone circle brings five files with it.');
    await s.click('Leave unassigned');
    await s.click(words('biomes/meadow.json'));
    await s.click('Add to project');
    await s.quiet();
    await s.say('The structure is in your pack. Preview shows it large.');
    await s.click('Preview');
    await s.wait(1);
    await s.drag({x: 560, y: 180, width: 280, height: 260}, 60, 4, {button: 'right', seconds: 1.4});
    await s.wait(1);
  }},
  'course2/henge-map': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await addStructure(s, 'generated/henge/north', 'meadow');
    await go(s, 'Views', 'Jigsaw replay');
    await s.roll();
    await s.say('Jigsaw replay is the view for structures. Open Placement.');
    await s.click(last('Placement'));
    await s.quiet();
    await s.zoom({x: 500, y: 50, width: 780, height: 500}, 1.5);
    await s.say('The meadows are light green. One of them has an orange dot.');
    await s.wait(1.5);
    await s.say('Spacing 32 is one try in 32 by 32 chunks. Smaller gives more.');
    await s.type('biomes/meadow.json 1 spacing', '12', {enter: true});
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
    await addStructure(s, 'generated/henge/north', 'meadow');
    await go(s, 'Views', 'Jigsaw replay', last('Placement')); await s.wait(1.5); await s.quiet();
    const map = app => app.getByRole('img', {name: /Structure distribution/});
    await s.still('course2/henge-32', [], {crop: map, pad: 0});
    await put(s, 'biomes/meadow.json 1 spacing', '12'); await s.wait(1.5); await s.quiet();
    await s.page.mouse.move(700, 660); await s.wait(.5);
    await s.still('course2/structure-panel', [
      [map, 'Where one may stand'],
      ['Add placement', 'Uses the structure in one more place'],
      ['biomes/meadow.json 1 spacing', 'How far apart, in chunks'],
      ['biomes/meadow.json 1 separation', 'Smallest distance, in chunks'],
      [app => app.getByRole('button', {name: /anchor/}), 'On the ground or below'],
      [app => app.getByText('Remove from meadow'), 'Takes it out of this biome'],
    ]);
    await s.still('course2/henge-12', [], {crop: map, pad: 0});
  }},
  'course2/dungeon': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await addStructure(s, 'generated/henge/north', 'meadow');
    await go(s, 'Views', 'Jigsaw replay', last('Placement')); await s.wait(1); await s.quiet();
    await s.roll();
    await s.say('A dungeon is built from rooms that fit together. Open Structure.');
    await s.click(last('Structure'));
    await s.quiet();
    await s.click('Structure templates');
    await s.quiet();
    await s.click('Basic dungeon');
    await s.say('Place below ground puts it into the rock.');
    await s.mark('Place below ground', 'Under the surface');
    await s.click('Create structure');
    await s.quiet();
    await s.say('Textured model shows the blocks. Cutaway opens the roof.');
    await s.click('Textured model');
    await s.quiet();
    await s.wait(1);
    await s.click('Cutaway');
    await s.quiet();
    await s.wait(1);
    await s.say('Another seed joins the rooms in another way.');
    await s.click('Next seed');
    await s.quiet();
    await s.wait(1);
  }},
  'course2/foxes': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await s.roll();
    await s.say('Animals and loot have their own view.');
    await s.click('Entities and loot');
    await s.click('Create spawn group');
    await s.quiet();
    await s.say('A preset fills in everything. Woodland foxes suit a pine forest.');
    await s.click('Woodland foxes');
    await s.type('Spawn key', 'forest/foxes');
    await s.say('Spawn in decides where they live.');
    await s.click(words('Spawn in'));
    await s.click(words('biomes/pine-forest.json'));
    await s.quiet();
    await s.say('The blue strip shows the hours when foxes may appear.');
    await s.wait(.6);
    await s.click('Create linked resources');
    await s.quiet();
    await s.say('Studio made two files: the fox, and the spawner that brings it.');
    await s.wait(1.5);
  }},
  'course2/foxes-pictures': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await foxes(s);
    await s.page.mouse.move(700, 660); await s.wait(.5);
    await s.still('course2/spawner', []);
    await s.still('course2/spawner-panel', [
      [{x: 954, y: 236, width: 232, height: 30}, 'The hours'],
      ['Entity 1', 'Which creature, and how many'],
      ['Chunk limit', 'How many a chunk may hold'],
      ['Light min', 'How bright it may be'],
      ['Add maximum rate', 'How often it may happen'],
      ['Assign spawner', 'Adds it to another biome'],
    ]);
  }},
  'course2/sheep': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await go(s, 'Entities and loot', 'Create spawn group');
    await s.roll();
    await s.say('These sheep get a drop of their own. Start with Grazing sheep.');
    await s.click('Grazing sheep');
    await s.type('Spawn key', 'meadow/sheep');
    await s.click(words('Spawn in'));
    await s.click(words('biomes/meadow.json'));
    await s.quiet();
    await s.say('Replace vanilla drops swaps the normal drops for a loot table.');
    await s.click(app => app.getByText('True', {exact: true}).last());
    await s.click('Create linked resources');
    await s.quiet();
    await s.say('A third file appeared. Open the loot table.');
    await s.click(file('loot/meadow/sheep.json'));
    await s.quiet();
    await s.say('Add item puts one more thing into it.');
    await s.click('Add item');
    await s.type('Search choices', 'mutton');
    await s.wait(.6);
    await s.click(words('mutton'));
    await s.quiet();
    await s.say('Two picks, so that one sheep can drop both.');
    await s.type('maxPicked', '2', {enter: true});
    await s.quiet();
    await s.wait(1);
  }},
  'course2/chest': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await sheep(s);
    await go(s, 'Biomes');
    await s.roll();
    await s.say('The chest in the lookout is empty. Make a loot table for it.');
    await s.click('Entities and loot');
    await s.click('New resource');
    await s.wait(.5);
    await s.click(last('loot'));
    await s.type('Resource key', 'chests/lookout');
    await s.click('Create loot table');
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
    await s.click('Pack');
    if (!await s.has('dimensions/pine-coast.json')) await s.click('dimensions');
    await s.click('dimensions/pine-coast.json');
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
    await biome(s, 'pine-forest');
    await go(s, 'Pack', 'generators', 'generators/hills.json');
    await s.roll();
    await s.say('This generator shapes the forest hills. See what happens without it.');
    await s.click('Manage resource');
    await s.click('Delete');
    await s.wait(.5);
    await s.click('Delete resource');
    await s.quiet();
    await s.say('The sign at the top turns red: something in the pack is broken.');
    await s.click('Project issues');
    await s.wait(1);
   
    await s.say('Each line names the file and what it misses. Repair helps to fix it.');
    await s.click('Repair');
    await s.wait(1);
    await s.press('Escape');
    await s.say('Here Undo is quicker. The file is back and the sign is gone.');
    await s.click('Undo');
    await s.quiet();
    await s.wait(1);
  }},
  'course2/issues-pictures': {after: 'course2/creatures-pack', play: async s => {
    await s.load('course-9');
    await go(s, 'Pack', 'generators', file('generators/hills.json'), 'Manage resource', 'Delete', 'Delete resource', 'Project issues'); await s.wait(.5);
    await s.still('course2/issues', [
      [app => app.getByText(/errors? ·/), 'Errors stop the pack, warnings are advice'],
      [{x: 340, y: 146, width: 260, height: 22}, 'Opens the file'],
      ['Repair', 'Chooses another file or makes a new one'],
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
    await s.say('Green means that every file the pack names is there.');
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
    await go(s, 'Save version', 'Views');
    await biome(s, 'highlands');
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
    await s.click('Views');
    await s.click('Geography');
    await s.click(file('biomes/highlands.json'));
    await s.quiet();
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
    await biome(s, 'pine-forest');
    await go(s, 'Add ground cover', 'Forest ferns'); await put(s, 'Cover 1 chance', '0.4');
    await biome(s, 'meadow');
    await go(s, 'Add ground cover', 'Meadow grass', 'Add ground cover', 'Wildflowers');
    await go(s, 'Choose Cover 2 style'); await (await s.find('Search choices')).fill('SIMPLEX'); await s.wait(.5);
    await go(s, words('SIMPLEX')); await put(s, 'Cover 2 style zoom', '0.7'); await put(s, 'Cover 2 chance', '0.3');
    await biome(s, 'sea');
    for (const [n, block, low, high, chance] of [[1, 'kelp_plant', '3', '12', '0.1'], [2, 'seagrass', '1', '1', '0.3']]) {
      await go(s, 'Add ground cover', 'Meadow grass', `Choose Cover ${n} partOf`, words('SEA_FLOOR'), `Choose Cover ${n} palette 1 block`);
      await (await s.find('Find a block')).fill(block.split('_')[0]); await s.wait(.6);
      await go(s, file(block), 'Use block');
      await put(s, `Cover ${n} stackMin`, low); await put(s, `Cover ${n} stackMax`, high); await put(s, `Cover ${n} chance`, chance);
    }
    await makePine(s);
    for (const [home, chance, density] of [['pine-forest', '1', '3'], ['highlands', '0.3', '1']]) {
      if (await s.has('Views')) await go(s, 'Views');
      await go(s, 'Procedural', file('procedural/trees/pine.json'), last('Placement'), 'Place object', words(`biomes/${home}.json`));
      await put(s, 'Chance per chunk', chance); await put(s, 'Density per chunk', density);
      await go(s, 'Add placement'); await s.wait(1);
    }
    await go(s, 'Overview', 'My templates', 'Browse Iris templates', 'Objects');
    await (await s.find('Find an Iris template')).fill('boulder'); await s.wait(.5);
    await go(s, 'Use objects/clutter/boulder1.iob', 'Leave unassigned', words('biomes/highlands.json'), 'Add to project');
    await s.save('course-7');
  },
  'course2/structures-pack': {after: 'course2/plants-pack', play: async s => {
    await s.load('course-7');
    await importLookout(s);
    await go(s, 'Place object', words('biomes/highlands.json')); await s.wait(1);
    await put(s, 'Chance per chunk', '0.005'); await put(s, 'Spacing', '128');
    await go(s, words('VACUUM'), 'Add placement'); await s.wait(1);
    await addStructure(s, 'generated/henge/north', 'meadow');
    await go(s, 'Views', 'Jigsaw replay', last('Placement')); await s.wait(1);
    await put(s, 'biomes/meadow.json 1 spacing', '12'); await s.wait(1);
    await go(s, last('Structure'), 'Structure templates', 'Basic dungeon', 'Create structure'); await s.wait(1.5);
    await fixedLookout(s);
    await s.save('course-8');
  }},
  'course2/creatures-pack': {after: 'course2/structures-pack', play: async s => {
    await s.load('course-8');
    await foxes(s);
    await sheep(s);
    await lookoutLoot(s);
    await go(s, 'Pack');
  if (!await s.has(file('dimensions/pine-coast.json'))) await go(s, 'dimensions');
  await go(s, file('dimensions/pine-coast.json'));
    await (await s.find('Find a setting')).fill('loot'); await s.wait(.5);
    await go(s, 'Add loot', 'Add tables'); await s.wait(.7);
    await s.save('course-9');
  }},
};
