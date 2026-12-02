// QA flow runner: attaches to the Chrome that `scripts/dev.sh -d chrome` launched (over its
// DevTools port), runs one flow file against the app's tab, saves screenshots to qa/screens
// and prints browser console output and page errors seen during the flow.
//   NODE_PATH=<dir with playwright> CDP=http://127.0.0.1:<port> node qa/driver.js qa/flows/01_home.js
// A flow file exports `async (t) => {...}`. State carries over between flows (same tab).
const path = require('path');
const { chromium } = require('playwright');

const SCREENS = path.join(__dirname, 'screens');

(async () => {
  const flow = require(path.resolve(process.argv[2]));
  const browser = await chromium.connectOverCDP(process.env.CDP);
  const context = browser.contexts()[0];
  const page = context.pages().find((p) => p.url().includes('localhost:8080'));
  await page.setViewportSize({ width: Number(process.env.VW || 412), height: Number(process.env.VH || 915) });
  const logs = [];
  page.on('console', (m) => logs.push(`[${m.type()}] ${m.text()}`));
  page.on('pageerror', (e) => logs.push(`[pageerror] ${e.message}`));
  page.on('requestfailed', (r) => {
    if (!r.url().includes('arcgisonline')) logs.push(`[requestfailed] ${r.url()} ${r.failure()?.errorText}`);
  });

  const t = {
    page,
    context,
    logs,
    wait: (ms = 1000) => page.waitForTimeout(ms),
    async shot(name) {
      await page.waitForTimeout(700);
      await page.screenshot({ path: path.join(SCREENS, `${name}.png`) });
      console.log(`shot ${name}`);
    },
    // Flutter draws to a canvas; the semantics tree gives clickable DOM nodes.
    async semantics() {
      for (let i = 0; i < 20 && !(await page.$('flt-semantics')); i++) {
        await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
        await page.waitForTimeout(500);
      }
    },
    async tap(name, opts = {}) {
      const loc = page.getByRole(opts.role || 'button', { name, exact: opts.exact }).first();
      await loc.click({ timeout: opts.timeout || 5000 });
      await page.waitForTimeout(opts.after ?? 1000);
    },
    async tapText(text) {
      await page.getByText(text, { exact: false }).first().click({ timeout: 5000 });
      await page.waitForTimeout(1000);
    },
    async labels() {
      return page.evaluate(() =>
        [...document.querySelectorAll('flt-semantics')]
          .filter((e) => e.getAttribute('role') || e.getAttribute('aria-label') || !e.querySelector('flt-semantics'))
          .map((e) => {
            const r = e.getBoundingClientRect();
            const label = (e.getAttribute('aria-label') || e.innerText || '').replace(/\s+/g, ' ').trim();
            const role = e.getAttribute('role') || '';
            return label || role ? `${role}|${label}|${Math.round(r.x)},${Math.round(r.y)} ${Math.round(r.width)}x${Math.round(r.height)}` : null;
          })
          .filter(Boolean),
      );
    },
    async pickFile(file, buttonName = 'GPX') {
      const [chooser] = await Promise.all([page.waitForEvent('filechooser'), t.tap(buttonName, { after: 0 })]);
      await chooser.setFiles(file);
      await page.waitForTimeout(2500);
    },
    // Back to the home page without reloading (keeps the in-browser database and the debug session).
    async home() {
      for (let i = 0; i < 6 && !(await page.getByText('Previous runs').count()); i++) {
        await page.goBack();
        await page.waitForTimeout(800);
      }
    },
  };

  await t.semantics();
  try {
    await flow(t);
  } catch (e) {
    console.log('FLOW ERROR', e.message.split('\n')[0]);
    await page.screenshot({ path: path.join(SCREENS, `zz_error_${path.basename(process.argv[2], '.js')}.png`) });
  }
  console.log('--- browser logs ---\n' + logs.filter((l) => !/DDC|Injecting/.test(l)).join('\n'));
  await browser.close(); // detaches only; Chrome keeps running
})();
