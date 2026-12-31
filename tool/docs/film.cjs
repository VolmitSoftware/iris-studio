// Films Studio for the documentation. Every clip and picture in the Studio section comes from a scene in scenes/.
const {chromium} = require('playwright');
const {createHash} = require('node:crypto');
const {spawn} = require('node:child_process');
const fs = require('node:fs');
const {availableParallelism, tmpdir} = require('node:os');
const {dirname, extname, join, resolve} = require('node:path');

const home = 'https://iris.volmitsoftware.com/';
const site = resolve(process.env.IRIS_WEB_ROOT || 'build/hosting');
const cache = resolve(process.env.IRIS_FILM_CACHE || '.cache/film');
const packs = resolve(process.env.IRIS_FILM_PACKS || join(cache, 'packs'));
const width = 1280, height = 800, strip = 72;
const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.webp': 'image/webp', '.png': 'image/png',
  '.woff2': 'font/woff2', '.ttf': 'font/ttf', '.json': 'application/json', '.css': 'text/css',
};
// A rehearsal plays the scenes fast and keeps the pictures and one image of every step, but no film.
const rehearsal = process.env.IRIS_FILM_REHEARSE === '1';
const sleep = seconds => new Promise(done => setTimeout(done, seconds * 1000));
/** A wait for the viewer and not for Studio. */
const pause = seconds => sleep(rehearsal ? seconds * .3 : seconds);

// Mojang's ranges are kept on disk, so a hundred scenes ask for them once.
async function outside(route) {
  const request = route.request(), url = request.url();
  if (new URL(url).hostname === '127.0.0.1') return route.continue();
  const range = (await request.allHeaders()).range ?? '';
  const file = join(cache, createHash('sha256').update(url + ' ' + range).digest('hex').slice(0, 32));
  if (!fs.existsSync(file + '.json')) {
    const answer = await fetch(url, {headers: range ? {range} : {}});
    const body = Buffer.from(await answer.arrayBuffer());
    if (!answer.ok) return route.fulfill({status: answer.status, body: ''});
    fs.mkdirSync(cache, {recursive: true});
    fs.writeFileSync(file, body);
    fs.writeFileSync(file + '.json', JSON.stringify({
      status: answer.status, type: answer.headers.get('content-type'), range: answer.headers.get('content-range'),
    }));
  }
  const known = JSON.parse(fs.readFileSync(file + '.json', 'utf8'));
  const headers = {'access-control-allow-origin': '*', 'access-control-expose-headers': '*', 'content-type': known.type ?? 'application/octet-stream'};
  if (known.range) headers['content-range'] = known.range;
  return route.fulfill({status: known.status, headers, body: fs.readFileSync(file)});
}

async function serve(route) {
  const url = new URL(route.request().url());
  if (url.origin + '/' !== home) return outside(route);
  const path = decodeURIComponent(url.pathname);
  const file = path.startsWith('/__film/') ? join(__dirname, path.slice(8)) : join(site, path === '/' ? 'index.html' : path);
  if (!fs.existsSync(file)) return route.fulfill({status: 404, body: ''});
  return route.fulfill({contentType: types[extname(file)] ?? 'application/octet-stream', body: fs.readFileSync(file)});
}

class Scene {
  constructor(page, id, out) {
    Object.assign(this, {page, id, out, steps: [], stills: [], problems: [], frames: [], cutTime: 0, readUntil: 0, at: [640, 420]});
    this.seed = createHash('sha256').update(id).digest().readInt32LE();
    page.on('pageerror', error => this.problems.push(error.message));
    this.app = page.frameLocator('#app');
  }

  get frame() { return this.page.frames().find(f => f.parentFrame() !== null); }

  async open(hash = '') {
    await this.page.goto(home + '__film/stage.html');
    await this.page.addStyleTag({content: `:root { --strip: ${strip}px }`});
    await this.page.evaluate(url => film.open(url), home + hash);
    await this.find('Create dimension');
    await this.page.evaluate(([x, y, text]) => { film.start(x, y); film.say(text); }, [...this.at, this.caption ?? '']);
    await this.quiet();
  }

