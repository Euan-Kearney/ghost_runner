// B8 on the long route: the headline margin and the Finish split's lead should agree.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page } = t;
  await t.home();
  await t.tapText('Upload run');
  await t.pickFile(ex('Afternoon_Run.gpx'));
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { exact: true, after: 2500 });
  await t.tap('Next', { after: 1000 });
  await page.getByRole('button', { name: 'Ready' }).waitFor({ timeout: 30000 });
  await t.tap('Ready', { after: 7000 });
  await t.tap('Skip', { after: 2500 });
  const labels = await t.labels();
  console.log('B8:', labels.find((l) => /beat|won/.test(l) && l.startsWith('|')), '| finish lead:', labels.find((l) => l.startsWith('row|Finish')));
  await t.shot('169_b8_long_results');
  await t.tap('Finish', { exact: true });
};
