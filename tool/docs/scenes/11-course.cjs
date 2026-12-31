// Lessons 11 to 16 of the course: Pine Coast from a blank project to land, water and caves.
// Each step is written once. A film plays it slowly with captions, a pack scene plays it quickly
// and keeps the result, so the pack always is what the film shows.
const {around, canvas, row} = require('../kit.cjs');

/** A field by its name in the file or on screen. */
const field = name => app => app.locator(`input[name="${name}"], input[aria-label="${name}"]`);

/** A field whose name on the page ends like this. Fields of a part of a file begin with the name of that part. */
const ending = name => app => app.locator(`input[name$="${name}" i], input[aria-label$="${name}" i]`).first();

/** The topmost button with exactly this name. */
const last = name => app => app.getByRole('button', {name, exact: true}).last();

/** The button with exactly this name, not a text that says the same. */
const button = name => app => app.getByRole('button', {name, exact: true}).first();

/** An entry in an open list of choices. */
const option = name => app => app.getByRole('option', {name}).first();

/** The search field of the open list of choices. */
const search = app => app.getByRole('combobox').first();

/** The land in a 3D view, away from its sliders. */
const land = {x: 520, y: 200, width: 560, height: 340};

/** The things in the tree that are one page and no list. */
const single = ['Dimension', 'Water'];

/** Waits until a picture is drawn. A film leaves the wait out. */
const drawn = async s => {
  await s.quiet();
  const busy = () => s.frame.evaluate(() => /Sampling |Loading terrain|Partial coverage|so far|Updating…|Refining…/.test(document.body.innerText));
  if (await busy()) await s.cut(async () => { for (let i = 0; i < 300 && await busy(); i++) await s.wait(.2); });
};

class Hand {
  constructor(s) { this.s = s; }

  /** Where a row of the tree is. The tree turns until the row is in sight. */
  row(name, kind) { return row(this.s, name, kind); }

  /** Opens a list in the tree. An open one stays open. */
  async list(kind) {
    if (!await this.s.app.getByRole('button', {name: 'Close ' + kind, exact: true}).count()) await this.click(await this.row(kind));
  }

  /** Opens something of the tree by its name, and one of its tabs. */
  async open(kind, name, ...tabs) {
    if (single.includes(kind)) await this.click(await this.row(kind));
    else {
      await this.list(kind);
      await this.click(await this.row('Open ' + name, kind));
    }
    for (const tab of tabs) await this.click(button(tab));
  }

  /** Clicks the plus beside a list. */
  async plus(kind, one) {
    await this.row(kind);
    await this.click('New ' + one);
  }

  /** Opens a page of the tree, and a layer of the map. */
  async view(name, layer) {
    await this.click(await this.row(name));
    if (layer) await this.click(button(layer));
  }

  /** Opens a list of choices, searches it and takes one. */
  async pick(opener, text, name = text) {
    await this.click(opener);
    await this.type(search, text, false);
    await this.click(option(name));
  }

  /** Takes a block in the block window. */
  async block(name) {
    await this.type('Find a block', name, false);
    await this.s.wait(.5);
    await this.click(app => app.getByText(name.replaceAll('_', ' '), {exact: true}).first());
    await this.click('Use block');
  }

  /** Adds a setting to the part of the file that is open. */
  async property(name, value) {
    await this.type('Find a setting', name, false);
    await this.click('Add ' + name);
    if (value !== undefined) await this.type(field(name), value);
  }

  /** Turns the settings until a row has room for more rows below it. Rows out of sight are not on the page. */
  async bring(name) {
    const row = this.s.app.getByRole('button', {name, exact: true}).last();
    for (let i = 0; i < 12; i++) {
      if (await row.count() && (await this.s.box(row)).y < 560) return;
      await this.s.wheel({x: 440, y: 400, width: 60, height: 40}, 240, {turns: 4});
    }
    throw new Error('The settings have no ' + name);
  }

  /** Turns the panel of a page until a control is in sight. */
  async down(target) {
    for (let i = 0; i < 12; i++) {
      const item = this.s.candidates(target)[0].first();
      if (await item.count() && (await this.s.box(item)).y < 640) return;
      await this.s.wheel({x: 1140, y: 470, width: 60, height: 40}, 240, {turns: 4});
    }
    throw new Error('The panel has no ' + target);
  }

  /** The place of a field with the name beside it. */
  async line(name, label = 140) {
    const {x, y, width, height} = await this.s.area(field(name));
    return {x: x - label, y, width: width + label, height};
  }

  /** Gives an open entry of the tree another name. */
  async rename(from, to) {
    await this.click('More for ' + from);
    await this.click(app => app.getByRole('menuitem', {name: 'Rename', exact: true}));
    await this.type('Name', to, false);
    await this.click('Rename');
  }
}

/** Does the steps at once, for scenes that prepare a pack. */
class Quick extends Hand {
  row(name, kind) {
    // A click without the hand moves the pointer, so the hand has to go to the tree from anywhere.
    this.s.at = [0, 0];
    return super.row(name, kind);
  }
  async click(target) {
    if (typeof target === 'object') {
      const v = await this.s.page.evaluate(() => film.view());
      await this.s.page.mouse.click(v.x + (target.x + target.width / 2) * v.s, v.y + (target.y + target.height / 2) * v.s);
    } else await (await this.s.find(target)).click();
    await this.s.wait(.25);
    await this.s.quiet();
  }
  async type(target, text, enter = true) {
    const item = await this.s.find(target);
    await item.fill(String(text));
    if (enter) await item.press('Enter');
    await this.s.wait(.35);
  }
  async say() {}
  async mark() {}
  async rest() {}
  async off(work) { await work(this); }
  /** Puts the pointer into the middle, where a film goes on from. */
  async leave() {
    this.s.at = [0, 0];
    await this.s.glide(640, 420, .1);
  }
}