  /** Waits until nothing on the page says that it is loading. The film skips all but the first second of a wait. */
  async quiet(limit = 60) {
    const start = Date.now(), until = start + limit * 1000, filming = this.rolling && !this.cutting;
    let skipped = 0;
    try {
      for (let calm = 0; calm < 3 && Date.now() < until;) {
        const busy = await this.frame.evaluate(() =>
          /(^|\n)[A-Z][a-z]+ing\b[^\n]*(…|· \d+s)|Loading|Generating|Preparing|Sketching|Calculating/.test(document.body.innerText));
        calm = busy ? 0 : calm + 1;
        if (busy && filming && !skipped && Date.now() - start > 1000) {
          this.cutting = true;
          skipped = Date.now() / 1000;
        }
        await sleep(.15);
      }
    } finally {
      if (skipped) await this.resume(skipped);
    }
  }

  // Recording

  async roll() {
    this.temp ??= fs.mkdtempSync(join(tmpdir(), 'film-'));
    if (rehearsal) return;
    this.session = await this.page.context().newCDPSession(this.page);
    this.session.on('Page.screencastFrame', ({data, metadata, sessionId}) => {
      void this.session.send('Page.screencastFrameAck', {sessionId}).catch(() => {});
      if (this.cutting) return;
      const file = join(this.temp, String(this.frames.length).padStart(6, '0') + '.jpg');
      this.frames.push({file, time: metadata.timestamp - this.cutTime});
      fs.writeFileSync(file, Buffer.from(data, 'base64'));
    });
    await this.session.send('Page.startScreencast', {format: 'jpeg', quality: 96, everyNthFrame: 1, maxWidth: 4096, maxHeight: 4096});
    this.rolling = true;
    await sleep(.4);
  }

  /** Does something off camera. The film goes on with the finished screen. */
  async cut(work) {
    if (!this.rolling) return work();
    this.cutting = true;
    const start = Date.now() / 1000;
    try {
      return await work();
    } finally {
      await this.resume(start);
    }
  }

  async resume(start) {
    await sleep(.1);
    const gone = Date.now() / 1000 - start;
    this.cutTime += gone;
    if (this.readUntil > start) this.readUntil += gone;
    this.cutting = false;
    await this.page.evaluate(() => { document.body.style.outline = '0 solid transparent'; film.nudge(); });
    await sleep(.15);
  }

  async finish() {
    if (rehearsal) await this.step();
    if (!this.rolling) return;
    await sleep(Math.max(.9, this.readUntil - Date.now() / 1000));
    const end = Date.now() / 1000 - this.cutTime;
    await this.session.send('Page.stopScreencast');
    await sleep(.2);
    const list = this.frames.map(({file, time}, i) =>
      `file '${file.replaceAll('\\', '/')}'\nduration ${Math.max(.001, (this.frames[i + 1]?.time ?? end) - time).toFixed(4)}`);
    fs.writeFileSync(join(this.temp, 'list.txt'), list.join('\n') + `\nfile '${this.frames.at(-1).file.replaceAll('\\', '/')}'\n`);
    const film = join(this.out, this.id + '-editor.webm');
    fs.mkdirSync(dirname(film), {recursive: true});
    await run('ffmpeg', ['-y', '-v', 'error', '-f', 'concat', '-safe', '0', '-i', join(this.temp, 'list.txt'),
      '-t', (end - this.frames[0].time).toFixed(3),
      '-vf', 'fps=30,scale=1920:-2:flags=lanczos,format=yuv420p', '-c:v', 'libvpx-vp9', '-crf', '33', '-b:v', '0',
      '-row-mt', '1', '-tile-columns', '2', '-threads', '6', '-deadline', 'good', '-cpu-used', '3', '-g', '240', film]);
    fs.rmSync(this.temp, {recursive: true, force: true});
    this.seconds = Math.round(end - this.frames[0].time);
    this.rolling = false;
  }

  // Finding things

