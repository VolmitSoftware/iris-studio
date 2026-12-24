// Sketches must come out the same whatever happens to the browser's workers.
const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const assert=require('node:assert/strict');
const {picture,readPicture,until,changed}=require('./pixels.cjs');

const home=pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href;
const file='build/workers.zip';

// Runs before the page. Counts what the page holds and plays the bad browser.
function browser({refuse,late,crash,silent}) {
  const Native=window.Worker;
  const trace=window.trace=[], urls=window.urls=new Set();
  const make=URL.createObjectURL.bind(URL), drop=URL.revokeObjectURL.bind(URL);
  URL.createObjectURL=blob=>{const url=make(blob);urls.add(url);return url;};
  URL.revokeObjectURL=url=>{urls.delete(url);drop(url);};
  const canvases=[], create=Document.prototype.createElement;
  Document.prototype.createElement=function(name,...rest) {
    const node=create.call(this,name,...rest);
    if(name==='canvas') canvases.push(node);
    return node;
  };
  window.held=()=>({
    urls:urls.size,
    shown:canvases.filter(c=>c.isConnected).length,
    loose:canvases.reduce((n,c)=>c.isConnected ? n : n+c.width*c.height,0),
  });
  let started=0;
  const doomed=new Set();
  window.Worker=class extends Native {
    constructor(url) {
      if(refuse) throw new Error('Workers are blocked');
      const mute=silent && !started;
      super(late ? 'data:text/javascript,throw 1' : mute ? make(new Blob([
        'onmessage=e=>{if(e.data.op==="start")postMessage({op:"ready",id:0,meta:"{}",arrays:[]})}'])) : url);
      this.number=++started;
      this.addEventListener('message',e=>trace.push({from:this.number,op:e.data.op,id:e.data.id}));
    }
    postMessage(message,transfer) {
      trace.push({to:this.number,op:message.op,id:message.id});
      super.postMessage(message,transfer);
      if(message.op==='map') window.mapping?.();
      if(message.op==='map' && (doomed.has(this.number) || doomed.size<(crash||0))) {
        doomed.add(this.number);
        super.postMessage(null);
      }
    }
  };
}