/** Does the steps in front of the camera. */
class Slow extends Hand {
  async click(target) { await this.s.click(target); await this.s.quiet(); }
  type(target, text, enter = true) { return this.s.type(target, String(text), {enter}); }
  say(text) { return this.s.say(text); }
  mark(...args) { return this.s.mark(...args); }
  async rest(seconds) { await drawn(this.s); await this.s.wait(seconds); }
  /** Repeats something the viewer has seen, off camera. */
  off(work) {
    return this.s.cut(async () => {
      const quick = new Quick(this.s);
      await work(quick);
      await quick.leave();
    });
  }
}

// Lesson 11

async function blank(a) {
  await a.say('Create dimension starts a design from nothing.');
  await a.click('Create dimension');
  await a.say('Give your dimension a name. Files and commands get it as pine-coast.');
  await a.type('Dimension name', 'Pine Coast', false);
  await a.say('Author and description are notes for people who open your pack.');
  await a.type('Description', 'Pine forest on a cold coast', false);
  await a.say('Foundation is the landscape you start with. Blank is empty and flat.');
  await a.click(button('Foundation'));
  await a.mark('Blank', 'Empty and flat', {side: 'below'});
  await a.rest(1);
  await a.say('World settings hold the height of the world and of the sea.');
  await a.click(button('World settings'));
  await a.mark('Sea level', 'Height of the water');
  await a.rest(1);
  await a.say('Keep these numbers. Go to Review and create the project.');
  await a.click(button('Review'));
  await a.click('Create project');
  await a.s.ready();
  await a.s.quiet();
  await a.say('The workspace opens. Your dimension is flat grass with no end.');
}

// Lesson 12

async function noise(a) {
  await a.say('The tree on the left holds everything your dimension is made of.');
  await a.list('Terrain shapes');
  await a.say('Terrain shapes has one entry, Flat. Open it.');
  await a.open('Terrain shapes', 'Flat');
  await a.say('The picture is the shape of your land. FLAT is the same height everywhere.');
  await a.rest(1);
  await a.say('Choose SIMPLEX, a soft pattern like clouds.');
  await a.pick('Choose noise style', 'SIMPLEX', /^SIMPLEX\b(?!_)/);
  await a.say('Light places become high ground, dark places low ground.');
  await a.rest(1);
  await a.say('Style zoom stretches the pattern. Type 3 for wide hills.');
  await a.type(field('Style zoom'), 3);
  await a.rest(1);
}

async function output(a) {
  await a.say('Output changes the pattern after it is made.');
  await a.click(button('Output'));
  await a.say('An exponent of 2 presses low ground flat and keeps the peaks.');
  await a.type(field('Terrain shape exponent'), 2);
  await a.rest(1);
  await a.say('Interpolation blends the ground where two biomes meet. ROUND is soft on every side.');
  await a.pick('Choose Interpolator function', 'ROUND', /^ROUND\b(?!_)/);
  await a.type(field('Interpolator horizontalScale'), 24);
  await a.say('This shape makes hills now. The three dots in its row give it that name.');
  await a.rename('Flat', 'Hills');
  await a.rest(1);
}

async function heights(a) {
  await a.say('The biome decides how high the pattern reaches, counted from the sea.');
  await a.open('Biomes', 'Starter Plains');
  await a.mark(await a.line('Terrain 1 min'), 'Lowest', {side: 'left'});
  await a.mark(await a.line('Terrain 1 max'), 'Highest', {side: 'left'});
  await a.rest(1);
  await a.say('-14 puts the lowest ground 14 blocks under the sea.');
  await a.type(field('Terrain 1 min'), -14);
  await a.say('70 lets the highest peaks rise 70 blocks above it.');
  await a.type(field('Terrain 1 max'), 70);
  await a.rest(1.5);
}

// Lesson 13

async function names(a) {
  await a.say('The region is a list of biomes. It needs a real name.');
  await a.open('Regions', 'Starter');
  await a.rename('Starter', 'Lowlands');
  await a.say('The dimension learns the new name by itself.');
  await a.rest(.5);
  await a.say('Now the biome. It becomes the pine forest.');
  await a.open('Biomes', 'Starter Plains');
  await a.rename('Starter Plains', 'Pine Forest');
  await a.rest(1);
}

async function forest(a) {
  await a.say('The page of the forest shows it as land, with its settings beside it.');
  await a.rest(.8);
  await a.say('Biome gives the forest its Minecraft climate, grass color and weather.');
  await a.pick('Choose derivative', 'taiga', /minecraft:taiga/);
  await a.say('Vanilla biome tells Minecraft what to treat it as.');
  await a.pick('Choose vanillaDerivative', 'taiga', /minecraft:taiga/);
  await a.say('Land gets its own sea soon, so the forest stays above the water.');
  await a.type(field('Terrain 1 min'), 3);
  await a.type(field('Terrain 1 max'), 46);
  await a.rest(1);
}

