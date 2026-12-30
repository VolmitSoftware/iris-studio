// The pages about a paired server, the desktop app and its engine.
const fs = require('node:fs');
const {join} = require('node:path');
const apps = require('../apps.cjs');
const {Server, connect, relay} = require('../../fake-iris.cjs');

/** Shows the server that [link] leads to, as a click on it in the chat would. */
async function follow(s, link) {
  await s.click('Pair a server');
  await (await s.find('Pairing link')).fill(link);
  await s.find('Pair');
}

/** Pairs with the server off camera and stops in the workspace. */
async function pair(s) {
  await s.open();
  await follow(s, await apps.link());
  await s.click('Pair');
  await workspace(s);
}

/** Waits for the pack of a server. */
async function workspace(s) {
  await s.find('Search everywhere', {limit: 60});
  await s.quiet();
  await s.move(land);
}
const land = {x: 560, y: 260, width: 60, height: 60};

/** The upper left part of a page of the side Iris. */
const page = {x: 272, y: 34, width: 680, height: 380};
const sheet = {x: 272, y: 34, width: 760, height: 440}, wide = {x: 272, y: 34, width: 1000, height: 560};
/** A picture of the window from one height to another, with room for numbers on both sides. */
const slice = (y, height) => ({x: 276, y, width: 728, height});
/** The same for a page of the side Iris. */
const paper = (height, width = 700) => ({x: 270, y: 40, width, height});
/** Only the words of a line that is as wide as the page. */
const words = async (s, target) => (await s.find(target)).evaluate(e => {
  const range = document.createRange();
  range.selectNodeContents(e);
  const {x, y, width, height} = range.getBoundingClientRect();
  return {x, y, width, height};
});
/** The part of the window or page from one text to another. */
async function part(s, from, to = from, {x = 306, width = 668} = {}) {
  const a = await s.area(from), b = await s.area(to);
  return {x, y: a.y - 6, width, height: b.y + b.height - a.y + 12};
}
/** From one control to another in the same row. */
async function around(s, first, last) {
  const a = await s.area(first), b = await s.area(last);
  return {x: a.x, y: a.y, width: b.x + b.width - a.x, height: a.height};
}
const {server} = apps;
/** The open window, with some room below it. */
const panel = async (s, below = 0) => (await s.find('Cancel')).evaluate((e, below) => {
  let box = e;
  while (getComputedStyle(box).position !== 'absolute') box = box.parentElement;
  const {x, y, width, height} = box.getBoundingClientRect();
  return {x, y, width, height: height + below};
}, below);
/** What stands beside a name such as Allows. */
const value = async (s, name) => (await s.find(app => app.getByText(name, {exact: true}))).evaluate(e => {
  let row = e;
  while (!row.nextElementSibling) row = row.parentElement;
  const range = document.createRange(), texts = document.createTreeWalker(row.nextElementSibling, NodeFilter.SHOW_TEXT), boxes = [];
  while (texts.nextNode()) {
    range.selectNodeContents(texts.currentNode);
    boxes.push(range.getBoundingClientRect());
  }
  const x = Math.min(...boxes.map(box => box.left)), y = Math.min(...boxes.map(box => box.top));
  return {x, y, width: Math.max(...boxes.map(box => box.right)) - x, height: Math.max(...boxes.map(box => box.bottom)) - y};
});
/** From one row to another. */
async function rows(s, from, to) {
  const a = await s.area(from), b = await s.area(to);
  return {x: a.x, y: a.y, width: a.width, height: b.y + b.height - a.y};
}
/** Waits until a text is not on screen any more. */
async function gone(s, target) {
  while (await s.has(target)) await s.wait(.3);
}
/** The picture of a structure in the app, down to a control below it. A plan of one step has none. */
async function picture(s, below) {
  const buttons = await s.area('Footprint'), y = buttons.y + buttons.height + 5;
  return {x: 540, y, width: 736, height: (below ? (await s.area(below)).y : 690) - y - 5};
}
/** Opens the settings of a biome, off camera. */
async function hills(s) {
  await s.click('Pack');
  await s.click('Biomes');
  await s.type('Search biomes', 'frozen hills');
  await s.click(app => app.getByRole('button', {name: /^Open Frozen Hills/}));
  await s.click('Settings');
  await s.quiet();
  await s.move(rarity);
}
const rarity = app => app.locator('input[name="rarity"]');
/** A page of the side Iris, off camera. */
async function side(s, name) {
  await s.click('Iris');
  await s.click(name);
  await s.quiet();
}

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
    this.list = JSON.parse(fs.readFileSync(join(this.folder, name + '.json'), 'utf8'));
    await this.places(this.list);
  }

  /** Where a control or text of a window is. The page behind the window can have the same name, and it comes first. */
  area(name) {
    const [, , x, y, width, height] = this.list.findLast(item => item[1] === name);
    return {x, y, width, height};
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
    const link = await apps.link();
    await s.open();
    await s.click('Pair a server');
    await s.still('server/connect-form', [
      [await words(s, '/iris editor pair'), 'The command', 'right'],
      ['Copy', 'Copy it', 'left'],
      ['Pairing link', 'The link', 'within'],
    ], {crop: await panel(s)});
    await (await s.find('Pairing link')).fill(link);
    await s.click('Details');
    await s.still('server/connect-card', [
      [await value(s, 'Link'), 'Time left', 'right'],
      [await value(s, 'Allows'), 'Rights', 'right'],
      ['True', 'Keep the pairing', 'left'],
      [await value(s, 'Fingerprint'), 'Fingerprint', 'right'],
      [await value(s, 'Direct'), 'Address', 'right'],
      ['Browser name', 'Your name on the server', 'within'],
      ['Pair', 'Open the pack', 'below'],
    ], {crop: await panel(s, 20)});
  },
  'server/connect': {after: 'server/cards', play: async s => {
    const link = await apps.link();
    await s.open();
    await s.roll();
    await s.say('The pack lies on your server. Choose Pair a server.');
    await s.click('Pair a server');
    await s.zoom(await panel(s));
    await s.say('Run this command on the server. It answers with a link.');
    await s.mark('/iris editor pair', 'On the server');
    await s.wait(1);
    await s.say('Click the link in the chat, or paste it here.');
    await s.click('Pairing link');
    await (await s.find('Pairing link')).fill(link);
    await s.wait(.4);
    await s.say('Studio shows what the link allows. It works once.');
    await s.mark(await value(s, 'Allows'), '');
    await s.wait(1);
    await s.say('Pair opens the pack.');
    await s.click('Pair');
    await s.cut(async () => {
      await s.whole();
      await workspace(s);
    });
    await s.say('This is a copy. The server changes only when you apply something.');
    await s.wait(.6);
    await s.say('Click Iris in the sidebar, then Connection.');
    await s.click('Iris');
    await s.click('Connection');
    await s.zoom({...page, y: 220});
    await s.say('The pairing stays. It ends after seven days without use.');
    await s.mark(await value(s, 'Pairing ends'), '');
    await s.wait(1);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/connection', [
        [await words(s, 'Online'), 'State', 'right'],
        [`Open pine-coast of ${server}`, 'Packs', 'within'],
        [await value(s, 'Allows'), 'Rights', 'right'],
        [await value(s, 'Pairing ends'), 'End', 'right'],
        ['Forget server', 'End it now', 'right'],
      ], {crop: paper(560)});
      await s.zoom({...page, y: 220});
    });
  }},
  'server/apply': {after: 'server/connect', play: async s => {
    await pair(s);
    await hills(s);
    await s.roll();
    await s.say('This biome gets rarity 3, so it turns up less often.');
    await s.type(rarity, '3', {enter: true});
    await s.quiet();
    await s.say('The server still has the old value. Click Iris, then Server changes.');
    await s.click('Iris');
    await s.click('Server changes');
    await s.zoom(sheet);
    await s.say('Your changes are listed with the value on the server, then yours.');
    await s.mark(await words(s, app => app.getByText(/^Rarity\s+1\s+→\s+3$/)), 'From 1 to 3');
    await s.wait(1);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/review-apply', [
        [app => app.getByText(/^Local changes/), 'Changed files', 'right'],
        [await words(s, app => app.getByText(/^Rarity\s+1\s+→\s+3$/)), 'Server value, then yours', 'right'],
        ['Apply to server', 'Send', 'right'],
      ], {crop: paper(300, 1010)});
      await s.zoom(sheet);
    });
    await s.say('Apply to server sends them.');
    await s.click('Apply to server', {after: .1});
    await s.cut(async () => {
      await s.find('Applied', {limit: 60});
      await s.quiet();
      await s.move({x: 700, y: 420, width: 60, height: 40});
    });
    await s.say('Iris checked the pack and kept the old one as a backup.');
    await s.mark(await part(s, 'Applied', app => app.getByText(/^Backup/), {x: 280, width: 560}), '');
    await s.wait(2);
  }},
  'server/update': {after: 'server/apply', play: async s => {
    await pair(s);
    await hills(s);
    await s.type(rarity, '3', {enter: true});
    await s.quiet();
    await s.roll();
    await s.say('Somebody else changes the pack on the server while you work.');
    await apps.change();
    const line = `1 conflict with ${server}`;
    await s.cut(async () => { await s.find(line, {limit: 30}); await s.quiet(); });
    await s.say('Two files came in by themselves. The third you changed too. Click the line below.');
    await s.mark(line, '');
    await s.click(line);
    await s.zoom(wide);
    await s.say('Here is the value on your side, then the one on the server.');
    await s.mark('Frozen Hills', 'Changed on both sides', {hold: 1});
    await s.cut(async () => {
      await s.whole();
      await s.still('server/incoming', [
        [app => app.getByText(/^Changed in Studio and on/), 'Conflicts', 'right'],
        [await words(s, 'Frozen Hills'), 'Click to take the one of the server', 'right'],
        [await words(s, app => app.getByText('Studio → server')), 'Yours, then the one of the server', 'right'],
        ['Keep local versions', 'Decide', 'right'],
      ], {crop: paper(330, 1010)});
      await s.zoom(wide);
    });
    await s.say('Keep yours, or click the file to take the one of the server.');
    await s.click('Keep local versions');
    await s.cut(async () => { await s.whole(); await s.quiet(); });
    await s.say('Undo also takes back what came in from the server.');
    await s.mark('Undo', 'One step back');
    await s.wait(1.4);
  }},
  'server/break': {after: 'server/update', play: async s => {
    await pair(s);
    await hills(s);
    await s.roll();
    await s.say('The server restarts while you work.');
    const line = `${server} not reachable`;
    await s.cut(async () => { await apps.pauseServer(); await s.find(line, {limit: 30}); });
    await s.say('Studio says so at the bottom. You go on working.');
    await s.mark(line, '');
    await s.wait(1);
    await s.type(rarity, '3', {enter: true});
    await s.cut(async () => {
      await s.quiet();
      await s.click(line);
      await s.still('server/break', [[line, 'Below on every page', 'above'], ['Try now', 'At once', 'right']], {crop: {x: 0, y: 40, width: 1280, height: 688}});
      await s.click('Pack');
      await s.quiet();
    });
    await s.say('The server is back, and Studio finds it by itself.');
    await s.cut(async () => {
      await apps.resume();
      await gone(s, line);
      await s.quiet();
    });
    await s.click('Iris');
    await s.click('Server changes');
    await s.zoom(sheet);
    await s.say('What you changed in between waits here for Apply to server.');
    await s.mark(await words(s, app => app.getByText(/^Rarity\s+1\s+→\s+3$/)), '');
    await s.wait(1.4);
  }},
  'server/watch-job': async s => {
    const watch = '91a0ed48-5f91-4691-ac4d-e079f1bb4e31';
    const initial = {watch, generated: 6528, total: 16384, pending: 24, failed: 0, rate: 47.8, rate30: 45.4, rate60: 42.1,
      overallRate: 40.8, elapsed: 160000, eta: 206000};
    const one = new Server({name: server, scopes: ['read', 'monitor'], pregen: initial});
    await s.page.routeWebSocket(relay + '/app', socket => connect(socket, [one]));
    await s.open();
    const link = '#/pregen/' + one.fingerprint.slice(7, 23) + '/' + watch;
    const visit = hash => s.frame.evaluate(route => { location.hash = route; }, hash);
    await visit(link);
    await s.click('Paste pairing link');
    await (await s.find('Pairing link')).fill(one.link());
    await s.click('Pair');
    await s.find('Chunks per second');
    await s.click('Close');
    await visit('');
    await s.quiet();
    await s.roll();
    await s.say('Run /iris pregen status in Minecraft and click Watch in Iris Studio.');
    await visit(link);
    await s.find('Chunks per second');
    await s.zoom({x: 293, y: 140, width: 700, height: 400});
    await s.say('The link opens just this job. It uses the pairing on this device.');
    for (let i = 1; i <= 4; i++) {
      one.work({...initial, generated: initial.generated + i * 48, elapsed: initial.elapsed + i * 1000,
        rate: initial.rate + i / 10, eta: initial.eta - i * 1000});
      await s.wait(1);
    }
    await s.say('Compare the last 10, 30 and 60 seconds with the overall rate.');
    await s.wait(1.8);
    one.work({...one.state.pregen, paused: true, pending: 0});
    await s.find(app => app.getByText(/^Paused/));
    await s.say('When the server pauses, the time estimate disappears.');
    await s.wait(2);
    one.work({...initial, watch: '21281dc1-64d3-4c98-9496-448d859613fb', generated: 1});
    await s.find('This job is no longer running.');
    await s.say('A later job has a separate link.');
    await s.wait(1.4);
    if (one.asked('pregen')) throw new Error('Watching sent a control request');
  },
  'server/monitor': {after: 'server/break', play: async s => {
    await pair(s);
    // Land that exists goes by too fast, so every take fills another place.
    const far = 10_000 + Math.floor(Math.random() * 40) * 5000;
    await apps.pregen(`radius=1500 world=pine_coast center=${far},0`);
    await s.click('Iris');
    await s.cut(async () => {
      await s.click('Monitor');
      await s.find('Pause', {limit: 30});
      await s.wait(12);
      await s.still('server/diagnostics', [
        [await part(s, 'Not in use', 'No studio world open', {x: 280, width: 230}), 'State of the pack', 'right'],
        [await words(s, app => app.getByText(/errors?\s+·/)), 'Last check of the pack', 'right'],
        [await words(s, app => app.getByText(/%$/)), 'Progress', 'right'],
        [await words(s, app => app.getByText(/per second/)), 'Speed', 'right'],
        [await words(s, app => app.getByText(/^Time remaining/)), 'Time left', 'right'],
        ['Pause', 'Hold the job', 'below'],
        ['Cancel pregeneration', 'End the job', 'right'],
      ], {crop: paper(420)});
      await s.click('Connection');
      await s.move(land);
    });
    await s.roll();
    await s.say('Monitor shows what Iris is doing on the server.');
    await s.click('Monitor');
    await s.find('Pause');
    await s.zoom(page);
    await s.say('First comes the pack: whether a world uses it, and the last check.');
    await s.mark(await part(s, 'Not in use', 'No studio world open', {x: 280, width: 230}), '');
    await s.wait(1);
    await s.say('A running pregeneration shows its progress, speed and time left.');
    await s.wait(3.2);
    await s.say('Pause holds the job. Nothing it finished is lost.');
    await s.click('Pause');
    await s.find('Resume');
    await s.wait(1.6);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/diagnostics-paused', [['Resume', 'Continue', 'below']], {crop: paper(420)});
      await s.zoom(page);
    });
    await s.say('Resume goes on from the same place.');
    await s.click('Resume');
    await s.find('Pause');
    await s.wait(3.4);
    await s.finish();
    await apps.stopPregen();
  }},
  // Shows only Studio, so its two servers are in the browser.
  'server/servers': async s => {
    const pack = name => ({[`dimensions/${name}.json`]: {name, regions: []}});
    const servers = [
      new Server({name: server, packs: {overworld: pack('overworld'), 'pine-coast': pack('pine-coast')}}),
      new Server({name: 'Build server', packs: {'amber-hills': pack('amber-hills'), arena: pack('arena')}}),
    ];
    await s.page.routeWebSocket(relay + '/app', socket => connect(socket, servers));
    await s.open();
    for (const one of servers) {
      await follow(s, one.link());
      await s.click('Pair');
      await s.click('Back');
      await s.quiet();
    }
    await s.move(land);
    await s.still('server/servers', [
      [await words(s, app => app.getByText(server, {exact: true})), 'Server', 'right'],
      [`Open overworld of ${server}`, 'One of its packs', 'within'],
      [`Connection of ${server}`, 'Page of the server', 'right'],
      ['Pair a server', 'One more', 'within'],
    ], {crop: {x: 0, y: 54, width: 520, height: 460}});
    await s.roll();
    await s.say('Paired servers stay on the start page with their packs.');
    await s.mark(await rows(s, server, 'Open arena of Build server'), '');
    await s.wait(1);
    await s.say('Click a pack to go on with it.');
    await s.move(`Open overworld of ${server}`);
    await s.wait(.6);
    await s.say('The button beside a server opens its page.');
    await s.click('Connection of Build server');
    await s.wait(1);
    await s.say('Forget server ends the pairing. Undo brings it back while the notice shows.');
    await s.click('Forget server');
    await s.wait(1);
    await s.click('Undo');
    await s.wait(1.2);
  },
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
  'server/folder': async s => {
    const desk = await Desk.open(s, 'folder', 'map');
    await s.roll();
    await s.say('Click Linked folder in the toolbar.');
    await desk.click('Linked folder', 'none');
    await s.zoom({x: 272, y: 34, width: 760, height: 400});
    await s.say('Choose folder asks for a folder on your computer.');
    await desk.click('Choose folder', 'linked');
    await s.say('The empty folder now has the whole pack, and every change goes there.');
    await s.wait(1.6);
    await s.say('Open in VSCode or Zed starts the editor. VSCode and Zed files only prepares the folder.');
    await desk.click('VSCode and Zed files', 'files');
    await s.whole();
    await s.wait(1.6);
  },
  'server/folder-conflicts': async s => {
    const desk = await Desk.open(s, 'folder', 'conflicts');
    await s.still('server/folder-conflicts', [
      [{x: 286, y: 273, width: 300, height: 60}, 'Files', 'right'], [{x: 1190, y: 273, width: 42, height: 60}, 'Version', 'left'],
      [{x: 1240, y: 273, width: 22, height: 60}, 'Compare', 'above'], [{x: 286, y: 345, width: 220, height: 74}, 'Difference', 'right'], ['Keep Studio versions', 'Decide', 'right'],
    ], {crop: {x: 270, y: 40, width: 1010, height: 440}});
  },
  'server/pregen': async s => {
    const desk = await Desk.open(s, 'pregen', 'map');
    await s.roll();
    await s.say('Click Iris in the sidebar, then Pregeneration.');
    await desk.click('Iris', 'list');
    await desk.click('Pregeneration', 'empty');
    await s.zoom({x: 272, y: 34, width: 760, height: 400});
    await s.say('Seed and chunk say where. Radius 2 means two chunks each way.');
    await desk.click('Radius in chunks', 'radius');
    await s.mark('Generate 25 chunks', '5 by 5 chunks');
    await s.wait(1);
    await desk.click('Generate 25 chunks', 'begin');
    await desk.say('The first chunk takes the longest.', 'run', 7);
    await desk.play('run', 7);
    await s.whole();
    await desk.show('done');
    await s.say('Studio shows the chunk in the middle.');
    await s.wait(1);
    await s.cut(() => s.still('server/pregen', [
      ['World seed', 'Seed', 'within'], [{x: 466, y: 105, width: 354, height: 28}, 'Middle', 'within'], ['Radius in chunks', 'Size', 'right'],
      ['Generate 25 chunks', 'Start', 'right'], [{x: 636, y: 200, width: 268, height: 366}, 'Chunk', 'right'],
    ], {crop: {x: 272, y: 40, width: 1000, height: 548}}));
    await s.move({x: 620, y: 560, width: 200, height: 30});
    await desk.show('low');
    await s.say('Type a height in Slice at Y, here 70.');
    await desk.click('Slice at Y', 'slice');
    await s.wait(.6);
    await s.say('Everything above it is hidden, and you see the stone.');
    await s.wait(1);
  },
  'server/checks': async s => {
    const desk = await Desk.open(s, 'checks', 'map');
    await s.roll();
    await s.say('Click Iris in the sidebar. Iris checks is the first page.');
    await desk.click('Iris', 'list');
    await s.mark('Iris checks', '');
    await s.wait(.6);
    await s.say('Say which chunk you want, here 28 and 31.');
    await desk.click('Chunk X', 'x');
    await desk.click('Chunk Z', 'z');
    await desk.say('Generate chunk asks Iris for it.', 'chunk', 5);
    await desk.click('Generate chunk', 'begin');
    await desk.play('chunk', 5);
    await desk.show('chunk');
    await s.say('Iris made a steep peak of snow and ice.');
    await s.wait(1.6);
    await s.cut(async () => {
      await desk.show('all');
      const seed = await s.area('World seed'), z = await s.area('Chunk Z');
      await s.still('server/checks', [
        [{...seed, width: z.x + z.width - seed.x}, 'Place', 'right'], ['Generate chunk', 'Start', 'foot'],
        ['Chunk slice', 'Sliders', 'left'], ['Slice at Y', 'Exact height', 'within'],
        [app => app.getByText(/^Chunk 28, 31/), 'Numbers', 'within'],
      ], {crop: {x: 272, y: 40, width: 1000, height: 660}});
    });
    await s.move({x: 620, y: 560, width: 200, height: 30});
    await desk.show('low');
    await s.say('The list names all 18 kinds of blocks. Click one to read more.');
    await s.mark({x: 286, y: 576, width: 968, height: 116}, '');
    await s.wait(1.2);
    await s.say('Type 20 in Slice at Y to look into the ground.');
    await desk.click('Slice at Y', 'slice');
    await s.wait(.6);
    await s.say('A cave opens under the peak. Its floor is ice and snow.');
    await s.zoom({x: 470, y: 38, width: 600, height: 376});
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
    await s.say('The line below says 1,024 chunks once the land is finished.');
    await s.mark(app => app.getByText(/(?<!\/ )1,024 chunks/), '');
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
    await s.say('Edit in Pack opens the dimension. Choose its tab Settings.');
    await desk.click('Edit in Pack', 'pack');
    await desk.click('Settings', 'settings');
    await s.say('landChance is the share of land. Lower it to 0.35.');
    await desk.click({x: 502, y: 549, width: 133, height: 22}, 'typed');
    await desk.say('Iris checks the draft, then makes the region again.', 'redraw', 7);
    await desk.play('redraw', 7);
    await desk.show('done');
    await s.say('The sea now covers the whole left corner.');
    await s.zoom({x: 850, y: 90, width: 420, height: 540}, 1.35);
    await s.wait(1.8);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/live', [
        [{x: 270, y: 542, width: 370, height: 36}, 'The setting', 'right'], ['Refresh live region', 'Draw again', 'left'],
        ['Close live region', 'Close', 'above'], [app => app.getByText(/(?<!\/ )1,024 chunks/), 'State', 'right'],
      ], {});
    });
  },
  'server/plan': async s => {
    const desk = await Desk.open(s, 'plan', 'map');
    await s.roll();
    await s.say('In the app, Iris plans every castle, town and dungeon.');
    await desk.click('Structures', 'open');
    await desk.click('Old hamlet', 'model');
    await s.wait(.8);
    await s.say('Footprint shows the plan from above.');
    await desk.click('Footprint', 'footprint');
    await s.wait(.6);
    await s.say('Start goes to the first building. Next adds one more.');
    await desk.click('Start', 'start');
    for (let i = 1; i <= 4; i++) await desk.click('Next', 'next-' + i);
    await desk.click('Final layout', 'final');
    await s.wait(.6);
    await s.say('Another seed gives another plan from the same rules.');
    for (let i = 1; i <= 2; i++) { await desk.click('Next seed', 'seed-' + i); await s.wait(.8); }
    await s.say('Turn the blocks with the right mouse button.');
    await desk.click('Textured model', 'blocks');
    await desk.drag({x: 888, y: 360, width: 40, height: 40}, 240, 60, 'turn', 30);
    await s.say('A dungeon opens with the ground cut away above its rooms.');
    await desk.click('Old crypt', 'crypt');
    await s.wait(1.4);
    await s.say('Vaults have rooms on several levels. Side shows them from the south.');
    await desk.click('Old vaults', 'vaults');
    await s.wait(.8);
    await desk.click('Side', 'side');
    await s.wait(1.8);
    await s.cut(async () => {
      await desk.show('model');
      await s.still('server/plan-view', [
        ['Assemble', 'Plan it again', 'above'], ['Assembly seed', 'Which plan', 'above'], [app => app.getByText(/COMPLETE/), 'The result', 'right'],
        ['Decay', 'How old it looks', 'left'], ['Textured model', 'Blocks or from above', 'above'], ['Cutaway', 'Look inside', 'right'],
        ['Assembly timeline', 'The steps', 'above'], ['Start', 'First and last step', 'below'],
      ]);
      await s.still('server/plan-model', [], {crop: await picture(s, 'Previous'), pad: 0});
      await desk.show('footprint');
      await s.still('server/plan-footprint', [], {crop: await picture(s, 'Previous'), pad: 0});
      await desk.show('crypt');
      await s.still('server/plan-crypt', [], {crop: await picture(s), pad: 0});
      await desk.show('outside');
      await s.still('server/plan-crypt-outside', [], {crop: await picture(s), pad: 0});
      await desk.show('side');
      // The land goes down far below the vaults, so the plan is narrow.
      const all = await picture(s, 'Previous');
      await s.still('server/plan-side', [], {crop: {...all, x: all.x + all.width / 4, width: all.width / 2}, pad: 0});
    });
  },
  'workspace/speed': async s => {
    const desk = await Desk.open(s, 'speed', 'pack');
    const from = (first, last) => { const a = desk.area(first), b = desk.area(last); return {x: a.x, y: a.y, width: b.x + b.width - a.x, height: a.height}; };
    const cost = () => ({...desk.area('CPU time per chunk'), width: 636});
    await s.roll();
    await s.say('The gauge in Pack opens the speed test.');
    await desk.click('Speed test', 'open');
    await s.wait(.4);
    await s.say('Start builds 512 chunks four times, the first time to warm up.');
    await desk.click('Start', 'begin');
    await desk.play('begin', 4);
    await s.say('That takes a minute or more. This film leaves most of it out.');
    await desk.show('round');
    await s.wait(1.6);
    await desk.show('result');
    await s.say('The result: what a chunk costs, and which work takes the time.');
    await s.mark(cost(), 'The number to compare', {side: 'above'});
    await s.wait(1.6);
    await s.say('Biomes shows the most expensive one first.');
    await desk.click(desk.area('Biomes'), 'biomes');
    await s.wait(2.2);
    await s.cut(async () => {
      await desk.show('compared');
      await s.still('workspace/speed', [
        [from('Choose result', 'Compare with'), 'The two times', 'right'], [cost(), 'What one chunk costs', 'left'],
        [from('Stages', 'Structures'), 'What the time goes to', 'right'], [from('Before', 'Difference'), 'Before and after', 'left'],
      ], {crop: slice(34, 662)});
      await desk.show('biomes');
    });
  },
  'server/build': async s => {
    const desk = await Desk.open(s, 'export', 'map');
    await s.roll();
    await s.say('Open Export dimension at the bottom right.');
    await desk.click('Export dimension', 'open');
    await s.zoom({x: 272, y: 34, width: 820, height: 420});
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
    ], {crop: {x: 258, y: 40, width: 754, height: 400}});
    await desk.show('datapack');
    // A switch is the two words in front of its name.
    const option = name => { const {x, y, width, height} = desk.area(name); return {x: 313, y: y - 6, width: x + width - 307, height: height + 12}; };
    await s.still('server/datapack', [
      [await around(s, '26.4.1', '26.3'), 'Version', 'right'], [await around(s, 'Preset', 'Overworld'), 'World type', 'right'],
      ['Namespace', 'Prefix', 'within'], [option('Include objects'), 'Objects', 'right'], [option('Remove unused files'), 'Unused', 'right'],
      ['Different from Iris', 'Limits', 'right'], ['Build and review', 'Build', 'right'],
    ], {crop: slice(34, 660)});
    await desk.show('datapacked');
    await s.still('server/datapack-report', [], {crop: slice(34, 660)});
  },
  'server/share': async s => {
    const secret = app => app.locator('input[type=password]');
    const code = await apps.share();
    await s.load(join(apps.pictures, 'packs/amber-hills.zip'));
    await s.move(land);
    await s.roll();
    await s.say('This is the browser. The app has the same project open and shows a code.');
    await s.click('Iris');
    await s.click('Connection');
    await s.zoom(page);
    await s.say('Paste that code into Preview code.');
    await s.click(secret);
    await (await s.find(secret)).fill(code);
    await s.wait(.5);
    await s.cut(async () => {
      await s.whole();
      await s.still('server/share', [[secret, 'The code', 'within'], ['Connect preview', 'Connect', 'right']], {crop: paper(300)});
      await s.zoom(page);
    });
    await s.click('Connect preview', {after: .1});
    await s.cut(async () => {
      await s.find('End preview link', {limit: 90});
      await s.whole();
    });
    await s.say('The first line says that Iris now runs in the app.');
    await s.mark('Iris on Studio desktop', '');
    await s.wait(1.2);
    await s.say('Go back to Views. Iris draws the map.');
    await s.click('Views');
    await s.cut(async () => { await s.quiet(200); await s.move(land); });
    await s.wait(1.6);
    await s.click('3D world');
    await s.cut(async () => { await s.find(app => app.getByText(/(?<!\/ )1,024 chunks/), {limit: 200}); await s.quiet(); });
    await s.say('The 3D world is the finished land, too.');
    await s.wait(1.6);
    apps.unshare();
  },
  'server/exact': async s => {
    await Desk.open(s, 'map', 'iris');
    await s.still('server/map', [
      ['Exact map', 'Exact or quick', 'above'], [app => app.getByText(/blocks.px/), 'Scale', 'right'],
      [{x: 962, y: 90, width: 310, height: 584}, 'Lists', 'left'],
    ]);
  },
};
