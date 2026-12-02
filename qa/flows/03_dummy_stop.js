// F6, F7: preview, countdown, running, pause/go, stop confirmation (keep going, stop), Done.
// Also double-taps Start to look for a doubled RunPage.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);

module.exports = async (t) => {
  const { page } = t;
  await t.home();
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.wait();
  // Double-tap Start.
  const start = page.getByRole('button', { name: 'Start' });
  await start.dblclick();
  await t.wait(2000);
  await t.shot('30_preview');
  console.log((await t.labels()).join('\n'));
  await t.tap('Back');
  await t.shot('31_after_preview_back'); // a second preview here = doubled push
  await t.home();
  await t.shot('31b_home_after_back');

  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { after: 2000 });
  await t.tap('Next', { after: 300 });
  await t.shot('32_loading');
  await t.wait(2000);
  await t.shot('33_ready');
  console.log((await t.labels()).join('\n'));
  await t.tap('Ready', { after: 1500 });
  await t.shot('34_countdown');
  await t.wait(5000);
  await t.shot('35_running');
  await t.wait(5000);
  await t.shot('36_running_later');
  await t.tap('Pause', { after: 1500 });
  await t.shot('37_paused');
  await t.tap('Go', { after: 1500 });
  await t.tap('Stop', { after: 1000 });
  await t.shot('38_stop_dialog');
  await t.tap('Keep going');
  await t.shot('39_kept_going');
  await t.tap('Stop', { after: 1000 });
  await page.getByRole('button', { name: 'Stop' }).last().click();
  await t.shot('40_stopped');
  await t.wait(2000);
  await t.shot('41_stopped_later');
  console.log((await t.labels()).join('\n'));
  await t.tap('Done');
  await t.shot('42_after_done');
};
