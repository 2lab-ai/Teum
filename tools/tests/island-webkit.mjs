// NODE_PATH=/path/to/node_modules node tools/tests/island-webkit.mjs [ui-dir] [evidence-dir] [--capture | --foil-only]
// Requires Playwright with WebKit installed. --capture collects a known-bad baseline.
import { mkdir, mkdtemp, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const { webkit } = createRequire(import.meta.url)('playwright');
const args = process.argv.slice(2);
const capture = args.includes('--capture');
const foilOnly = args.includes('--foil-only');
const [ui = fileURLToPath(new URL('../../desktop/ui', import.meta.url)), out] =
  args.filter(arg => arg !== '--capture' && arg !== '--foil-only');
const output = out ? resolve(out) : await mkdtemp(join(tmpdir(), 'teum-webkit-'));
await mkdir(output, { recursive: true });
const url = pathToFileURL(resolve(ui, 'index.html')).href;
const report = { ui: url, screenshots: [], foil: [], failures: [] };
const today = '2026-12-19';

// Keep data at the WKScriptMessageHandler boundary. Never touch user storage or devices.
function installBridge(host) {
  window.teumHost = host;
  const note = (id, day, time, text, audio = null) => ({
    id, day, date: Date.parse(day + 'T' + time + ':00+09:00'), text, audio,
    deletedAt: null, charCount: [...text].length, mediaCount: 0, photoIds: [], availablePhotos: []
  });
  const snapshot = {
    notes: [
      note('audio', '2026-12-19', '18:25', '', 'synthetic.m4a'),
      note('text', '2026-12-19', '09:15', '산책하면서 들은 이야기와 다음 주에 꼭 다시 읽어 보고 싶은 문장들을 정리하기'),
      note('past', '2026-12-18', '11:30', '우산 챙기기')
    ],
    ddays: [
      { id: 'trip', title: '가족과 함께 강릉으로 겨울 여행 가는 날', day: '2026-12-26', label: 'D-7' },
      { id: 'year', title: '새해', day: '2027-01-01', label: 'D-13' }
    ],
    stats: { current: 2, longest: 2, slot: 81, voiceStreak: 1 }, repo: null, pending: false
  };
  if (location.search === '?empty') {
    snapshot.notes = [];
    snapshot.ddays = [];
    snapshot.stats = { current: 0, longest: 0, slot: 81, voiceStreak: 0 };
  }
  window.calls = [];
  window.webkit = { messageHandlers: { teum: { postMessage(raw) {
    const msg = JSON.parse(raw);
    window.calls.push(msg);
    let result;
    if (msg.op === 'state') result = snapshot;
    else if (msg.op === 'search') result = { ...snapshot, notes: snapshot.notes.filter(n => n.text.includes(msg.query)) };
    else if (msg.op === 'window' && msg.action === 'resize') result = { ok: true };
    else if (msg.op === 'record' && ['play', 'stopPlayback'].includes(msg.action)) result = { ok: true };
    else if (msg.op === 'record' && msg.action === 'recover') result = { ok: true, recordings: [] };
    else if (msg.op === 'record' && msg.action === 'start') result = { error: '마이크 사용을 허용해 주세요.' };
    else if (msg.op === 'save') result = { error: '메모를 저장하지 못했어요.' };
    else {
      console.error('Unhandled host request: ' + raw);
      result = { error: '지원하지 않는 요청이에요.' };
    }
    queueMicrotask(() => window.teumReply(msg.id, result));
  } } } };
}

// Inspect the rendered PNG, including transparent pixels beyond the native panel.
async function inspect({ png, host, screen }) {
  const issues = [];
  const image = new Image();
  image.src = 'data:image/png;base64,' + png;
  await image.decode();
  const canvas = document.createElement('canvas');
  canvas.width = image.width;
  canvas.height = image.height;
  const ctx = canvas.getContext('2d');
  ctx.drawImage(image, 0, 0);
  const pixel = (x, y) => Array.from(ctx.getImageData(x, y, 1, 1).data);
  const island = document.querySelector('#island').getBoundingClientRect();
  const compact = screen === 'compact';
  const black = (x, y) => {
    const [r,g,b,a] = pixel(x, y);
    return Math.max(r,g,b) <= 3 && a >= 250;
  };
  if ([0, innerWidth - 1].some(x => [innerHeight - 1, innerHeight / 2].some(y => pixel(x, y)[3] > 15))) {
    issues.push('rectangular backdrop leaks into window corners');
  }
  if (compact) {
    if (!black(innerWidth / 2, 3)) issues.push('compact silhouette is not solid black');
  } else {
    // Sample the uninterrupted gutter between the black shoulder and content.
    for (const x of [island.left + 25, island.right - 26]) {
      const y = [65, 140, 235, 320, 395].find(y => !black(x, y));
      if (y != null) issues.push('non-black inner edge at ' + x + ',' + y + ' rgba=' + pixel(x, y));
    }
  }
  const root = document.querySelector('dialog[open]') || document.querySelector(compact ? '#compact' : '#panel');
  const target = 'button, a[href], input, textarea, [role=button]';
  const label = e => e.id || e.getAttribute('aria-label') || e.className || e.tagName;
  if (host.notchWidth) {
    const hits = new Set();
    const start = (innerWidth - host.notchWidth) / 2;
    for (let x = start + 0.5; x < start + host.notchWidth; x += 2) {
      for (let y = 0.5; y < host.topInset; y += 2) {
        const hit = document.elementFromPoint(x, y)?.closest(target);
        if (hit) hits.add(label(hit));
      }
    }
    if (hits.size) issues.push('hardware notch covers ' + [...hits].join(', '));
  }
  const containers = 'main, section, nav, .scroll, .split, .card, .row, .item, form, .metrics, .prompts';
  for (const e of [root, ...root.querySelectorAll(containers + ', ' + target)]) {
    const box = e.getBoundingClientRect();
    if (!box.width || !box.height || e.closest('[hidden]')) continue;
    const boundary = e.closest('dialog, .scroll, main')?.getBoundingClientRect() || island;
    if (box.left < boundary.left - 1 || box.right > boundary.right + 1 ||
        (e.clientWidth && e.scrollWidth > e.clientWidth + 1 && !e.matches('input,textarea'))) {
      issues.push('horizontal overflow at ' + label(e) + ' (' + e.scrollWidth + '/' + e.clientWidth + ')');
    }
  }
  for (const audio of root.querySelectorAll('[data-edit="audio"]')) {
    if (audio.getClientRects().length && /(^|\D)0자/.test(audio.closest('.item').innerText)) {
      issues.push('audio-only row shows 0자');
    }
  }
  if (screen === 'edit' && /(^|\D)0자/.test(root.innerText)) issues.push('audio-only dialog shows 0자');
  if (screen === 'home' && host.maxWidth === 662) {
    const main = document.querySelector('main').getBoundingClientRect();
    for (const id of ['audio', 'text']) {
      const button = document.querySelector('#latest [data-edit="' + id + '"]');
      const box = button?.getBoundingClientRect();
      if (!box?.height || box.top < main.top - 1 || box.bottom > main.bottom + 1 ||
          !button.contains(document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2))) {
        issues.push('today’s ' + id + ' note is missing or obscured');
      }
    }
  }
  return [...new Set(issues)];
}

