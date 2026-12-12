// Run with a local playwright-core install and a disposable Chrome for Testing instance.
const { chromium } = require('playwright-core');
const { spawn } = require('node:child_process');
const { once } = require('node:events');
const fs = require('node:fs');
const assert = require('node:assert/strict');

(async () => {
  const browser = await chromium.launch({ headless: false, executablePath: process.env.CHROMIUM_PATH,
    args: ['--window-size=550,300', '--disable-background-networking'] });
  const done = '.build/pasted-' + process.pid;
  try {
    const page = await browser.newPage({ offline: true });
    await page.setContent(`<meta charset="utf-8"><div contenteditable>Piko · 本地三图粘贴测试</div>
      <script>document.addEventListener('paste', e => {
        e.preventDefault()
        window.received = Array.from(e.clipboardData.files).filter(f=>f.type === 'image/png').map(f=>f.size)
      })</script>`);
    await page.locator('div').focus();
    const helper = spawn('.build/paste-web', ['--chromium', done], { stdio: ['ignore', 'pipe', 'inherit'] });
    const ended = once(helper, 'exit');
    try {
      const data = await Promise.race([once(helper.stdout, 'data'), ended.then(()=>{throw Error('Clipboard helper stopped')})]);
      const expected = JSON.parse(data[0].toString());
      await page.keyboard.press('Meta+v');
      await page.waitForFunction(()=>Array.isArray(window.received), null, { timeout: 2500 });
      const actual = await page.evaluate(()=>window.received);
      console.log('Chromium received', actual.length, 'PNG files');
      assert.deepEqual(actual, expected);
      console.log('PASS Chromium Command-V, 3 PNG sizes match in order');
    } finally {
      fs.writeFileSync(done, '');
      await ended;
      fs.unlinkSync(done);
    }
  } finally {
    await browser.close();
  }
})().catch(e=>{ console.error(e); process.exitCode=1 });
