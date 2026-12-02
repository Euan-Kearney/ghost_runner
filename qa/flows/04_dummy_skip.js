// F8: dummy run → Skip → results (Gap / Pace) → Finish; the run is saved. Named with emoji.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);

module.exports = async (t) => {
  const { page } = t;
  await t.home();
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await page.getByRole('textbox').nth(0).click();
  await page.keyboard.type('River loop 🏃‍♀️');
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { after: 2000 });
  await t.tap('Next', { after: 3000 });
  await t.tap('Ready', { after: 7000 });
  await t.tap('Skip', { after: 2500 });
  await t.shot('50_results_gap');
  console.log((await t.labels()).join('\n'));
  await t.tap('Pace', { role: 'radio' }).catch(() => t.tapText('Pace'));
  await t.shot('51_results_pace');
  await page.mouse.wheel(0, 2000);
  await t.shot('52_results_scrolled');
  await t.tap('Finish');
  await t.shot('53_after_finish');
};
