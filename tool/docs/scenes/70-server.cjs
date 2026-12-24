// The pages about a paired server, the desktop app and its engine.
const fs = require('node:fs');
const {join} = require('node:path');
const apps = require('../apps.cjs');

/** Pairs with the server off camera and stops in the workspace. */
async function pair(s, options = 'apply=true pregen=true') {
  await s.open();
  await s.click('Connect to server');
  await (await s.find('Studio code')).fill(await apps.code(options));
  await s.click('Open server draft');
  await s.find('Search everywhere', {limit: 60});
  await s.quiet();
  await s.move(land);
}
const land = {x: 560, y: 260, width: 60, height: 60};

const upper = {x: 300, y: 34, width: 680, height: 380};
/** A picture of the panel from one height to another, with room for numbers on both sides. */
const slice = (y, height) => ({x: 276, y, width: 728, height});
const corner = {x: 1150, y: 560, width: 40, height: 40};
/** The part of the open panel from one text to another. */
async function part(s, from, to = from) {
  const a = await s.area(from), b = await s.area(to);
  return {x: 306, y: a.y - 6, width: 668, height: b.y + b.height - a.y + 12};
}
/** Changes the rarity of a biome, off camera. */
async function edit(s) {
  await s.click('Edit biomes/frozen/hills.json');
  await s.quiet();
}
const rarity = app => app.locator('input[name="rarity"]');
const secret = app => app.locator('input[type=password]');

/**
 * The desktop app on film. `node tool/docs/apps.cjs draw` keeps pictures of the real app with the place of every
 * control and text. This page shows them in turn and puts a clear button over each control.
 */
class Desk {
  constructor(s, name) { Object.assign(this, {s, folder: join(apps.pictures, name)}); }

  static async open(s, name, first) {
    const desk = new Desk(s, name);
    if (!fs.existsSync(join(desk.folder, first + '.png'))) throw new Error('Run node tool/docs/apps.cjs draw first');
    await s.page.route('**/__desk/**', route => {
      const file = join(desk.folder, new URL(route.request().url()).pathname.split('/').pop());
      return fs.existsSync(file) ? route.fulfill({contentType: 'image/png', body: fs.readFileSync(file)}) : route.fulfill({status: 404, body: ''});
    });
    await s.page.route('**/__desk.html', route => route.fulfill({contentType: 'text/html', body: `<!doctype html><style>
      html, body { margin: 0; background: #1b1c1f; overflow: hidden } img { position: absolute; left: 0; top: 0; width: 1280px; height: 728px }
      #over > * { position: absolute; padding: 0; border: 0; background: none; color: transparent; font: 12px sans-serif; overflow: hidden; white-space: pre }
    </style><img id="shot" alt=""><div id="over"></div>`}));
    await s.page.goto('https://iris.volmitsoftware.com/__film/stage.html');
    await s.page.addStyleTag({content: ':root { --strip: 72px }'});
    await s.page.evaluate(() => film.open('https://iris.volmitsoftware.com/__desk.html'));
    await desk.show(first);
    await s.page.evaluate(([x, y]) => film.start(x, y), s.at);
    return desk;
  }

  /** Puts a picture on screen, with its controls. */
  async show(name) {
    await this.picture(name + '.png');
    await this.places(JSON.parse(fs.readFileSync(join(this.folder, name + '.json'), 'utf8')));
  }

  picture(file) {
    return this.s.frame.evaluate(async src => {
      const next = new Image();
      next.src = src;
      await next.decode();
      next.id = 'shot';
      document.getElementById('shot').replaceWith(next);
    }, '/__desk/' + file);
  }

  places(list) {
    return this.s.frame.evaluate(items => {
      document.getElementById('over').replaceChildren(...items.filter(([, , , , w, h]) => w < 500 || h < 300).map(([kind, name, x, y, w, h]) => {
        const e = document.createElement(kind === 'control' ? 'button' : kind === 'field' ? 'input' : 'span');
        if (kind === 'control') e.setAttribute('aria-label', name); else if (kind === 'text') e.textContent = name.replace(/\s+/g, ' ').trim();
        Object.assign(e.style, {left: x + 'px', top: y + 'px', width: w + 'px', height: h + 'px'});
        return e;
      }));
    }, list);
  }

