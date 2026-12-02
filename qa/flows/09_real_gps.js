// F9: real (non-dummy) run with Chrome's geolocation override: far from the start, at the
// start (Ready enables), then walk the straight_line track to the finish at ~4 m/s.
const fs = require('fs');
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page, context } = t;
  const pts = [...fs.readFileSync(ex('straight_line.gpx'), 'utf8').matchAll(/lat="([-\d.]+)" lon="([-\d.]+)"/g)]
    .map((m) => ({ latitude: +m[1], longitude: +m[2], accuracy: 5 }));
  await context.grantPermissions(['geolocation'], { origin: 'http://localhost:8080' });
  await context.setGeolocation({ latitude: -27.4698, longitude: 153.0251, accuracy: 5 }); // ~3 km away
  await t.home();
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { after: 2500 });
  await t.tap('Next', { after: 5000 });
  await t.shot('100_gps_far');
  console.log((await t.labels()).join('\n'));
  await context.setGeolocation(pts[0]);
  await t.wait(3000);
  await t.shot('101_gps_at_start');
  await t.tap('Ready', { after: 6500 });
  // Interpolate ~4 m/s along the track (points are ~9 m apart): one point every 2s.
  for (const [i, p] of pts.entries()) {
    await context.setGeolocation(p);
    await t.wait(2000);
    if (i === 6) await t.shot('102_gps_running');
    if (await page.getByText('Your time').count()) break;
  }
  await t.wait(3000);
  await t.shot('103_gps_results');
  console.log((await t.labels()).filter((l) => /beat|won|Overtakes|Your time/.test(l)).join('\n'));
};
