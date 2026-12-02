// Verifies B6-B13 in the browser after the fixes.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page, context } = t;
  const origin = 'http://localhost:8080';
  const cdp = await context.browser().newBrowserCDPSession();
  const setLocation = (setting) =>
    cdp.send('Browser.setPermission', { permission: { name: 'geolocation' }, setting, origin });
  const leadAtFinish = async () =>
    (await t.labels()).find((l) => l.startsWith('row|Finish'))?.split('|')[1];

  // B11: the picker only offers .gpx. B13: server down → Retry → works without re-picking.
  await t.home();
  await t.tapText('Upload run');
  await page.route('**/api/runs/upload', (r) => r.abort('connectionrefused'));
  const [chooser] = await Promise.all([page.waitForEvent('filechooser'), t.tap('GPX', { after: 0 })]);
  console.log('B11: file input accept =', await chooser.element().getAttribute('accept'));
  await chooser.setFiles(ex('straight_line.gpx'));
  await t.wait(2500);
  await t.shot('160_b13_offline_retry');
  await page.unroute('**/api/runs/upload');
  await t.tap('Retry', { after: 2500 });
  console.log('B13: after Retry, summary shows:', await page.getByText('Ghost finishes in').count() > 0);
  await t.shot('161_b13_after_retry');

  // B10: 00:00.
  const pace = page.getByRole('textbox').nth(1);
  await pace.click();
  await page.keyboard.type('00:00');
  await page.getByRole('textbox').nth(0).click();
  await t.shot('162_b10_zero_pace');
  await pace.click();
  await page.keyboard.press('Control+A');
  await page.keyboard.press('Backspace');
  await t.wait(1500);

  // B7 + B8: dummy run on straight_line, Skip → overtakes and margin.
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { exact: true, after: 2500 });
  await t.tap('Next', { after: 1000 });
  await page.getByRole('button', { name: 'Ready' }).waitFor({ timeout: 30000 });
  await t.tap('Ready', { after: 7000 });
  await t.wait(10000); // ghost pulls ahead first
  await t.tap('Skip', { after: 2500 });
  await t.shot('163_b7_results');
  console.log('B7/B8:', (await t.labels()).filter((l) => /beat|won|Overtakes/.test(l)).join(' | '), '| finish lead', await leadAtFinish());
  await t.tap('Finish', { exact: true });

  // B9: saved preview distance. B12: replay page has no elevation toggle.
  await t.tapText('Previous runs');
  await t.tapText('straight_line');
  await page.mouse.move(206, 500);
  await page.mouse.wheel(0, 600);
  await t.tap('Preview route', { after: 3000 });
  await t.shot('164_b9_preview_distance');
  await t.tap('Back', { exact: true });
  await t.tapText('Original run');
  await t.tap('Race', { exact: true, after: 2500 });
  console.log('B12: elevation toggle on replay page:', await page.getByText('Adjust for elevation').count());
  await t.shot('165_b12_replay_page');
  await t.home();

  // B6: location permission left unanswered → Loading… and Stop works.
  await setLocation('prompt');
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { exact: true, after: 2500 });
  await t.tap('Next', { after: 3000 });
  await t.shot('166_b6_loading');
  await t.tap('Stop', { exact: true });
  await page.getByRole('button', { name: 'Stop' }).last().click();
  await t.wait(1500);
  await t.shot('167_b6_stopped_while_loading');
  await t.tap('Done');
  await setLocation('granted');

  // B8 on the long route (the margin that read 00:13 vs -14).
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
  console.log('B8 long:', (await t.labels()).filter((l) => /beat|won|Overtakes/.test(l)).join(' | '), '| finish lead', await leadAtFinish());
  await t.shot('168_b8_long_results');
  await t.tap('Finish', { exact: true });
};
