// Long route: dummy run at original pace, Skip, results with many splits, overtake count,
// floating buttons over the splits, pace chart.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page } = t;
  await t.home();
  await t.tapText('Upload run');
  await t.pickFile(ex('Afternoon_Run.gpx'));
  await t.shot('90_long_upload');
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { after: 2500 });
  await t.shot('91_long_preview');
  await t.tap('Next', { after: 3000 });
  await t.tap('Ready', { after: 7000 });
  await t.wait(8000);
  await t.shot('92_long_running');
  const t0 = Date.now();
  await t.tap('Skip', { after: 500 });
  await page.getByText('Your time').first().waitFor({ timeout: 60000 });
  console.log('skip took ms', Date.now() - t0);
  await t.shot('93_long_results');
  console.log((await t.labels()).filter((l) => /Overtakes|beat|won/.test(l)).join('\n'));
  await page.mouse.wheel(0, 700);
  await t.shot('94_long_results_scrolled');
  await t.tap('Pace', { exact: true });
  await t.shot('95_long_pace');
  await page.mouse.wheel(0, 3000);
  await t.shot('96_long_pace_bottom');
};
