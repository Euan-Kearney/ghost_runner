// F8 continued: Pace chart on the results just shown, then Finish (home).
module.exports = async (t) => {
  const { page } = t;
  await t.tap('Pace', { exact: true });
  await t.shot('51_results_pace');
  await t.tap('Finish', { exact: true });
  await t.shot('53_after_finish');
  await t.tapText('Previous runs');
  await t.shot('54_previous_one');
  console.log((await t.labels()).join('\n'));
};
