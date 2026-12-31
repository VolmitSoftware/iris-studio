// Exercise the draft storage and the archives: stops, two windows, a full disk, no storage and no workers.
const {chromium}=require('playwright');
const {execFileSync}=require('node:child_process');
const {pathToFileURL}=require('node:url');
const {resolve,join,extname}=require('node:path');
const fs=require('node:fs');
const os=require('node:os');
const assert=require('node:assert/strict');
const {openPlace}=require('./tree.cjs');

const root=resolve(process.env.IRIS_WEB_ROOT||'build/hosting');
const temp=fs.mkdtempSync(join(os.tmpdir(),'iris-drafts-'));
const python=code=>execFileSync('python3',['-c',code],{cwd:temp,encoding:'utf8'});

const stops=()=>{
  window.inflated=0;
  const Real=window.DecompressionStream;
  window.DecompressionStream=class extends Real{constructor(format){super(format);window.inflated++;}};
  window.stopAt=0;
  for(const name of ['put','delete']){
    const real=IDBObjectStore.prototype[name];
    IDBObjectStore.prototype[name]=function(...args){
      if(window.stopAt>0&&--window.stopAt===0){this.transaction.abort();throw new DOMException('Stopped','AbortError');}
      return real.apply(this,args);
    };
  }
};

// The page of a real site, but every byte comes from the disk.
const site='http://iris.test/';
const serve=context=>context.route(site+'**',route=>{
  const path=join(root,new URL(route.request().url()).pathname.slice(1)||'index.html');
  if(!fs.existsSync(path))return route.fulfill({status:404});
  const type={'.html':'text/html','.js':'text/javascript','.css':'text/css'}[extname(path)];
  return route.fulfill({body:fs.readFileSync(path),contentType:type});
});

const session=page=>{
  page.setDefaultTimeout(12000);
  const button=name=>page.getByRole('button',{name,exact:true}).last();
  const click=name=>button(name).click();
  const name=page.locator('input[name="name"]').first();
  const it={
    page,click,button,name,
    saved:()=>page.getByText('Draft saved',{exact:true}).first().waitFor(),
    ready:()=>button('Toggle sidebar').waitFor(),
    import:async file=>{
      const [chooser]=await Promise.all([page.waitForEvent('filechooser'),click('Open ZIP')]);
      await chooser.setFiles(join(temp,file));
    },
    rename:async value=>{await name.fill(value);await name.press('Enter');},
    dimension:async()=>{await it.ready();await page.keyboard.press('Control+e');await name.waitFor();},
    rows:page.getByText(/^valley( \(\d+\))?$/),
    open:async(index=0)=>{await it.rows.nth(index).click();await it.dimension();},
    export:async()=>{
      await openPlace(page,'Export');
      const [download]=await Promise.all([page.waitForEvent('download'),click('Save ZIP')]);
      return download.path();
    },
  };
  return it;
};