  /** Clicks a control and shows what the app shows after it. */
  async click(target, next, options = {}) {
    await this.s.click(target, {after: .06, ...options});
    await this.show(next);
    await this.s.wait(.45);
  }

  film(name) { return JSON.parse(fs.readFileSync(join(this.folder, name + '.film.json'), 'utf8')); }

  /** Shows a caption for a stretch of the app, and says so when play() squeezes it. */
  say(text, name, seconds) { return this.s.say(this.film(name).seconds > seconds ? text + ' This film runs faster.' : text); }

  /** Plays a stretch of the app in at most so many seconds. */
  async play(name, seconds) {
    const film = this.film(name);
    const pace = Math.min(1, seconds / film.seconds), start = Date.now();
    for (const [at, file] of film.frames) {
      const left = at * pace * 1000 - (Date.now() - start);
      if (left > 0) await this.s.wait(left / 1000);
      await this.picture(file);
    }
    await this.places(film.places);
  }

  /** Follows a drag through a row of pictures. */
  async drag(target, dx, dy, name, count, options = {}) {
    let shown = 0;
    await this.s.move(target, {x: .5, y: .5});
    // The pictures follow the same curve as glide() in film.cjs.
    const seconds = options.seconds ?? 2.4;
    await this.s.page.mouse.down({button: 'right'});
    const steps = (async () => {
      const begin = Date.now();
      for (;;) {
        const part = Math.min(1, (Date.now() - begin) / 1000 / seconds), t = part ** .82;
        const next = Math.max(1, Math.round(t ** 3 * (10 - 15 * t + 6 * t * t) * count));
        if (next !== shown) { shown = next; await this.picture(`${name}-${String(next).padStart(2, '0')}.png`); }
        if (part === 1) return;
        await this.s.wait(.02);
      }
    })();
    await this.s.glide(this.s.at[0] + dx, this.s.at[1] + dy, seconds);
    await steps;
    await this.s.page.mouse.up({button: 'right'});
  }
}

