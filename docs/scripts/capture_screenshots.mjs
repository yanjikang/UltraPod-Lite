import { mkdirSync } from 'node:fs';
import { resolve } from 'node:path';
import { chromium } from 'playwright';

const url = process.env.DEMO_URL || 'http://127.0.0.1:8787/';
const outDir = resolve(process.env.OUT_DIR || 'docs/screenshots');
mkdirSync(outDir, { recursive: true });

async function wait(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

async function press(page, key, times = 1, delay = 220) {
  for (let i = 0; i < times; i++) {
    await page.keyboard.press(key);
    await wait(delay);
  }
}

async function backToMain(page) {
  await press(page, 'Escape', 5, 180);
  await wait(450);
}

const browser = await chromium.launch({
  headless: true,
  args: [
    '--no-sandbox',
    '--disable-setuid-sandbox',
    '--disable-dev-shm-usage',
    '--use-gl=angle',
    '--use-angle=swiftshader',
    '--enable-unsafe-swiftshader',
  ],
});

try {
  const context = await browser.newContext({
    viewport: { width: 430, height: 932 },
    deviceScaleFactor: 2,
    locale: 'zh-CN',
  });
  const page = await context.newPage();

  console.log(`Opening ${url} ...`);
  await page.goto(url, { waitUntil: 'networkidle', timeout: 90000 });
  // Wait for Flutter engine & first paint
  await page.waitForSelector('flutter-view, flt-glass-pane, canvas', { timeout: 60000 }).catch(() => {});
  await wait(3500);

  // Focus the Flutter app surface so keyboard navigation works
  await page.mouse.click(215, 220);
  await wait(600);

  // 1. Main menu (Home)
  await backToMain(page);
  await page.screenshot({ path: resolve(outDir, '01-home.png') });
  console.log('Captured 01-home.png');

  // 2. Album Flow (index 1 on main menu)
  await press(page, 'ArrowDown', 1);
  await press(page, 'Enter', 1);
  await wait(1200);
  await page.screenshot({ path: resolve(outDir, '02-album-flow.png') });
  console.log('Captured 02-album-flow.png');

  // 3. Now Playing (index 3 on main menu)
  await backToMain(page);
  await press(page, 'ArrowDown', 3);
  await press(page, 'Enter', 1);
  await wait(1200);
  await page.screenshot({ path: resolve(outDir, '03-now-playing.png') });
  console.log('Captured 03-now-playing.png');

  // 4. Source Accounts Settings (Settings index 4 -> Source Accounts index 1)
  await backToMain(page);
  await press(page, 'ArrowDown', 4);
  await press(page, 'Enter', 1);
  await wait(600);
  await press(page, 'ArrowDown', 1);
  await press(page, 'Enter', 1);
  await wait(800);
  await page.screenshot({ path: resolve(outDir, '04-sources.png') });
  console.log('Captured 04-sources.png');

  // 5. Music Menu (index 0 on main menu)
  await backToMain(page);
  await press(page, 'Enter', 1);
  await wait(700);
  await page.screenshot({ path: resolve(outDir, '05-music-menu.png') });
  console.log('Captured 05-music-menu.png');
} finally {
  await browser.close();
}
