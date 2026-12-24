// How tabs stand on the page.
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

module.exports = {inLine};