  candidates(target) {
    if (typeof target !== 'string') return [typeof target === 'function' ? target(this.app) : target];
    return [
      this.app.getByRole('button', {name: target, exact: true}),
      this.app.getByLabel(target, {exact: true}),
      this.app.locator(`input[name="${target}"]`),
      this.app.getByText(target, {exact: true}),
    ];
  }

  /** The first control of that name that nothing covers. */
  async find(target, {limit = 20} = {}) {
    for (const until = Date.now() + limit * 1000; ;) {
      let hidden;
      for (const locator of this.candidates(target)) {
        for (const item of await locator.all()) {
          const state = await item.evaluate(e => {
            const r = e.getBoundingClientRect();
            if (r.width < 1 || r.height < 1 || getComputedStyle(e).visibility === 'hidden') return 'none';
            const x = r.x + r.width / 2, y = r.y + r.height / 2;
            const top = document.elementFromPoint(x, y);
            return top && (e.contains(top) || top.contains(e)) ? 'free' : 'covered';
          }).catch(() => 'none');
          if (state === 'free') return item;
          if (state === 'covered') hidden ??= item;
        }
        if (hidden) {
          await hidden.scrollIntoViewIfNeeded({timeout: 2000}).catch(() => {});
          const box = await this.box(hidden);
          if (await hidden.evaluate((e, [x, y]) => {
            const top = document.elementFromPoint(x, y);
            return top !== null && (e.contains(top) || top.contains(e));
          }, [box.x + box.width / 2, box.y + box.height / 2]).catch(() => false)) return hidden;
          hidden = undefined;
        }
      }
      if (Date.now() > until) throw new Error(`Nothing on screen is called ${target}`);
      await sleep(.1);
    }
  }

  async has(target) {
    return this.find(target, {limit: .3}).then(() => true, () => false);
  }

  /** Where a control is inside Studio, in Studio's own pixels. */
  box(item) {
    return item.evaluate(e => {
      const {x, y, width, height} = (e.closest('button, a, [role=button], [role=tab], [role=option]') ?? e).getBoundingClientRect();
      return {x, y, width, height};
    });
  }

  async area(target) {
    if (target && typeof target === 'object' && 'width' in target) return target;
    return this.box(await this.find(target));
  }

  /** From Studio's pixels to the pixels of the film. */
  async onFilm(box) {
    const v = await this.page.evaluate(() => film.view());
    return {x: v.x + box.x * v.s, y: v.y + box.y * v.s, width: box.width * v.s, height: box.height * v.s};
  }

  /** The controls and words on screen, for writing a scene. */
  look() {
    return this.frame.evaluate(() => {
      const lines = [];
      const shown = e => { const r = e.getBoundingClientRect(); return r.width > 1 && r.height > 1 && r.bottom > 0 && r.top < innerHeight && r.right > 0 && r.left < innerWidth; };
      const place = e => { const r = e.getBoundingClientRect(); return `${Math.round(r.x)},${Math.round(r.y)} ${Math.round(r.width)}x${Math.round(r.height)}`; };
      const control = 'button, a, input, select, textarea, canvas, [role=button], [role=tab], [role=slider], [role=switch], [role=option], [role=checkbox]';
      for (const e of document.querySelectorAll('*')) {
        if (!shown(e)) continue;
        if (e.matches(control)) {
          const name = e.getAttribute('aria-label') || e.innerText?.trim().replace(/\s+/g, ' ') || e.getAttribute('placeholder') || e.title;
          lines.push(`[${e.getAttribute('role') || e.localName}] ${name ?? ''}${e.value ? ' = ' + String(e.value).slice(0, 40) : ''}  @${place(e)}`);
        } else if (!e.closest(control) && [...e.childNodes].some(n => n.nodeType === 3 && n.data.trim())) {
          lines.push(`  "${e.innerText?.trim().replace(/\s+/g, ' ').slice(0, 160)}"  @${place(e)}`);
        }
      }
      return lines.join('\n');
    });
  }

  // Acting

  /** A number between two others. The same scene always gets the same ones. */
  some(low, high) {
    this.seed = Math.imul(this.seed ^ (this.seed >>> 15), 0x2c1b3c6d) + 0x6d2b79f5 | 0;
    const share = ((this.seed ^ (this.seed >>> 13)) >>> 0) / 2 ** 32;
    return low + (high - low) * share;
  }

