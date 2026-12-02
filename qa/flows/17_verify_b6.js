// B6: slow sound loading (8s) holds the run page on "Loading…"; Stop must work meanwhile.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page, context } = t;
  const cdp = await context.browser().newBrowserCDPSession();
  await cdp.send('Browser.setPermission', {
    permission: { name: 'geolocation' }, setting: 'granted', origin: 'http://localhost:8080',
  });
  await t.tap('Done').catch(() => {}); // leave the previous flow's error page
  await t.home();
  await page.route('**/assets/audio/**', async (r) => {
    await new Promise((res) => setTimeout(res, 8000));
    await r.continue().catch(() => {});
  });
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { exact: true, after: 2500 });
  await t.tap('Next', { after: 1500 });
  await t.shot('166_b6_loading');
  console.log((await t.labels()).filter((l) => /Loading|Stop|GPS/.test(l)).join('\n'));
  await t.tap('Stop', { exact: true });
  await page.getByRole('button', { name: 'Stop' }).last().click();
  await t.wait(1500);
  await t.shot('167_b6_stopped_while_loading');
  await t.wait(9000); // let the delayed sounds land after the stop
  await t.shot('168_b6_stopped_after_load');
  console.log((await t.labels()).filter((l) => /Run stopped|Done|Ready|Loading/.test(l)).join('\n'));
  await page.unroute('**/assets/audio/**');
  await t.tap('Done');
};
