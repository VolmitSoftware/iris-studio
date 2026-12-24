const assert=require('node:assert/strict');

/** Waits until the row of a setting is marked and on the screen, with the filter empty. */
module.exports=async function marked(page,key) {
  await page.locator('input[name="Find a setting"]').last().waitFor();
  await page.waitForFunction(key=>{
    const color=row=>{
      for(let box=row;box;box=box.firstElementChild) {
        const fill=getComputedStyle(box).backgroundColor;
        if(fill!=='rgba(0, 0, 0, 0)') return fill;
      }
    };
    return [...document.querySelectorAll('[role=list]')].some(list=>{
      const rows=[...list.querySelectorAll('[role=listitem]')]
        .sort((a,b)=>a.getAttribute('aria-posinset')-b.getAttribute('aria-posinset'));
      const view=list.getBoundingClientRect();
      return rows.some((row,i)=>{
        const box=row.getBoundingClientRect();
        return row.querySelector(`[aria-label="${CSS.escape(key)}"]`) && box.top>=view.top-1 && box.bottom<=view.bottom+1 &&
          [-2,-1,1,2].every(step=>!rows[i+step] || color(rows[i+step])!==color(row));
      });
    });
  },key);
  assert.equal(await page.locator('input[name="Find a setting"]').last().inputValue(),'');
};