async function run(browser, colorScheme, width, notchWidth) {
  const host = { platform: 'macOS', notchWidth, topInset: notchWidth ? 32 : 0, maxWidth: width, maxHeight: 460 };
  const name = [colorScheme, width, 'notch' + notchWidth].join('-');
  const page = await browser.newPage({
    viewport: { width, height: 460 }, colorScheme, locale: 'ko-KR', timezoneId: 'Asia/Seoul',
    reducedMotion: 'reduce', serviceWorkers: 'block'
  });
  page.setDefaultTimeout(2500);
  const fail = message => {
    report.failures.push(name + ' ' + message);
    console.error('FAIL', name, message);
  };
  page.on('pageerror', error => fail(error.message));
  page.on('console', msg => { if (msg.type() === 'error') fail(msg.text()); });
  await page.route(/^https?:/, route => {
    fail('unexpected network request');
    return route.abort();
  });
  const click = selector => page.locator(selector).click();
  const check = (ok, message) => { if (!ok) fail(message); };
  const text = selector => page.locator(selector).innerText();
  const shot = async (screen, selector) => {
    await page.locator(selector).waitFor({ state: 'visible' });
    await page.mouse.move(0, 450);
    const file = name + '-' + screen + '.png';
    const buffer = await page.screenshot({ path: join(output, file), omitBackground: true, animations: 'disabled' });
    report.screenshots.push(file);
    const issues = await page.evaluate(inspect, { host, screen, png: buffer.toString('base64') });
    for (const issue of issues) fail(screen + ' ' + issue);
  };
  const step = async (label, action) => {
    try { await action(); }
    catch (error) { fail(label + ' ' + error.message.split('\n')[0]); }
  };
  const tab = id => click('nav [data-tab="' + id + '"]');
  const open = async empty => {
    await page.goto(url + (empty ? '?empty' : ''));
    await page.waitForFunction(() => !!document.querySelector('#todayCount').textContent);
    if (!empty) await shot('compact', '#expand');
    if (notchWidth) {
      // Try both exposed sides. Check immediately so a delayed hover cannot stand in for a click.
      const x = width / 2 + (empty ? -1 : 1) * (notchWidth / 2 + 10);
      await page.mouse.click(x, 19);
      const expanded = await page.evaluate(() => document.querySelector('#expand').getAttribute('aria-expanded') === 'true');
      check(expanded, 'the compact wing at x=' + x + ' did not open immediately');
      if (!expanded) await click('#expand > .row:first-child');
    } else await click('#expand > .row:first-child');
    await shot(empty ? 'empty' : 'home', '#home');
    check(await page.evaluate(() => !window.calls.some(m => m.op === 'record' && m.action !== 'recover')), 'expansion triggered recording');
    check(await page.evaluate(() => document.activeElement.id === 'quick'), 'click did not focus the composer');
  };
  try {
    await page.addInitScript(installBridge, host);
    await page.clock.setFixedTime(new Date('2026-12-19T20:15:00+09:00'));
    await open(false);
    if (width === 662 && !notchWidth) {
      await page.setViewportSize({width, height: 300});
      await page.evaluate(() => {
        Object.assign(window.teumHost, {maxHeight: 300, detached: true});
        window.dispatchEvent(new Event('teumHostChanged'));
      });
      check(await page.evaluate(() => {
        const bottom = document.querySelector('main').getBoundingClientRect().bottom;
        return ['#clock', '#progress'].every(selector => {
          const box = document.querySelector(selector).getBoundingClientRect();
          return box.top >= bottom || box.bottom <= bottom;
        });
      }), 'timeline labels are clipped at 662 × 300');
      await page.setViewportSize({width, height: 460});
      await page.evaluate(() => {
        Object.assign(window.teumHost, {maxHeight: 460, detached: false});
        window.dispatchEvent(new Event('teumHostChanged'));
      });
    }
    await step('composer', async () => {
      await page.locator('#quick').fill('작성 중인 메모');
      await page.keyboard.press('Shift+Enter');
      await page.keyboard.insertText('두 번째 줄');
      await page.evaluate(() => {
        window.dispatchEvent(new Event('teumHostChanged'));
        window.dispatchEvent(new Event('blur'));
      });
      check(await page.evaluate(() => document.activeElement.id === 'quick' && !document.querySelector('#panel').hidden),
        'host change or blur closed the focused composer');
    });
    await step('notes', async () => {
      await tab('notes');
      await shot('notes', '#results [data-edit="text"]');
      await click('#results [data-edit="audio"]');
      await shot('edit', '#editor[open] #audio');
      await click('#audio [data-action="play"]');
      check(await page.evaluate(() => window.calls.some(m => m.op === 'record' && m.action === 'play' &&
        m.name === 'synthetic.m4a')), 'audio play sent the wrong request');
      await click('#editor [data-action="cancel"]');
    });
    await step('search', async () => {
      await page.locator('#query').fill('우산');
      await page.waitForFunction(() => document.querySelectorAll('#results [data-edit]').length === 1);
      check((await text('#results')).includes('우산 챙기기'), 'search returned the wrong note');
      await page.locator('#query').fill('일치하지않는검색어');
      await page.locator('#results .empty').waitFor();
      check((await text('#results')).includes('일치하는 메모가 없어요'), 'incorrect no-results message');
      await page.keyboard.press('Escape');
      await page.locator('#results [data-edit="text"]').waitFor();
    });
    await step('calendar', async () => {
      await tab('calendar');
      await shot('calendar', '#onDay [data-edit="audio"]');
      await click('#dates [data-date="2026-12-17"]');
      check((await text('#onDay')).includes('이날 남긴 메모가 없어요'), 'incorrect empty date message');
      await click('#calendar [data-action="next"]');
      check((await text('#month')).includes('2027년 1월'), 'next month failed');
      await click('#calendar [data-action="today"]');
      check(await page.locator('#dates [aria-pressed="true"]').getAttribute('data-date') === today, 'today failed');
    });
    await step('D-Day', async () => {
      await tab('dday');
      await click('#days [data-day="trip"]');
      await shot('dday', '#deleteDay');
      check(await page.locator('#dayDate').inputValue() === '2026-12-26', 'D-Day selection failed');
      await click('#dayForm [data-action="resetDay"]');
      check(await page.locator('#dayTitle').inputValue() === '', 'D-Day reset failed');
    });
    await step('settings', async () => {
      await click('#menu');
      await shot('settings', '#settings #pair');
      await click('#settings [data-tab="trash"]');
      check((await text('#deleted')).includes('휴지통이 비어 있어요'), 'incorrect empty trash message');
      await tab('home');
      check(await page.locator('#quick').inputValue() === '작성 중인 메모\n두 번째 줄', 'lost composer draft across tabs');
      await click('#save');
      check((await text('#toast')).includes('저장하지 못했어요'), 'save error missing');
      check(await page.evaluate(() => document.activeElement.id === 'quick' &&
        document.activeElement.value === '작성 중인 메모\n두 번째 줄'), 'failed save discarded draft or focus');
      await click('header .voice');
      check((await text('#toast')).includes('마이크 사용을 허용해 주세요'), 'recording error missing');
      check(await page.locator('header .voice').isEnabled(), 'recording error left control disabled');
      await click('#collapse');
      await page.locator('#expand').waitFor();
    });
    await step('empty states', async () => {
      await open(true);
      check(/오늘의 메모\s*0/.test(await text('#todayCount')) &&
        (await text('#latest')).includes('감사한 일'), 'incorrect empty home count or prompts');
      await click('#latest [data-prompt="감사한 일"]');
      check(await page.evaluate(() => document.activeElement.id === 'quick' &&
        document.activeElement.value.includes('감사한 일')), 'prompt did not populate and focus the composer');
      await tab('notes');
      check((await text('#results')).includes('아직 메모가 없어요'), 'incorrect empty notes message');
      await tab('dday');
      check((await text('#days')).includes('기억하고 싶은 날을 추가하세요'), 'incorrect empty D-Day message');
    });
  } finally {
    await page.close();
  }
}

