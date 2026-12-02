// P11 follow-up: stopping at the start check (dummy and real) leaves just "Run stopped, not saved".
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
module.exports = async (t) => {
  const { page } = t;
  for (const dummy of [true, false]) {
    await t.home();
    await t.tapText('Upload run');
    await t.pickFile(ex('straight_line.gpx'));
    if (dummy) await t.tap('Dummy run', { role: 'switch' });
    await page.mouse.wheel(0, 600);
    await t.tap('Start', { exact: true, after: 2500 });
    await t.tap('Next', { after: 1000 });
    await page.getByRole('button', { name: 'Ready' }).waitFor({ timeout: 30000 });
    await t.wait(2000);
    await t.tap('Stop', { exact: true });
    await page.getByRole('button', { name: 'Stop' }).last().click();
    await t.wait(1000);
    await t.shot(`187_stopped_startcheck_${dummy ? 'dummy' : 'real'}`);
    console.log(dummy ? 'dummy:' : 'real:', (await t.labels()).filter((l) => !/^button|Esri|^\|00:00/.test(l)).join(' / '));
    await t.tap('Done');
  }
  await t.home();
};
