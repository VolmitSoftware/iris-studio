// The first design steps of a dimension: Project, Foundation, World settings, Geography, Regions, Biomes and Materials.
const land = {x: 809, y: 117, width: 419, height: 369};
const map = {x: 820, y: 117, width: 397, height: 397};
const pane = {x: 738, y: 44, width: 536, height: 660};
const work = {x: 236, y: 44, width: 1034, height: 560};
const list = {x: 10, y: 78, width: 212, height: 408};

/** Waits until the picture on the right is finished too. */
async function calm(s, limit = 60) {
  const busy = () => /Loading|Generating|Preparing|Sketching|Calculating|Sampling|Planning|Updating|Finding candidate/.test(document.body.innerText);
  for (let still = 0, until = Date.now() + limit * 1000; still < 4 && Date.now() < until;) {
    still = await s.frame.evaluate(busy) ? 0 : still + 1;
    await s.wait(.12);
  }
}

/** Starts a design off camera and opens one of its steps. */
async function design(s, foundation, step, name = 'Amber Hills') {
  await s.open();
  await (await s.find('Create dimension')).click();
  await (await s.find('Dimension name')).fill(name);
  await (await s.find('Foundation')).click();
  await (await s.find(foundation)).click();
  if (step) await (await s.find(step)).click();
  await calm(s);
}

/** Writes a value into a field without the pointer. */
async function set(s, label, value) {
  await (await s.find(label)).fill(String(value));
  await s.wait(.45);
  await calm(s);
}

/** Clicks controls without the pointer. */
async function press(s, ...targets) {
  for (const target of targets) await (await s.find(target)).click();
  await s.wait(.35);
  await calm(s);
}

/** The button below the settings. The list on the left has one of the same name. */
const review = app => app.getByRole('button', {name: 'Review', exact: true}).last();
const starts = text => app => app.getByRole('button', {name: new RegExp('^' + text)});

/** Scrolls over the middle of a box without the pointer. */
async function scroll(s, box, amount) {
  const at = await s.onFilm({x: box.x + box.width / 2, y: box.y + box.height / 2, width: 0, height: 0});
  await s.page.mouse.move(at.x, at.y);
  await s.page.mouse.wheel(0, amount);
  await s.wait(.8);
  await calm(s);
}

/** Pictures of the same view with one setting changed. The land starts from the same distance every time. */
async function pair(s, name, crop, ...looks) {
  for (const [suffix, change, amount] of looks) {
    if (change) await change();
    await calm(s);
    if (crop === land) await close(s, amount);
    await s.wait(.5);
    await s.still(`wizard/${name}-${suffix}`, [], {crop, pad: 0});
  }
}

/** Shows the 3D picture from its first view and comes a little closer. The view keeps its zoom otherwise. */
async function close(s, amount = -80) {
  await press(s, '3D', 'Frame selection');
  await scroll(s, land, amount);
}

/** A seed where region 0, 0 has a coast and hardly any starter land. The map stays there when regions change. */
async function wideLand(s) {
  await set(s, 'Land chance', .8);
  await press(s, 'Fit current region');
  await set(s, 'World seed', 9);
}

/** The hills of the starter biome alone in 3D, without rivers and ponds. */
async function bareLand(s) {
  await design(s, 'Rolling hills', 'Regions');
  await press(s, 'Clear regions', 'Water', 'Rivers, ponds and lakes', 'Geography', '3D');
}

/** One region of the templates after another, on the same land. */
async function regionPictures(s, foundation, names) {
  await design(s, foundation, 'Regions');
  await press(s, 'Clear regions', names[0], 'Geography');
  await wideLand(s);
  await press(s, 'Regions');
  for (const [i, name] of names.entries()) {
    if (i > 0) {
      await press(s, 'Clear regions');
      await set(s, 'Find a region or biome', name);
      await press(s, name);
    }
    await pair(s, 'region', land, [name.toLowerCase().replaceAll(' ', '-'), null, -62]);
  }
}