  /** Moves like a hand: along a slight arc, quick at first, slower near the end. */
  async glide(x, y, seconds) {
    const v = await this.page.evaluate(() => film.view());
    const [fromX, fromY] = this.at, dx = x - fromX, dy = y - fromY, far = Math.hypot(dx, dy);
    if (far < 1) return;
    if (rehearsal) {
      this.at = [x, y];
      return this.page.mouse.move(v.x + x * v.s, v.y + y * v.s, {steps: 3});
    }
    const time = seconds ?? Math.min(1.1, (.2 + .13 * Math.log2(far / 24 + 1)) * this.some(.9, 1.15));
    const bend = far < 30 ? 0 : this.some(.03, .09) * (this.some(0, 1) < .5 ? -1 : 1);
    const middle = [fromX + dx * .45 - dy * bend, fromY + dy * .45 + dx * bend];
    for (let part = 0, start = Date.now(); part < 1;) {
      part = Math.min(1, (Date.now() - start) / 1000 / time);
      const t = part ** .82, eased = t ** 3 * (10 - 15 * t + 6 * t * t), rest = 1 - eased;
      const px = rest * rest * fromX + 2 * rest * eased * middle[0] + eased * eased * x;
      const py = rest * rest * fromY + 2 * rest * eased * middle[1] + eased * eased * y;
      await this.page.mouse.move(v.x + px * v.s, v.y + py * v.s);
      await sleep(.01);
    }
    this.at = [x, y];
  }

  /** Goes to a control. Without a given spot it lands a little beside the middle, after a long way with a small correction. */
  async move(target, {x, y, seconds} = {}) {
    const box = await this.area(target);
    const spread = size => Math.min(.16, 9 / size);
    const toX = box.x + box.width * (x ?? .5 + this.some(-1, 1) * spread(box.width));
    const toY = box.y + box.height * (y ?? .5 + this.some(-1, 1) * spread(box.height));
    const far = Math.hypot(toX - this.at[0], toY - this.at[1]);
    if (seconds === undefined && far > 420 && this.some(0, 1) < .4) {
      const past = this.some(6, 13) / far;
      await this.glide(toX + (toX - this.at[0]) * past, toY + (toY - this.at[1]) * past);
      await sleep(this.some(.03, .08));
      return this.glide(toX, toY, this.some(.14, .2));
    }
    await this.glide(toX, toY, seconds);
  }

  async click(target, options = {}) {
    await this.move(target, options);
    await pause(this.some(.09, .24));
    await this.page.mouse.down({button: options.button ?? 'left'});
    await pause(this.some(.05, .1));
    await this.page.mouse.up({button: options.button ?? 'left'});
    await this.page.evaluate(() => film.clear());
    await pause(options.after ?? this.some(.35, .6));
  }

  /** Types unevenly: quicker inside a word, with a short breath before the next one. */
  async type(target, text, {enter = false, pace = .062} = {}) {
    await this.move(target);
    await this.page.mouse.click(...await this.#point(), {clickCount: 3});
    await sleep(.2);
    await this.page.keyboard.press('ControlOrMeta+A');
    for (const letter of String(text)) {
      await this.page.keyboard.type(letter);
      if (!rehearsal) await sleep(pace * this.some(.55, 1.5) + (letter === ' ' ? this.some(.02, .1) : 0));
    }
    await sleep(this.some(.1, .25));
    if (enter) await this.page.keyboard.press('Enter');
    await sleep(.45);
  }

  async #point() {
    const v = await this.page.evaluate(() => film.view());
    return [v.x + this.at[0] * v.s, v.y + this.at[1] * v.s];
  }

  /** Drags from a point of the target, given as a share of its size, by an amount in pixels. */
  async drag(target, dx, dy, {button = 'left', x = .5, y = .5, seconds = this.some(1, 1.4)} = {}) {
    await this.move(target, {x, y});
    await this.page.mouse.down({button});
    await this.glide(this.at[0] + dx, this.at[1] + dy, seconds);
    await this.page.mouse.up({button});
    await sleep(.3);
  }

