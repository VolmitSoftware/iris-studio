/** Saves what a 3D view shows: "Picture", "Schematic" or "Iris object" from its Download menu. */
module.exports=async function saveView(page,kind) {
  await page.getByRole('button',{name:'Download',exact:true}).last().click();
  const saved=page.waitForEvent('download');
  await page.getByRole('menuitem',{name:kind,exact:true}).click();
  return saved;
};
