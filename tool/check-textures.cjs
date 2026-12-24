// File-only preview check. --download also tests the public client's first
// launch from disk, followed by a reload with the network disabled.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');
const {busiest} = require('./controls.cjs');

async function check(browser, download) {
  const page = await browser.newPage({offline: !download, viewport: {width: 1360, height: 906}});
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  page.setDefaultTimeout(30000);
  const folder = download ? 'hosting' : 'preview';
  await page.goto(pathToFileURL(resolve('build', folder, 'index.html')).href);
  const sample = async () => {
    await page.getByText(/Minecraft \d/).first().waitFor();
    await page.locator('[role=img][aria-label^="Iris region"]').first().click();
    const canvas = page.locator('canvas').first();
    await canvas.waitFor();
    await page.waitForFunction(() => document.querySelector('canvas')?.width === 1024);
    const {x, y} = await busiest(canvas);
    await page.mouse.move(x, y);
    await page.mouse.wheel(0, -940);
    await page.waitForFunction(() => document.querySelector('canvas')?.style.clipPath);
    // Without the textures of Mojang the region is drawn in plain colors.
    const pixels = await page.waitForFunction(least => {
      const detail = document.querySelector('canvas').nextElementSibling;
      if (!detail?.width) return null;
      const pixels = detail.getContext('2d').getImageData(detail.width/2-160, detail.height/2-120, 320, 240).data;
      return new Set(new Uint32Array(pixels.buffer)).size < least ? null : [...pixels];
    }, download ? 300 : 40);
    return pixels.jsonValue();
  };
  const initial = await sample();
  await page.context().setOffline(true);
  await page.reload();
  assert.deepEqual(await sample(), initial);
  await page.screenshot({path: 'build/' + folder + '-redwood.png'});
  assert.deepEqual(errors, []);
  await page.close();
  console.log(folder + ' rendered identical terrain after an offline reload.');
}

(async () => {
  const browser = await chromium.launch({executablePath: process.env.BROWSER});
  try {
    await check(browser, false);
    if (process.argv.includes('--download')) await check(browser, true);
  } finally {
    await browser.close();
  }
})().catch(error => {console.error(error); process.exitCode = 1;});
