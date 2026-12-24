// Lessons 11 to 16 of the course: Pine Coast from a blank project to land, water and caves.
// Each step is written once. A film plays it slowly with captions, a pack scene plays it quickly
// and keeps the result, so the pack always is what the film shows.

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

class Hand {
  constructor(s) { this.s = s; }

  /** Opens a view, and a file in its list. */
  async view(name, file) {
    if (await this.s.app.getByPlaceholder('Search pack').isVisible().catch(() => false)) await this.click('Views');
    await this.click(button(name));
    if (file && name === 'Cave explorer') await this.click('Cave design');
    if (file) await this.open(file);
  }

  /** The row of a file in the list beside a view. The project has the same name as its dimension. */
  async open(file) {
    for (let i = 0; i < 40; i++) {
      const {app} = this.s;
      for (const rows of [app.getByText(file, {exact: true}), app.getByRole('button', {name: file + '.json', exact: true})]) {
        for (const row of await rows.all()) {
          const box = await this.s.box(row).catch(() => ({x: 0}));
          if (box.x > 200 && box.x < 420) return this.click(box);
        }
      }
      await this.s.wait(.1);
    }
    throw new Error('The list has no ' + file);
  }

  /** Opens a list of choices, searches it and takes one. */
  async pick(opener, text, name = text) {
    await this.click(opener);
    await this.type(search, text, false);
    await this.click(option(name));
  }

