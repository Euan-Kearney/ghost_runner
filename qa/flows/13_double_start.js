// B2 repro: double-click Start, then press Back once. One run page → upload page; two → a preview again.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page } = t;
  await t.home();
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await page.mouse.wheel(0, 600);
  await t.wait();
  await page.getByRole('button', { name: 'Start', exact: true }).dblclick();
  await t.wait(2000);
  await t.tap('Back', { exact: true, after: 2000 });
  const previews = await page.getByText('Route preview').count();
  console.log('Route preview still showing after one Back:', previews > 0);
  await t.shot('140_double_start_after_back');
  if (previews) {
    await t.tap('Back', { exact: true, after: 2000 });
    console.log('after a second Back, preview showing:', (await page.getByText('Route preview').count()) > 0);
  }
  await t.home();
};