async function main() {
  const chrome=await chromium.launch({executablePath:process.env.BROWSER});
  const verified=[];
  try {
    async function visit(options={},clock=false) {
      const context=await chrome.newContext({offline:true,viewport:{width:1360,height:906}});
      const page=await context.newPage();
      page.setDefaultTimeout(20000);
      page.errors=[];
      page.on('pageerror',e=>page.errors.push(e.message));
      if(clock) await page.clock.install();
      await page.addInitScript(browser,options);
      if(options.script) await page.route('**/worker.*.js*',route=>options.script==='missing' && route.abort());
      page.press=name=>page.getByRole('button',{name,exact:true}).last().click();
      page.trace=()=>page.evaluate(()=>window.trace);
      // Each archive has a worker of its own.
      page.starts=async()=>{
        const trace=await page.trace(), archives=trace.filter(e=>e.op==='unzip' || e.op==='zip').map(e=>e.to);
        return trace.filter(e=>e.op==='start' && !archives.includes(e.to)).length;
      };
      page.map=name=>picture(page,name+' map field').first();
      await page.goto(home);
      await page.getByRole('button',{name:'Open ZIP',exact:true}).first().waitFor();
      return page;
    }
    async function open(options,clock) {
      const page=await visit(options,clock);
      const picker=page.waitForEvent('filechooser');
      await page.press('Open ZIP');
      await (await picker).setFiles(file);
      await page.map('Biomes').waitFor();
      return page;
    }
    async function close(page,name) {
      assert.deepEqual(page.errors,[]);
      await page.context().close();
      verified.push(name);
    }

    let page=await visit();
    await page.waitForTimeout(400);
    assert.equal(page.workers().length,0,'The welcome screen started a worker');
    await page.press('Rolling hills');
    await page.press('Create dimension');
    await page.getByLabel('Dimension name',{exact:true}).first().fill('Worker check');
    await page.press('Foundation');
    await page.press('Rolling hills');
    await page.press('Review');
    await page.press('Create project');
    await page.press('Rivers');
    await page.map('Rivers').waitFor();
    const drawn=await page.trace();
    assert(drawn.some(e=>e.from===1 && e.op==='done'),'The worker drew nothing');
    // At one block per pixel a map is put together from regions. Wider maps are drawn in one go.
    for(const at of [-768,768]) {
      const shades=[];
      for(const scale of [1,1.02]) {
        const old=await readPicture(page.map('Rivers'));
        await page.press('Position');
        for(const [name,value] of [['Block X',at],['Block Z',at],['Blocks per pixel',scale]]) await page.getByLabel(name,{exact:true}).last().fill(String(value));
        await page.press('Go to position');
        await until(page.map('Rivers'),now=>now.pixels!==old.pixels,'The map stayed where it was');
        await page.waitForTimeout(1500);
        shades.push(await page.map('Rivers').evaluate(node=>{
          const small=document.createElement('canvas');
          small.width=small.height=24;
          const pen=small.getContext('2d');
          pen.imageSmoothingQuality='high';
          pen.drawImage(node,0,0,24,24);
          return [...pen.getImageData(0,0,24,24).data];
        }));
      }
      const apart=shades[0].reduce((sum,shade,i)=>sum+Math.abs(shade-shades[1][i]),0)/shades[0].length;
      console.log('Rivers at',at,'differ by',apart.toFixed(1));
      assert(apart<4,`Rivers at ${at} shows other land at one block per pixel`);
    }
    await page.press('Export dimension');
    const download=page.waitForEvent('download');
    await page.press('Save ZIP');
    await (await download).saveAs(file);
    await close(page,'welcome');

    page=await visit();
    const picker=page.waitForEvent('filechooser');
    await page.press('Open ZIP');
    const choice=await picker;
    await page.waitForFunction(()=>window.trace.some(e=>e.op==='ready'));
    assert((await page.trace()).every(e=>e.op!=='map'));
    await choice.setFiles(file);
    await page.map('Biomes').waitFor();
    assert.equal(await page.starts(),1);
    assert.equal(await page.map('Biomes').evaluate(n=>n.localName),'canvas');
    await page.getByRole('img',{name:'Biomes map field',exact:true}).first().waitFor();
    await page.press('Rivers');
    await page.map('Rivers').waitFor();
    const rivers=await readPicture(page.map('Rivers'));
    await page.press('Height');
    await page.map('Height').waitFor();
    const height=await readPicture(page.map('Height'));
    await close(page,'ready before the first map');
    const same=async (page,name,old)=>{
      await page.press(name);
      await until(page.map(name),now=>now.pixels===old.pixels,name+' differs from the worker map');
    };

    for(const [name,options] of [
      ['refused',{refuse:true}],
      ['refused after a moment',{late:true}],
      ['no script',{script:'missing'}],
      ['stalled script',{script:'stalled'}],
    ]) {
      page=await visit(options,options.script==='stalled');
      const picker=page.waitForEvent('filechooser');
      await page.press('Open ZIP');
      await (await picker).setFiles(file);
      if(options.script==='stalled') {
        await page.waitForTimeout(400);
        assert.equal(await page.map('Biomes').count(),0);
        for(let i=0;i<2;i++) {
          await page.clock.runFor(21000);
          await page.waitForTimeout(50);
        }
      }
      await page.map('Biomes').waitFor();
      await same(page,'Rivers',rivers);
      await same(page,'Height',height);
      assert(!(await page.trace()).some(e=>e.op==='done'));
      await close(page,name);
    }

    page=await open({crash:1});
    await same(page,'Rivers',rivers);
    await same(page,'Height',height);
    assert.equal(await page.starts(),2);
    await close(page,'crash');

    page=await visit({crash:2});
    const chooser=page.waitForEvent('filechooser');
    await page.press('Open ZIP');
    await (await chooser).setFiles(file);
    await page.getByText('The sketch stopped. Change a setting or reload the page.').first().waitFor();
    await same(page,'Rivers',rivers);
    await close(page,'repeated crash');

    page=await visit({silent:true},true);
    const files=page.waitForEvent('filechooser');
    await page.press('Open ZIP');
    await (await files).setFiles(file);
    await page.waitForFunction(()=>window.trace.some(e=>e.op==='map'));
    assert.equal(await page.map('Biomes').count(),0);
    for(let i=0;i<9;i++) {
      await page.clock.runFor(5000);
      await page.waitForTimeout(50);
    }
    await page.map('Biomes').waitFor();
    await same(page,'Rivers',rivers);
    await close(page,'silent');

    page=await open({},true);
    await same(page,'Rivers',rivers);
    assert.equal(page.workers().length,1);
    await page.clock.runFor(125000);
    await page.waitForTimeout(100);
    assert.equal(page.workers().length,0,'The worker outlived two idle minutes');
    await same(page,'Height',height);
    assert.equal(page.workers().length,1);
    await close(page,'idle');

    page=await open();
    const session=await page.context().newCDPSession(page);
    await page.press('Rivers');
    await session.send('Page.setWebLifecycleState',{state:'frozen'});
    await new Promise(done=>setTimeout(done,2500));
    await session.send('Page.setWebLifecycleState',{state:'active'});
    await until(page.map('Rivers'),now=>now.pixels===rivers.pixels,'The map was lost while the tab slept');
    await close(page,'background tab');

    page=await open();
    const refused=await open({refuse:true});
    for(const p of [page,refused]) {
      await p.press('Noise');
      await p.press('Dunes');
    }
    await refused.press('Rivers');
    const dunes=await until(refused.map('Rivers'),now=>now.pixels!==rivers.pixels,'Dunes changed nothing');
    await close(refused,'edited on the page');
    const from=(await page.trace()).length;
    // The page presses Undo itself, before the map can be finished.
    await page.getByRole('button',{name:'Undo',exact:true}).last().evaluate(undo=>{
      window.mapping=()=>{
        window.mapping=null;
        setTimeout(()=>undo.click());
      };
    });
    await page.press('Rivers');
    await until(page.map('Rivers'),now=>now.pixels===rivers.pixels,'Undo kept the replaced pack');
    const jobs=(await page.trace()).slice(from);
    const first=jobs.find(e=>e.op==='map');
    assert(jobs.some(e=>e.op==='cancel' && e.id===first.id),'The replaced map ran to its end');
    await page.press('Redo');
    await until(page.map('Rivers'),now=>now.pixels===dunes.pixels,'Redo differs from the page map');
    await close(page,'replaced pack');

    page=await open();
    await page.press('Height');
    await page.map('Height').waitFor();
    const held=()=>page.evaluate(()=>window.held());
    const surface=page.getByRole('img',{name:'Height map',exact:true}).first();
    const before=await held();
    assert.equal(before.loose,0);
    for(let i=0;i<12;i++) {
      const old=await readPicture(page.map('Height'));
      await surface.focus();
      await page.keyboard.press(i%2 ? 'Shift+ArrowRight' : 'Shift+ArrowDown');
      await changed(page.map('Height'),old);
    }
    assert.deepEqual(await held(),before,'Maps left something behind');
    await page.press('3D world');
    await page.getByRole('img',{name:/^Iris region/}).first().waitFor();
    await page.press('Noise');
    await page.map('Height').waitFor({state:'detached'});
    await picture(page,'Noise samples field').first().waitFor();
    const noise=await held();
    assert.equal(noise.loose,0,'A closed view kept its canvases');
    await page.press('Pack references');
    await picture(page,'Noise samples field').first().waitFor({state:'detached'});
    assert.equal((await held()).loose,0,'The noise view kept its canvas');
    await close(page,'steady page');
    console.log('Verified sketches: '+verified.join(', ')+'.');
  } finally {
    await chrome.close();
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
