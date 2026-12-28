// Open an official pack from its ZIP, take a newer commit, delete resources and remove the project.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {resolve} = require('node:path');
const {pathToFileURL} = require('node:url');
const assert = require('node:assert/strict');
const openEntry = require('./pack-list.cjs');

const first = '7a4c9b42dd6416191f29c4c3346673ecb1e6ad94', second = 'c8aa75ee86c268ef50a156a51de05aea1d5fe03a';
/** The ZIP that GitHub makes of a commit. */
const archive = (commit,biomes) => execFileSync('python3',['-c',`
import json,sys,zipfile
commit,biomes = sys.argv[1],json.loads(sys.argv[2])
with zipfile.ZipFile(sys.stdout.buffer,'w') as pack:
    def write(name,value): pack.writestr('overworld-master/'+name+'.json',json.dumps(value))
    pack.writestr('overworld-master/README.md','Overworld')
    write('dimensions/overworld',dict(name='Overworld',regions=['plains']))
    write('regions/plains',dict(name='Plains',landBiomes=list(biomes)))
    for key,name in biomes.items(): write('biomes/'+key,dict(name=name,derivative='minecraft:plains'))
    pack.comment = commit.encode()
`,commit,JSON.stringify(biomes)]);

async function check(width) {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({viewport:{width,height:width < 500 ? 844 : 1000}});
  page.setDefaultTimeout(8000);
  const errors = [], trace = [], asked = [];
  let newest = first;
  page.on('pageerror',error=>errors.push(error.message));
  await page.route('**/*',route=>{
    const request = route.request();
    if (/^(file|blob):/.test(request.url())) return route.continue();
    if (new URL(request.url()).host !== 'api.github.com') return route.abort();
    asked.push(request);
    return newest ? route.fulfill({headers:{'Access-Control-Allow-Origin':'*'},body:newest}) : route.abort();
  });
  const button = name => page.getByRole('button',{name,exact:true});
  const click = async name => {
    trace.push(name);
    await button(name).last().click();
  };
  const text = value => page.getByText(value,{exact:true}).last();
  const shot = async name => {
    await page.waitForTimeout(500);
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),`${name} is wider than ${width} px`);
    await page.screenshot({path:`build/lists-${name}-${width}.png`});
  };
  const openZip = async buffer => {
    const chooser = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await chooser).setFiles({name:'overworld-master.zip',mimeType:'application/zip',buffer});
  };
  const narrow = width < 500;
  const list = async () => {
    if (narrow && !await button('Pack').last().isVisible()) await click('Toggle sidebar');
    await openEntry(page,'Biomes');
  };
  const overview = async () => {
    if (narrow) await page.keyboard.press('Escape');
    await click('Overview');
  };
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    await button('Open Overworld from GitHub').last().waitFor();
    await shot('start');

    await click('Open End from GitHub');
    assert.equal(await page.getByRole('link',{name:'Download ZIP'}).getAttribute('href'),'https://github.com/IrisDimensions/end/archive/refs/heads/main.zip');
    await page.keyboard.press('Escape');
    await page.getByRole('link',{name:'Download ZIP'}).waitFor({state:'detached'});

    // The page cannot read the archive, so it links it and opens what was downloaded.
    await click('Open Overworld from GitHub');
    const link = page.getByRole('link',{name:'Download ZIP'});
    assert.equal(await link.getAttribute('href'),'https://github.com/IrisDimensions/overworld/archive/refs/heads/master.zip');
    assert.match(await link.getAttribute('rel'),/noreferrer/);
    await shot('zip');
    await openZip(archive('',{meadow:'Meadow'}));
    await text('This is not the ZIP of Overworld from GitHub.').waitFor();
    await openZip(archive(first,{meadow:'Meadow',hill:'Hill',marsh:'Marsh'}));
    await button('Search everywhere').waitFor();
    await overview();
    await button('Overworld 7a4c9b4').last().waitFor();
    assert.equal(asked.length,1);

    // The menu of an entry, the question, and one step back.
    await list();
    await button('Open Hill').last().click({button:'right'});
    await page.getByRole('menuitem',{name:'Delete',exact:true}).waitFor();
    await shot('menu');
    await page.getByRole('menuitem',{name:'Delete',exact:true}).click();
    await text('Used by').waitFor();
    await shot('delete');
    await page.keyboard.press('Escape');
    await text('Used by').waitFor({state:'detached'});
    await list();
    await button('Open Hill').last().click();
    await button('Delete resource').last().waitFor();
    await page.keyboard.press('Delete');
    await text('Used by').waitFor();
    // The panel starts at its button, so Enter confirms.
    await page.keyboard.press('Enter');
    await text('Used by').waitFor({state:'detached'});
    await list();
    await button('Open Hill').waitFor({state:'detached'});
    if (narrow) await page.keyboard.press('Escape');
    await click('Undo');
    await list();
    await button('Open Hill').last().waitFor();

    // A click beside the panel cancels too.
    await button('Open Marsh').last().click();
    await click('Delete resource');
    await text('Used by').waitFor();
    await page.mouse.click(width/2,(narrow ? 844 : 1000)-60);
    await text('Used by').waitFor({state:'detached'});
    await click('Delete resource');
    await click('Delete');

    // A newer commit comes in under the own change.
    newest = second;
    await overview();
    await click('Overworld 7a4c9b4');
    await button('Update Overworld to c8aa75e').last().waitFor();
    assert.equal(asked.at(-1).url(),'https://api.github.com/repos/IrisDimensions/overworld/commits/master');
    assert.equal(asked.at(-1).headers().referer,undefined);
    assert.equal(asked.at(-1).headers().cookie,undefined);
    await click('Update Overworld to c8aa75e');
    await openZip(archive(second,{meadow:'Meadow',hill:'High hill',marsh:'Marsh',shore:'Shore'}));
    await button('Keep my changes').last().waitFor();
    await shot('update');
    await click('Keep my changes');
    await button('Overworld c8aa75e').last().waitFor();
    await list();
    await button('Open High hill').last().waitFor();
    assert.equal(await button('Open Marsh').count(),0);
    if (narrow) await page.keyboard.press('Escape');
    await click('Undo');
    await overview();
    await button('Update Overworld to c8aa75e').last().waitFor();
    await click('Redo');
    if (!narrow) await text('Draft saved').waitFor();
    else await page.waitForTimeout(1500);

    // The list names the commit. A removed project is gone for good.
    await click('Projects');
    await text('Overworld c8aa75e').waitFor();
    await shot('recent');
    await page.reload();
    await text('Overworld c8aa75e').waitFor();
    newest = '';
    await page.getByRole('button',{name:/^overworld\s+·/}).click();
    await button('Search everywhere').waitFor();
    await overview();
    await button('Overworld c8aa75e').last().waitFor();
    await click('Projects');
    await click('Remove overworld');
    await shot('remove');
    await click('Remove');
    // The rows are disabled until the project is gone.
    await button('Open Overworld from GitHub').last().waitFor();
    assert.equal(await button('Remove overworld').count(),0);
    await page.reload();
    await button('Open Overworld from GitHub').last().waitFor();
    await page.waitForTimeout(500);
    assert.equal(await button('Remove overworld').count(),0);
    assert.deepEqual(await page.evaluate(()=>new Promise((done,fail)=>{
      const open = indexedDB.open('iris-studio');
      open.onerror = fail;
      open.onsuccess = ()=>{
        const tx = open.result.transaction(['drafts','files','history']);
        const drafts = tx.objectStore('drafts').getAllKeys(), files = tx.objectStore('files').count(), history = tx.objectStore('history').count();
        tx.oncomplete = ()=>done([drafts.result.filter(key=>key!=='recent'),files.result,history.result]);
      };
    })),[[],0,0]);
    assert.deepEqual(errors,[]);
  } catch (error) {
    await page.screenshot({path:`build/lists-failed-${width}.png`});
    console.error(trace.slice(-6),errors);
    throw error;
  } finally {
    await browser.close();
  }
}
(async () => {
  for (const width of [1500,390]) await check(width);
  console.log('An official pack opens, updates, loses resources and is removed, at 1500 and 390 px.');
})().catch(error=>{console.error(error);process.exitCode=1;});