async function main(){
  python(`
import zipfile,io,random
r=random.Random(4)
def write(name,extra=0,method=zipfile.ZIP_DEFLATED,out=None):
    with zipfile.ZipFile(out or name,'w',method) as z:
        z.writestr('valley/dimensions/valley.json','{"name":"Valley","regions":["valley"]}')
        z.writestr('valley/regions/valley.json','{"name":"Valley","landBiomes":["meadow"]}')
        z.writestr('valley/biomes/meadow.json','{"name":"Meadow","layers":[{"palette":[{"block":"minecraft:grass_block"}]}]}')
        for i in range(extra): z.writestr(f'valley/objects/{i}.iob',r.randbytes(3000))
write('small.zip'); write('large.zip',1500); write('stored.zip',3,zipfile.ZIP_STORED)
class Pipe(io.RawIOBase):
    def __init__(self): self.data=bytearray()
    def writable(self): return True
    def write(self,b): self.data+=bytes(b); return len(b)
p=Pipe(); write(None,3,out=p); open('piped.zip','wb').write(p.data)
b=bytearray(open('small.zip','rb').read())
i=b.rfind(b'PK\\x01\\x02'); b[i+16]^=1; open('crc.zip','wb').write(b)
open('text.zip','w').write('not an archive')
`);
  execFileSync('dart',['compile','js','-O1','--no-source-maps','test/drafts_page.dart','-o',join(temp,'page.js')],{cwd:resolve('web'),stdio:'inherit'});
  const data=join(root,'static/data'), worker=fs.readdirSync(data).find(name=>/^worker\..*\.js$/.test(name));
  fs.writeFileSync(join(temp,'page.html'),`<!doctype html><meta charset="utf-8"><script src="${pathToFileURL(join(data,worker))}"></script><script>irisScript=async()=>{}</script><script src="page.js"></script>`);

  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const errors=[];
  const open=async(context,url)=>{
    const page=await context.newPage();
    page.on('pageerror',e=>errors.push(e.message));
    await page.goto(url);
    return page;
  };
  const home=pathToFileURL(join(root,'index.html')).href;
  try{
    // The storage and the archive reader on their own.
    let context;
    for(let i=0,count=1;i<count;i++){
      context=await browser.newContext({offline:true});
      await context.addInitScript(stops);
      const page=await context.newPage();
      await page.goto(pathToFileURL(join(temp,'page.html')).href);
      const names=await page.evaluate(()=>window.irisChecks);
      count=names.length;
      assert.equal(await page.evaluate(name=>window.irisCheck(name),names[i]),'');
      await context.close();
      console.log('  '+names[i]);
    }

    // Archives through the interface, with workers and without them.
    for(const [mode,script] of [
      ['worker',()=>{
        const real=window.Worker;
        window.workers=0;
        window.Worker=function(...args){window.workers++;return new real(...args);};
      }],
      ['no workers',()=>{window.Worker=class{constructor(){throw new Error('refused');}};}],
      ['a failing worker',()=>{Object.defineProperty(window,'irisWorker',{get:()=>function(){throw new Error('stopped');},set(){}});}],
    ]){
      context=await browser.newContext({offline:true});
      await context.addInitScript(script);
      const it=session(await open(context,home));
      for(const [file,message] of [
        ['crc.zip','zip: CRC32 of biome Meadow does not match'],
        ['text.zip','zip: end of central directory not found'],
      ]){
        await it.import(file);
        await it.page.getByText(message).first().waitFor();
      }
      for(const file of mode==='worker'?['stored.zip','piped.zip']:['piped.zip']){
        await it.page.goto(home);
        await it.import(file);
        await it.dimension();
        assert.equal(await it.name.inputValue(),'Valley');
      }
      if(mode==='worker')assert(await it.page.evaluate(()=>window.workers)>0);
      const out=await it.export();
      fs.copyFileSync(out,join(temp,'out.iris'));
      const names=python(`
import zipfile
z=zipfile.ZipFile('out.iris'); assert z.testzip() is None
p=zipfile.ZipFile('piped.zip')
assert z.namelist() and all(z.read(n)==p.read(n) for n in p.namelist() if n.endswith('.iob')), 'contents'
print(len(z.namelist()))`);
      assert.equal(+names,6);
      await context.close();
      console.log('  archives with '+mode);
    }

    // Two windows on one draft.
    context=await browser.newContext({offline:true});
    const a=session(await open(context,home));
    await a.import('small.zip');
    await a.dimension();
    await a.saved();
    const b=session(await open(context,home));
    await b.open();
    await a.rename('First');
    await a.saved();
    await b.rename('Second');
    await b.page.getByText(/Another window changed this draft/).first().waitFor();
    await b.rename('Third');
    await b.saved();
    await a.rename('Fourth');
    await a.saved();
    await a.page.reload();
    await a.rows.nth(1).waitFor();
    const found=[];
    for(const index of [0,1]){
      await a.page.reload();
      await a.open(index);
      found.push(await a.name.inputValue());
    }
    assert.deepEqual(found.sort(),['Fourth','Third']);
    await context.close();
    console.log('  two windows');

    // A browser that is killed in the middle of an import, of a save and right after a save.
    const profile=join(temp,'profile');
    const start=async()=>{
      const context=await chromium.launchPersistentContext(profile,{executablePath:process.env.BROWSER,offline:true});
      const page=context.pages()[0]??await context.newPage();
      const killed=new Promise(done=>{
        const kill=()=>{execFileSync('pkill',['-9','-f',profile]);context.close().catch(()=>{});done();};
        page.exposeFunction('dieNow',kill);
      });
      await page.addInitScript(()=>{
        window.dieAt=0;
        const real=IDBObjectStore.prototype.put;
        IDBObjectStore.prototype.put=function(...args){
          const request=real.apply(this,args);
          if(window.dieAt>0&&--window.dieAt===0){
            window.dieNow();
            for(const end=performance.now()+20000;performance.now()<end;);
          }
          return request;
        };
      });
      const it=session(page);
      await page.goto(home);
      return {...it,killed,context};
    };
    const stored=page=>page.evaluate(()=>new Promise((done,fail)=>{
      const open=indexedDB.open('iris-studio');
      open.onerror=fail;
      open.onsuccess=()=>{
        const tx=open.result.transaction(['drafts','files','history']);
        const list=tx.objectStore('drafts').get('recent');
        const files=tx.objectStore('files').count(),history=tx.objectStore('history').count();
        tx.oncomplete=()=>done({drafts:Object.keys(JSON.parse(list.result||'{}')).length,files:files.result,history:history.result});
      };
    }));
    let before={drafts:0,files:0,history:0},value='Valley';
    for(const [at,edit] of [[3],[4],[0],[1,'Lost'],[3,'Lost'],[0,'Kept']]){
      const it=await start();
      if(edit)await it.open();
      await it.page.evaluate(at=>{window.dieAt=at;},at);
      const work=edit?it.rename(edit):it.import('large.zip');
      if(at)work.catch(()=>{});
      else{await work;if(!edit)await it.ready();await it.saved();await it.page.evaluate(()=>window.dieNow()).catch(()=>{});}
      await it.killed;
      const next=await start();
      await next.button('Open ZIP').waitFor();
      const now=await stored(next.page);
      if(at)assert.deepEqual(now,before,`after a kill at write ${at}`);
      else{assert.equal(now.drafts,1);if(edit)value=edit;}
      before=now;
      if(now.drafts){
        await next.open();
        assert.equal(await next.name.inputValue(),value);
      }
      await next.context.close();
    }
    console.log('  a browser killed during a write');

    // No room for the second draft.
    context=await browser.newContext();
    await serve(context);
    const full=session(await open(context,'about:blank'));
    const cdp=await context.newCDPSession(full.page);
    const quota=size=>cdp.send('Storage.overrideQuotaForOrigin',{origin:site.slice(0,-1),quotaSize:size});
    await quota(2000000);
    await full.page.goto(site);
    await full.import('small.zip');
    await full.ready();
    await full.saved();
    await full.page.reload();
    await full.import('large.zip');
    await full.ready();
    await full.click('Unsaved');
    await full.page.getByText(/There is no room for this draft/).first().waitFor();
    assert.equal(await full.button('Save recovery ZIP').count(),1);
    await quota();
    await full.click('Retry save');
    await full.saved();
    await full.page.reload();
    await full.rows.nth(1).waitFor();
    for(const index of [0,1]){
      await full.page.reload();
      await full.open(index);
      assert.equal(await full.name.inputValue(),'Valley');
    }
    await context.close();
    console.log('  no room');

    // A browser that refuses the storage.
    for(const script of [
      ()=>{IDBFactory.prototype.open=()=>{throw new DOMException('Denied','SecurityError');};},
      ()=>{Object.defineProperty(window,'indexedDB',{get:()=>null});},
    ]){
      context=await browser.newContext({offline:true});
      await context.addInitScript(script);
      const denied=session(await open(context,home));
      await denied.page.getByText('Could not read the local draft list.').first().waitFor();
      await denied.import('small.zip');
      await denied.dimension();
      await denied.click('Unsaved');
      await denied.page.getByText(/^The browser refused to open the draft storage\.$/).first().waitFor();
      const [download]=await Promise.all([denied.page.waitForEvent('download'),denied.click('Save recovery ZIP')]);
      const recovered=await download.path();
      assert.match(execFileSync('unzip',['-Z1',recovered],{encoding:'utf8'}),/valley\/dimensions\/valley\.json/);
      await context.close();
    }
    console.log('  no storage');
    assert.deepEqual(errors,[]);
    console.log('Verified draft storage, archives, two windows, stops, a full disk and denied storage.');
  }catch(e){
    for(const context of browser.contexts())for(const page of context.pages())
      console.error(errors,(await page.locator('body').innerText()).slice(-900));
    throw e;
  }finally{
    await browser.close();
    fs.rmSync(temp,{recursive:true,force:true});
  }
}
main().catch(e=>{console.error(e);process.exitCode=1;});
