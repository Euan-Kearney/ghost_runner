// F2-F5: upload form validation, files with/without timestamps/elevation, bad files.
const fx = (f) => require('path').join(__dirname, '..', 'fixtures', f);
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);

module.exports = async (t) => {
  const { page } = t;
  const boxes = await page.evaluate(() =>
    [...document.querySelectorAll('input,textarea,[role=textbox]')].map((e) => `${e.tagName} aria-label=${e.getAttribute('aria-label')}`),
  );
  console.log('home textboxes', boxes);
  await t.home();
  await t.tapText('Upload run');
  console.log(
    'upload textboxes',
    await page.evaluate(() =>
      [...document.querySelectorAll('input,textarea,[role=textbox]')].map((e) => `${e.tagName} aria-label=${e.getAttribute('aria-label')}`),
    ),
  );
  const pace = page.getByRole('textbox').nth(1);
  const name = page.getByRole('textbox').nth(0);

  // Invalid file types / contents.
  await t.pickFile(fx('notes.txt'));
  await t.shot('10_upload_txt');
  await t.pickFile(fx('broken.gpx'), 'GPX');
  await t.shot('11_upload_broken');
  await t.pickFile(fx('empty.gpx'), 'GPX');
  await t.shot('12_upload_empty_gpx');

  // A good file.
  await t.pickFile(ex('straight_line.gpx'), 'GPX');
  await t.shot('13_upload_ok');

  // Pace validation.
  await pace.click();
  await page.keyboard.type('abc');
  await name.click(); // blur
  await t.shot('14_pace_invalid');
  await pace.click();
  await page.keyboard.press('Control+A');
  await page.keyboard.type('00:00');
  await name.click();
  await t.shot('15_pace_zero');
  await pace.click();
  await page.keyboard.press('Control+A');
  await page.keyboard.type('5:30');
  await page.waitForTimeout(1500);
  await name.click();
  await t.shot('16_pace_valid');
  await t.tap('Adjust for elevation', { role: 'switch', after: 2000 });
  await t.shot('17_elevation_on');

  // Long emoji name.
  await name.click();
  await page.keyboard.type('My very very long Sunday morning river run with friends 🏃‍♀️🔥 and then some more words');
  await t.shot('18_long_name');

  // No timestamps: pace required.
  await pace.click();
  await page.keyboard.press('Control+A');
  await page.keyboard.press('Backspace');
  await t.pickFile(fx('no_times.gpx'), 'GPX');
  await t.shot('19_no_times');
  // Scroll down to Start and press it with a blank pace.
  await page.mouse.wheel(0, 600);
  await t.wait();
  await t.tap('Start', { after: 1000 });
  await t.shot('20_no_times_start');
  console.log((await t.labels()).filter((l) => /pace|Enter|timestamps/i.test(l)).join('\n'));

  // Dummy and walk-to-start toggles.
  await t.tap('Dummy run', { role: 'switch' });
  await t.tap('Walk to start', { role: 'switch' });
  await t.shot('21_toggles');
};
