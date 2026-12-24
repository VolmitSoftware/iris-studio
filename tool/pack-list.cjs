/** Opens an entry of Pack by the title of its list and its name, as in "Biomes" and "Dune". */
module.exports=async function openEntry(page,list,name=list) {
  const button=label=>page.getByRole('button',{name:label,exact:true}).last();
  await button('Pack').click();
  if(await button('Back to Pack').count()) await button('Back to Pack').click();
  await button(list).click();
  if(name===list) return;
  await page.locator(`input[name="Search ${list.toLowerCase()}"]`).fill(name.split(' · ')[0]);
  await button('Open '+name).click();
};