async function meadow(a) {
  await a.say('The plus beside Biomes makes a second biome.');
  await a.plus('Biomes', 'biome');
  await a.type('Name', 'Meadow', false);
  await a.say('Start with Meadow. It brings low ground, grass and a mild climate.');
  await a.click('Choose Start with');
  await a.click(option('Meadow'));
  await a.mark('Choose Land region', 'Joins the lowlands');
  await a.rest(.8);
  await a.say('Plants come in a later lesson. Set Ground cover to None.');
  await a.pick('Choose Ground cover', 'None');
  await a.click(last('Create'));
  await a.rest(1);
}

/** Makes an empty biome for one of the lists of the region and takes the forest out of that list. */
async function role(a, list, name, vanilla, min, max) {
  await a.click('Add ' + list);
  await a.click(last('Create biome'));
  await a.type('Name', name, false);
  await a.click(last('Create'));
  await a.click(`Remove ${list} 1`);
  await a.click(`Design ${list} ${name}`);
  await a.pick('Choose derivative', vanilla, new RegExp(`minecraft:${vanilla}$`));
  await a.pick('Choose vanillaDerivative', vanilla, new RegExp(`minecraft:${vanilla}$`));
  await a.type(field('Terrain 1 min'), min);
  await a.type(field('Terrain 1 max'), max);
}

async function sea(a) {
  await a.say('The forest also stands in the lists Sea and Shore. Give both their own biome.');
  await a.open('Regions', 'Lowlands');
  await a.mark('Add seaBiomes', 'Sea');
  await a.mark('Add shoreBiomes', 'Shore');
  await a.rest(1);
  await a.say('Add an entry to Sea and create a biome with that name.');
  await a.click('Add seaBiomes');
  await a.click(last('Create biome'));
  await a.type('Name', 'Sea', false);
  await a.click(last('Create'));
  await a.say('Take the forest out of the list.');
  await a.click('Remove seaBiomes 1');
  await a.say('Click the new biome to open it. It needs a cold ocean.');
  await a.click('Design seaBiomes Sea');
  await a.pick('Choose derivative', 'cold_ocean', /minecraft:cold_ocean$/);
  await a.pick('Choose vanillaDerivative', 'cold_ocean', /minecraft:cold_ocean$/);
  await a.say('Both heights are below zero, so this ground is always under water.');
  await a.type(field('Terrain 1 min'), -36);
  await a.type(field('Terrain 1 max'), -6);
  await a.rest(1);
}

async function beach(a) {
  await a.open('Regions', 'Lowlands');
  await role(a, 'shoreBiomes', 'Beach', 'beach', 0, 3);
}

async function region(a) {
  await a.say('Mountains get a region of their own. The plus beside Regions makes one.');
  await a.plus('Regions', 'region');
  await a.type('Name', 'Uplands', false);
  await a.say('The pine forest grows here too, so it is the first biome.');
  await a.mark('Choose first land biome', 'Its first biome');
  await a.rest(.5);
  await a.click(last('Create'));
  await a.rest(1);
}

async function highlands(a) {
  await a.say('The uplands are open. Make a biome for them.');
  await a.plus('Biomes', 'biome');
  await a.type('Name', 'Highlands', false);
  await a.click('Choose Start with');
  await a.click(option('Forest'));
  await a.mark('Choose Land region', 'Joins the uplands');
  await a.say('Terrain chooses the shape. Mountain range goes up to 136 blocks.');
  await a.pick('Choose Terrain', 'Mountain range');
  await a.say('Polar brings little rain. Windswept hills gives a cool sky.');
  await a.pick('Choose Climate', 'Polar');
  await a.pick('Choose Minecraft biome', 'windswept_hills', /windswept_hills/);
  await a.off(async q => { await q.pick('Choose Object', 'None'); await q.pick('Choose Ground cover', 'None'); });
  await a.click(last('Create'));
  await a.say('The region needs the same sea and beach as the lowlands.');
  await a.open('Regions', 'Uplands');
  await a.pick('Add seaBiomes', 'Sea');
  await a.pick('Add shoreBiomes', 'Beach');
  await a.rest(1);
}

const mapColors = [['Pine Forest', '#2F6B46'], ['Meadow', '#8DBB5A'], ['Highlands', '#8F9284'], ['Beach', '#E4C88D'], ['Sea', '#3A6EA5']];

async function color(a, name, hex) {
  await a.open('Biomes', name, 'Settings');
  await a.property('color');
  await a.type('Hex color', hex);
  await a.click('Use color');
}

async function colors(a) {
  await a.say('The forest is blue on the maps, like water. Give it a color you know.');
  await a.open('Biomes', 'Pine Forest', 'Settings');
  await a.say('Settings lists everything a biome can have. Look for color.');
  await a.property('color');
  await a.type('Hex color', '#2F6B46');
  await a.click('Use color');
  await a.rest(.5);
  await a.say('Do the same in the other four biomes.');
  await a.off(async q => { for (const [name, hex] of mapColors.slice(1)) await color(q, name, hex); });
  await a.view('Map');
  await a.rest(1);
}

