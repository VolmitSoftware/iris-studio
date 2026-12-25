// Open every JSON file of a pack folder in the JSON server that VSCode and Zed share, over stdin and stdout.
// node tool/editors.cjs <jsonServerMain.js> <pack folder with the project files of Studio>
const {spawn}=require('node:child_process');
const {readdirSync,readFileSync,writeFileSync}=require('node:fs');
const {availableParallelism}=require('node:os');
const {join,relative,resolve}=require('node:path');
const {pathToFileURL}=require('node:url');
const assert=require('node:assert/strict');

const [program,folder]=process.argv.slice(2).map(path=>resolve(path));
const uri=path=>pathToFileURL(join(folder,path)).href;
const read=path=>readFileSync(join(folder,path),'utf8');

/** The JSON server with one open project. */
class Server {
  constructor() {
    this.waiting=new Map(), this.next=1, this.rest=Buffer.alloc(0);
    this.process=spawn(process.execPath,[program,'--stdio'],{stdio:['pipe','pipe','inherit']});
    this.process.stdout.on('data',data=>this.receive(data));
  }
  receive(data) {
    this.rest=Buffer.concat([this.rest,data]);
    for(;;) {
      const head=this.rest.indexOf('\r\n\r\n');
      if(head<0) return;
      const length=+/Content-Length: (\d+)/.exec(this.rest.subarray(0,head).toString())[1];
      if(this.rest.length<head+4+length) return;
      const message=JSON.parse(this.rest.subarray(head+4,head+4+length));
      this.rest=this.rest.subarray(head+4+length);
      if(message.method && message.id!==undefined) this.write({id:message.id,result:null});
      else if(this.waiting.has(message.id)) {
        const {done,fail}=this.waiting.get(message.id);
        this.waiting.delete(message.id);
        message.error ? fail(new Error(message.error.message)) : done(message.result);
      }
    }
  }
  write(message) {
    const text=Buffer.from(JSON.stringify({jsonrpc:'2.0',...message}));
    this.process.stdin.write(`Content-Length: ${text.length}\r\n\r\n`);
    this.process.stdin.write(text);
  }
  tell(method,params) { this.write({method,params}); }
  ask(method,params) {
    const id=this.next++;
    return new Promise((done,fail)=>{
      this.waiting.set(id,{done,fail});
      this.write({id,method,params});
    });
  }
  async start(json) {
    await this.ask('initialize',{processId:process.pid,rootUri:pathToFileURL(folder).href,
      workspaceFolders:[{uri:pathToFileURL(folder).href,name:'pack'}],
      initializationOptions:{handledSchemaProtocols:['file']},
      capabilities:{textDocument:{diagnostic:{},completion:{completionItem:{snippetSupport:true}}}}});
    this.tell('initialized',{});
    this.configure(json);
  }
  // Both editors make the address of a schema absolute before the server gets it.
  configure(json,more={}) {
    this.tell('workspace/didChangeConfiguration',{settings:{...more,json:{validate:{enable:true},...json,
      schemas:json.schemas.map(({url,...rule})=>({...rule,url:new URL(url,uri('')+'/').href}))}}});
  }
  open(path,text=read(path)) {
    this.tell('textDocument/didOpen',{textDocument:{uri:uri(path),languageId:'json',version:1,text}});
  }
  close(path) { this.tell('textDocument/didClose',{textDocument:{uri:uri(path)}}); }
  async problems(path,text) {
    this.open(path,text);
    const {items}=await this.ask('textDocument/diagnostic',{textDocument:{uri:uri(path)}});
    this.close(path);
    return items;
  }
  /** What is offered where [text] has a bar. */
  async offers(path,text) {
    const at=text.indexOf('|'), before=text.slice(0,at).split('\n');
    this.open(path,text.replace('|',''));
    const found=await this.ask('textDocument/completion',{textDocument:{uri:uri(path)},
      position:{line:before.length-1,character:before.at(-1).length}});
    this.close(path);
    return (found?.items ?? found ?? []).map(item=>item.label);
  }
  stop() { this.process.kill(); }
}

(async()=>{
  const files=readdirSync(folder,{recursive:true,withFileTypes:true}).filter(item=>item.isFile() && item.name.endsWith('.json'))
    .map(item=>relative(folder,join(item.parentPath,item.name)).replaceAll('\\','/')).filter(path=>!path.startsWith('.')).sort();
  const workspace=readdirSync(folder).find(name=>name.endsWith('.code-workspace'));
  const code=JSON.parse(read(workspace)).settings, zed=JSON.parse(read('.zed/settings.json')).lsp['json-language-server'].settings;
  assert.deepEqual(zed.json.schemas,code['json.schemas']);

  const counts=new Map();
  let wrong=0, next=0;
  const begin=Date.now();
  await Promise.all(Array.from({length:Math.min(6,availableParallelism())},async()=>{
    const server=new Server();
    await server.start({schemas:code['json.schemas']});
    while(next<files.length) {
      const path=files[next++], found=await server.problems(path);
      if(found.length) wrong++;
      for(const {message,range} of found) {
        const kind=message.replace(/"[^"]*"/g,'"…"');
        if(!counts.has(kind)) counts.set(kind,[]);
        counts.get(kind).push(`${path}:${range.start.line+1} ${message}`);
      }
    }
    server.stop();
  }));
  console.log(`${files.length} files, ${wrong} with problems, ${((Date.now()-begin)/1000).toFixed(1)} s`);
  for(const [kind,places] of [...counts].sort((a,b)=>b[1].length-a[1].length)) {
    console.log(`${places.length} x ${kind}\n    ${places.slice(0,4).join('\n    ')}`);
  }
})().catch(error=>{ console.error(error); process.exit(1); });
