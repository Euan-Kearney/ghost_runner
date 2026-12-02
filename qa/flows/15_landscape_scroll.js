// B5: scroll the route page's list in landscape (mouse over the list).
module.exports = async (t) => {
  const { page } = t;
  await page.setViewportSize({ width: 915, height: 412 });
  await t.wait();
  await page.mouse.move(457, 200);
  await page.mouse.wheel(0, 400);
  await t.shot('155_b5_route_landscape_scrolled');
  await page.setViewportSize({ width: 412, height: 915 });
};