async function sizes(a) {
  await a.say('The biomes are small patches. Four numbers of the dimension change that.');
  await a.open('Dimension');
  await a.click('Preview Biome map');
  await a.say('Land chance 0.8 gives you more land than sea.');
  await a.type(field('landChance'), .8);
  await a.rest(1);
  await a.say('Continent zoom sets the size of land and sea.');
  await a.type(field('continentZoom'), 4);
  await a.rest(1);
  await a.say('Region zoom sets how far the lowlands and uplands reach.');
  await a.type(field('regionZoom'), 8);
  await a.rest(1);
  await a.say('Biome zoom sets the size of forests and meadows inside a region.');
  await a.type(field('biomeZoom'), 4);
  await a.rest(1.5);
}

async function shores(a) {
  await a.say('Shore width makes sure that steep coasts get a beach too.');
  await a.open('Regions', 'Lowlands');
  await a.type(field('shoreMinimumWidth'), 5);
  await a.say('Set it in both regions.');
  await a.open('Regions', 'Uplands');
  await a.type(field('shoreMinimumWidth'), 5);
  await a.say('The map shows wide land with a coast.');
  await a.view('Map');
  await a.rest(1.5);
}

// Lesson 14

/** Lets the blocks of the first layer lie in patches. */
async function spread(a) {
  await a.click('Layer 1');
  await a.type(field('Layer zoom'), .5);
  await a.click('Layer noise');
  await a.pick(last('Edit style'), 'SIMPLEX', /^SIMPLEX\b(?!_)/);
  await a.click(button('Design'));
  await a.click(button('Materials'));
}

async function floor(a) {
  await a.say('Materials cuts the ground of a biome open. The forest is grass and nothing else.');
  await a.open('Biomes', 'Pine Forest', 'Design', 'Materials');
  await a.rest(1);
  await a.say('Material templates has a forest floor.');
  await a.click('Material templates');
  await a.click('Replace with Forest floor');
  await a.rest(1);
  await a.say('Now there are three layers: the top, the soil and the first rock.');
  await a.rest(1);
  await a.say('Weight 5 gives the forest more dark podzol.');
  await a.type(field('Weight 2'), 5);
  await a.rest(1);
}

async function patches(a) {
  await a.say('The blocks are mixed like salt and pepper. A forest floor has patches.');
  await a.click('Layer 1');
  await a.say('Layer zoom is the size of the patches.');
  await a.type(field('Layer zoom'), .5);
  await a.say('Layer noise is their shape. SIMPLEX makes soft ones.');
  await a.click('Layer noise');
  await a.pick(last('Edit style'), 'SIMPLEX', /^SIMPLEX\b(?!_)/);
  await a.rest(1);
  await a.click(button('Design'));
  await a.rest(1.5);
}

async function light(a) {
  await a.open('Biomes', 'Meadow', 'Design', 'Materials');
  await a.click('Remove block 3');
  await a.click('Remove block 2');
}

async function sand(a) {
  await a.say('The beach needs sand. Start with the Sandstone template.');
  await a.open('Biomes', 'Beach', 'Design', 'Materials');
  await a.click('Material templates');
  await a.click('Replace with Sandstone');
  await a.rest(1);
  await a.say('Click a block to change it. Gravel fits a cold coast.');
  await a.click('Change block 2');
  await a.block('gravel');
  await a.type(field('Weight 2'), 3);
  await a.say('Under the sand lies sandstone, so the sand does not fall into caves.');
  await a.rest(1);
}

async function bed(a) {
  await a.open('Biomes', 'Sea', 'Design', 'Materials');
  await a.click('Material templates');
  await a.click('Replace with Reef bed');
}

async function stones(a) {
  await a.open('Biomes', 'Highlands', 'Design', 'Materials');
  for (const [i, name, weight] of [[2, 'stone', 3], [3, 'gravel', 1]]) {
    await a.click('Change block ' + i);
    await a.block(name);
    await a.type(field('Weight ' + i), weight);
  }
  await a.type(field('Weight 1'), 4);
  await spread(a);
}

/** Leaves a layer out where the ground is steep. */
async function limit(a) {
  await a.property('slopeCondition');
  await a.property('maximumSlope', 3);
}

async function slopes(a) {
  await a.say('Grass does not hold on a cliff. Open the settings of layer 1.');
  await a.click('Layer 1');
  await a.click('Layer settings');
  await a.say('slopeCondition limits how steep the ground may be for this layer.');
  await a.property('slopeCondition');
  await a.property('maximumSlope', 3);
  await a.say('3 is a slope of 45 degrees. Steeper ground skips the layer.');
  await a.rest(1);
  await a.click(button('Design'));
  await a.say('Give the soil in layer 2 the same limit. Only stone is left.');
  await a.off(async q => {
    await q.click('Layer 2');
    await q.click('Layer settings');
    await limit(q);
    await q.click(button('Design'));
  });
  await a.rest(1.5);
}

const ores = [
  ['coal_ore', {minHeight: 64, maxHeight: 192, minSize: 6, maxSize: 16, maxPerChunk: 12, minPerChunk: 6}],
  ['iron_ore', {minHeight: 32, maxHeight: 136, minSize: 3, maxSize: 9, maxPerChunk: 8, minPerChunk: 4}],
  ['diamond_ore', {minHeight: 1, maxHeight: 48, minSize: 2, maxSize: 6, maxPerChunk: 2, minPerChunk: 0}],
  ['andesite', {minHeight: 1, maxHeight: 192, minSize: 40, maxSize: 100, maxPerChunk: 5, minPerChunk: 2}],
];

