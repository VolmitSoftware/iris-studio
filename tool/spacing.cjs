// Every box keeps the same gap around it and the same distance to its text.
const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const assert=require('node:assert/strict');

const home=pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href;
const gap=6, inner=12, top=38, bottom=26;

// Rounded areas of the panel color, and the lines that divide the window.
function measure() {
  const boxes=[], lines=[];
  for(const node of document.querySelectorAll('div')) {
    const style=getComputedStyle(node), at=node.getBoundingClientRect();
    if(style.backgroundColor==='rgba(0, 0, 0, 0)') continue;
    if(at.width===1 && at.height>300) lines.push({x:at.left,top:at.top,bottom:innerHeight-at.bottom});
    if(parseFloat(style.borderTopLeftRadius)<3 || at.width<150 || at.height<300) continue;
    const walk=document.createTreeWalker(node,NodeFilter.SHOW_TEXT), range=document.createRange();
    let text=Infinity;
    while(walk.nextNode()) {
      range.selectNodeContents(walk.currentNode);
      const word=range.getBoundingClientRect();
      if(word.width>0 && walk.currentNode.data.trim()) text=Math.min(text,word.left-at.left);
    }
    boxes.push({left:at.left,right:at.right,top:at.top,bottom:innerHeight-at.bottom,text,name:node.innerText.slice(0,20)});
  }
  return {boxes,lines,width:innerWidth};
}

async function check(page,name,count) {
  const {boxes,lines,width}=await page.evaluate(measure);
  assert.equal(boxes.length,count,name+' has '+boxes.map(box=>box.name).join(', '));
  for(const line of lines) assert.deepEqual([line.top,line.bottom],[top,bottom],name+' has a short divider');
  for(const box of boxes) {
    const near=x=>Math.round(x*10)/10, title=name+', '+box.name;
    const before=lines.map(line=>line.x+1).filter(x=>x<=box.left), after=lines.map(line=>line.x).filter(x=>x>=box.right);
    assert.deepEqual({top:near(box.top-top),bottom:near(box.bottom-bottom),left:near(box.left-Math.max(0,...before)),text:near(box.text)},
      {top:gap,bottom:gap,left:gap,text:inner},title);
    // Steps have no divider after them.
    if(name!=='Wizard' || box.right>width/2) assert.equal(near(Math.min(width,...after)-box.right),gap,title);
  }
}

async function main() {
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  try {
    for(const width of [1100,1440]) {
      const page=await browser.newPage({viewport:{width,height:900},offline:true});
      page.setDefaultTimeout(8000);
      const press=name=>page.getByRole('button',{name,exact:true}).first().click();
      await page.goto(home);
      await page.getByRole('button',{name:'Use Standard Overworld',exact:true}).waitFor();
      await check(page,'Welcome',2);
      await press('Browse blocks');
      await page.getByText('Block states',{exact:true}).waitFor();
      await check(page,'Blocks',1);
      await press('Back');
      await press('Blank');
      await press('Use Blank');
      await page.getByLabel('Dimension name',{exact:true}).waitFor();
      await check(page,'Wizard',2);
      await page.close();
    }
    console.log('Boxes keep one spacing.');
  } finally {
    await browser.close();
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
