// F15: each key screen at small phone, landscape phone, tablet and desktop sizes.
const ex = (f) => require('path').join(__dirname, '..', '..', 'back-end', 'example-routes', f);
const sizes = { small: [320, 568], land: [915, 412], tablet: [800, 1280], desk: [1440, 900] };
module.exports = async (t) => {
  const { page } = t;
  const all = async (screen) => {
    for (const [k, [w, h]] of Object.entries(sizes)) {
      await page.setViewportSize({ width: w, height: h });
      await t.shot(`12x_${screen}_${k}`);
    }
    await page.setViewportSize({ width: 412, height: 915 });
    await t.wait(500);
  };
  await t.home();
  await all('home');
  await t.tapText('Upload run');
  await t.pickFile(ex('Afternoon_Run.gpx'));
  await all('upload');
  await page.mouse.wheel(0, 600);
  await t.tap('Start', { after: 2500 });
  await all('preview');
  await t.tap('Next', { after: 4000 });
  await all('startcheck');
  await t.tap('Stop');
  await page.getByRole('button', { name: 'Stop' }).last().click();
  await t.wait();
  await t.tap('Done');
  await t.home();
  await t.tapText('Previous runs');
  await all('previous');
  await t.tapText('Afternoon');
  await all('route');
  await t.tapText('Dummy');
  await all('results');
};