async function ore(a, [name, values]) {
  await a.bring('Edit palette');
  for (const [key, value] of Object.entries(values)) await a.type(field(key), value);
  await a.say('The palette names the block. It is still air.');
  await a.click('Edit palette');
  await a.click(last('Edit #1'));
  await a.click('Edit block');
  await a.block(name);
}

async function deposits(a) {
  await a.say('Ores are deposits: pockets of another block in the rock.');
  await a.open('Dimension', '', 'Settings');
  await a.property('deposits');
  await a.click('Edit #1');
  await a.say('Heights count from the bottom of the world, so 64 is Y 0.');
  await ore(a, ores[0]);
  await a.rest(1);
}

async function moreOres(a) {
  await a.open('Dimension', '', 'Settings');
  // The lesson before leaves the first ore open.
  if (await a.s.has('Duplicate #1')) for (const row of ['Edit #1', 'Edit deposits']) await a.click(row);
  for (const [i, kind] of ores.slice(1).entries()) {
    if (await a.s.has('Root')) await a.click('Root');
    await a.click('Edit deposits');
    await a.click(`Duplicate #${i + 1}`);
    await a.click(`Edit #${i + 2}`);
    await ore(a, kind);
  }
}

// Lesson 15

async function rivers(a) {
  await a.say('Water has its own row in the tree. It is still off.');
  await a.open('Water');
  await a.rest(1);
  await a.say('Winding river turns it on and gives the rivers soft banks.');
  await a.pick('Water templates', 'Winding river');
  await a.rest(1.5);
  await a.say('3D shows the land with its water.');
  await a.click('3D');
  await a.rest(2);
}

async function lakes(a) {
  await a.say('Lake country turns the large hollows into lakes.');
  await a.pick('Water templates', 'Lake country');
  await a.rest(1.5);
  await a.say('Ponds and lakes stand in the low ground.');
  await a.click('3D');
  await a.rest(2);
}

// Lesson 16

/** Adds a cave to the dimension. */
async function assign(a, cave) {
  await a.open('Dimension', '', 'Design', 'Geography');
  await a.down('Add caves');
  await a.click('Add caves');
  await a.click(option(cave));
}

async function halls(a) {
  await a.say('The plus beside Caves makes a new cave.');
  await a.plus('Caves', 'cave');
  await a.type('Name', 'Halls', false);
  await a.say('Start with a finished shape. Pillar halls are wide and high.');
  await a.click('Choose start');
  await a.click(option('Pillar halls'));
  await a.click(last('Create'));
  await a.rest(1);
  await a.say('Nothing uses the shape yet. Add it to the caves of the dimension.');
  await assign(a, 'Halls');
  await a.rest(1);
}

async function passages(a) {
  await a.say('Winding passages are tunnels. They connect the halls.');
  await a.plus('Caves', 'cave');
  await a.type('Name', 'Passages', false);
  await a.click('Choose start');
  await a.click(option('Winding passages'));
  await a.click(last('Create'));
  await a.rest(1);
  await a.say('This template is dense. A gap of 160 leaves rock between the tunnels.');
  await a.type(ending('horizontal'), 160);
  await a.type(ending('vertical'), 70);
  await a.rest(1);
  await a.say('Add them to the dimension too.');
  await assign(a, 'Passages');
  await a.rest(1);
}

async function mouths(a) {
  await a.say('All of this is closed. Players need a way in.');
  await a.click('Limits');
  await a.say('Opens to surface makes an entrance where a tunnel meets the ground.');
  await a.click('Opens to surface');
  await a.rest(1.5);
}

async function moss(a) {
  await a.say('A cave biome paints the floor, walls and ceiling of the caves.');
  await a.open('Regions', 'Lowlands', 'Geography');
  await a.click('Add caveBiomes');
  await a.click(last('Create biome'));
  await a.type('Name', 'Moss Cave', false);
  await a.click(last('Create'));
  await a.click('Design caveBiomes Moss Cave');
  await a.say('Lush caves is its Minecraft biome.');
  await a.pick('Choose derivative', 'lush_caves', /minecraft:lush_caves/);
  await a.pick('Choose vanillaDerivative', 'lush_caves', /minecraft:lush_caves/);
  await a.say('The uplands use the same cave biome.');
  await a.open('Regions', 'Uplands', 'Geography');
  await a.pick('Add caveBiomes', 'Moss Cave');
}

async function mossBlocks(a) {
  await a.say('Change the grass to moss.');
  await a.open('Biomes', 'Moss Cave', 'Design', 'Materials');
  await a.click('Change block 1');
  await a.block('moss_block');
  await a.type(field('Weight 1'), 5);
  await a.say('Weight 5 keeps the moss common. Clay is the second block.');
  await a.click('Add block');
  await a.block('clay');
  await a.say('Cave ceiling has its own layers.');
  await a.click('Cave ceiling');
  await a.click('Choose first block');
  await a.block('moss_block');
  await a.say('Moss and stone get equal shares.');
  await a.click('Add block');
  await a.block('stone');
}

async function pools(a) {
  await a.say('Underground river puts water on the floor of the caves.');
  await a.open('Water');
  await a.pick('Water templates', 'Underground river');
  await a.rest(1.5);
}

