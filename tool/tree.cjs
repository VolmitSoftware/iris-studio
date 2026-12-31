// The sidebar as the checks use it. It draws only the rows in sight and has one list open at a time.
const rows=page=>page.locator('xpath=//input[@placeholder="Search"]/ancestor::div[following-sibling::div//*[@role="list"]][1]/following-sibling::div//*[@role="list"]').first();

const search=page=>page.getByPlaceholder('Search',{exact:true}).first();

/** Waits for an open project and shows the sidebar, which a phone hides. */
async function show(page) {
  const toggle=page.getByRole('button',{name:'Toggle sidebar',exact:true}).first();
  await toggle.waitFor();
  for(let left=3;!await search(page).count();left--) {
    // While a window is resized, the first press can close the sidebar that is just coming back.
    await toggle.click();
    await search(page).waitFor({timeout:left ? 1200 : undefined}).catch(error=>{if(!left) throw error;});
  }
}

/** Finds a button of the tree by its name and scrolls to it. */
async function row(page,name) {
  await show(page);
  if(await search(page).inputValue()) await search(page).fill('');
  const list=rows(page), button=list.getByRole('button',{name,exact:true}).first();
  await list.waitFor();
  for(let top=0;!await button.count();top+=400) {
    const more=await list.evaluate(async (list,top)=>{
      list.scrollTop=top;
      await new Promise(done=>requestAnimationFrame(()=>setTimeout(done,30)));
      return top<list.scrollHeight;
    },top);
    if(!more && !await button.count()) throw Error('The tree has no '+name);
  }
  return button;
}

/** Opens a page of the tree, as in "Map", or the page of a list, as in "Objects". */
const openPlace=async (page,name)=>(await row(page,name)).click();

/** Unfolds a list without leaving the page that is open. */
async function openList(page,list) {
  await row(page,list);
  const closed=rows(page).getByRole('button',{name:'Open '+list,exact:true});
  if(await closed.count()) await closed.click();
}

/** Opens a thing by its list and its name, as in "Biomes" and "Dune". "Dimension" and "Water" are one thing each. */
async function openEntry(page,list,name=list) {
  if(name===list) return openPlace(page,list);
  await openList(page,list);
  await (await row(page,'Open '+name)).click();
}

/** Opens a thing on its Design tab. A dimension, region or biome has several editors there. */
async function openDesign(page,list,name,editor) {
  await openEntry(page,list,name);
  if(list==='Water') return;
  await page.getByRole('button',{name:'Design',exact:true}).first().click();
  if(editor) await page.getByRole('button',{name:editor,exact:true}).first().click();
}

/** Opens what the search over the tree finds first, as in "objects/keep/hall.iob". */
async function find(page,text) {
  await show(page);
  await search(page).fill(text);
  await search(page).press('Enter');
}

/** Presses the plus of a list, as in "New biome". */
const make=async (page,noun)=>(await row(page,'New '+noun)).click();

/** Takes an item of the menu of the open thing, as in "Duplicate". */
async function menu(page,item) {
  await page.getByRole('button',{name:'More',exact:true}).first().click();
  await page.getByRole('menuitem',{name:item,exact:true}).click();
}

module.exports={rows,search,show,row,find,openPlace,openList,openEntry,openDesign,make,menu};