module.exports = {
  'server/cards': async s => {
    const code = await apps.code('apply=true pregen=true');
    await s.open();
    await s.click('Connect to server');
    await s.still('server/connect-form', [
      ['/iris studio editor pack=overworld', 'The command', 'within'],
      [secret, 'The code', 'within'],
      ['Open .pair file', 'The file with the code', 'right'],
    ], {crop: slice(34, 366)});
    await (await s.find('Studio code')).fill(code);
    await s.wait(.5);
    await s.still('server/connect-card', [
      ['Pack pine-coast', 'Pack', 'within'],
      ['http://127.0.0.1:25672', 'Address', 'left'],
      [app => app.getByText(/^sha256:/), 'Fingerprint', 'within'],
      ['Apply and pregeneration control', 'Access', 'left'],
      ['Open server draft', 'Connect', 'below'],
    ], {crop: slice(262, 330)});
  },
  'server/connect': {after: 'server/cards', play: async s => {
    const code = await apps.code('apply=true pregen=true');
    await s.open();
    await s.roll();
    await s.say('The pack lives on your server. Choose Connect to server.');
    await s.click('Connect to server');
    await s.zoom(upper);
    await s.say('Run this command on the server. It makes a code that works once.');
    await s.mark('/iris studio editor pack=overworld', 'On the server');
    await s.wait(1);
    await s.say('Paste the code here, or open the file the server console names.');
    await s.click(secret);
    await (await s.find(secret)).fill(code);
    await s.wait(.4);
    await s.zoom({x: 300, y: 250, width: 680, height: 310});
    await s.say('Studio reads the pack, the address and the rights from the code.');
    await s.mark(await part(s, 'Pack pine-coast', 'Apply and pregeneration control'), '');
    await s.wait(1);
    await s.say('Open server draft copies the pack into Studio.');
    await s.click('Open server draft');
    await s.cut(async () => {
      await s.whole();
      await s.find('Search everywhere', {limit: 60});
      await s.quiet();
    });
    await s.move(land);
    await s.say('This is a copy. The server changes only when you apply something.');
    await s.wait(.6);
    await s.say('Server snapshot shows the connection.');
    await s.click('Server snapshot');
    await s.zoom({x: 300, y: 34, width: 680, height: 250});
    await s.wait(1.6);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/snapshot', [
        ['http://127.0.0.1:25672', 'Address', 'within'],
        [app => app.getByText(/Session ends/), 'Access and end of the session', 'left'],
        [app => app.getByText(/^Revision/), 'Revision', 'within'],
        ['Check for updates', 'Compare', 'left'],
        ['Disconnect', 'End the connection', 'right'],
        ['Server diagnostics', 'Live state', 'foot'],
      ], {crop: slice(34, 250)});
      await s.zoom({x: 300, y: 34, width: 680, height: 250});
    });
  }},
  'server/apply': {after: 'server/connect', play: async s => {
    await pair(s);
    await edit(s);
    await s.roll();
    await s.say('This biome gets rarity 3, so it turns up less often.');
    await s.type(rarity, '3', {enter: true});
    await s.quiet();
    await s.say('The server still has the old value. Open Server snapshot.');
    await s.click('Server snapshot');
    await s.zoom(upper);
    await s.say('Studio counts one changed file. Review Apply shows it.');
    await s.click('Review Apply');
    await s.wait(.4);
    await s.say('Here is the value on the server, then yours.');
    await s.mark('/ rarity 1 → 3', 'From 1 to 3');
    await s.wait(1);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/review-apply', [
        ['biomes/frozen/hills.json', 'Changed file', 'left'],
        ['/ rarity 1 → 3', 'Server value, then yours', 'within'],
        ['Replace these files on the server', 'Your yes', 'left'],
        ['Apply to server', 'Send', 'below'],
      ], {crop: slice(34, 402)});
      await s.zoom(upper);
    });
    await s.say('Tick the box, then choose Apply to server.');
    await s.click('Replace these files on the server');
    await s.click('Apply to server', {after: .1});
    await s.cut(async () => {
      await s.find(app => app.getByText(/^Iris verified/), {limit: 60});
      await s.whole();
      await s.move(corner);
    });
    await s.say('Iris checked the pack and kept the old one as a backup.');
    await s.zoom(app => app.getByText(/^Iris verified/), 1.7);
    await s.wait(2);
  }},
  'server/update': {after: 'server/apply', play: async s => {
    await pair(s);
    await edit(s);
    await s.type(rarity, '3', {enter: true});
    await apps.change();
    await s.roll();
    await s.say('Somebody else changed the pack on the server while you worked.');
    await s.click('Server snapshot');
    await s.zoom(upper);
    await s.click('Check for updates');
    await s.find(app => app.getByText(/^Incoming changes/));
    await s.zoom({x: 300, y: 250, width: 680, height: 350});
    await s.say('Three files are different on the server. One of them you edited too.');
    await s.mark('biomes/frozen/hills.json', 'Edited on both sides', {hold: 1});
    await s.cut(async () => {
      await s.whole();
      await s.still('server/incoming', [
        ['biomes/frozen/hills.json', 'Conflict, not ticked', 'left'],
        ['biomes/frozen/ice-spikes.json', 'Ticked, comes in', 'left'],
        ['Compare biomes/frozen/hills.json', 'Show the difference', 'right'],
        [app => app.getByText(/^Import selected/), 'Import', 'right'],
      ], {crop: slice(34, 572)});
      await s.zoom({x: 300, y: 250, width: 680, height: 350});
    });
    await s.say('The compare button shows your value and the one on the server.');
    await s.click('Compare biomes/frozen/tundra-winter.json');
    await s.wait(1.4);
    await s.say('Ticked files come in. The file you edited stays as it is.');
    await s.click(app => app.getByText(/^Import selected/));
    await s.cut(async () => { await s.whole(); await s.move(corner); await s.quiet(); });
    await s.say('Both changes are in your draft. Undo takes them out again.');
    await s.mark('Undo', 'One step back');
    await s.wait(1.4);
  }},
  'server/monitor': {after: 'server/update', play: async s => {
    await pair(s, 'pregen=true');
    // Land that exists goes by too fast, so every take fills another place.
    const far = 10_000 + Math.floor(Math.random() * 40) * 5000;
    await apps.pregen(`radius=1500 world=pine_coast center=${far},0 gui=false`);
    await s.click('Server snapshot');
    await s.click('Server diagnostics');
    await s.find('Pause', {limit: 30});
    await s.wait(12);
    await s.still('server/diagnostics', [
      [await part(s, 'Authoring pack', 'No pending server operations'), 'State of the pack'],
      [app => app.getByText(/errors?\s+·/), 'Last check of the pack'],
      [app => app.getByText(/%$/), 'Progress'],
      [app => app.getByText(/per second/), 'Speed'],
      [app => app.getByText(/^Time remaining/), 'Time left'],
      ['Pause', 'Hold the job'],
      ['Cancel pregeneration', 'End the job'],
    ], {crop: slice(34, 590)});
    await s.roll();
    await s.say('Server diagnostics shows what Iris is doing on the server.');
    await s.zoom(upper);
    await s.mark(await part(s, 'Authoring pack', 'No pending server operations'), '');
    await s.say('First comes the pack. Applying needs it to be free.');
    await s.wait(1);
    await s.zoom({x: 300, y: 300, width: 680, height: 390});
    await s.say('A running pregeneration shows its progress, speed and time left.');
    await s.wait(3.2);
    await s.say('Pause holds the job. Nothing it finished is lost.');
    await s.click('Pause');
    await s.find('Resume');
    await s.wait(1.6);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/diagnostics-paused', [['Resume', 'Continue']], {crop: slice(34, 590)});
      await s.zoom({x: 300, y: 300, width: 680, height: 390});
    });
    await s.say('Resume goes on from the same place.');
    await s.click('Resume');
    await s.find('Pause');
    await s.wait(3.4);
    await s.cut(apps.stopPregen);
  }},
  'server/agent': async s => {
    const desk = await Desk.open(s, 'agent', 'map');
    await s.roll();
    await s.say('Agent access sits at the bottom right.');
    await desk.click('Agent access (MCP)', 'off');
    await s.zoom({x: 370, y: 164, width: 540, height: 338});
    await s.say('It is off until you choose something else.');
    await s.mark('Off', 'No access');
    await s.wait(.9);
    await s.say('Read only lets a program look at the open project.');
    await desk.click('Read only', 'read');
    await s.wait(.8);
    await s.say('Edit draft also lets it change files.');
    await desk.click('Edit draft', 'edit');
    await s.wait(.8);
    await s.say('Set up your program with this path.');
    await s.mark('/Applications/Iris Studio.app/Contents/MacOS/iris-studio-mcp', 'Copy this');
    await s.wait(1.4);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/agent', [
        ['Off', 'No access', 'left'], ['Read only', 'Look', 'above'], ['Edit draft', 'Look and change', 'right'],
        [{x: 388, y: 416, width: 504, height: 32}, 'Path', 'within'],
      ], {crop: {x: 340, y: 164, width: 600, height: 338}});
      await s.zoom({x: 370, y: 164, width: 540, height: 338});
    });
    await s.say('Choose Off when you are done.');
    await desk.click('Off', 'offagain');
    await s.wait(1);
  },
  'server/pregen': async s => {
    const desk = await Desk.open(s, 'pregen', 'list');
    await s.roll();
    await s.say('Pregeneration is on the left, under Generation.');
    await desk.click('Pregeneration', 'empty');
    await s.zoom({x: 272, y: 34, width: 760, height: 400});
    await s.say('Seed and chunk say where. Radius 2 means two chunks each way.');
    await desk.click('Radius in chunks', 'radius');
    await s.mark('Generate 25 chunks', '5 by 5 chunks');
    await s.wait(1);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/pregen', [
        ['World seed', 'Seed', 'within'], [{x: 466, y: 105, width: 354, height: 28}, 'Middle', 'within'], ['Radius in chunks', 'Size', 'right'],
        ['Generate 25 chunks', 'Start', 'right'], [{x: 565, y: 186, width: 418, height: 418}, 'Sketch', 'right'],
      ], {crop: {x: 272, y: 40, width: 780, height: 610}});
      await s.zoom({x: 272, y: 34, width: 760, height: 400});
    });
    await desk.click('Generate 25 chunks', 'begin');
    await desk.say('The first chunk takes the longest.', 'run', 7);
    await desk.play('run', 7);
    await s.whole();
    await desk.show('done');
    await s.say('Studio shows the chunk in the middle.');
    await s.wait(1.6);
    await s.move({x: 620, y: 560, width: 200, height: 30});
    await desk.show('low');
    await s.say('Type a height in Slice at Y, here 70.');
    await desk.click('Slice at Y', 'slice');
    await s.wait(.6);
    await s.say('Everything above it is hidden, and you see the stone.');
    await s.wait(1);
  },
  'server/checks': async s => {
    const desk = await Desk.open(s, 'checks', 'list');
    await s.roll();
    await s.say('Iris checks is on the left, under Generation.');
    await desk.click('Iris checks', 'empty');
    await s.say('Say which chunk you want, here 8 and 30.');
    await desk.click('Chunk X', 'x');
    await desk.click('Chunk Z', 'z');
    await desk.say('Generate chunk asks Iris for it.', 'chunk', 5);
    await desk.click('Generate chunk', 'begin');
    await desk.play('chunk', 5);
    await desk.show('chunk');
    await s.say('Iris made a steep slope of snow and ice, with a few trees.');
    await s.wait(1.6);
    await s.cut(() => s.still('server/checks', [
      [{x: 286, y: 118, width: 536, height: 58}, 'Place', 'right'], ['Generate chunk', 'Start', 'foot'],
      ['Chunk slice', 'Sliders', 'left'], ['Slice at Y', 'Exact height', 'within'],
      [app => app.getByText(/^Chunk 8, 30/), 'Numbers', 'within'],
    ], {crop: {x: 272, y: 40, width: 1000, height: 650}}));
    await s.move({x: 620, y: 560, width: 200, height: 30});
    await desk.show('low');
    await s.say('The list names all 35 kinds of blocks. Click one to read more.');
    await s.mark({x: 286, y: 508, width: 968, height: 184}, '');
    await s.wait(1.2);
    await s.say('Type 20 in Slice at Y to look into the ground.');
    await desk.click('Slice at Y', 'slice');
    await s.wait(.6);
    await s.say('A cave opens under the stone. Its floor is ice and snow.');
    await s.zoom({x: 520, y: 50, width: 500, height: 340});
    await s.wait(1.8);
  },
  'server/region': async s => {
    const desk = await Desk.open(s, 'checks', 'again');
    await s.roll();
    await desk.say('One chunk is small. A region holds 1,024.', 'region', 6);
    await desk.click(app => app.getByRole('button', {name: /^Generate region/}), 'regionbegin');
    await desk.play('region', 6);
    await desk.show('region');
    await s.say('Iris made all of this. It is what a server would generate.');
    await s.wait(2.2);
    await s.say('Turn it with the right mouse button.');
    await desk.drag({x: 760, y: 360, width: 40, height: 40}, 240, 60, 'turn', 30);
    await s.wait(1);
  },
  'server/world': async s => {
    const desk = await Desk.open(s, 'land', 'map');
    await s.roll();
    await s.say('Open 3D world. In the app, Iris makes the land itself.');
    await desk.click('3D world', 'begin');
    await desk.say('It counts the finished chunks.', 'load', 7);
    await desk.play('load', 7);
    await desk.show('land');
    await s.say('Generated by Iris means that this is the finished land.');
    await s.mark(app => app.getByText(/Generated by Iris/), '');
    await s.wait(1.4);
    await s.say('Turn it with the right mouse button.');
    await desk.drag({x: 755, y: 297, width: 40, height: 40}, 240, 60, 'turn', 30);
    await s.wait(1);
  },
  'server/live': async s => {
    const desk = await Desk.open(s, 'live', 'land');
    await s.roll();
    await s.say('Keep the land in sight while you edit. Click Live region.');
    await desk.click('Live region', 'dock');
    await s.say('The region stays on the right, whatever you open.');
    await s.wait(.6);
    await desk.click('Pack', 'settings');
    await s.say('landChance is the share of land. Lower it to 0.35.');
    await desk.click({x: 502, y: 549, width: 133, height: 22}, 'typed');
    await desk.say('Iris checks the draft, then makes the region again.', 'redraw', 7);
    await desk.play('redraw', 7);
    await desk.show('done');
    await s.say('The hill at the back is gone. The sea takes its place.');
    await s.zoom({x: 850, y: 90, width: 420, height: 540}, 1.35);
    await s.wait(1.8);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/live', [
        [{x: 270, y: 542, width: 370, height: 36}, 'The setting', 'right'], ['Refresh live region', 'Draw again', 'left'],
        ['Close live region', 'Close', 'above'], [app => app.getByText('Generated by Iris'), 'State', 'right'],
      ], {});
    });
  },
  'server/build': async s => {
    const desk = await Desk.open(s, 'export', 'map');
    await s.roll();
    await s.say('Open Export dimension at the bottom right.');
    await desk.click('Export dimension', 'open');
    await s.zoom({x: 272, y: 34, width: 740, height: 370});
    await desk.say('Validate with Iris loads the pack without making a file.', 'validate', 3);
    await desk.click('Validate with Iris', 'validatebegin');
    await desk.play('validate', 3);
    await desk.show('validated');
    await s.say('No errors. The pack is ready to build.');
    await s.wait(1.2);
    await desk.click('Close', 'closed');
    await desk.say('Compile .iris puts the pack into one file.', 'compile', 4);
    await desk.click('Compile .iris', 'compile');
    await s.wait(.6);
    await desk.click('Build and review', 'compilebegin');
    await desk.play('compile', 4);
    await desk.show('compiled');
    await s.say('The report comes first. Then you save the file.');
    await s.whole();
    await s.mark('Save amber-hills.iris', 'Save here');
    await s.wait(1.6);
  },
  'server/datapack': async s => {
    const desk = await Desk.open(s, 'export', 'closed');
    await s.still('server/build', [
      ['Export pack folder', 'Folder', 'foot'], ['Validate with Iris', 'Check', 'left'], ['Compile .iris', 'One file', 'below'], ['Minecraft datapack', 'Without Iris', 'right'],
    ], {crop: {x: 250, y: 40, width: 762, height: 370}});
    await desk.show('datapack');
    await s.still('server/datapack', [
      [{x: 313, y: 114, width: 104, height: 28}, 'Version', 'right'], [{x: 313, y: 194, width: 234, height: 28}, 'World type', 'right'],
      ['Namespace', 'Prefix', 'within'], [{x: 313, y: 322, width: 204, height: 26}, 'Objects', 'right'], ['Build and review', 'Build', 'below'],
    ], {crop: slice(34, 430)});
    await desk.show('datapacked');
    await s.still('server/datapack-report', [], {crop: slice(34, 660)});
  },
  'server/share': async s => {
    const code = await apps.share();
    await s.load(join(apps.pictures, 'packs/amber-hills.zip'));
    await s.move(land);
    await s.roll();
    await s.say('This is the browser. Its map is a quick sketch.');
    await s.click('Position');
    await s.zoom(upper);
    await s.say('The desktop app has the same project open and shows a code.');
    await s.click('Pair desktop preview');
    await s.say('Paste that code here.');
    await s.click(secret);
    await (await s.find(secret)).fill(code);
    await s.wait(.5);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/share', [[secret, 'The code', 'within'], ['Connect preview', 'Connect', 'below']], {crop: slice(34, 250)});
      await s.zoom(upper);
    });
    await s.click('Connect preview', {after: .1});
    await s.cut(async () => {
      await s.whole();
      await s.find(app => app.getByText(/Iris . Desktop/), {limit: 90});
      await s.quiet();
      await s.move(land);
    });
    await s.say('The label says that Iris on the desktop made this map.');
    await s.mark(app => app.getByText(/Iris . Desktop/), 'Made by Iris');
    await s.wait(1.6);
    await s.click('3D world');
    await s.cut(async () => { await s.find(app => app.getByText(/Generated by Iris/), {limit: 200}); await s.quiet(); });
    await s.say('The 3D world is the finished land, too.');
    await s.wait(1.6);
    apps.unshare();
  },
  'server/exact': async s => {
    await Desk.open(s, 'map', 'iris');
    await s.still('server/map', [
      ['Use bundled Iris', 'Iris or sketch', 'above'], [app => app.getByText(/blocks.px/), 'Scale', 'right'],
      [{x: 962, y: 90, width: 310, height: 584}, 'Lists', 'left'],
    ]);
  },
};
