// Drive the packaged controls. Native code owns storage and UI updates.
(() => {
  const q = selector => document.querySelector(selector);
  const show = selector => q(selector) && q(selector).getClientRects().length;
  const click = selector => {
    const btn = q(selector);
    if (!show(selector) || btn.disabled) throw Error('Unavailable ' + selector);
    btn.focus({preventScroll: true});
    btn.click();
  };
  const input = (selector, value) => {
    const target = q(selector);
    if (!show(selector)) throw Error('Unavailable input ' + selector);
    target.focus({preventScroll: true});
    target.value = value;
    target.dispatchEvent(new Event('input', {bubbles: true}));
  };
  const title = '한강 자전거 여행';
  const note = '강을 따라 달리다 노을을 만났다.';
  const day = new Date();
  day.setDate(day.getDate() + 7);
  const date = [day.getFullYear(),String(day.getMonth()+1).padStart(2,'0'),String(day.getDate()).padStart(2,'0')].join('-');
  const positions = ['#island', 'nav [data-tab="dday"]','#onDay .entry','#dayTitle','#dayDate',
    '#dayForm [type="submit"]','#days .dayItem','#days .dayItem b','#nearest','#nearest strong','#latest .entry'];
  let f = -2;
  window.recordTeumStep = () => {
    if (f === -2) {
      if (!q('#yearGrid button') || !show('#expand')) return 'wait';
      click('#expand');
      f++;
      return 'wait';
    }
    if (f === -1) {
      if (!q('#compact').hidden || !show('#panel') || innerWidth !== 662 || innerHeight !== 460) return 'wait';
      click('nav [data-tab="calendar"]');
      f++;
      return 'wait';
    }
    if (f === 0 && (!show('#onDay') || !q('#onDay').textContent.includes(note))) return 'wait';
    if (f === 171) return 'done';
    let mark = '';
    if (f === 0) mark = 'calendar';
    if (f === 31) {
      click('nav [data-tab="dday"]');
      mark = 'open-form';
    }
    if (f === 36 && (!show('#dayTitle') || q('#days .dayItem'))) throw Error('Expected a new calendar event');
    if (f === 44) {
      q('#dayTitle').focus({preventScroll:true});
      mark = 'focus-title';
    }
    const hits = [48,50,52,55,57,59,61,64,66];
    const index = hits.indexOf(f);
    if (index >= 0) {
      input('#dayTitle',title.slice(0,index+1));
      mark = 'type-' + (index + 1);
    }
    if (f === 72) {
      input('#dayDate',date);
      q('#dayDate').dispatchEvent(new Event('change', {bubbles:true}));
      mark = 'set-date';
    }
    if (f === 76) {
      if (q('#dayTitle').value !== title || q('#dayDate').value !== date || q('#dayForm [type="submit"]').disabled) {
        throw Error('Title/date did not reach the form');
      }
      mark = 'form-filled';
    }
    if (f === 104) {
      click('#dayForm [type="submit"]');
      mark = 'save';
    }
    if (f === 105) {
      if (!show('#days .dayItem') || q('#dayForm').hasAttribute('aria-busy')) return 'wait';
      if (!q('#days').textContent.includes(title) || q('#days .dayItem b').textContent !== 'D-7' ||
          q('#days .dayItem small').textContent !== date || document.querySelectorAll('#days .dayItem').length !== 1)
        throw Error('Unexpected D-Day result');
      mark = 'saved-d7';
    }
    if (f === 137) {
      click('nav [data-tab="home"]');
      mark = 'open-home';
    }
    if (f === 141) {
      if (!show('#nearest') || !q('#nearest').textContent.includes(title) || q('#nearest strong').textContent !== 'D-7' ||
          !q('#latest').textContent.includes(note)) throw Error('Expected D-7 and the journal on the home screen');
      mark = 'home-d7-and-note';
    }
    const rects = {};
    for (const sel of positions) {
      if (!show(sel)) continue;
      const elem = q(sel), r = elem.getBoundingClientRect();
      rects[sel] = [r.x, r.y, r.width, r.height].map(n => Math.round(n*100)/100);
    }
    return JSON.stringify({frame:f++, mark, rects, viewport:[innerWidth,innerHeight], dpr:devicePixelRatio,
      tab:q('nav [aria-current="page"]').dataset.tab, date, web_ms:Math.round(performance.now())});
  };
  return 'ready';
})();
