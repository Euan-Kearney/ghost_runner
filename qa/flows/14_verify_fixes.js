// Verifies B1, B2, B3, B5 in the browser after the fixes.
const fs = require('fs');
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page, context } = t;
  const pts = [...fs.readFileSync(ex('straight_line.gpx'), 'utf8').matchAll(/lat="([-\d.]+)" lon="([-\d.]+)"/g)]
    .map((m) => ({ latitude: +m[1], longitude: +m[2], accuracy: 5 }));

  // B1: start check ~3 km away (city zoom), walk to the start, run: the map should be street level.
  await context.grantPermissions(['geolocation'], { origin: 'http://localhost:8080' });
  await context.setGeolocation({ latitude: -27.4698, longitude: 153.0251, accuracy: 5 });
  await t.home();
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { exact: true, after: 2500 });
  await t.tap('Next', { after: 1000 });
  await page.getByRole('button', { name: 'Ready' }).waitFor({ timeout: 30000 });
  await t.wait(2000);
  await t.shot('150_b1_startcheck_far');
  await context.setGeolocation(pts[0]);
  await t.wait(3000);
  await t.tap('Ready', { after: 6500 });
  for (const [i, p] of pts.entries()) {
    await context.setGeolocation(p);
    await t.wait(2000);
    if (i === 6) await t.shot('151_b1_running_zoom');
    if (await page.getByText('Your time').count()) break;
  }
  await t.wait(2000);
  await t.tap('Finish', { exact: true });

  // B2: double-click Start, then one Back should leave the run page entirely.
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await page.mouse.wheel(0, 600);
  await t.wait();
  await page.getByRole('button', { name: 'Start', exact: true }).dblclick();
  await t.wait(2000);
  await t.tap('Back', { exact: true, after: 2000 });
  console.log('B2: preview still showing after one Back:', (await page.getByText('Route preview').count()) > 0);
  await t.shot('152_b2_after_one_back');
  await t.home();

  // B3: race from the route page, come back with back: the new attempt is listed.
  await t.tapText('Previous runs');
  await t.tapText('straight_line');
  const before = await page.getByText(/· vs |Original run/).count();
  await t.tap('Race the ghost', { after: 2500 });
  await page.getByRole('textbox').first().click();
  await page.keyboard.type('4:00');
  await t.wait(2000);
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { exact: true, after: 2500 });
  await t.tap('Next', { after: 1000 });
  await page.getByRole('button', { name: 'Ready' }).waitFor({ timeout: 30000 });
  await t.tap('Ready', { after: 7000 });
  await t.tap('Skip', { after: 2500 });
  await page.goBack();
  await t.wait(1500);
  await page.goBack();
  await t.wait(2000);
  const after = await page.getByText(/· vs |Original run/).count();
  console.log(`B3: attempts listed before ${before}, after ${after}`);
  await t.shot('153_b3_route_page_after_race');

  // B5: the route page in landscape and on a small phone.
  await page.setViewportSize({ width: 915, height: 412 });
  await t.shot('154_b5_route_landscape');
  await page.mouse.wheel(0, 400);
  await t.shot('155_b5_route_landscape_scrolled');
  await page.setViewportSize({ width: 320, height: 568 });
  await t.shot('156_b5_route_small');
  await page.setViewportSize({ width: 412, height: 915 });
};