/** The steps of the lessons. A film begins with the pack that the step before it left behind. */
const lessons = [
  [blank],
  [noise, output, heights],
  [names, forest, meadow, sea, beach, region, highlands, colors, sizes, shores],
  [floor, patches, light, sand, bed, stones, slopes, deposits, moreOres],
  [rivers, lakes],
  [halls, passages, mouths, moss, mossBlocks, pools],
];

/** What is open when a step begins. The others begin with the map. */
const places = new Map([
  [output, a => a.open('Terrain shapes', 'Flat')],
  [heights, a => a.open('Terrain shapes', 'Hills')],
  [forest, a => a.open('Biomes', 'Pine Forest')],
  [highlands, a => a.open('Regions', 'Uplands')],
  [patches, a => a.open('Biomes', 'Pine Forest', 'Design', 'Materials')],
  [slopes, a => a.open('Biomes', 'Highlands', 'Design', 'Materials')],
  [lakes, a => a.open('Water')],
  [passages, a => a.open('Caves', 'Halls')],
  [mouths, a => a.open('Caves', 'Passages')],
]);

const enter = async (a, step) => places.has(step) && places.get(step)(a);

/** Builds lessons quickly and keeps the pack after every step. The last step of lesson 3 is course-3. */
async function packs(s, from = 1, to = lessons.length, name = 'course') {
  if (from > 1) await s.load('course-' + (from - 1));
  else await s.open();
  const a = new Quick(s);
  for (const [n, steps] of lessons.entries()) {
    if (n + 1 < from || n + 1 > to) continue;
    for (const [i, step] of steps.entries()) {
      await enter(a, step);
      await step(a);
      await s.save(`${name}-${n + 1}` + (i + 1 < steps.length ? '-' + step.name : ''));
    }
    await a.view('Overview');
    console.log(`lesson ${n + 1}: ` + (await s.look()).split('\n').filter(line => /issues|observations/i.test(line)).join(' '));
  }
}

/** Opens the pack `course-<from>` and what a film begins with, and starts the film. */
async function begin(s, from, open) {
  await s.load('course-' + from);
  const quick = new Quick(s);
  if (open) await open(quick);
  await quick.leave();
  await s.roll();
  return new Slow(s);
}

/** A film of some steps. */
const clip = (from, ...steps) => async s => {
  const a = await begin(s, from, quick => enter(quick, steps[0]));
  for (const step of steps) await step(a);
  await s.wait(1);
};

/** The land in the 3D world, without the sliders around it. */
const picture = {x: 326, y: 138, width: 896, height: 466};

/** The picture of the map, without its list and its corner. */
const map = {x: 285, y: 118, width: 650, height: 540}, sample = {x: 278, y: 126, width: 652, height: 328};

/** A field of the open window. */
const inForm = name => app => app.getByLabel(name, {exact: true}).last();

/** Words on the page. */
const text = words => app => app.getByText(words, {exact: true}).first();

/** Opens the 3D world and takes a picture of all of it. */
async function world(s, name) {
  const a = new Quick(s);
  await a.view('3D world');
  await s.wait(1);
  await drawn(s);
  await s.still(name, [], {crop: picture});
}

/** The map once for each value of one field of the dimension. */
async function compare(s, name, shots) {
  const a = new Quick(s);
  for (const [value, still] of shots) {
    await a.open('Dimension', '', 'Design');
    await a.type(field(name), value);
    await a.view('Map');
    await s.wait(1);
    await drawn(s);
    await s.still('course/' + still, [], {crop: map, pad: 0});
  }
}

