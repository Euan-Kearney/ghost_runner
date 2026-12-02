// F12, F13: Race the ghost on a saved route (Race PB screen, pace race), system back from
// results to the route page (does the list refresh?), then replay an attempt.
module.exports = async (t) => {
  const { page } = t;
  await t.home();
  await t.tapText('Previous runs');
  await t.tapText('Ridiculously');
  await t.tap('Race the ghost', { after: 2500 });
  await t.shot('80_saved_upload');
  console.log((await t.labels()).join('\n'));
  await t.tap('Race PB', { role: 'switch' });
  await t.shot('81_race_pb_on');
  await t.tap('Race PB', { role: 'switch' });
  await page.getByRole('textbox').first().click();
  await page.keyboard.type('4:00');
  await page.waitForTimeout(2000);
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { after: 2000 });
  await t.tap('Next', { after: 3000 });
  await t.tap('Ready', { after: 7000 });
  await t.tap('Skip', { after: 2500 });
  await t.shot('82_rerace_results');
  // System/browser back instead of Finish.
  await page.goBack();
  await t.wait(1500);
  await t.shot('83_back_from_results');
  await page.goBack();
  await t.wait(1500);
  await t.shot('84_route_page_after_race'); // does the new 4:00 attempt show?
  await page.goBack();
  await t.wait(1500);
  await t.tapText('Ridiculously');
  await t.shot('85_route_page_reopened');

  // Replay the original run.
  await t.tapText('Original run');
  await t.tap('Race', { exact: true, after: 2500 });
  await t.shot('86_replay_upload');
  console.log((await t.labels()).join('\n'));
};
