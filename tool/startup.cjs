// What a first visit downloads and waits for. The site is served from disk.
const {chromium}=require('playwright');
const {existsSync,readFileSync}=require('node:fs');
const {extname,join,resolve}=require('node:path');
const zlib=require('node:zlib');
const assert=require('node:assert/strict');

const site=resolve(process.env.IRIS_WEB_ROOT || 'build/hosting');
const home='https://studio.test/';
const types={'.html':'text/html','.js':'text/javascript','.webp':'image/webp','.woff2':'font/woff2'};
// Bytes as Hosting sends them. The program shrinks once the editor is a script of its own.
const programLimit=1_050_000, otherLimit=205_000;
// A sixth of the speed of the computer that takes 'reference' ms for the loop below.
const slowdown=6, reference=31, taskLimit=500;

const sent=file=>/\.(webp|woff2)$/.test(file) ? readFileSync(file).length
  : zlib.brotliCompressSync(readFileSync(file),{params:{[zlib.constants.BROTLI_PARAM_QUALITY]:5}}).length;

// A new visitor. Requests to other hosts stay open until the page closes.
async function visit(browser,missing=()=>false) {
  const context=await browser.newContext({viewport:{width:1366,height:768}});
  const page=await context.newPage();
  page.setDefaultTimeout(20_000);
  const files=[],outside=[],errors=[];
  page.on('pageerror',e=>errors.push(e.stack || e.message));
  await context.route('**/*',route=>{
    const url=new URL(route.request().url());
    if(url.origin+'/'!==home) return void outside.push(route.request());
    const file=join(site,url.pathname==='/' ? 'index.html' : url.pathname);
    files.push(file.slice(site.length+1));
    if(missing(file) || !existsSync(file)) return route.fulfill({status:404,body:''});
    return route.fulfill({contentType:types[extname(file)],body:readFileSync(file)});
  });
  await page.addInitScript(()=>{
    window.tasks=[];
    new PerformanceObserver(list=>{
      for(const task of list.getEntries()) tasks.push(Math.round(task.duration));
    }).observe({type:'longtask',buffered:true});
    window.dropped=[];
    new MutationObserver(list=>{
      for(const {removedNodes} of list) for(const node of removedNodes) {
        if(node.nodeType===1) dropped.push(...[node,...node.querySelectorAll('button')].filter(e=>e.matches('button')));
      }
    }).observe(document,{childList:true,subtree:true});
    window.fetched=[];
    const send=window.fetch;
    window.fetch=(url,options)=>{
      fetched.push([String(url),new Headers(options?.headers).get('range'),options?.cache]);
      return send(url,options);
    };
  });
  const button=name=>page.getByRole('button',{name,exact:true}).last();
  return {page,files,outside,errors,button,welcome:async()=>{
    await button('Create dimension').waitFor();
    await button('Use Standard Overworld').waitFor();
  }};
}

// Slow this computer down to the speed the limits were set for.
async function throttle({page}) {
  const loop=await page.evaluate(()=>{
    let best=Infinity;
    for(let run=0;run<7;run++) {
      const start=performance.now();
      let value=1;
      for(let i=0;i<2e7;i++) value=Math.imul(value^(value>>>13),1597334677);
      best=Math.min(best,performance.now()-start+(value===0 ? 1 : 0));
    }
    return best;
  });
  const rate=Math.max(1,Math.min(slowdown,slowdown*reference/loop));
  const session=await page.context().newCDPSession(page);
  await session.send('Emulation.setCPUThrottlingRate',{rate});
  return `${rate.toFixed(1)}x (loop ${loop.toFixed(1)} ms)`;
}

// The editor's data follows on its own once the screen is idle.
async function settle({page,files}) {
  await page.waitForFunction(()=>performance.now()>1000);
  for(let known=-1;known!==files.length;) {
    known=files.length;
    await page.waitForTimeout(1500);
  }
}

