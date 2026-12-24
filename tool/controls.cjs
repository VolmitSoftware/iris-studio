const assert = require('node:assert/strict');

// One line with room between the names, and all in view on a desktop.
async function inLine(page,names) {
  const tabs = await Promise.all(names.map(name =>
    page.getByRole('button',{name,exact:true}).last().evaluate(button => {
      const box = button.getBoundingClientRect();
      let line = button;
      while (getComputedStyle(line).overflowX !== 'auto') line = line.parentElement;
      const view = line.getBoundingClientRect();
      return {top:Math.round(box.top),left:box.left,right:box.right,
        cut:button.scrollWidth>button.clientWidth+1,shown:box.left>=view.left-1 && box.right<=view.right+1};
    })));
  const width = page.viewportSize().width;
  assert.equal(new Set(tabs.map(tab=>tab.top)).size,1,`${names} at ${JSON.stringify(tabs)}`);
  for (const [index,tab] of tabs.entries()) {
    assert(!tab.cut,`${names[index]} is cut at ${width} px`);
    if (index) assert(tab.left>=tabs[index-1].right-1,`${names[index]} overlaps at ${width} px`);
    if (width>=1360) assert(tab.shown,`${names[index]} is out of view at ${width} px`);
  }
}

// The pointer waits on the button and stays there, as a hand does.
async function press(page,name) {
  const {x,y,width,height} = await page.getByRole('button',{name,exact:true}).last().boundingBox();
  await page.mouse.move(x+width/2,y+height/2,{steps:5});
  await page.waitForTimeout(500);
  await page.mouse.down();
  await page.mouse.up();
}

async function quiet(page) {
  await page.waitForTimeout(700);
  assert.equal(await page.getByRole('tooltip').count(),0,'A tooltip stayed open');
}

// Where the middle of a picture has the most colors, as a place on the page.
const busiest = canvas => canvas.evaluate(node => {
  const {x,y,width,height} = node.getBoundingClientRect(), side = 32;
  const fit = Math.min(width/node.width,height/node.height);
  const pen = node.getContext('2d');
  let most = 0, place;
  for (let top = node.height>>2; top+side<node.height*.75; top += side) {
    for (let left = node.width>>2; left+side<node.width*.75; left += side) {
      const colors = new Set(new Uint32Array(pen.getImageData(left,top,side,side).data.buffer)).size;
      if (colors<=most) continue;
      most = colors;
      place = {x:x+width/2+(left+side/2-node.width/2)*fit,y:y+height/2+(top+side/2-node.height/2)*fit};
    }
  }
  return place;
});

module.exports = {busiest,inLine,press,quiet};