  async wheel(target, amount, {x = .5, y = .5, turns = 8} = {}) {
    await this.move(target, {x, y});
    const parts = Array.from({length: turns}, () => this.some(.6, 1.4)), sum = parts.reduce((a, b) => a + b);
    for (const [i, part] of parts.entries()) {
      await this.page.mouse.wheel(0, amount * part / sum);
      await sleep(i % 4 === 3 ? this.some(.12, .22) : this.some(.035, .07));
    }
    await sleep(.4);
  }

  async press(key, {shown = key.replace('ControlOrMeta', 'Ctrl').replaceAll('+', ' + '), hold = 0} = {}) {
    await this.page.evaluate(text => film.keys(text), shown);
    await this.page.keyboard.press(key, {delay: hold * 1000});
    await pause(.9);
    await this.page.evaluate(() => film.keys(''));
  }

  /** Answers the file dialog that a click opens. */
  async choose(target, files) {
    const [dialog] = await Promise.all([this.page.waitForEvent('filechooser'), this.click(target)]);
    await dialog.setFiles([files].flat().map(file => resolve(file)));
    await sleep(.3);
  }

  // Explaining

  /** Shows a caption and takes the last labels away. The next step begins once most of it is read. */
  async say(text) {
    const wait = this.readUntil - Date.now() / 1000;
    if (this.rolling && wait > 0) await sleep(wait);
    if (rehearsal) await this.step();
    this.caption = text;
    await this.page.evaluate(words => { film.clear(); film.say(words); }, text);
    const reading = Math.max(1.5, text.split(/\s+/).length * .29);
    this.readUntil = Date.now() / 1000 + reading;
    if (this.rolling) {
      this.steps.push({time: Number((Date.now() / 1000 - this.cutTime - this.frames[0].time).toFixed(1)), text});
      await sleep(reading * .45);
    }
  }

  /** Keeps what a step of the rehearsal ended with. */
  async step() {
    if (!this.caption) return;
    const path = join(this.out, 'steps', `${this.id}-${String(this.steps.push({text: this.caption})).padStart(2, '0')}.jpg`);
    await this.page.screenshot({path, type: 'jpeg', quality: 70, scale: 'css'});
  }

  wait(seconds) { return pause(seconds); }

  async mark(target, text, {side, hold = .5} = {}) {
    const box = await this.onFilm(await this.area(target));
    await this.page.evaluate(mark => film.mark(mark), {box, text, side});
    await pause(hold);
  }

  async clear() {
    await this.page.evaluate(() => film.clear());
    await sleep(.25);
  }

  /** Brings a part of the screen closer. */
  async zoom(target, factor) {
    const box = await this.area(target), h = height - strip;
    const s = factor ?? Math.max(1, Math.min(2.2, .92 * Math.min(width / box.width, h / box.height)));
    const keep = (middle, whole) => Math.min(0, Math.max(whole - whole * s, whole / 2 - middle * s));
    await this.page.evaluate(([a, b, c]) => film.lens(a, b, c), [s, keep(box.x + box.width / 2, width), keep(box.y + box.height / 2, h)]);
    await sleep(.85);
  }

  async whole() {
    await this.page.evaluate(() => film.lens(1, 0, 0));
    await sleep(.85);
  }

  /** Takes a picture. Each label gets a number that the page explains. */
  async still(name, labels = [], {crop, pad = 14} = {}) {
    await this.quiet(20);
    await this.page.evaluate(() => { film.clear(); film.plain(true); });
    await sleep(.3);
    for (const [i, [target, , side]] of labels.entries()) {
      const box = await this.onFilm(await this.area(target));
      await this.page.evaluate(mark => film.mark(mark), {box, number: i + 1, side});
    }
    await sleep(.35);
    const whole = {x: 0, y: 0, width, height: height - strip};
    let clip = whole;
    if (crop) {
      const box = await this.onFilm(await this.area(crop));
      const x = Math.max(0, box.x - pad), y = Math.max(0, box.y - pad);
      clip = {x, y, width: Math.min(whole.width, box.x + box.width + pad) - x, height: Math.min(whole.height, box.y + box.height + pad) - y};
    }
    const shot = await this.page.screenshot({clip, type: 'png'});
    const file = join(this.out, name + '.webp');
    fs.mkdirSync(dirname(file), {recursive: true});
    await require('sharp')(shot).webp({quality: 88, effort: 6}).toFile(file);
    this.stills.push({name, labels: labels.map(([, text]) => text)});
    await this.page.evaluate(() => { film.clear(); film.plain(false); });
    await sleep(.3);
  }

