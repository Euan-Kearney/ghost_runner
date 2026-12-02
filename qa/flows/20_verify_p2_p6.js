// P2: open the preview at small and landscape sizes (the fit happens on open). P6: scrolled app bar.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page } = t;
  for (const [name, w, h] of [['small', 320, 568], ['landscape', 915, 412]]) {
    await page.setViewportSize({ width: 412, height: 915 });
    await t.home();
    await t.tapText('Upload run');
    await t.pickFile(ex('Afternoon_Run.gpx'));
    await page.setViewportSize({ width: w, height: h });
    await t.wait(800);
    if (name === 'landscape') {
      await page.mouse.move(457, 300);
      await page.mouse.wheel(0, 250);
      await t.shot('185_p6_upload_landscape_scrolled');
    }
    await page.mouse.move(w / 2, h / 2);
    await page.mouse.wheel(0, 2000);
    await t.tap('Start', { exact: true, after: 3000 });
    await t.shot(`186_p2_preview_${name}`);
    await t.tap('Back', { exact: true });
  }
  await page.setViewportSize({ width: 412, height: 915 });
  await t.home();
};
