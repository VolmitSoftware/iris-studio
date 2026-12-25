// Uses a disposable Studio code from an already running Iris instance.
const {chromium} = require('playwright');
const {readFileSync,existsSync} = require('node:fs');
const {pathToFileURL} = require('node:url');
const {execFileSync} = require('node:child_process');
const {writeFileSync} = require('node:fs');
const {resolve,dirname} = require('node:path');
const assert = require('node:assert/strict');

// Checks that write to a pack only accept a disposable instance.
const disposable=/\/instances\/iris-(editor|pairing)-(paper|fabric|forge|neoforge)-/;
// The mod loaders keep packs and codes in different folders.
const packs=file=>resolve(dirname(file),/\/config\/iris\/[^/]+$/.test(file) ? '../irisworldgen/packs' : 'packs');

async function main() {
  const file = process.env.IRIS_PAIR_FILE;
  assert(file,'Set IRIS_PAIR_FILE to the single-use .pair file.');
  const code = readFileSync(file,'utf8').trim();
  const {directUrl,tokenId,secret,folders:[key]} = JSON.parse(Buffer.from(code.slice(5),'base64url'));
  assert(/^(http:\/\/127\.0\.0\.1:\d+|https:\/\/[^/]+)$/.test(directUrl));
  const site = process.env.IRIS_STUDIO_URL || pathToFileURL(resolve('build/hosting/index.html')).href;
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  // Only a disposable server with a private certificate needs the exception.
  const context = await browser.newContext({viewport:{width:1360,height:906},
    ignoreHTTPSErrors:!!process.env.IRIS_PRIVATE_CERTIFICATE});
  if (site.startsWith('https:')) {
    await context.grantPermissions(['local-network-access'],{origin:new URL(site).origin});
  }
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(e.name));
  page.on('response', r => {if (r.url().startsWith(directUrl)) console.log(r.status(),new URL(r.url()).pathname);});
  page.on('requestfailed', r=>console.log('Failed request',r.failure().errorText));
  await page.route('**/*', route=>{
    const url=route.request().url();
    return url.startsWith(site.startsWith('file:') ? 'file:' : new URL(site).origin+'/') || url.startsWith(directUrl+'/iris/v1/') ? route.continue() : route.abort();
  });
  const button = name => page.getByRole('button',{name,exact:true}).last();
  const click = name => button(name).click();
  const visit = async name => {
    await click('Iris');
    await click(name);
  };
  // A full pack is read, compared and drawn again after each server step.
  page.setDefaultTimeout(30000);
  let bearer;
  page.on('request',r=>{
    if (r.url()===directUrl+'/iris/v1/project') bearer = r.headers().authorization?.slice(7);
  });
  const original=new Map();
  try {
    await page.goto(site);
    await click('Connect to server');
    const chooser=page.waitForEvent('filechooser');
    await click('Open .pair file');
    await (await chooser).setFiles(file);
    await click('Open server draft');
    await visit('Monitor');
    assert(!existsSync(file));
    if(process.env.IRIS_PREGEN_CHECK) {
      await page.getByText(/(Running|Paused).*%/).first().waitFor();
      const status=()=>page.waitForResponse(r=>r.url()===directUrl+'/iris/v1/status' && r.status()===200);
      await status();
      await page.screenshot({path:'build/pair-pregen.png'});
      // Each state has to survive a refresh that starts after the click.
      await click('Pause');
      await page.getByText(/^Paused.*%/).first().waitFor();
      await status(); await status();
      await page.getByText(/^Paused.*%/).first().waitFor();
      await page.setViewportSize({width:390,height:844});
      await button('Resume').waitFor();
      assert(await page.evaluate(()=>document.body.scrollWidth<=innerWidth));
      await page.screenshot({path:'build/pair-pregen-phone.png'});
      await page.setViewportSize({width:1360,height:906});
      await click('Resume');
      await page.getByText(/^Running.*%/).first().waitFor();
      await click('Cancel pregeneration');
      await page.getByText('No job',{exact:true}).waitFor();
      await page.screenshot({path:'build/pair-pregen-cancelled.png'});
      assert.deepEqual(errors,[]);
      console.log('Paused, resumed and cancelled the running pregeneration job.');
      return;
    }
    await page.getByText('No job',{exact:true}).waitFor();
    // A studio world of the pack is open on the server.
    const studioWorld=!!process.env.IRIS_STUDIO_WORLD;
    await page.getByText(studioWorld?'Studio world open':'No studio world open',{exact:true}).waitFor();
    await page.screenshot({path:'build/pair-diagnostics.png'});
    await click('Server changes');
    await click('Check for updates');
    await page.getByText('Your draft includes the latest server changes.').waitFor();
    const replay=await fetch(directUrl+'/iris/v1/pair',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({tokenId,secret})});
    assert.equal(replay.status,410);
    const unauth=await fetch(directUrl+'/iris/v1/project');
    assert.equal(unauth.status,401);
    await click('Mark reviewed');
    await page.keyboard.press('ControlOrMeta+E');
    const input = page.locator('input[name="name"]').first();
    const localName=await input.inputValue()==='Local Highlands'?'Birch Highlands':'Local Highlands';
    await input.fill(localName);
    await input.press('Enter');
    await page.getByText('Draft saved',{exact:true}).first().waitFor();
    await visit('Server changes');
    const writable=process.env.IRIS_APPLY_FIXTURE;
    if (writable) {
      assert.equal(key,'blank');
      const root=resolve(writable);
      assert.equal(root,resolve(packs(file),'blank'));
      assert(disposable.test(root));
      const dimension=resolve(root,'dimensions/blank.json');
      const before=readFileSync(dimension);
      const headers={Authorization:'Bearer '+bearer,'Content-Type':'application/json'};
      const snapshot=await (await fetch(directUrl+'/iris/v1/project',{headers})).json();
      const send=async(revision,files)=>fetch(directUrl+'/iris/v1/apply',{
        method:'POST',headers,body:JSON.stringify({revision,files})
      });
      const invalid={'dimensions/blank.json':Buffer.from(JSON.stringify({...JSON.parse(before),regions:['absent']})).toString('base64')};
      assert.equal((await send('outdated',invalid)).status,409);
      assert.equal((await send(snapshot.revision,invalid)).status,422);
      assert.deepEqual(readFileSync(dimension),before);
      await click('Review Apply');
      assert.equal(await button('Apply to server').count(),0);
      await page.getByText('Replace these files on the server',{exact:true}).first().click();
      await page.screenshot({path:'build/apply-review.png'});
      await click('Apply to server');
      const message=page.getByText(/Iris verified .*Backup saved/).first();
      await message.waitFor();
      await page.screenshot({path:'build/apply-result.png'});
      const result=await message.innerText();
      assert.equal(result.endsWith('Studio world reloaded.'),studioWorld,result);
      const backup=result.match(/blank-[a-f0-9-]{36}/)[0];
      assert.deepEqual(readFileSync(resolve(root,'../.backups',backup,'dimensions/blank.json')),before);
      assert.equal(JSON.parse(readFileSync(dimension)).name,localName);
      assert.equal((await send(snapshot.revision,invalid)).status,409);
      await visit('Server changes');
      await page.getByText(/0 local changes/).first().waitFor();
      await click('Check for updates');
      await page.getByText('Your draft includes the latest server changes.').waitFor();
      console.log('Verified stale revision, validation refusal, reviewed Apply, backup and activation'
        +(studioWorld?' with a studio world reload.':'.'));
    } else {
      assert.equal(await button('Review Apply').count(),0);
      const response=await fetch(directUrl+'/iris/v1/apply',{method:'POST',headers:{Authorization:'Bearer '+bearer,'Content-Type':'application/json'},body:'{}'});
      assert.equal(response.status,403);
    }
    const fixture=process.env.IRIS_DISPOSABLE_FIXTURE;
    if (fixture) {
      // Only opt into writes for a disposable, explicitly selected test copy.
      assert.equal(key,'standard');
      const root=resolve(fixture);
      assert.equal(root,resolve(packs(file),'standard'));
      assert(disposable.test(root));
      for (const type of ['dimensions/standard','regions/starter']) {
        const target=resolve(root,type+'.json');
        const bytes=readFileSync(target);
        original.set(target,bytes);
        writeFileSync(target,JSON.stringify({...JSON.parse(bytes),name:'Incoming Highlands'}));
      }
      await click('Check for updates');
      await page.getByText(/Conflict .*Update/).first().waitFor();
      await page.getByText(/Local Highlands.*Incoming Highlands/).first().waitFor();
      await page.getByRole('button',{name:/^Compare Region /}).first().click();
      await page.setViewportSize({width:390,height:844});
      await page.waitForFunction(()=>document.body.scrollWidth<=innerWidth);
      await page.screenshot({path:'build/pair-phone.png'});
      await page.setViewportSize({width:1360,height:906});
      await click('Import selected (1)');
      await click('Undo');
      await click('Redo');
    }
    await visit('Connection');
    await click('Disconnect');
    await click('Export dimension');
    const download=page.waitForEvent('download');
    await click('Save ZIP');
    const zip=await (await download).path();
    const read=entry=>execFileSync('unzip',['-p',zip,...entry],{maxBuffer:256<<20});
    assert.equal(JSON.parse(read([key+'/dimensions/'+key+'.json'])).name,localName);
    if(fixture) assert.equal(JSON.parse(read([key+'/regions/starter.json'])).name,'Incoming Highlands');
    const files=read([]);
    assert(bearer && [secret,bearer,tokenId].every(value=>!files.includes(value)));
    const storage=JSON.stringify(await page.context().storageState({indexedDB:true}));
    assert([secret,bearer,tokenId].every(value=>!storage.includes(value)));
    await page.reload();
    // Template captions can also contain the pack name.
    await page.getByText(key,{exact:true}).first().click();
    await page.getByText(/^Draft saved$/).first().waitFor();
    await page.keyboard.press('ControlOrMeta+E');
    assert.equal(await input.inputValue(),localName);
    await visit('Server changes');
    await page.getByText('No server connected.',{exact:true}).waitFor();
    console.log('Single-use pairing, snapshot refresh, local save and clean ZIP passed.');
    assert.deepEqual(errors,[]);
  } catch(e) {
    await page.screenshot({path:'build/pair-failed.png'});
    console.log((await page.locator('body').innerText()).replace(/IRS1\.\S+/g,'').slice(-700));
    throw e;
  } finally {
    for(const [target,bytes] of original) writeFileSync(target,bytes);
    await browser.close();
  }
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