  // Beginnings, off camera

  /** Opens a pack that another scene saved, or a ZIP file. */
  async load(pack) {
    await this.open();
    const button = await this.find('Open ZIP');
    const [dialog] = await Promise.all([this.page.waitForEvent('filechooser'), button.click()]);
    await dialog.setFiles(pack.endsWith('.zip') ? resolve(pack) : join(packs, pack + '.zip'));
    await this.ready();
    await this.park();
    await this.quiet();
  }

  /** Keeps the pack as it is now for a scene that names this one in `after`. */
  save(name) {
    return this.cut(async () => (await this.zip()).saveAs(join(packs, name + '.zip')));
  }

  /** Takes the ZIP of the project from its page Export. */
  async zip() {
    await this.quick('Export');
    const button = await this.find('Save ZIP');
    const [file] = await Promise.all([this.page.waitForEvent('download'), button.click()]);
    return file;
  }

  /** Opens a page of the tree through its search. */
  async quick(name) {
    const search = this.app.getByPlaceholder('Search', {exact: true}).first();
    await search.fill(name);
    await sleep(.3);
    for (const item of await this.app.getByRole('button', {name, exact: true}).all()) {
      if ((await this.box(item)).x < 60) { await item.click(); break; }
    }
    await search.fill('');
    await this.park();
    await this.quiet();
  }

  /** Puts the pointer back to where the film has it, after clicks off camera. */
  async park() {
    const v = await this.page.evaluate(() => film.view());
    await this.page.mouse.move(v.x + this.at[0] * v.s, v.y + this.at[1] * v.s);
  }

  /** Waits until a project is open. */
  async ready() {
    await this.app.getByRole('button', {name: '3D world', exact: true}).first().waitFor({timeout: 60_000});
  }

  /** Creates a project from a foundation without going through the steps. */
  async create(foundation, name) {
    await this.open();
    await (await this.find('Create dimension')).click();
    await (await this.find('Dimension name')).fill(name);
    await (await this.find('Foundation')).click();
    await (await this.find(foundation)).click();
    await (await this.find('Review')).click();
    await (await this.find('Create project')).click();
    await this.ready();
    await this.park();
    await this.quiet();
  }
}

function run(program, args) {
  return new Promise((done, fail) => {
    const child = spawn(program, args, {stdio: ['ignore', 'ignore', 'pipe']});
    let said = '';
    child.stderr.on('data', data => { said += data; });
    child.on('error', fail);
    child.on('exit', code => code === 0 ? done() : fail(new Error(`${program}: ${said.slice(-800)}`)));
  });
}

function alive(pid) {
  try { return pid === 0 || process.kill(pid, 0); } catch (error) { return error.code === 'EPERM'; }
}

/** One computer films a limited number of scenes at once, however many recorders run. */
async function place(work) {
  const folder = join(cache, 'places'), count = Number(process.env.IRIS_FILM_PLACES || availableParallelism() / 2);
  fs.mkdirSync(folder, {recursive: true});
  for (;;) {
    for (let i = 0; i < count; i++) {
      const file = join(folder, String(i));
      try {
        if (fs.existsSync(file) && !alive(Number(fs.readFileSync(file, 'utf8')))) fs.rmSync(file, {force: true});
        fs.writeFileSync(file, String(process.pid), {flag: 'wx'});
      } catch { continue; }
      try { return await work(); } finally { fs.rmSync(file, {force: true}); }
    }
    await sleep(.3);
  }
}

