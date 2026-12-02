// F15 continued: stop the open start check, then previous runs, route page, results at each size.
const sizes = { small: [320, 568], land: [915, 412], tablet: [800, 1280], desk: [1440, 900] };
module.exports = async (t) => {
  const { page } = t;
  const all = async (screen) => {
    for (const [k, [w, h]] of Object.entries(sizes)) {
      await page.setViewportSize({ width: w, height: h });
      await t.shot(`12x_${screen}_${k}`);
    }
    await page.setViewportSize({ width: 412, height: 915 });
    await t.wait(500);
  };
  await t.tap('Stop', { exact: true });
  await page.getByRole('button', { name: 'Stop' }).last().click();
  await t.wait();
  await t.shot('131_stopped_at_startcheck');
  await t.tap('Done');
  await t.home();
  await t.tapText('Previous runs');
  await all('previous');
  await t.tapText('Ridiculously');
  await all('route');
  await t.tapText('vs 4:00 ghost');
  await all('results');
};
