const openEntry=require('./pack-list.cjs');

/** Opens an entry of Pack on its Design tab. A dimension, region or biome has several editors there. */
module.exports=async function openDesign(page,list,name,editor) {
  await openEntry(page,list,name);
  await page.getByRole('button',{name:'Design',exact:true}).first().click();
  if(editor) await page.getByRole('button',{name:editor,exact:true}).first().click();
};
