// Runs in the real desktop WebKit view. Drive the controls only. The app's
// ordinary native bridge, engine and renderer own all data and UI changes.
(() => {
  const find = selector => document.querySelector(selector);
  const click = selector => {
    const element = find(selector);
    if (!element || element.disabled || !element.getClientRects().length) {
      throw new Error('Unavailable control ' + selector);
    }
    element.click();
  };
  const input = (selector, text) => {
    const el = find(selector);
    el.focus();
    el.value = text;
    el.dispatchEvent(new Event('input', {bubbles: true}));
  };
  const note = '산책길에서 들은 빗소리를 곡으로 남겨보기';
  const trip = '제주 여행';
  let tick = 0;
  window.recordTeumStep = () => {
    // Waiting for native replies does not advance the story.
    if (!find('#yearGrid button')) return 'wait';
    if (tick === 6) click('#expand');
    if (tick === 10 && (find('#compact').hidden === false || find('#panel').hidden)) return 'wait';
    if (tick >= 23 && tick < 23 + note.length) input('#quick', note.slice(0, tick - 22));
    if (tick === 49) click('#save');
    if (tick === 51 && !find('#latest').textContent.includes(note)) return 'wait';
    if (tick === 63) click('nav [data-tab="notes"]');
    if (tick === 69) input('#query', '산');
    if (tick === 71) input('#query', '산책');
    if (tick === 74 && (document.querySelectorAll('#results .entry').length !== 1 ||
                       !find('#results').textContent.includes(note))) return 'wait';
    if (tick === 81) click('#results [data-edit]');
    if (tick === 90) click('#shareNote');
    if (tick === 92 && !find('#shareStatus').textContent.includes('이미지 복사 완료')) return 'wait';
    if (tick === 104) click('#editor [data-action="cancel"]');
    if (tick === 106 && find('#editor').open) return 'wait';
    if (tick === 108) click('nav [data-tab="home"]');
    if (tick === 115) click('#pasteQuick');
    if (tick === 117 && !find('#quickImages img')) return 'wait';
    if (tick === 125) click('#quickImages .picture button');
    if (tick === 139) click('#preview button');
    if (tick === 144) click('#save');
    if (tick === 146 && (!find('#latest').textContent.includes('첨부 1') || find('#quickImages img'))) return 'wait';
    if (tick === 151) click('#latest [data-edit]');
    if (tick === 153 && !find('#editImages img')) return 'wait';
    if (tick === 165) click('#editor [data-action="cancel"]');
    if (tick === 170) click('nav [data-tab="calendar"]');
    if (tick === 184) click('nav [data-tab="dday"]');
    if (tick >= 190 && tick < 190 + trip.length) input('#dayTitle', trip.slice(0, tick - 189));
    if (tick === 197) {
      const date = new Date();
      date.setDate(date.getDate() + 14);
      input('#dayDate', [date.getFullYear(), String(date.getMonth() + 1).padStart(2,'0'),
        String(date.getDate()).padStart(2,'0')].join('-'));
    }
    if (tick === 202) click('#dayForm [type="submit"]');
    if (tick === 204 && !find('#days').textContent.includes(trip)) return 'wait';
    if (tick === 214) click('#menu');
    if (tick === 216 && !find('#pair').getClientRects().length) return 'wait';
    if (tick === 230) click('nav [data-tab="home"]');
    if (tick === 232 && !find('#nearest').textContent.includes(trip)) return 'wait';
    if (tick === 246) click('#collapse');
    return tick++ >= 255 ? 'done' : 'capture';
  };
  return 'ready';
})();