module.exports = {
  // Page 30: Project and Foundation

  'wizard/steps': async s => {
    await s.open();
    await s.roll();
    await s.say('Create dimension opens the design steps.');
    await s.click('Create dimension');
    await calm(s);
    await s.say('Twelve steps build your dimension. The number shows where you are.');
    await s.mark(list, 'The steps');
    await s.wait(.8);
    await s.say('Type a name first. The files get the same name.');
    await s.type('Dimension name', 'Amber Hills');
    await s.say('Next goes on to the following step.');
    await s.click('Next');
    await calm(s);
    await s.say('Choose a foundation. The picture on the right shows it.');
    await s.click('Rolling hills');
    await calm(s);
    await s.wait(.6);
    await s.say('You can also open any step from the list.');
    await s.click('Geography');
    await calm(s);
    await s.wait(.6);
    await s.say('Back returns to the step before it.');
    await s.click('Back');
    await calm(s);
    await s.wait(.5);
    await s.say('Review jumps to the end. Your files are made there, not before.');
    await s.click(review);
    await s.find('Create project');
    await s.mark('Create project', 'Makes the files');
    await s.wait(1.2);
    await s.say('Cancel throws the design away and closes the steps.');
    await s.mark('Cancel', 'Nothing is kept');
    await s.wait(1.2);
  },
  'wizard/project': async s => {
    await design(s, 'Rolling hills', 'Project');
    await set(s, 'Author', 'Robin');
    await set(s, 'Description', 'Quiet hills with orchards and redwoods');
    await s.still('wizard/project', [
      [list, 'The steps'], ['Dimension name', 'Name'], ['Author', 'Author'], ['Description', 'Description'],
      ['Next', 'Next'], [review, 'Review'], ['Cancel', 'Cancel'],
      [{x: 775, y: 82, width: 487, height: 264}, 'Picture'], [{x: 775, y: 420, width: 487, height: 70}, 'Facts'],
    ]);
  },
  'wizard/tools': async s => {
    await design(s, 'Rolling hills', 'Geography');
    await s.still('wizard/map-tools', [
      ['Height', 'Tab'], ['3D', '3D'], ['Grid', 'Grid'], ['Shading', 'Shading'], ['Fit current region', 'Fit'],
      [{x: 775, y: 517, width: 350, height: 18}, 'What you see'], [{x: 775, y: 538, width: 487, height: 126}, 'Measured'],
      [{x: 775, y: 669, width: 390, height: 18}, 'Region'],
    ], {crop: pane, pad: 0});
    await press(s, '3D');
    await s.still('wizard/view-tools', [
      ['Z range', 'Z'], ['Region slice', 'Y'], ['X range', 'X'], ['Walk around', 'Walk'], ['Pick starting block', 'Pick'],
      ['Frame selection', 'Frame'], ['Surface', 'Reset'], [{x: 775, y: 518, width: 330, height: 42}, 'Where'],
    ], {crop: pane, pad: 0});
  },
  'wizard/preview': async s => {
    await design(s, 'Rolling hills', 'Geography');
    await s.roll();
    await s.say('This map shows how high the land is. Point at it to read a place.');
    await s.move({x: 1040, y: 300, width: 10, height: 10});
    await s.wait(.5);
    await s.move({x: 1110, y: 390, width: 10, height: 10}, {seconds: 1.2});
    await s.wait(.6);
    await s.say('Scroll to come closer or to see more.');
    await s.wheel(map, -260);
    await calm(s);
    await s.wait(.6);
    await s.say('Drag with the middle mouse button to move the map.');
    await s.drag(map, -110, 60, {button: 'middle'});
    await calm(s);
    await s.say('Drag a rectangle with the left button to measure only that part.');
    await s.drag(map, 150, 130, {x: .28, y: .3});
    await calm(s);
    await s.wait(.8);
    await s.say('A right-click takes the rectangle away.');
    await s.click(map, {button: 'right'});
    await calm(s);
    await s.say('Fit current region shows one region: 512 by 512 blocks.');
    await s.click('Fit current region');
    await calm(s);
    await s.wait(.7);
    await s.say('3D shows the same region as land. Right-drag turns it.');
    await s.click('3D');
    await calm(s);
    await s.drag(land, 170, 20, {button: 'right', seconds: 1.6});
    await s.wait(.6);
    await s.say('Drag the end of a ruler to cut the land open.');
    await s.drag({x: 775, y: 137, width: 31, height: 14}, 0, 150, {seconds: 1.8});
    await s.wait(.8);
    await s.say('Surface puts everything back.');
    await s.click('Surface');
    await s.wait(1);
  },
  'wizard/foundation': async s => {
    await design(s, 'Rolling hills', 'World settings');
    await s.roll();
    await s.say('Here the sea level is raised to 80 first.');
    await s.type('Sea level', '80');
    await calm(s);
    await s.say('Go back to Foundation and choose another landscape.');
    await s.click('Foundation');
    await calm(s);
    await s.click('Tropical');
    await calm(s);
    await s.wait(.8);
    await s.click('Frozen');
    await calm(s);
    await s.wait(.8);
    await s.say('World settings still has your sea level of 80.');
    await s.click('World settings');
    await calm(s);
    await s.mark('Sea level', 'Kept');
    await s.wait(1);
    await s.say('The land has the heights of Frozen, counted from your sea level.');
    await s.mark({x: 844, y: 82, width: 350, height: 298}, 'Heights of Frozen');
    await s.wait(1.4);
  },
  'wizard/foundation-step': async s => {
    await design(s, 'Tropical');
    await s.still('wizard/foundation', [
      [{x: 250, y: 101, width: 200, height: 18}, 'Summary'], [{x: 250, y: 128, width: 470, height: 100}, 'Foundations'],
      ['Use an existing ZIP', 'ZIP'], [{x: 775, y: 82, width: 487, height: 264}, 'Sample'], [{x: 775, y: 420, width: 487, height: 70}, 'Facts'],
    ]);
  },
  'wizard/foundations': async s => {
    await s.open();
    for (const name of ['Blank', 'Rolling hills', 'Desert', 'Frozen', 'Volcanic', 'Archipelago', 'Standard Overworld', 'Continental',
      'Skylands', 'Cavernous', 'Tropical', 'Fantasy', 'Underworld', 'End']) {
      await press(s, name);
      await s.wait(1);
      await calm(s);
      // The rows above the picture have different heights.
      const ruler = await s.area('Z range');
      const sample = {x: ruler.x + 124, y: ruler.y - 14, width: 480, height: ruler.height + 10};
      await scroll(s, {...sample, y: sample.y + sample.height * .56, height: sample.height * .44}, {Blank: -20, Cavernous: -125, Underworld: -125}[name] ?? -80);
      await s.wait(.8);
      await s.still('wizard/foundation-' + name.toLowerCase().replaceAll(' ', '-'), [], {crop: sample, pad: 0});
    }
  },

  // Page 31: World settings

  'wizard/world-step': async s => {
    await design(s, 'Rolling hills', 'World settings');
    await s.still('wizard/world', [
      ['Floor', 'Floor'], ['Ceiling', 'Ceiling'], ['Sea level', 'Sea level'], [{x: 250, y: 250, width: 321, height: 28}, 'Environment'],
      [{x: 775, y: 82, width: 487, height: 298}, 'Section'],
    ]);
    await set(s, 'Floor', -60);
    await s.still('wizard/world-error', [], {crop: {x: 236, y: 44, width: 510, height: 320}, pad: 0});
  },
  'wizard/world-clip': async s => {
    await design(s, 'Rolling hills', 'World settings');
    await s.zoom(work, 1.22);
    await s.move({x: 480, y: 58, width: 20, height: 8});
    await s.roll();
    await s.say('The picture is a cut through your world, from the floor to the ceiling.');
    await s.wait(1);
    await s.say('A lower floor makes room for deeper caves.');
    await s.type('Floor', '-128');
    await calm(s);
    await s.wait(.6);
    await s.say('A higher ceiling makes room for taller mountains and buildings.');
    await s.type('Ceiling', '512');
    await calm(s);
    await s.wait(.6);
    await s.say('Sea level moves the water, and the land goes with it.');
    await s.type('Sea level', '120');
    await calm(s);
    await s.wait(.8);
    await s.say('Floor and ceiling are multiples of 16. Studio tells you when one is not.');
    await s.type('Ceiling', '500');
    await s.wait(1.6);
    await s.type('Ceiling', '512');
    await calm(s);
    await s.wait(.8);
  },
  'wizard/world-pairs': async s => {
    const section = {x: 844, y: 82, width: 350, height: 298};
    await design(s, 'Rolling hills', 'World settings');
    await pair(s, 'sea', section, ['63'], ['120', () => set(s, 'Sea level', 120)]);
    await set(s, 'Sea level', 63);
    await press(s, 'Geography', '3D');
    await pair(s, 'floor', land, ['64', undefined, -26], ['256', async () => {
      await press(s, 'World settings');
      await set(s, 'Floor', -256);
      await press(s, 'Geography', '3D');
    }, -100]);
  },
  'wizard/ceiling-pairs': async s => {
    await design(s, 'Rolling hills', 'Regions');
    await press(s, 'Clear regions', 'Alpine divide', 'Geography');
    await wideLand(s);
    await press(s, '3D');
    await pair(s, 'ceiling', land, ['320'], ['112', async () => {
      await press(s, 'World settings');
      await set(s, 'Ceiling', 112);
      await press(s, 'Geography', '3D');
    }, 2]);
  },

  // Page 32: Geography

  'wizard/geography-step': async s => {
    await design(s, 'Rolling hills', 'Geography');
    await s.still('wizard/geography', [
      ['Terrain scale', 'Scale'], ['Land chance', 'Land'], ['Generator seed', 'Generator seed'], ['World seed', 'World seed'],
      [map, 'Map'], [{x: 775, y: 538, width: 487, height: 126}, 'Heights'],
    ]);
    await press(s, 'Regions', 'Clear regions', 'Geography');
    await s.still('wizard/offsets', [['Low offset', 'Low'], ['High offset', 'High']], {crop: {x: 206, y: 44, width: 540, height: 300}, pad: 0});
    await press(s, 'Foundation', 'Skylands', 'Geography');
    await s.still('wizard/skylands', [
      ['Minimum island Y', 'Minimum'], ['Maximum island Y', 'Maximum'], ['Island threshold', 'Threshold'],
    ], {crop: {x: 206, y: 44, width: 540, height: 410}, pad: 0});
  },
  'wizard/end-islands': async s => {
    await design(s, 'End', 'Geography');
    await s.still('wizard/end-islands', [
      ['Minimum island Y', 'Minimum'], ['Maximum island Y', 'Maximum'], ['Island threshold', 'Threshold'],
    ], {crop: {x: 206, y: 44, width: 540, height: 410}, pad: 0});
  },
  'wizard/geography-clip': async s => {
    await bareLand(s);
    await s.zoom(work, 1.22);
    await s.move({x: 480, y: 58, width: 20, height: 8});
    await s.roll();
    await s.say('This is the starter biome alone: gentle hills, 3 to 32 blocks above the sea.');
    await s.wait(1);
    await s.say('High offset sets the tops. At 110 the hills become mountains.');
    await s.type('High offset', '110');
    await calm(s);
    await s.wait(1);
    await s.say('A bigger terrain scale makes the mountains wide and calm.');
    await s.type('Terrain scale', '3');
    await calm(s);
    await s.wait(1);
    await s.say('A low offset below zero puts the valleys under water.');
    await s.type('Low offset', '-40');
    await calm(s);
    await s.wait(1);
    await s.say('Another generator seed gives other mountains with the same settings.');
    await s.type('Generator seed', '42');
    await calm(s);
    await s.wait(1.2);
  },
  'wizard/height-pairs': async s => {
    await bareLand(s);
    await pair(s, 'high', land, ['32'], ['110', () => set(s, 'High offset', 110)]);
    await pair(s, 'scale', land, ['1'], ['3', () => set(s, 'Terrain scale', 3)]);
    await pair(s, 'low', land, ['3'], ['minus-40', () => set(s, 'Low offset', -40)]);
    await pair(s, 'generator-seed', land, ['310'], ['42', () => set(s, 'Generator seed', 42)]);
  },
  'wizard/flat': async s => {
    await bareLand(s);
    await pair(s, 'flat', land, ['32', () => set(s, 'Low offset', 32)]);
  },
  'wizard/island-pairs': async s => {
    await design(s, 'Skylands', 'Geography');
    await press(s, '3D');
    await pair(s, 'islands', land, ['52'], ['40', () => set(s, 'Island threshold', .4)], ['65', () => set(s, 'Island threshold', .65)]);
    await set(s, 'Island threshold', .52);
    await pair(s, 'islands', land, ['250', async () => {
      await set(s, 'Maximum island Y', 290);
      await set(s, 'Minimum island Y', 250);
    }, -125]);
  },
  'wizard/map-pairs': async s => {
    await design(s, 'Standard Overworld', 'Geography');
    await press(s, 'Grid');
    // A map that has been moved stays where it is when the world seed changes.
    await scroll(s, map, 120);
    await scroll(s, map, -120);
    await pair(s, 'land', map, ['68'], ['30', () => set(s, 'Land chance', .3)], ['95', () => set(s, 'Land chance', .95)]);
    await set(s, 'Land chance', .68);
    await pair(s, 'continents', map, ['1'], ['3', () => set(s, 'Terrain scale', 3)], ['05', () => set(s, 'Terrain scale', .5)]);
    await set(s, 'Terrain scale', 1);
    await pair(s, 'world-seed', map, ['1337'], ['2024', () => set(s, 'World seed', 2024)]);
  },

  // Page 33: Regions and Biomes

  'wizard/regions-step': async s => {
    await design(s, 'Rolling hills', 'Regions');
    await s.still('wizard/regions', [
      ['Restore defaults', 'Restore'], ['Clear regions', 'Clear'], ['Find a region or biome', 'Search'],
      [{x: 254, y: 212, width: 480, height: 106}, 'Chosen'], [{x: 254, y: 320, width: 480, height: 170}, 'Not chosen'],
      [map, 'Map'], [{x: 775, y: 538, width: 487, height: 17}, 'Shares'],
    ]);
    await set(s, 'Region name', 'Pine Coast');
    await press(s, 'Add region');
    await (await s.find('Region name')).scrollIntoViewIfNeeded();
    const row = await s.find('Choose Climate for Pine Coast');
    await row.scrollIntoViewIfNeeded();
    await s.wait(.3);
    await s.still('wizard/custom-regions', [
      ['Region name', 'Name'], ['Add region', 'Add', 'right'], ['Rainfall', 'Rainfall', 'right'],
      ['Choose Climate for Starter', 'Starter'], ['Choose Climate for Pine Coast', 'Climate'], ['Remove Pine Coast', 'Remove', 'below'],
    ], {crop: {x: 206, y: 220, width: 560, height: 470}, pad: 0});
  },
  'wizard/regions-clip': async s => {
    await design(s, 'Rolling hills', 'Regions');
    await s.zoom(work, 1.22);
    await s.move({x: 480, y: 58, width: 20, height: 8});
    await s.roll();
    await s.say('Every color on the map is a region. This design has three.');
    await s.wait(1);
    await s.say('Click a region to add it. The map makes room for it.');
    await s.click('Alpine divide');
    await calm(s);
    await s.wait(1);
    await s.say('Search for a biome to find the region it belongs to.');
    await s.type('Find a region or biome', 'mangrove');
    await s.wait(.5);
    await s.click('Willow floodplain');
    await calm(s);
    await s.wait(1);
    await s.say('Click a chosen region again to take it out.');
    await s.type('Find a region or biome', 'orchards');
    await s.wait(.3);
    await s.click('Golden orchards');
    await calm(s);
    await s.wait(1);
    await s.say('3D shows the regions as real land.');
    await s.click('3D');
    await calm(s);
    await s.wait(1.6);
  },
  'wizard/custom-clip': async s => {
    await design(s, 'Rolling hills', 'Biomes');
    await s.zoom({...work, y: 72}, 1.22);
    await s.move({x: 480, y: 58, width: 20, height: 8});
    await s.roll();
    await s.say('A biome of your own needs a name. This one is called Frost.');
    await s.type('Biome name', 'Frost');
    await s.say('Choose what it starts from. Frozen brings snow and high peaks.');
    await s.click('Frozen');
    await s.wait(.4);
    await s.click('Add biome');
    await calm(s);
    await s.wait(1);
    await s.say('It joins the starter region, next to the starter biome.');
    await s.wait(1);
    await s.say('Surface shows where it lands. Every color is one biome.');
    await s.click('Surface');
    await calm(s);
    await s.wait(1.6);
  },
  'wizard/biomes-step': async s => {
    await design(s, 'Rolling hills', 'Biomes');
    await s.still('wizard/biomes', [
      [{x: 250, y: 158, width: 488, height: 36}, 'Region'], [{x: 250, y: 200, width: 440, height: 59}, 'Land biomes'],
      ['Biome name', 'Name'], [{x: 250, y: 497, width: 465, height: 96}, 'Start'], ['Add biome', 'Add'],
      ['Land', 'Land'], ['Sea', 'Sea'], ['Surface', 'Surface'], [{x: 775, y: 538, width: 487, height: 93}, 'Shares'],
    ]);
  },
  'wizard/biomes-clip': async s => {
    await design(s, 'Rolling hills', 'Biomes');
    await s.zoom(work, 1.22);
    await s.move({x: 480, y: 58, width: 20, height: 8});
    await s.roll();
    await s.say('Each region lists its land biomes. The map shows how much each one covers.');
    await s.wait(1);
    await s.say('Click a biome to leave it out. The others fill its place.');
    await s.click('Toggle Meadows in Golden orchards');
    await calm(s);
    await s.wait(1);
    await s.say('Reset brings all biomes of that region back.');
    await s.click('Reset Golden orchards');
    await calm(s);
    await s.wait(.6);
    await s.say('Sea shows the biomes that would fill the ocean floor.');
    await s.click('Sea');
    await calm(s);
    await s.wait(1);
    await s.say('Surface puts land, shore and sea together, as in the world.');
    await s.click('Surface');
    await calm(s);
    await s.wait(1.5);
  },
  'wizard/region-pictures': {play: s => regionPictures(s, 'Rolling hills', ['Golden orchards', 'Redwood foothills', 'Alpine divide', 'Willow floodplain',
    'Oasis country', 'Painted mesas', 'Blue ice fields', 'Winter pines'])},
  'wizard/more-regions': {play: s => regionPictures(s, 'Rolling hills', ['Cinder highlands', 'Coral keys', 'Bamboo headwaters', 'Bloomspire groves',
    'Windcut spires', 'Magnetic badlands', 'Giant mushroom beds', 'Amethyst terraces', 'The Fallen Lands'])},
  'wizard/underworld-regions': {play: s => regionPictures(s, 'Underworld', ['Emberbark wastes', 'Soul glass barrens', 'Warped canopy', 'Basalt rift'])},
  'wizard/region-pairs': async s => {
    await design(s, 'Rolling hills', 'Regions');
    await press(s, 'Grid');
    await pair(s, 'regions', map, ['2'], ['5', () => press(s, 'Alpine divide', 'Willow floodplain', 'Oasis country')]);
  },
  'wizard/climate-pairs': async s => {
    await design(s, 'Rolling hills', 'Regions');
    await press(s, 'Clear regions', 'Water', 'Grid');
    await scroll(s, map, 600);
    const rain = value => async () => {
      await press(s, 'Regions');
      await set(s, 'Rainfall', value);
      await press(s, 'Water');
    };
    await pair(s, 'rainfall', map, ['1'], ['4', rain(4)], ['0', rain(0)]);
  },
  'wizard/biome-pairs': async s => {
    await design(s, 'Rolling hills', 'Regions');
    await press(s, 'Clear regions', 'Giant mushroom beds', 'Geography');
    await wideLand(s);
    await press(s, 'Biomes', '3D');
    await pair(s, 'land-biomes', land, ['4'], ['1', () => press(s, 'Toggle Mushroom Forest in Giant mushroom beds',
      'Toggle Crimson Mushroom Swamp in Giant mushroom beds', 'Toggle Mushroom Plains in Giant mushroom beds')]);
  },

  // Page 34: Materials

  'wizard/materials-step': async s => {
    await design(s, 'Standard Overworld', 'Materials');
    await s.still('wizard/materials', [
      [starts('Starter surface'), 'Surface', 'right'], [starts('Base rock'), 'Rock', 'right'], ['All deposits', 'All', 'left'], ['No deposits', 'None', 'right'],
      ['Toggle Granite', 'Deposit', 'within'], ['Layers', 'Layers'], ['3D', '3D'], [land, 'Sample'],
    ]);
    await press(s, starts('Starter surface'));
    await set(s, 'Find a block', 'moss');
    await s.still('wizard/blocks', [
      ['Back', 'Back'], ['Find a block', 'Search'], [{x: 16, y: 148, width: 932, height: 194}, 'Blocks'], ['Use block', 'Use'],
      [{x: 990, y: 182, width: 272, height: 76}, 'States'],
    ]);
  },
  'wizard/materials-clip': async s => {
    await design(s, 'Rolling hills', 'Regions');
    await press(s, 'Clear regions', 'Materials', '3D');
    await s.move({x: 480, y: 58, width: 20, height: 8});
    await s.roll();
    await s.say('The starter biome wears grass on stone.');
    await s.wait(.8);
    await s.say('Click Starter surface to choose another block.');
    await s.click(starts('Starter surface'));
    await calm(s);
    await s.type('Find a block', 'podzol');
    await s.wait(.4);
    await s.click('podzol');
    await s.say('Use block puts it on the land.');
    await s.click('Use block');
    await calm(s);
    await s.wait(1);
    await s.say('Base rock is everything below the surface.');
    await s.click(starts('Base rock'));
    await calm(s);
    await s.type('Find a block', 'calcite');
    await s.wait(.4);
    await s.click('calcite');
    await s.click('Use block');
    await calm(s);
    await s.zoom(work, 1.22);
    await s.wait(1.5);
  },
  'wizard/surface-pairs': async s => {
    await design(s, 'Rolling hills', 'Regions');
    await press(s, 'Clear regions', 'Geography');
    await set(s, 'High offset', 70);
    await press(s, 'Materials', '3D');
    const use = (which, search, block) => async () => {
      await press(s, starts(which));
      await set(s, 'Find a block', search);
      await press(s, block, 'Use block');
    };
    await pair(s, 'surface', land, ['grass'], ['mycelium', use('Starter surface', 'mycelium', 'mycelium')]);
    await use('Starter surface', 'grass block', 'grass_block')();
    await pair(s, 'rock', land, ['stone'], ['red-sandstone', use('Base rock', 'red_sandstone', 'red_sandstone')]);
  },
  'wizard/layers': async s => {
    await design(s, 'Rolling hills', 'Materials');
    for (const [name, slug] of [['Rolling hills', 'none'], ['Standard Overworld', 'forest'], ['Desert', 'sandstone'], ['Volcanic', 'volcanic'],
      ['Frozen', 'glacial'], ['Cavernous', 'sedimentary']]) {
      await press(s, 'Foundation', name, 'Materials');
      await s.wait(.4);
      await s.still('wizard/layers-' + slug, [], {crop: land, pad: 0});
    }
  },
};
