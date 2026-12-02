// F4, F9: server unreachable, slow server (+ leaving mid-upload), location permission denied.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page, context } = t;
  await t.home();
  await t.tapText('Upload run');
  await page.route('**/api/runs/upload', (r) => r.abort('connectionrefused'));
  await t.pickFile(ex('straight_line.gpx'));
  await t.shot('110_server_down');
  await page.unroute('**/api/runs/upload');

  // Slow server: 6s.
  await page.route('**/api/runs/upload', async (r) => {
    await new Promise((res) => setTimeout(res, 6000));
    await r.continue().catch(() => {});
  });
  await t.pickFile(ex('straight_line.gpx'));
  await t.shot('111_processing');
  await page.goBack(); // leave while it's still processing
  await t.wait(7000);
  await t.shot('112_left_mid_upload');
  await page.unroute('**/api/runs/upload');

  // Location permission denied.
  const cdp = await context.browser().newBrowserCDPSession();
  await cdp.send('Browser.setPermission', {
    permission: { name: 'geolocation' },
    setting: 'denied',
    origin: 'http://localhost:8080',
  });
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { after: 2500 });
  await t.tap('Next', { after: 4000 });
  await t.shot('113_location_denied');
  console.log((await t.labels()).join('\n'));
  await cdp.send('Browser.setPermission', {
    permission: { name: 'geolocation' },
    setting: 'granted',
    origin: 'http://localhost:8080',
  });
  await t.tap('Done');
};
