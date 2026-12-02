// Is the run page still stuck loading? What's the geolocation permission state?
module.exports = async (t) => {
  await t.shot('130_stuck_later');
  console.log(await t.page.evaluate(async () => (await navigator.permissions.query({ name: 'geolocation' })).state));
  console.log((await t.labels()).join('\n'));
};