async function shoot(id, {scale = 1.5, look = 'dark', play}, out) {
  const browser = await chromium.launch({
    channel: 'chromium',
    args: ['--force-color-profile=srgb', '--disable-features=LocalNetworkAccessChecks,PrivateNetworkAccessPermissionPrompt',
      ...(process.platform === 'win32' ? ['--use-angle=d3d11', '--ignore-gpu-blocklist'] : [])],
  });
  try {
    const context = await browser.newContext({viewport: {width, height}, deviceScaleFactor: scale, colorScheme: look, acceptDownloads: true});
    await context.route('**/*', serve);
    const page = await context.newPage();
    page.setDefaultTimeout(20_000);
    const scene = new Scene(page, id, out);
    try {
      await play(scene);
      await scene.finish();
    } catch (error) {
      fs.mkdirSync(join(out, 'failed'), {recursive: true});
      const failed = join(out, 'failed', id.replaceAll('/', '_'));
      await page.screenshot({path: failed + '.png'}).catch(() => {});
      fs.writeFileSync(failed + '.txt', error.stack + '\n\n' + (scene.frame ? await scene.look().catch(() => '') : ''));
      throw error;
    } finally {
      scene.cutting = true;
      if (scene.temp) fs.rmSync(scene.temp, {recursive: true, force: true});
    }
    if (scene.problems.length) throw new Error('Studio reported ' + scene.problems.join('; '));
    const notes = join(out, id + '.json');
    fs.mkdirSync(dirname(notes), {recursive: true});
    fs.writeFileSync(notes, JSON.stringify({seconds: scene.seconds, steps: scene.steps, stills: scene.stills}, null, 1) + '\n');
    return scene;
  } finally {
    await browser.close();
  }
}

/** node film.cjs [part of a scene name ...] */
async function main() {
  const folder = join(__dirname, 'scenes'), out = resolve(process.env.IRIS_FILM_OUT || 'build/film');
  const scenes = fs.readdirSync(folder).filter(f => f.endsWith('.cjs')).sort().flatMap(file =>
    Object.entries(require(join(folder, file))).map(([id, scene]) => [id, typeof scene === 'function' ? {play: scene} : scene]));
  const wanted = process.argv.slice(2);
  const queue = scenes.filter(([id]) => wanted.length === 0 || wanted.some(part => id.includes(part)));
  // A lane waits for the scene that its own needs, so that one has to start first.
  const needs = new Map(queue.map(([id, {after}]) => [id, after]));
  const depth = id => needs.has(needs.get(id)) ? 1 + depth(needs.get(id)) : 0;
  queue.sort(([a], [b]) => depth(a) - depth(b));
  if (queue.length === 0) throw new Error('No scene is called ' + wanted.join(' or '));
  const failed = [], done = new Map(queue.map(([id]) => [id, Promise.withResolvers()]));
  const lane = async () => {
    for (let next; (next = queue.shift());) {
      const [id, scene] = next;
      let start = Date.now();
      try {
        if (scene.after && done.has(scene.after)) await done.get(scene.after).promise;
        if (failed.includes(scene.after)) throw new Error(`it needs ${scene.after}`);
        const shot = await place(() => { start = Date.now(); return shoot(id, scene, out); });
        console.log(`ok ${id} ${shot.seconds ?? 0} s of film, ${shot.stills.length} pictures, took ${Math.round((Date.now() - start) / 1000)} s`);
      } catch (error) {
        failed.push(id);
        console.log(`FAILED ${id}: ${error.message.split('\n')[0]}`);
      } finally {
        done.get(id).resolve();
      }
    }
  };
  await Promise.all(Array.from({length: Math.min(queue.length, Number(process.env.IRIS_FILM_LANES || 6))}, lane));
  console.log(failed.length ? `${failed.length} scenes failed: ${failed.join(' ')}` : rehearsal ? 'Every scene works.' : 'Every scene is on film.');
  if (failed.length) process.exitCode = 1;
}

if (require.main === module) main().catch(error => { console.error(error); process.exitCode = 1; });
