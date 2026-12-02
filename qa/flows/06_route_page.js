// F10, F11, F14: search, route page, sort, rename (cancel / blank / long), attempt results, preview.
module.exports = async (t) => {
  const { page } = t;
  await t.home();
  await t.tapText('Previous runs');
  const search = page.getByRole('textbox').first();
  await search.click();
  await page.keyboard.type('zzz');
  await t.shot('60_search_nomatch');
  await page.keyboard.press('Control+A');
  await page.keyboard.type('river');
  await t.shot('61_search_match');
  await t.tapText('River loop');
  await t.shot('62_route_page');
  console.log((await t.labels()).join('\n'));
  await t.tap('Date', { exact: true });
  await t.shot('63_route_by_date');

  // Rename: cancel, blank, then a very long name.
  await t.tap('Rename');
  await t.shot('64_rename_dialog');
  await t.tap('Cancel');
  await t.tap('Rename');
  await page.keyboard.press('Control+A');
  await page.keyboard.press('Backspace');
  await t.tap('Save');
  await t.shot('65_rename_blank');
  await t.tap('Rename');
  await page.keyboard.press('Control+A');
  await page.keyboard.type('Ridiculously long route name that goes on and on along the river and back again 🏃‍♀️🏃‍♀️🏃‍♀️');
  await page.keyboard.press('Enter');
  await t.shot('66_rename_long');

  // Original run results.
  await t.tapText('Original run');
  await t.shot('67_original_results');
  await t.tap('Back', { exact: true });
  // The dummy attempt's results, with Race.
  await t.tapText('Dummy');
  await t.shot('68_attempt_results');
  console.log((await t.labels()).join('\n'));
  await t.tap('Back', { exact: true });

  await page.mouse.wheel(0, 600);
  await t.tap('Preview route', { after: 3000 });
  await t.shot('69_preview_only');
  await t.tap('Back', { exact: true });
  await t.page.goBack();
  await t.wait();
  await t.shot('70_previous_after_rename');
};