  /** Fills a field in, unless Studio has already done it. */
  async want(target, text) {
    if (await (await this.s.find(target)).inputValue() !== text) await this.type(target, text, false);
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

  /** Opens the settings of a file. */
  async settings(file) {
    await this.view('Geography', file);
    await this.click('Settings');
  }

  /** Gives the open file another key. */
  async rename(key) {
    await this.click('Manage resource');
    await this.type('New key', key, false);
    await this.click('Rename');
  }
}

/** Does the steps at once, for scenes that prepare a pack. */
class Quick extends Hand {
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
  async zoom() {}
  async whole() {}
  async off(work) { await work(this); }
}

/** Does the steps in front of the camera. */
class Slow extends Hand {
  async click(target) { await this.s.click(target); await this.s.quiet(); }
  type(target, text, enter = true) { return this.s.type(target, String(text), {enter}); }
  say(text) { return this.s.say(text); }
  mark(...args) { return this.s.mark(...args); }
  rest(seconds) { return this.s.wait(seconds); }
  zoom(...args) { return this.s.zoom(...args); }
  whole() { return this.s.whole(); }
  /** Repeats something the viewer has seen, off camera. */
  off(work) { return this.s.cut(() => work(new Quick(this.s))); }
}

// Lesson 11

async function blank(a) {
  await a.say('Create dimension starts a design from nothing.');
  await a.click('Create dimension');
  await a.say('Give your dimension a name.');
  await a.type('Dimension name', 'Pine Coast', false);
  await a.say('Studio makes the identifier from the name. Files and commands use it.');
  await a.mark('Identifier', 'Used by files and commands');
  await a.rest(1);
  await a.say('Author and description are notes for people who open your pack.');
  await a.type('Description', 'Pine forest on a cold coast', false);
  await a.say('Foundation is the landscape you start with. Blank is empty and flat.');
  await a.click(button('Foundation'));
  await a.click('Blank');
  await a.say('World settings hold the height of the world and of the sea.');
  await a.click(button('World settings'));
  await a.mark('Sea level', 'Height of the water');
  await a.rest(1);
  await a.say('Keep these numbers. Go to Review and create the project.');
  await a.click(button('Review'));
  await a.click('Create project');
  await a.s.find('Search everywhere', {limit: 60});
  await a.s.quiet();
  await a.say('The workspace opens. Your dimension is flat grass with no end.');
}

// Lesson 12

async function noise(a) {
  await a.view('Noise');
  await a.say('This is the generator of your land. FLAT gives the same height everywhere.');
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
  await a.click('Output');
  await a.say('An exponent of 2 presses low ground flat and keeps the peaks.');
  await a.type(field('Generator exponent'), 2);
  await a.rest(1);
  await a.say('The interpolator blends the ground where two biomes meet.');
  await a.pick('Choose Interpolator function', 'BILINEAR_STARCAST_9');
  await a.type(field('Interpolator horizontalScale'), 24);
  await a.say('This generator makes hills now, so give it that name.');
  await a.rename('hills');
  await a.rest(1);
}

async function heights(a) {
  await a.view('Geography', 'biomes/starter');
  await a.say('The biome decides how high the pattern reaches, counted from the sea.');
  await a.mark(field('Terrain 1 min'), 'Lowest');
  await a.mark(field('Terrain 1 max'), 'Highest');
  await a.rest(1);
  await a.say('-14 puts the lowest ground 14 blocks under the sea.');
  await a.type(field('Terrain 1 min'), -14);
  await a.say('70 lets the highest peaks rise 70 blocks above it.');
  await a.type(field('Terrain 1 max'), 70);
  await a.rest(1.5);
}

// Lesson 13

async function names(a) {
  await a.view('Geography', 'regions/starter');
  await a.say('The region is a list of biomes. It needs a real name.');
  await a.rename('lowlands');
  await a.say('Studio changes every file that uses the old key.');
  await a.view('Geography', 'regions/lowlands');
  await a.type(field('name'), 'Lowlands');
  await a.say('Now the biome. It becomes the pine forest.');
  await a.open('biomes/starter');
  await a.rename('pine-forest');
}

async function forest(a) {
  await a.view('Geography', 'biomes/pine-forest');
  await a.type(field('name'), 'Pine Forest');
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
  await a.open('regions/lowlands');
  await a.say('Create biome adds a second biome to this region.');
  await a.click('Create biome');
  await a.say('Meadow brings low ground, grass and a mild climate with it.');
  await a.click('Meadow');
  await a.type('Biome name', 'Meadow', false);
  await a.want('Biome key', 'meadow');
  await a.say('Plants come in a later lesson. Set Ground cover to None.');
  await a.pick('Ground cover', 'None');
  await a.click(last('Create biome'));
  await a.rest(1);
}

/** Makes an empty biome for one of the lists of the region and takes the forest out of that list. */
async function role(a, list, key, vanilla, min, max) {
  await a.click('Add ' + list);
  await a.click(last('Create biome'));
  await a.type('Resource key', key, false);
  await a.click(last('Create biome'));
  await a.click(`Remove ${list} 1`);
  await a.open('biomes/' + key);
  await a.pick('Choose derivative', vanilla, new RegExp(`minecraft:${vanilla}$`));
  await a.pick('Choose vanillaDerivative', vanilla, new RegExp(`minecraft:${vanilla}$`));
  await a.type(field('Terrain 1 min'), min);
  await a.type(field('Terrain 1 max'), max);
}

async function sea(a) {
  await a.open('regions/lowlands');
  await a.say('The forest also stands in the Sea and Shore lists. Give both their own biome.');
  await a.mark('Add seaBiomes', 'Sea');
  await a.mark('Add shoreBiomes', 'Shore');
  await a.rest(1);
  await a.say('Add an entry to Sea and create a biome with the key sea.');
  await a.click('Add seaBiomes');
  await a.click(last('Create biome'));
  await a.type('Resource key', 'sea', false);
  await a.click(last('Create biome'));
  await a.say('Take the forest out of the list.');
  await a.click('Remove seaBiomes 1');
  await a.say('Open the biome. It has its name already and needs a cold ocean.');
  await a.open('biomes/sea');
  await a.pick('Choose derivative', 'cold_ocean', /minecraft:cold_ocean$/);
  await a.pick('Choose vanillaDerivative', 'cold_ocean', /minecraft:cold_ocean$/);
  await a.say('Both heights are below zero, so this ground is always under water.');
  await a.type(field('Terrain 1 min'), -36);
  await a.type(field('Terrain 1 max'), -6);
  await a.rest(1);
}

async function beach(a) {
  await a.open('regions/lowlands');
  await role(a, 'shoreBiomes', 'beach', 'beach', 0, 3);
}

async function region(a) {
  await a.open('dimensions/pine-coast');
  await a.say('Mountains get a region of their own. Open the dimension and create one.');
  await a.click('Create region');
  await a.type('Region name', 'Uplands', false);
  await a.want('Region key', 'uplands');
  await a.say('The pine forest grows here too, so it is the first biome.');
  await a.click('Add region');
  await a.rest(1);
}

async function highlands(a) {
  await a.open('regions/uplands');
  await a.say('Create the highlands in this region.');
  await a.click('Create biome');
  await a.click('Forest');
  await a.type('Biome name', 'Highlands', false);
  await a.want('Biome key', 'highlands');
  await a.say('Terrain chooses the shape. Mountain range goes up to 136 blocks.');
  await a.pick('Terrain', 'Mountain range');
  await a.say('Polar brings little rain. Windswept hills gives a cool sky.');
  await a.pick('Climate', 'Polar');
  await a.pick('Minecraft biome', 'windswept_hills', /windswept_hills/);
  await a.off(async q => { await q.pick('Object', 'None'); await q.pick('Ground cover', 'None'); });
  await a.click(last('Create biome'));
  await a.say('The region needs the same sea and beach as the lowlands.');
  await a.open('regions/uplands');
  await a.pick('Add seaBiomes', 'sea');
  await a.pick('Add shoreBiomes', 'beach');
  await a.rest(1);
}

async function sizes(a) {
  await a.view('Geography', 'dimensions/pine-coast');
  await a.say('The biomes are small patches. Four numbers of the dimension change that.');
  await a.rest(1);
  await a.say('Land chance 0.8 gives you more land than sea.');
  await a.type(field('landChance'), .8);
  await a.rest(1);
  await a.say('This map shows only regions. Continent zoom sets the size of land and sea.');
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
  for (const name of ['lowlands', 'uplands']) {
    await a.open('regions/' + name);
    if (name === 'lowlands') await a.say('Shore width makes sure that steep coasts get a beach too.');
    else await a.say('Set it in both regions.');
    await a.type(field('shoreMinimumWidth'), 5);
  }
  await a.say('The Biomes map shows wide land with a coast.');
  await a.view('Biomes');
  await a.rest(1.5);
}

const mapColors = [['pine-forest', '#2F6B46'], ['meadow', '#8DBB5A'], ['highlands', '#8F9284'], ['beach', '#E4C88D'], ['sea', '#3A6EA5']];

async function color(a, key, hex) {
  await a.settings('biomes/' + key);
  await a.property('color');
  await a.type('Hex color', hex);
  await a.click('Use color');
}

async function colors(a) {
  await a.say('The forest has the blue of the water on the maps. Give it a color you know.');
  await a.settings('biomes/pine-forest');
  await a.say('Search for color and add it.');
  await a.property('color');
  await a.type('Hex color', '#2F6B46');
  await a.click('Use color');
  await a.say('Do the same in the other four biomes.');
  await a.off(async q => { for (const [key, hex] of mapColors.slice(1)) await color(q, key, hex); await q.view('Biomes'); });
}

// Lesson 14

/** Lets the blocks of the first layer lie in patches. */
async function spread(a, file) {
  await a.click('Layer 1');
  await a.type(field('Layer zoom'), .5);
  await a.click('Layer noise');
  await a.pick(last('Edit style'), 'SIMPLEX', /^SIMPLEX\b(?!_)/);
  await a.view('Palettes', file);
}

async function floor(a) {
  await a.view('Palettes', 'biomes/pine-forest');
  await a.say('Palettes cuts the ground open. The forest is grass and nothing else.');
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
  await a.view('Palettes', 'biomes/pine-forest');
  await a.rest(1);
}

async function light(a) {
  await a.open('biomes/meadow');
  await a.click('Remove block 3');
  await a.click('Remove block 2');
}

async function sand(a) {
  await a.open('biomes/beach');
  await a.say('The beach needs sand. Start with the Sandstone template.');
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
  await a.open('biomes/sea');
  await a.click('Material templates');
  await a.click('Replace with Reef bed');
}

async function stones(a) {
  await a.open('biomes/highlands');
  await a.say('High ground is thin grass with bare stone between it.');
  for (const [i, name, weight] of [[2, 'stone', 3], [3, 'gravel', 1]]) {
    await a.click('Change block ' + i);
    await a.block(name);
    await a.type(field('Weight ' + i), weight);
  }
  await a.type(field('Weight 1'), 4);
  await a.off(q => spread(q, 'biomes/highlands'));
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
  await a.view('Palettes', 'biomes/highlands');
  await a.say('Give the soil in layer 2 the same limit. Only stone is left.');
  await a.off(async q => {
    await q.click('Layer 2');
    await q.click('Layer settings');
    await q.property('slopeCondition');
    await q.property('maximumSlope', 3);
  });
  await a.rest(1);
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
  await a.settings('dimensions/pine-coast');
  await a.say('Ores are deposits: pockets of another block in the rock.');
  await a.property('deposits');
  await a.click('Edit #1');
  await a.say('Heights count from the bottom of the world, so 64 is Y 0.');
  await ore(a, ores[0]);
  await a.rest(1);
}

async function moreOres(a) {
  await a.settings('dimensions/pine-coast');
  for (const [i, kind] of ores.slice(1).entries()) {
    while (!await a.s.has('Root')) await a.click('Edit deposits');
    await a.click('Root');
    await a.click('Edit deposits');
    await a.click(`Duplicate #${i + 1}`);
    await a.click(`Edit #${i + 2}`);
    await ore(a, kind);
  }
}

// Lesson 15

async function rivers(a) {
  await a.view('Hydrology', 'dimensions/pine-coast');
  await a.say('Hydrology is everything about water on land. It is still off.');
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

async function cave(a, template, key) {
  await a.view('Cave explorer');
  await a.pick('Cave templates', template);
  await a.type('Resource key', key, false);
  await a.click('Create cave');
  await a.rest(1);
}

async function assign(a) {
  await a.pick('Assign cave', 'pine-coast');
  await a.click('Assign cave');
}

async function halls(a) {
  await a.say('A cave template is a finished shape. Pillar halls are wide and high.');
  await cave(a, 'Pillar halls', 'halls');
  await a.say('Nothing uses the shape yet. Assign it to the dimension.');
  await assign(a);
  await a.rest(1);
}

async function passages(a) {
  await a.say('Winding passages are tunnels. They connect the halls.');
  await cave(a, 'Winding passages', 'passages');
  await a.say('Assign them to the dimension too.');
  await assign(a);
  await a.say('This template is dense. A gap of 160 leaves rock between the tunnels.');
  await a.type(ending('horizontal'), 160);
  await a.type(ending('vertical'), 70);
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
  await a.view('Geography', 'regions/lowlands');
  await a.say('A cave biome paints the floor, walls and ceiling of the caves.');
  await a.click('Add caveBiomes');
  await a.click(last('Create biome'));
  await a.type('Resource key', 'moss-cave', false);
  await a.click(last('Create biome'));
  await a.open('biomes/moss-cave');
  await a.type(field('name'), 'Moss Cave');
  await a.say('Lush caves is its Minecraft biome.');
  await a.pick('Choose derivative', 'lush_caves', /minecraft:lush_caves/);
  await a.pick('Choose vanillaDerivative', 'lush_caves', /minecraft:lush_caves/);
  await a.open('regions/uplands');
  await a.say('The uplands use the same cave biome.');
  await a.pick('Add caveBiomes', 'moss-cave');
}

async function mossBlocks(a) {
  await a.view('Palettes', 'biomes/moss-cave');
  await a.say('Change the grass to moss.');
  await a.click('Change block 1');
  await a.block('moss_block');
  await a.type(field('Weight 1'), 5);
  await a.say('Weight 5 keeps the moss common. Clay is the second block.');
  await a.click('Add block');
  await a.block('clay');
  await a.say('Cave ceiling has its own layers.');
  await a.click('Cave ceiling');
  await a.click('Add layer');
  await a.block('moss_block');
  await a.say('Moss and stone get equal shares.');
  await a.click('Add block');
  await a.block('stone');
}

async function pools(a) {
  await a.view('Hydrology', 'dimensions/pine-coast');
  await a.say('Underground river puts water on the floor of the caves.');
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

/** What is open when a step begins. */
const places = new Map([
  [noise, ['3D world']],
  [output, ['Noise']],
  [heights, ['3D world']],
  [names, ['Geography']],
  [forest, ['Geography']],
  [meadow, ['Geography', 'regions/lowlands']],
  [sea, ['Geography', 'regions/lowlands']],
  [beach, ['Geography', 'regions/lowlands']],
  [region, ['Geography', 'dimensions/pine-coast']],
  [highlands, ['Geography', 'regions/uplands']],
  [sizes, ['Biomes']],
  [shores, ['Geography', 'regions/lowlands']],
  [colors, ['Geography', 'biomes/pine-forest']],
  [floor, ['3D world']],
  [patches, ['Palettes', 'biomes/pine-forest']],
  [light, ['Palettes', 'biomes/meadow']],
  [sand, ['Palettes', 'biomes/meadow']],
  [bed, ['Palettes', 'biomes/sea']],
  [stones, ['Palettes', 'biomes/highlands']],
  [slopes, ['Palettes', 'biomes/highlands']],
  [deposits, ['Geography']],
  [rivers, ['3D world']],
  [lakes, ['Hydrology', 'dimensions/pine-coast']],
  [halls, ['Cave explorer']],
  [passages, ['Cave explorer']],
  [mouths, ['Cave explorer', 'caves/passages']],
  [moss, ['Cave explorer']],
  [mossBlocks, ['Palettes']],
  [pools, ['Cave explorer']],
]);

const enter = async (a, step) => places.has(step) && a.view(...places.get(step));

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
    await a.click('Overview');
    console.log(`lesson ${n + 1}: ` + (await s.look()).split('\n').filter(line => /checks passed|issue|observations/i.test(line)).join(' '));
  }
}

/** A film of some steps. It begins with the pack `course-<from>`. */
const clip = (from, ...steps) => async s => {
  await s.load('course-' + from);
  await enter(new Quick(s), steps[0]);
  await s.roll();
  const a = new Slow(s);
  for (const step of steps) await step(a);
  await s.wait(1);
};

/** The land in the 3D world, without the sliders around it. */
const picture = {x: 326, y: 100, width: 896, height: 470};

/** The picture of a map, and of a noise. */
const map = {x: 285, y: 52, width: 650, height: 636}, sample = {x: 494, y: 150, width: 443, height: 365};

/** Words on the page. */
const text = words => app => app.getByText(words, {exact: true}).first();

/** The place of two controls and everything between them. */
async function span(s, first, last) {
  const a = await s.area(first), b = await s.area(last);
  return {x: a.x, y: a.y, width: b.x + b.width - a.x, height: b.y + b.height - a.y};
}

/** Opens the 3D world and takes a picture of all of it. */
async function world(s, name, turn = 0) {
  const a = new Quick(s);
  await a.view('3D world');
  await s.wait(1);
  await s.quiet();
  if (turn) { await s.drag(land, turn, 0, {button: 'right', seconds: .3}); await s.wait(.5); await s.quiet(); }
  await s.still(name, [], {crop: picture});
}

/** The same view once for each value of one field. */
async function compare(s, file, name, shots, view = '3D world', turn = 0) {
  const a = new Quick(s);
  for (const [value, still] of shots) {
    await a.view('Geography', file);
    await a.type(field(name), value);
    await a.view(view);
    await s.wait(1);
    await s.quiet();
    if (turn) { await s.drag(land, turn, 0, {button: 'right', seconds: .3}); await s.wait(.5); await s.quiet(); }
    await s.still('course/' + still, [], {crop: view === '3D world' ? picture : map});
  }
}

/** A file in the tree of the Pack tab. */
const inPack = (name, i = 0) => app => app.getByText(name, {exact: true}).nth(i);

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
    await s.still('course/project', [['Dimension name', 'Name'], ['Identifier', 'Identifier'], ['Author', 'Author'], ['Description', 'Description']]);
    await a.click(button('Foundation'));
    await a.click('Blank');
    await a.click(button('World settings'));
    await s.still('course/world', [['Floor', 'Lowest block'], ['Ceiling', 'Top'], ['Sea level', 'Water']]);
  },
  'course/files': async s => {
    await s.load('course-1');
    await s.roll();
    await s.say('Pack shows the files your dimension is made of. There are four.');
    await s.click('Pack');
    await s.quiet();
    await s.wait(.6);
    await s.say('The dimension holds what is true everywhere and names its regions.');
    await s.click(inPack('pine-coast.json'));
    await s.quiet();
    await s.wait(.8);
    await s.say('The region names the biomes that may grow in it.');
    await s.click(last('regions'));
    await s.click(inPack('starter.json'));
    await s.quiet();
    await s.wait(.8);
    await s.say('The biome says what the ground is made of and how high it is.');
    await s.click(last('biomes'));
    await s.click(inPack('starter.json'));
    await s.quiet();
    await s.wait(.8);
    await s.say('The generator is the shape of the ground. This one is flat.');
    await s.click(last('generators'));
    await s.click(inPack('flat.json'));
    await s.quiet();
    await s.wait(1.5);
  },
  'course/files-pictures': async s => {
    await s.load('course-1');
    await s.click('Pack');
    for (const folder of ['regions', 'generators', 'biomes']) await s.click(last(folder));
    await s.quiet();
    await s.still('course/files', [[inPack('pine-coast.json'), 'Dimension'], [inPack('starter.json', 1), 'Region'], [inPack('starter.json', 0), 'Biome'], [inPack('flat.json'), 'Generator']]);
    await world(s, 'course/blank-done');
  },
  'course/back': async s => {
    await s.load('course-1');
    await s.roll();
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
    await s.load('course-2');
    const a = new Slow(s);
    await s.roll();
    await s.say('Height shows the land from above. Blue is under water.');
    await a.click(button('Height'));
    await s.move({x: 620, y: 250, width: 120, height: 90});
    await s.wait(.8);
    await s.move({x: 820, y: 420, width: 80, height: 60});
    await s.say('The line below reads the height under the pointer.');
    await s.wait(1);
    await s.say('3D world shows the same place as land.');
    await a.click(button('3D world'));
    await s.say('Turn it with the right mouse button. Scroll to come closer.');
    await s.drag(land, 230, 20, {button: 'right', seconds: 2});
    await s.wheel(land, -420);
    await s.wait(1);
  },
  'course/terrain-pictures': async s => {
    await s.load('course-2-noise');
    const a = new Quick(s);
    await a.view('Noise');
    await s.still('course/noise-view', [[sample, 'Noise'], ['Choose noise style', 'Style'], [field('Style zoom'), 'Zoom'], ['Output', 'Second page']]);
    await s.load('course-2');
    await world(s, 'course/terrain-done');
    for (const [value, name] of [[1, 'zoom-1'], [8, 'zoom-8'], [3, 'zoom-3']]) {
      await a.view('Noise');
      await a.type(field('Style zoom'), value);
      await world(s, 'course/' + name);
    }
    for (const [value, name] of [[1, 'exponent-1'], [4, 'exponent-4'], [2, 'exponent-2']]) {
      await a.view('Noise');
      await a.click('Output');
      await a.type(field('Generator exponent'), value);
      await world(s, 'course/' + name);
    }
  },
  'course/range-pictures': async s => {
    await s.load('course-2');
    const a = new Quick(s);
    await a.view('Geography', 'biomes/starter');
    await s.still('course/offsets', [['hills', 'Generator'], [field('Terrain 1 min'), 'Lowest'], [field('Terrain 1 max'), 'Highest']]);
    for (const [min, max, name] of [[3, 20, 'range-low'], [-40, 70, 'range-deep'], [-14, 70, 'range-mid']]) {
      await a.view('Geography', 'biomes/starter');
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
    await a.view('Biomes');
    await s.still('course/biomes-map');
    await s.load('course-3-beach');
    await a.view('Geography', 'regions/lowlands');
    await s.still('course/region-panel', [['Create biome', 'Makes a biome'], ['Add landBiomes', 'Land', 'left'], ['Add seaBiomes', 'Sea', 'left'], ['Add shoreBiomes', 'Shore', 'left'], ['Remove landBiomes 1', 'Takes it out', 'foot']]);
    await s.load('course-3-forest');
    await a.view('Geography', 'regions/lowlands');
    await a.click('Create biome');
    await a.click('Meadow');
    await a.type('Biome name', 'Meadow', false);
    await a.want('Biome key', 'meadow');
    await s.still('course/create-biome', [['Meadow', 'Landscapes'], ['In region', 'Between its neighbors'], ['Biome name', 'Name and key'], ['Land region', 'Region'], ['Terrain', 'Shape'], ['Climate', 'Rain']]);
  },
  'course/size-pictures': async s => {
    await s.load('course-3');
    await compare(s, 'dimensions/pine-coast', 'continentZoom', [[1, 'continent-1'], [12, 'continent-12'], [4, 'continent-4']], 'Biomes');
    await compare(s, 'dimensions/pine-coast', 'biomeZoom', [[1, 'biome-1'], [4, 'biome-4']], 'Biomes');
    await compare(s, 'dimensions/pine-coast', 'landChance', [[.35, 'chance-35'], [.625, 'chance-62'], [.8, 'chance-80']], 'Biomes');
  },
  'course/shore-pictures': async s => {
    await s.load('course-3');
    const a = new Quick(s);
    for (const [value, name] of [[0, 'shore-0'], [20, 'shore-20'], [5, 'shore-5']]) {
      for (const region of ['lowlands', 'uplands']) {
        await a.view('Geography', 'regions/' + region);
        await a.type(field('shoreMinimumWidth'), value);
      }
      await a.view('Biomes');
      if (value === 0) {
        for (let i = 0; i < 2; i++) await a.click('Zoom in');
        await s.drag(map, 200, 260, {button: 'middle', seconds: .3});
      }
      await s.wait(1);
      await s.quiet();
      await s.still('course/' + name, [], {crop: map});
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
    await a.view('Palettes', 'biomes/pine-forest');
    await a.click('Layer 1');
    await s.still('course/palettes', [[{x: 514, y: 126, width: 420, height: 300}, 'Ground'], ['Material templates', 'Finished stacks'], ['Layer 1', 'Layers'], [field('Minimum thickness'), 'Thickness'], [field('Layer zoom'), 'Pattern'], [field('Weight 1'), 'Share']]);
  },

  // Lesson 5
  'course/river': clip('4', rivers),
  'course/lakes': clip('5-rivers', lakes),
  'course/find-river': async s => {
    await s.load('course-5');
    await s.roll();
    await s.say('Where does the river run? The Rivers map knows.');
    await s.click('Rivers');
    await s.quiet();
    await s.wait(.8);
    await s.say('Click a kind of water in the list to light it up.');
    await s.click(app => app.getByRole('button', {name: /^River\b/}).last());
    await s.quiet();
    await s.wait(1.2);
    await s.say('View in 3D opens the middle of the map as blocks.');
    await s.click('View in 3D');
    await s.quiet();
    await s.wait(.6);
    await s.drag(land, -170, 30, {button: 'right', seconds: 2});
    await s.wheel(land, -300);
    await s.wait(1);
  },
  'course/water-pictures': async s => {
    await s.load('course-5-rivers');
    const a = new Quick(s);
    await a.view('Hydrology', 'dimensions/pine-coast');
    await a.click('Channels');
    await a.click('river');
    await s.still('course/hydrology', [['Water templates', 'Templates'], [await span(s, 'Channel', '3D'), 'Preview'], [await span(s, 'stream', 'major'), 'Size'], [{x: 948, y: 46, width: 306, height: 62}, 'Groups'], [text('Catchment'), 'Begins'], [text('Half width'), 'Width']]);
    await s.load('course-5');
    await a.view('Rivers');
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
    await s.load('course-6');
    await new Quick(s).view('Cave explorer');
    await s.roll();
    await s.say('Region caves hides the rock and shows only the caves.');
    await s.click('Region caves');
    await s.quiet();
    await s.wait(1);
    await s.say('Mint is air, blue is water. Turn them with the right mouse button.');
    await s.drag({x: 480, y: 180, width: 600, height: 340}, 240, 10, {button: 'right', seconds: 2});
    await s.say('Pull the top number of Y down to look deeper.');
    await s.drag({x: 1240, y: 151, width: 26, height: 18}, 0, 300, {seconds: 2.4});
    await s.quiet();
    await s.wait(1.2);
    await s.say('Section shows a flat cut through rock and caves.');
    await s.click('Section');
    await s.quiet();
    await s.wait(1.5);
  },
  'course/cave-pictures': async s => {
    await s.load('course-6-halls');
    const a = new Quick(s);
    await a.view('Cave explorer', 'caves/halls');
    await a.click('Shape');
    await s.still('course/cave-design', [['caves/halls.json', 'File'], ['Cave templates', 'Templates'], ['Assign cave', 'Use'], [await span(s, 'Across X', '3D cutaway'), 'Views'], [await span(s, 'Shape', 'Position'), 'Groups'], [await span(s, field('Cavern size'), field('Cavern coverage')), 'Size']]);
    await s.load('course-6');
    await a.view('Cave explorer');
    await a.click('Region caves');
    await s.still('course/region-caves');
  },
};