// Inspect the real file:// rendering, including the antialiased edges of the mark.
async function checkFoil(browser, scale) {
  const page = await browser.newPage({
    viewport: { width: 662, height: 460 }, deviceScaleFactor: scale, reducedMotion: 'no-preference',
    serviceWorkers: 'block'
  });
  const fail = message => {
    report.failures.push('foil ' + scale + 'x ' + message);
    console.error('FAIL foil', scale + 'x', message);
  };
  page.setDefaultTimeout(3000);
  page.on('pageerror', error => fail(error.message));
  page.on('console', msg => { if (msg.type() === 'error') fail(msg.text()); });
  await page.route(/^https?:/, route => { fail('unexpected network request'); return route.abort(); });
  try {
    await page.addInitScript(installBridge, { platform: 'macOS', maxWidth: 662, maxHeight: 460 });
    await page.goto(url);
    await page.waitForFunction(() => !!document.querySelector('#todayCount').textContent);
    // Wait until WebKit has decoded the local SVG mask and committed the initial layout.
    // On a fresh 2x context the first paint can still contain a placeholder raster.
    await page.evaluate(async () => {
      await document.fonts.ready;
      const image = new Image();
      image.src = document.querySelector('#markInk image').getAttribute('href');
      await image.decode();
      await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)));
    });
    for (const id of ['expand', 'brand']) {
      if (id === 'brand') {
        await page.locator('#expand').evaluate(button => button.click());
        await page.locator('#compact').waitFor({ state: 'hidden' });
      }
      const logo = page.locator('#' + id + ' .logo');
      const box = await logo.boundingBox();
      if (!box || box.width !== 16 || box.height !== 16) { fail(id + ' mark changed size'); continue; }
      const frames = {};
      for (const [name, time] of Object.entries({
        idle: 500, early: 1400, late: 1750, rest: 2500, repeat: 16400, reduced: 1400
      })) {
        if (name === 'reduced') await page.emulateMedia({ reducedMotion: 'reduce' });
        // Seek the real CSS animation, including its delay and iteration boundaries.
        const count = await logo.evaluate(async (element, ms) => {
          const animations = element.getAnimations({ subtree: true });
          for (const animation of animations) { animation.pause(); animation.currentTime = ms; }
          await Promise.all(animations.map(a => a.ready));
          await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)));
          return animations.length;
        }, time);
        if (name === 'reduced' && count) fail(id + ' animation runs with reduced motion');
        const file = 'foil-' + scale + 'x-' + id + '-' + name + '.png';
        frames[name] = (await logo.screenshot({ path: join(output, file) })).toString('base64');
      }
      const metrics = await page.evaluate(async images => {
        const canvas = document.createElement('canvas');
        const ctx = canvas.getContext('2d');
        const pixels = {};
        for (const [name, png] of Object.entries(images)) {
          const image = new Image();
          image.src = 'data:image/png;base64,' + png;
          await image.decode();
          canvas.width = image.width;
          canvas.height = image.height;
          ctx.drawImage(image, 0, 0);
          pixels[name] = ctx.getImageData(0, 0, image.width, image.height).data;
        }
        const results = {};
        for (const [name, data] of Object.entries(pixels)) {
          let ink = 0, tinted = 0, outside = 0, weight = 0, position = 0, delta = 0;
          for (let i = 0; i < data.length; i += 4) {
            const [r, g, b] = data.subarray(i, i + 3);
            const chroma = Math.max(r, g, b) - Math.min(r, g, b);
            if (Math.max(r, g, b) > 40) ink++;
            if (chroma > 6) {
              tinted++;
              weight += chroma;
              position += chroma * ((i / 4) % canvas.width);
              if (pixels.idle[i] < 5) outside++;
            }
            const ref = name === 'repeat' ? pixels.early : pixels.idle;
            for (let c = 0; c < 3; c++) delta = Math.max(delta, Math.abs(data[i + c] - ref[i + c]));
          }
          results[name] = { ink, tinted, outside, x: weight ? position / weight / canvas.width : 0, delta };
        }
        return results;
      }, frames);
      report.foil.push({ scale, id, frames: Object.keys(frames), metrics });
      for (const name of ['idle', 'rest', 'reduced']) {
        const m = metrics[name];
        if (m.ink < 25 * scale * scale || m.ink > 140 * scale * scale || m.tinted || m.delta > 2)
          fail(id + ' ' + name + ' is not the same monochrome mark');
      }
      for (const name of ['early', 'late', 'repeat']) {
        const m = metrics[name];
        if (m.outside || m.tinted < 3 * scale * scale) fail(id + ' ' + name + ' missing or leaking foil');
      }
      if (metrics.late.x - metrics.early.x < .2) fail(id + ' sheen did not move across the mark');
      if (metrics.repeat.delta > 3) fail(id + ' 15s recurrence differs');
      await page.emulateMedia({ reducedMotion: 'no-preference' });
    }
  } finally {
    await page.close();
  }
}

const browser = await webkit.launch();
try {
  if (!capture || foilOnly) for (const scale of [1, 2]) await checkFoil(browser, scale);
  if (!foilOnly) for (const scheme of ['dark', 'light']) {
    for (const [width, notch] of [[662, 0], [662, 180], [420, 180], [520, 0], [390, 0]]) {
      await run(browser, scheme, width, notch);
    }
  }
} finally {
  await browser.close();
  await writeFile(join(output, 'report.json'), JSON.stringify(report, null, 2) + '\n');
}
const foilFrames = report.foil.reduce((count, sample) => count + sample.frames.length, 0);
console.log(report.screenshots.length + ' screenshots, ' + foilFrames + ' foil frames, ' +
  report.failures.length + ' failures in ' + output);
if (report.failures.length && !capture) process.exitCode = 1;