module.exports = {
  'course/packs': s => packs(s),

  // Lesson 1
  'course/blank': async s => {
    await s.open();
    await s.roll();
    await blank(new Slow(s));
    await s.wait(1);
  },
  'course/blank-pictures': async s => {
    const a = new Quick(s);
    await s.open();
    await a.click('Create dimension');
    await a.type('Dimension name', 'Pine Coast', false);
    await a.type('Description', 'Pine forest on a cold coast', false);
    await s.still('course/project', [['Dimension name', 'Name'], ['Author', 'Author'], ['Description', 'Description']]);
    await a.click(button('Foundation'));
    await a.click('Blank');
    await a.click(button('World settings'));
    await s.still('course/world', [['Floor', 'Lowest block'], ['Ceiling', 'Top'], ['Sea level', 'Water']]);
  },
  'course/files': async s => {
    const a = await begin(s, 1);
    await s.say('The tree on the left shows what your dimension is made of.');
    await s.wait(.6);
    await s.say('The dimension holds what is true everywhere and names its regions.');
    await a.open('Dimension');
    await a.mark('Design regions Starter', 'Its only region');
    await a.rest(.8);
    await s.say('The region names the biomes that may grow in it.');
    await a.open('Regions', 'Starter');
    await a.mark('Design landBiomes Starter Plains', 'Its biome');
    await a.rest(.8);
    await s.say('The biome says what the ground is made of and how high it is.');
    await a.open('Biomes', 'Starter Plains');
    await a.mark(await a.line('Terrain 1 min'), 'The height', {side: 'left'});
    await a.rest(.8);
    await s.say('The terrain shape is the pattern of high and low ground. This one is flat.');
    await a.open('Terrain shapes', 'Flat');
    await a.rest(1.5);
  },
  'course/files-pictures': async s => {
    await s.load('course-1');
    const labels = [];
    for (const [name, text] of [['Dimension', 'Dimension'], ['Regions', 'Region'], ['Biomes', 'Biome'], ['Terrain shapes', 'Terrain shape']]) {
      const {x, y} = await row(s, name);
      labels.push([{x, y: y + 5, width: 150, height: 20}, text, 'right']);
    }
    await new Quick(s).leave();
    await s.still('course/files', labels);
    await world(s, 'course/blank-done');
  },
  'course/back': async s => {
    await begin(s, 1);
    await s.say('Draft saved means that your last change is stored.');
    await s.mark('Draft saved', 'Saved by itself', {side: 'above'});
    await s.wait(1);
    await s.say('Projects closes the project and opens the start page.');
    await s.click('Projects');
    await s.quiet();
    await s.wait(.6);
    await s.say('It waits for you under Recent projects.');
    await s.click(app => app.getByText('pine-coast', {exact: true}).first());
    await s.quiet();
    await s.wait(1.5);
  },

  // Lesson 2
  'course/noise': clip('1', noise),
  'course/output': clip('2-noise', output),
  'course/heights': clip('2-output', heights),
  'course/relief': async s => {
    const a = await begin(s, 2, quick => quick.open('Biomes', 'Starter Plains'));
    await s.say('Map shows your land from above. Open it and choose Height.');
    await a.view('Map', 'Height');
    await s.say('Blue is under water, green is low and brown is high.');
    await s.move({x: 620, y: 250, width: 120, height: 90});
    await s.wait(.8);
    await s.move({x: 820, y: 420, width: 80, height: 60});
    await s.say('The line below reads the height under the pointer.');
    await s.wait(1);
    await s.say('3D world shows the same place as land.');
    await a.view('3D world');
    await s.say('Turn it with the right mouse button. Scroll to come closer.');
    await s.drag(land, 230, 20, {button: 'right', seconds: 2});
    await s.wheel(land, -260);
    await s.wait(1);
  },
  'course/terrain-pictures': async s => {
    await s.load('course-2-noise');
    const a = new Quick(s);
    await a.open('Terrain shapes', 'Flat');
    await s.still('course/noise-view', [[sample, 'Noise', 'inside'], ['Choose noise style', 'Style'], [field('Style zoom'), 'Zoom'], [button('Output'), 'Second page']]);
    await s.load('course-2');
    await world(s, 'course/terrain-done');
    for (const [value, name] of [[1, 'zoom-1'], [8, 'zoom-8'], [3, 'zoom-3']]) {
      await a.open('Terrain shapes', 'Hills');
      await a.type(field('Style zoom'), value);
      await world(s, 'course/' + name);
    }
    for (const [value, name] of [[1, 'exponent-1'], [4, 'exponent-4'], [2, 'exponent-2']]) {
      await a.open('Terrain shapes', 'Hills', 'Output');
      await a.type(field('Terrain shape exponent'), value);
      await world(s, 'course/' + name);
    }
  },
  'course/range-pictures': async s => {
    await s.load('course-2');
    const a = new Quick(s);
    await a.open('Biomes', 'Starter Plains');
    await s.still('course/offsets', [['Choose Terrain 1 generator', 'Terrain shape'], [field('Terrain 1 min'), 'Lowest'], [field('Terrain 1 max'), 'Highest']]);
    for (const [min, max, name] of [[3, 20, 'range-low'], [-40, 70, 'range-deep'], [-14, 70, 'range-mid']]) {
      await a.open('Biomes', 'Starter Plains');
      await a.type(field('Terrain 1 min'), min);
      await a.type(field('Terrain 1 max'), max);
      await world(s, 'course/' + name);
    }
  },

  // Lesson 3
  'course/names': clip('2', names),
  'course/forest': clip('3-names', forest),
  'course/meadow': clip('3-forest', meadow),
  'course/sea': clip('3-meadow', sea),
  'course/region': clip('3-beach', region),
  'course/highlands': clip('3-region', highlands),
  'course/colors': clip('3-highlands', colors),
  'course/sizes': clip('3-colors', sizes, shores),
  'course/region-pictures': async s => {
    await s.load('course-3');
    const a = new Quick(s);
    await a.view('Map');
    await s.still('course/biomes-map');
    await s.load('course-3-beach');
    await a.open('Regions', 'Lowlands');
    await drawn(s);
    await s.still('course/region-panel', [['Add landBiomes', 'Land', 'left'], ['Add seaBiomes', 'Sea', 'left'], ['Add shoreBiomes', 'Shore', 'left'], ['Remove shoreBiomes 1', 'Takes it out', 'foot']]);
    await s.load('course-3-forest');
    await a.plus('Biomes', 'biome');
    await a.type('Name', 'Meadow', false);
    await a.click('Choose Start with');
    await a.click(option('Meadow'));
    await a.pick('Choose Ground cover', 'None');
    await drawn(s);
    await s.still('course/create-biome', [[inForm('Name'), 'Name'], ['Choose Start with', 'Landscape', 'left'], ['Choose Land region', 'Region', 'left'], ['Choose Terrain', 'Shape', 'left'], ['Choose Climate', 'Rain', 'left'], ['In region', 'Between its neighbors']]);
  },
  'course/size-pictures': async s => {
    await s.load('course-3');
    await compare(s, 'continentZoom', [[1, 'continent-1'], [12, 'continent-12'], [4, 'continent-4']]);
    await compare(s, 'biomeZoom', [[1, 'biome-1'], [4, 'biome-4']]);
    await compare(s, 'landChance', [[.35, 'chance-35'], [.625, 'chance-62'], [.8, 'chance-80']]);
  },
  'course/shore-pictures': async s => {
    await s.load('course-3');
    const a = new Quick(s);
    for (const [value, name] of [[0, 'shore-0'], [20, 'shore-20'], [5, 'shore-5']]) {
      for (const region of ['Lowlands', 'Uplands']) {
        await a.open('Regions', region);
        await a.type(field('shoreMinimumWidth'), value);
      }
      await a.view('Map');
      if (value === 0) {
        for (let i = 0; i < 2; i++) await a.click('Zoom in');
        await s.drag(map, 230, -190, {button: 'middle', seconds: .3});
      }
      await s.wait(1);
      await s.quiet();
      await s.still('course/' + name, [], {crop: map, pad: 0});
    }
  },

  // Lesson 4
  'course/floor': clip('3', floor),
  'course/patches': clip('4-floor', patches),
  'course/sand': clip('4-light', sand),
  'course/slopes': clip('4-stones', slopes),
  'course/ores': clip('4-slopes', deposits),
  'course/palette-pictures': async s => {
    await s.load('course-4-floor');
    const a = new Quick(s);
    await a.open('Biomes', 'Pine Forest', 'Design', 'Materials');
    await a.click('Layer 1');
    await s.still('course/palettes', [[canvas, 'Ground', 'inside'], ['Material templates', 'Finished stacks'], [await around(s, 'Layer 1', 'Layer 3'), 'Layers', 'end'], [await a.line('Minimum thickness', 112), 'Thickness', 'left'], [await a.line('Layer zoom', 112), 'Pattern', 'left'], [await a.line('Weight 1', 112), 'Share', 'left']]);
  },

  // Lesson 5
  'course/river': clip('4', rivers),
  'course/lakes': clip('5-rivers', lakes),
  'course/find-river': async s => {
    await begin(s, 5, quick => quick.open('Water'));
    await s.say('Where does the river run? Rivers map opens the map of all water.');
    await s.click('Rivers map');
    await drawn(s);
    await s.wait(.8);
    await s.say('Click a kind of water in the list to light it up.');
    await s.click(app => app.getByRole('button', {name: /^River\b/}).last());
    await drawn(s);
    await s.wait(1.2);
    await s.say('Click the river on the map, and then View in 3D.');
    await s.click({x: 388, y: 343, width: 4, height: 4});
    await s.quiet();
    await s.wait(.6);
    await s.click('View in 3D');
    await drawn(s);
    await s.wait(.6);
    await s.say('The same place opens as blocks.');
    await s.drag({x: 440, y: 200, width: 400, height: 300}, -170, 30, {button: 'right', seconds: 2});
    await s.wheel({x: 440, y: 200, width: 400, height: 300}, -300);
    await s.wait(1);
  },
  'course/water-pictures': async s => {
    await s.load('course-5-rivers');
    const a = new Quick(s);
    await a.open('Water');
    await a.click('Channels');
    await a.click('river');
    await s.still('course/hydrology', [['Water templates', 'Templates'], [await around(s, button('Channel'), 'Region caves'), 'Preview'], [await around(s, 'stream', 'major'), 'Size'], [await around(s, 'Climate', button('Caves'), button('Policy')), 'Groups'], [await a.line('Tier minCatchment'), 'Begins', 'left'], [await around(s, text('Half width'), field('Tier halfWidth max')), 'Width', 'left']]);
    await s.load('course-5');
    await a.view('Map', 'Rivers');
    await drawn(s);
    await s.still('course/rivers-map');
  },

  // Lesson 6
  'course/halls': clip('5', halls),
  'course/passages': clip('6-halls', passages),
  'course/mouths': clip('6-passages', mouths),
  'course/moss': clip('6-mouths', moss),
  'course/mossblocks': clip('6-moss', mossBlocks),
  'course/pools': clip('6-mossBlocks', pools),
  'course/explore': async s => {
    const a = await begin(s, 6);
    await s.say('3D world has a second tab, Caves. It shows all caves of a region together.');
    await a.view('3D world');
    await a.click(button('Caves'));
    await a.rest(1);
    await s.say('Mint is air, blue is water. Turn them with the right mouse button.');
    await s.drag({x: 456, y: 164, width: 640, height: 390}, 240, 10, {button: 'right', seconds: 2});
    await s.say('Pull the top number of Y down to look deeper.');
    await s.drag({x: 1240, y: 151, width: 26, height: 18}, 0, 300, {seconds: 2.4});
    await a.rest(1.2);
    await s.say('Section shows a flat cut through rock and caves.');
    await a.click('Section');
    await a.rest(1.5);
  },
  'course/cave-pictures': async s => {
    await s.load('course-6-halls');
    const a = new Quick(s);
    await a.open('Caves', 'Halls');
    await drawn(s);
    await s.still('course/cave-design', [[{...await row(s, 'Open Halls', 'Caves'), width: 160}, 'Cave', 'right'], [await around(s, 'Across X', '3D cutaway'), 'Views'], [await around(s, 'Shape', 'Position'), 'Groups'], [await around(s, await a.line('Cavern size', 112), field('Cavern coverage')), 'Size', 'left']]);
    await s.load('course-6');
    await a.view('3D world', 'Caves');
    await drawn(s);
    await s.still('course/region-caves');
  },
};
