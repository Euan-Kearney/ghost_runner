// Verifies P1-P14 in the browser after the polish changes.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page, context } = t;
  const origin = 'http://localhost:8080';
  const cdp = await context.browser().newBrowserCDPSession();
  const setLocation = (setting) =>
    cdp.send('Browser.setPermission', { permission: { name: 'geolocation' }, setting, origin });
  const sizes = async (re) => (await t.labels()).filter((l) => re.test(l)).join('\n');

  // P1 (Start on screen), P8 (muted hint), P6 (no tinted app bar on scroll).
  await t.home();
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await page.getByRole('textbox').nth(0).click();
  await t.shot('170_p1_p8_upload');
  console.log('P1 Start:', await sizes(/^button\|Start\|/));
  await page.mouse.move(206, 500);
  await page.mouse.wheel(0, 300);
  await t.shot('171_p6_upload_scrolled');

  // P2/P3/P13: dummy run preview at small and landscape sizes, markers, semantics.
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { exact: true, after: 2500 });
  console.log('P13 map semantics:', await sizes(/Map of the route|🏁|🏆/));
  await page.setViewportSize({ width: 320, height: 568 });
  await t.shot('172_p2_preview_small');
  await page.setViewportSize({ width: 915, height: 412 });
  await t.shot('173_p2_preview_landscape');
  await page.setViewportSize({ width: 1440, height: 900 });
  await t.shot('174_p4_preview_desktop');
  await page.setViewportSize({ width: 412, height: 915 });
  await t.tap('Next', { after: 1000 });
  await page.getByRole('button', { name: 'Ready' }).waitFor({ timeout: 30000 });
  await t.tap('Ready', { after: 9000 });
  await t.shot('175_p3_running_start');
  await t.tap('Pause', { after: 1500 });
  await t.shot('176_p9_paused');
  await t.tap('Go', { after: 1000 });
  await t.tap('Skip', { after: 2500 });
  await page.setViewportSize({ width: 1440, height: 900 });
  await t.shot('177_p4_results_desktop');
  console.log('P14 targets (desktop):', await sizes(/^button\|(Gap|Pace)\|/));
  await page.setViewportSize({ width: 412, height: 915 });
  await t.tap('Finish', { exact: true });

  // P11: stopped message.
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await t.tap('Dummy run', { role: 'switch' });
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { exact: true, after: 2500 });
  await t.tap('Next', { after: 1000 });
  await page.getByRole('button', { name: 'Ready' }).waitFor({ timeout: 30000 });
  await t.tap('Stop', { exact: true });
  await page.getByRole('button', { name: 'Stop' }).last().click();
  await t.wait(1000);
  await t.shot('178_p11_stopped');
  await t.tap('Done');
  await t.home();

  // P1 (no big header), P7 (rounded hover), P12 + P5 (rename dialog), P14 (back/rename sizes).
  await t.tapText('Previous runs');
  await t.shot('179_p1_previous');
  await t.tapText('straight_line');
  await page.mouse.move(206, 250);
  await t.wait(500);
  await t.shot('180_p7_route_hover');
  console.log('P14 targets:', await sizes(/^button\|(Back|Rename|Time|Date)\|/));
  await t.tap('Rename');
  await page.keyboard.press('Control+A');
  await page.keyboard.type('A very long route name that keeps on going well past forty characters');
  await t.shot('181_p5_p12_rename');
  await t.tap('Save');
  await t.shot('182_p5_renamed');
  await t.home();

  // P10: location denied → red error, Retry; allow → Retry reaches the start check.
  await setLocation('denied');
  await t.tapText('Upload run');
  await t.pickFile(ex('straight_line.gpx'));
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { exact: true, after: 2500 });
  await t.tap('Next', { after: 3000 });
  await t.shot('183_p10_denied');
  await setLocation('granted');
  await t.tap('Retry', { exact: true, after: 4000 });
  await t.shot('184_p10_after_retry');
  console.log('P10 after Retry:', await sizes(/Ready|start|GPS|Loading|!/));
  await t.tap('Stop', { exact: true });
  await page.getByRole('button', { name: 'Stop' }).last().click();
  await t.wait(1000);
  await t.tap('Done');
};
