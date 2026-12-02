// F1: home page, both cards, back navigation; semantics labels.
module.exports = async (t) => {
  await t.shot('01_home');
  console.log((await t.labels()).join('\n'));
  await t.tapText('Upload run');
  await t.shot('02_upload_empty');
  console.log((await t.labels()).join('\n'));
  await t.page.goBack();
  await t.wait();
  await t.tapText('Previous runs');
  await t.shot('03_previous_empty');
  console.log((await t.labels()).join('\n'));
};