// Other programs on this computer only ever make a task longer, so one good visit counts.
async function slowVisit(browser) {
  let best=Infinity;
  for(let run=0;run<3 && best>taskLimit;run++) {
    const visitor=await visit(browser);
    try {
      const rate=await throttle(visitor);
      await visitor.page.goto(home,{waitUntil:'commit'});
      await visitor.welcome();
      await settle(visitor);
      const tasks=await visitor.page.evaluate(()=>window.tasks);
      console.log(`Long tasks at ${rate}: ${tasks.join(', ')} ms`);
      best=Math.min(best,Math.max(0,...tasks));
    } finally {
      await visitor.page.context().close();
    }
  }
  assert(best<=taskLimit,`A task takes ${best} ms`);
}

async function firstVisit(browser) {
  const visitor=await visit(browser);
  const {page,files,outside,errors,button}=visitor;
  try {
    await page.goto(home,{waitUntil:'commit'});
    await visitor.welcome();
    const before=[...files];
    assert.deepEqual(outside.map(r=>r.url()),[],'The welcome screen asks another host');
    const program=before.filter(f=>f.endsWith('main.js')), other=before.filter(f=>!f.endsWith('main.js'));
    const size=list=>list.reduce((sum,file)=>sum+sent(join(site,file)),0);
    console.log(`Before the welcome screen: program ${size(program)} bytes, ${other.length} other files ${size(other)} bytes`);
    assert(size(program)<=programLimit,`The program has ${size(program)} bytes`);
    assert(size(other)<=otherLimit,`${other.join(', ')} have ${size(other)} bytes`);
    await settle(visitor);
    assert.equal(new Set(files).size,files.length,`Fetched twice: ${files.join(', ')}`);
    const dropped=await page.evaluate(()=>window.dropped.filter(e=>!e.isConnected).map(e=>e.ariaLabel || e.textContent));
    assert.deepEqual(dropped,[],'The first screen is built more than once');
    assert(!files.some(f=>f.includes('regions/')),'A region is fetched before anyone asks for it');

    // Minecraft's images never arrive in this visit.
    const picture=page.locator('[role=img][aria-label^="Iris region"]').first();
    const box=await picture.boundingBox();
    await page.mouse.click(box.x+box.width/2+.4,box.y+box.height/2+.3);
    await page.waitForFunction(()=>document.querySelector('canvas')?.width>300);
    assert.equal(files.filter(f=>f.includes('regions/')).length,1);
    await page.waitForFunction(()=>document.activeElement.ariaLabel?.startsWith('Iris region') &&
      document.activeElement.querySelector('canvas'));
    const media=(await page.evaluate(()=>window.fetched)).filter(([url])=>url.includes('mojang'));
    assert(media.length>0 && media.length===outside.length);
    for(const [url,range,cache] of media) {
      assert.match(range,/^bytes=\d+-\d+$/,url);
      assert.equal(cache,'no-store','Chromium downloads the whole client for this range');
    }
    await button('Use Standard Overworld').click();
    await page.getByLabel('Dimension name',{exact:true}).last().waitFor();
    assert.deepEqual(errors,[]);
  } finally {
    await page.context().close();
  }
}

// A release replaced the files that an open page still wants.
async function oldPage(browser) {
  const visitor=await visit(browser,file=>/static\/iris\/|regions|landscapes|data\/media/.test(file));
  const {page,button}=visitor;
  const problem=page.getByText('Studio could not load some of its files.',{exact:true}).last();
  try {
    await page.goto(home);
    await visitor.welcome();
    await button('Browse blocks').click();
    await problem.waitFor();
    await button('Dismiss').click();
    await page.locator('[role=img][aria-label^="Iris region"]').first().press('Enter');
    await problem.waitFor();
    await button('Textures offline').click();
    await button('Retry').waitFor();
    assert.equal(await page.getByText(/could not reach Mojang/).count(),0);
    await button('Close').click();
    await button('Terrain').click();
    await problem.waitFor();
    const again=page.waitForEvent('load');
    await button('Reload').click();
    await again;
    await visitor.welcome();
    assert.deepEqual(visitor.errors,[]);
  } finally {
    await page.context().close();
  }
}

async function main() {
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  try {
    await firstVisit(browser);
    await slowVisit(browser);
    await oldPage(browser);
    console.log('Verified the first visit, a silent Minecraft host and files that are gone.');
  } finally {
    await browser.close();
  }
}
main().catch(e=>{console.error(e);process.exitCode=1;});
