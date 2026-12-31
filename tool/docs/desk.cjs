// Shows pictures of the desktop app in a film.
const fs = require('node:fs');
const {join} = require('node:path');
const apps = require('./apps.cjs');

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
      @font-face { font-family: Inter; src: url(/__film/Inter-400.ttf) }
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

  /**
   * Where a control or text of a window is. The page behind the window can have the same name, and it comes first.
   * A row of the tree counts only when nothing else has the name.
   */
  area(name) {
    const found = this.list.filter(item => item[1] === name);
    if (!found.length) throw new Error(`The picture has no ${name}`);
    const [, , x, y, width, height] = found.findLast(item => item[0] !== 'row') ?? found.at(-1);
    return {x, y, width, height};
  }

  /** Where a row of the tree is, or its plus ("New town"). */
  row(name) {
    const found = this.list.findLast(item => item[0] === 'row' && item[1] === name);
    if (!found) throw new Error(`The tree in the picture has no ${name}`);
    const [, , x, y, width, height] = found;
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
        const e = document.createElement(kind === 'control' || kind === 'row' ? 'button' : kind === 'field' ? 'input' : 'span');
        if (kind === 'control' || kind === 'row') e.setAttribute('aria-label', name); else if (kind === 'text') e.textContent = name.replace(/\s+/g, ' ').trim();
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

  /** Types in a field of the app and shows the app after it. */
  async type(target, text, next) {
    const near = this.area(target);
    // The next picture knows where the text of the field is.
    const after = JSON.parse(fs.readFileSync(join(this.folder, next + '.json'), 'utf8'));
    const [, , x, y, width, height] = after.findLast(item => item[0] === 'field' && item[1] === text && Math.abs(item[2] - near.x) < 12 && Math.abs(item[3] - near.y) < 6);
    const place = {x, y, width, height};
    const old = this.list.findLast(item => item[0] === 'field' && Math.abs(item[2] - x) < 6 && Math.abs(item[3] - y) < 6);
    await this.s.frame.evaluate(({x, y, width, height, value}) => {
      const shot = document.getElementById('shot'), copy = document.createElement('canvas'), scale = shot.naturalWidth / 1280;
      Object.assign(copy, {width: 1, height: 1});
      const pen = copy.getContext('2d');
      pen.drawImage(shot, (x + width - 2) * scale, (y + 2) * scale, 1, 1, 0, 0, 1, 1);
      const field = Object.assign(document.createElement('input'), {value, spellcheck: false});
      Object.assign(field.style, {left: x + 'px', top: y + 'px', width: width + 'px', height: height + 'px', outline: 'none', color: '#e7e7ea', background: `rgb(${pen.getImageData(0, 0, 1, 1).data.slice(0, 3)})`, font: '400 14px Inter'});
      document.getElementById('over').append(field);
    }, {...place, value: old?.[1] ?? ''});
    await this.s.type(place, text);
    await this.show(next);
    await this.s.wait(.35);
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
    this.list = film.places;
    await this.places(this.list);
  }

  /** Cuts a part out of a picture. */
  async cut(name, {x, y, width, height}) {
    const picture = require('sharp')(join(this.folder, name + '.png')), scale = (await picture.metadata()).width / 1280;
    return picture.extract({left: Math.round(x * scale), top: Math.round(y * scale), width: Math.round(width * scale), height: Math.round(height * scale)}).toBuffer();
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

module.exports = {Desk};
