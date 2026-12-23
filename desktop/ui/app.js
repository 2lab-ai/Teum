'use strict';

// Only the two native shells handle files, credentials, networking and sound.
// Keep editor drafts outside the state snapshot so an incoming sync is safe.
const $ = id => document.getElementById(id);
const all = selector => [...document.querySelectorAll(selector)];
const icon = id => '<svg aria-hidden="true"><use href="#' + id + '"/></svg>';
const escapeHTML = value => String(value).replace(/[&<>"']/g, c =>
  ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const pad = n => String(n).padStart(2, '0');
const dayOf = d => [d.getFullYear(), pad(d.getMonth() + 1), pad(d.getDate())].join('-');
const dayDate = day => new Date(day + 'T12:00:00');
const today = () => dayOf(new Date());
const clock = d => pad(d.getHours()) + ':' + pad(d.getMinutes());
const dateLabel = day => dayDate(day).toLocaleDateString('ko-KR', {
  ...(day.slice(0, 4) === today().slice(0, 4) ? {} : { year: 'numeric' }),
  month: 'long', day: 'numeric', weekday: 'short'
});
const empty = label => '<p class="empty">' + label + '</p>';
const pending = new Map();
let requestId = 0;
function native(op, args = {}) {
  return new Promise((resolve, reject) => {
    const bridge = window.webkit?.messageHandlers?.teum;
    if (!bridge) return reject(new Error('Teum 앱에서 열어 주세요.'));
    const id = ++requestId;
    pending.set(id, { resolve, reject });
    try {
      bridge.postMessage(JSON.stringify({ ...args, op, id }));
    } catch (error) {
      pending.delete(id);
      reject(error);
    }
  });
}
window.teumReply = (id, result) => {
  const job = pending.get(id);
  if (!job) return;
  pending.delete(id);
  if (!result || result.error || result.ok === false) {
    const error = new Error(result?.error || '요청을 처리할 수 없어요.');
    if (result?.code) error.code = result.code;
    job.reject(error);
  } else job.resolve(result);
};
let toastTimer;
function notify(message, stay = false) {
  const box = $('toast');
  clearTimeout(toastTimer);
  if (!stay && !box.hidden && box.dataset.stay === 'true') {
    message = box.textContent + ' ' + message;
    stay = true;
  }
  box.dataset.stay = stay;
  box.textContent = message;
  box.hidden = false;
  if (!stay) toastTimer = setTimeout(() => { box.hidden = true; }, 3600);
}
// Nobody is waiting for a message that Teum starts by itself. It stays until the person uses the open panel.
// The click that opens the panel comes before anyone could read it.
for (const type of ['pointerdown', 'keydown']) addEventListener(type, () => {
  if (opened && $('toast').dataset.stay === 'true') $('toast').hidden = true;
}, true);
function report(error) {
  if ($('editor').open) {
    $('editError').textContent = error.message;
    $('editError').hidden = false;
  } else notify(error.message);
}
const run = task => task.catch(report);

// Grow the backing window once. Shrink it only after settling.
const island = $('island'), panel = $('panel'), compact = $('compact');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
let opened = false, pinned = false, frame, hoverTimer, size;
let pose = { width: 240, height: 38, reveal: 0 };
function draw({ width: w, height: h, reveal: r }) {
  pose = { width: w, height: h, reveal: r };
  island.style.width = w + 'px';
  island.style.height = h + 'px';
  $('silhouette').firstElementChild.setAttribute('d', TeumIslandGeometry.shapePath(w, h, r, size.detached));
  compact.style.opacity = Math.max(0, 1 - 4 * r);
  panel.style.opacity = Math.min(1, Math.max(0, (r - .45) / .49));
  panel.style.setProperty('--scale', 1 - .058 * (1-r) * Math.cos(Math.PI * r));
  panel.style.clipPath = TeumIslandGeometry.panelClip(size.open.width, size.open.height, w, h, r, size.detached);
}
function resize({width, height}) {
  run(native('window', { action: 'resize', width, height: height + 6 }));
}
function setupScreen() {
  cancelAnimationFrame(frame);
  const { notchWidth = 0, topInset = 0, maxWidth = 662, maxHeight = 460, detached = false } = window.teumHost || {};
  const head = Math.max(38, topInset);
  size = {
    detached,
    closed: { width: Math.min(240 + notchWidth, maxWidth), height: head, reveal: 0 },
    open: { width: Math.min(662, maxWidth), height: Math.min(460, maxHeight) - 6, reveal: 1 }
  };
  document.documentElement.style.setProperty('--head', head + 'px');
  island.classList.toggle('detached', detached);
  updatePlaceholder();
  // A centered notch divides the top row into two independent usable areas.
  const wing = (size.closed.width - notchWidth) / 2;
  compact.classList.toggle('notched', notchWidth > 0);
  compact.style.setProperty('--notch', notchWidth + 'px');
  compact.style.setProperty('--wing', wing + 'px');
  compact.classList.toggle('narrow', wing < 112);
  compact.classList.toggle('tight', wing < 92);
  panel.classList.toggle('below-notch', notchWidth > 0 && (size.open.width - notchWidth) / 2 < 216);
  compact.style.width = size.closed.width + 'px';
  panel.style.width = size.open.width + 'px';
  panel.style.height = size.open.height + 'px';
  compact.hidden = opened;
  panel.hidden = !opened;
  const end = opened ? size.open : size.closed;
  draw(end);
  if (window.teumHost) resize(end);
}
function present(open, pin = true) {
  clearTimeout(hoverTimer);
  if (!open && document.querySelector('dialog[open]')) return;
  pinned = open && pin;
  if (open === opened) return;
  opened = open;
  if (!open) { document.activeElement.blur(); if (tab === 'settings') resetSetup(); }
  cancelAnimationFrame(frame);
  const start = pose, end = open ? size.open : size.closed;
  const duration = Math.max(65, Math.round((open ? 225 : 175) * Math.sqrt(Math.abs(end.reveal - start.reveal))));
  const began = performance.now();
  compact.hidden = panel.hidden = false;
  compact.inert = open;
  panel.inert = !open;
  $('expand').setAttribute('aria-expanded', String(open));
  if (open) {
    resize(end);
    run(refresh(true));
  }
  function tick(now) {
    const t = reduced.matches ? 1 : Math.min(1, Math.max(0, now - began) / duration);
    const c = (1-t) ** 3, lag = c * t * 1.65;
    draw({
      width: end.width + (start.width - end.width) * (open ? c : c + lag),
      height: end.height + (start.height - end.height) * (open ? c + lag * .4 : c),
      reveal: end.reveal + (start.reveal - end.reveal) * c
    });
    if (t < 1) frame = requestAnimationFrame(tick);
    else {
      compact.hidden = open;
      panel.hidden = !open;
      if (!open) resize(end);
    }
  }
  tick(began);
}
window.addEventListener('teumHostChanged', setupScreen);
island.addEventListener('mouseenter', () => {
  clearTimeout(hoverTimer);
  if (!opened) hoverTimer = setTimeout(() => present(true, false), 300);
});
island.addEventListener('mouseleave', () => {
  clearTimeout(hoverTimer);
  if (!pinned && opened) hoverTimer = setTimeout(() => {
    if (!pinned && !document.activeElement.matches('input,textarea')) present(false);
  }, 500);
});
island.addEventListener('mousedown', () => { if (opened) pinned = true; });
window.addEventListener('blur', () => {
  if (!document.activeElement.matches('input,textarea') && tab !== 'settings') present(false);
});
$('expand').onclick = () => {
  present(true);
  if (tab === 'home') $('quick').focus({preventScroll: true});
};
compact.querySelector('.voice').onmouseenter = () => clearTimeout(hoverTimer);
$('collapse').onclick = () => present(false);

let state, tab = 'home', previous = 'home', selected = today(), dayId;
let syncing = false, syncTimer, lastSynced, syncError, queryTimer, queryVersion = 0;
const visibleNotes = () => state.notes.filter(n => n.deletedAt == null);
function renderConnection() {
  const linked = !!state.repo;
  $('pair').hidden = linked;
  $('connected').hidden = !linked;
  $('syncNow').hidden = !linked;
  $('repository').textContent = state.repo || '';
  const status = syncing ? '동기화 중…' : syncError || (state.pending ? '전송 대기 중' :
    lastSynced ? '마지막 동기화 ' + clock(lastSynced) : '연결됨');
  $('syncStatus').textContent = status;
  $('syncNow').title = status;
  $('syncNow').classList.toggle('busy', syncing);
  $('syncNow').classList.toggle('failed', !!syncError);
  for (const button of all('#connected button, #syncNow')) button.disabled = syncing;
  if (linked && (setupToken || !$('setupPacket').hidden || $('accessToken').value)) resetSetup();
  if (!linked && !$('tokenForm').hidden) showTokenForm(false);
}
function apply(snapshot) {
  if (!Array.isArray(snapshot.notes) || !snapshot.stats) throw new Error('메모를 불러오지 못했어요.');
  state = snapshot;
  renderConnection();
  displayClock();
  render();
}
async function refresh(onOpen = false) {
  apply(await native('state'));
  if (onOpen && state.repo) {
    nextCheck = Date.now() + 10000;
    await synchronize();
  }
}
async function synchronize(op = 'sync', args = {}) {
  if (syncing || (op === 'sync' && !state?.repo)) return;
  clearTimeout(syncTimer);
  const before = syncError;
  syncing = true;
  syncError = null;
  renderConnection();
  try {
    const result = await native(op, args);
    lastSynced = result.repo ? new Date() : null;
    apply(result);
    if (op !== 'sync') notify(op === 'githubToken' ? '토큰을 교체했어요.' :
      result.repo ? '기기를 연결했어요.' : '연결을 해제했어요.');
  } catch (error) {
    // A refused replacement leaves the saved connection and its status as they were.
    syncError = op === 'githubToken' && error.code !== 'githubTokenReplaced' ? before : error.message;
    if (error.code === 'githubTokenExpired' && $('tokenForm').hidden) showTokenForm(true);
    throw error;
  } finally {
    syncing = false;
    renderConnection();
  }
}
async function change(op, data) {
  apply(await native(op, data));
  if (state.repo && ['save','trash','restore','purge'].includes(op)) {
    clearTimeout(syncTimer);
    syncTimer = setTimeout(() => run(synchronize()), 1300);
  }
}
$('syncNow').onclick = () => run(synchronize());
// Credentials live only for this panel session. Never restore them from a sync snapshot.
let setupToken = '', account, selectedBackup = '', newWords = '', setupGeneration = 0, setupRetryHandler = null;
function concealWords() {
  $('createdWords').replaceChildren();
  $('createdWords').hidden = true;
  $('showWords').setAttribute('aria-expanded','false');
  $('showWords').textContent = '복구 문구 20단어 보기';
}
window.addEventListener('blur', concealWords);
let setupErrorCode = '';
function setupMessage(text = '', retry = null, code = '') {
  setupErrorCode = code;
  $('setupMessage').textContent = text;
  $('setupMessage').hidden = !text;
  setupRetryHandler = retry;
  $('setupErrorActions').hidden = !retry && !code;
  $('setupRetry').hidden = !retry;
  $('setupChangeToken').textContent = code === 'githubCreateRecover' ? '기존 백업 찾기' : '토큰 바꾸기';
  if (text && tab === 'settings') $('setupMessage').scrollIntoView({block:'nearest'});
}
$('setupRetry').onclick = () => {
  const retry = setupRetryHandler;
  if (retry) run(retry());
};
$('setupChangeToken').onclick = () => {
  if (setupErrorCode !== 'githubCreatePending' || !newWords || !selectedBackup) return resetSetup();
  setupToken = '';
  concealWords();
  $('pendingTokenForm').querySelector('.repoTitle').textContent = selectedBackup;
  showSetup('pendingTokenForm');
  $('pendingToken').focus();
};
$('pendingTokenForm').onsubmit = event => {
  event.preventDefault();
  const token = $('pendingToken').value.trim();
  if (!token || !account || !selectedBackup || !newWords || !$('keptWords').checked) return;
  setupToken = token;
  $('pendingToken').value = '';
  showSetup('setupCreate');
  $('setupCreate').requestSubmit();
};
function tokenMessage(text = '') {
  $('tokenMessage').textContent = text;
  $('tokenMessage').hidden = !text;
}
function showTokenForm(visible) {
  $('tokenForm').hidden = !visible;
  $('replaceToken').setAttribute('aria-expanded', String(visible));
  $('newToken').value = '';
  tokenMessage();
}
$('replaceToken').onclick = () => {
  showTokenForm($('tokenForm').hidden);
  $('tokenForm').scrollIntoView({block:'nearest'});
};
// Issuing a token leaves this window, so keep the form open and drop only its value.
window.addEventListener('blur', () => { $('newToken').value = $('pendingToken').value = ''; });
$('tokenForm').onsubmit = event => {
  event.preventDefault();
  const token = $('newToken').value.trim();
  if (!token || syncing) return;
  tokenMessage('새 토큰을 확인하는 중…');
  run(synchronize('githubToken', {token}).then(() => showTokenForm(false), error => {
    if (error.code === 'githubTokenReplaced') showTokenForm(false);
    if ($('tokenForm').hidden) throw error;
    tokenMessage(error.message);
    $('tokenMessage').scrollIntoView({block:'nearest'});
  }));
};
function showSetup(name) {
  setupMessage();
  for (const step of all('#pair > div, #pair > form')) step.hidden = step.id !== name;
  if (name !== 'setupCreate' && name !== 'pendingTokenForm') {
    newWords = '';
    concealWords();
    $('keptWords').checked = false;
    $('keptWords').disabled = true;
    $('setupCreate').querySelector('[type=submit]').disabled = true;
  }
  if (name !== 'setupRecover') $('recoveryWords').value = '';
  if (tab === 'settings') document.querySelector('main').scrollTop = 0;
}
function resetSetup() {
  ++setupGeneration;
  setupToken = selectedBackup = '';
  account = null;
  $('pair').removeAttribute('aria-busy');
  for (const el of all('#pair > div, #pair > form')) el.inert = false;
  for (const form of all('#pair form')) form.reset();
  $('backupList').replaceChildren();
  $('accounts').textContent = $('unavailable').textContent = '';
  for (const title of all('#pair .repoTitle')) title.textContent = '';
  $('tokenScope').open = false;
  showTokenForm(false);
  showSetup('setupStart');
}
async function setupJob(message, work, retry = null) {
  if ($('pair').hasAttribute('aria-busy') || syncing || state?.repo) return;
  const generation = ++setupGeneration;
  const current = () => generation === setupGeneration;
  const busy = value => {
    if (value) $('pair').setAttribute('aria-busy','true');
    else $('pair').removeAttribute('aria-busy');
    for (const step of all('#pair > div, #pair > form')) step.inert = value;
  };
  busy(true);
  setupMessage(message);
  try {
    await work(current);
  } catch (error) {
    if (current()) {
      const recover = error.code === 'githubCreateRecover';
      if (recover) {
        $('keptWords').checked = false;
        $('keptWords').disabled = true;
        $('setupCreate').querySelector('[type=submit]').disabled = true;
        $('showWords').disabled = true;
        concealWords();
        newWords = '';
      }
      setupMessage(error.message, recover ? null : retry, error.code);
    }
  } finally {
    if (current()) {
      busy(false);
      if ($('setupMessage').textContent === message) setupMessage();
    }
  }
}
$('usePacket').onclick = () => showSetup('setupPacket');
for (const back of all('[data-back]')) back.onclick = () => {
  if (back.dataset.back === 'setupStart') resetSetup();
  else showSetup(back.dataset.back);
};
$('findBackups').onsubmit = event => {
  event.preventDefault();
  const token = $('accessToken').value.trim();
  if (!token) return setupMessage('복사한 GitHub 토큰을 붙여넣으세요.');
  run(setupJob('비공개 백업을 찾는 중…', async current => {
    const result = await native('githubDiscover', {token});
    if (!current()) return;
    setupToken = token;
    $('accessToken').value = '';
    account = result;
    $('accounts').textContent = '@' + result.login + ' · 내 백업 ' + result.repositories.length + '개';
    $('unavailable').textContent = result.unavailable ? '사용할 수 없는 저장소 ' + result.unavailable + '개가 있어요. 방금 만든 백업이면 잠시 뒤 다시 찾아 보세요. 계속 보이지 않으면 토큰 권한을 확인하세요.' :
      result.repositories.length ? '' : '기존 백업이 있다면 토큰이 해당 저장소를 읽고 쓸 수 있는지 확인하세요.';
    $('backupList').replaceChildren();
    for (const name of result.repositories) {
      const button = document.createElement('button');
      button.innerHTML = '<span>' + escapeHTML(name) + '</span>' + icon('next');
      button.onclick = () => {
        selectedBackup = name;
        $('setupRecover').querySelector('.repoTitle').textContent = name;
        showSetup('setupRecover');
        $('recoveryWords').focus();
      };
      $('backupList').append(button);
    }
    showSetup('setupChoose');
  }));
};
$('createBackup').onclick = () => run(setupJob('복구 문구 준비 중…', async current => {
  const next = await native('githubPrepare');
  if (!current()) return;
  newWords = next.seed;
  $('showWords').disabled = false;
  selectedBackup = account.login + '/' + next.name;
  $('setupCreate').querySelector('.repoTitle').textContent = selectedBackup;
  showSetup('setupCreate');
}));
$('showWords').onclick = () => {
  if (!$('createdWords').hidden) return concealWords();
  $('createdWords').textContent = newWords;
  $('createdWords').hidden = false;
  $('showWords').textContent = '복구 문구 가리기';
  $('showWords').setAttribute('aria-expanded','true');
  $('keptWords').disabled = false;
};
$('keptWords').onchange = () => {
  $('setupCreate').querySelector('[type=submit]').disabled = !$('keptWords').checked;
};
for (const creating of [false,true]) {
  $(creating ? 'setupCreate' : 'setupRecover').onsubmit = event => {
    event.preventDefault();
    if (creating && ($('keptWords').disabled || !$('keptWords').checked)) return;
    const seed = creating ? newWords : $('recoveryWords').value.trim();
    if (!seed || !account || !selectedBackup) return;
    concealWords();
    const start = () => setupJob(creating ? '새 비공개 백업을 만드는 중…' : '백업을 확인하고 합치는 중…', async () => {
      await synchronize(creating ? 'githubCreate' : 'githubConnect',
        {token:setupToken, login:account.login, repo:selectedBackup, seed, confirmed:true});
    }, creating ? start : null);
    run(start());
  };
}
$('packet').onchange = () => { $('packetName').textContent = $('packet').files[0]?.name || ''; };
$('setupPacket').onreset = () => { $('packetName').textContent = ''; };
$('setupPacket').onsubmit = event => {
  event.preventDefault();
  run(setupJob('백업을 확인하는 중…', async current => {
    const file = $('packet').files[0];
    if (!file || file.size > 65536 || !file.name.endsWith('.teum-link')) throw new Error('.teum-link 파일을 선택하세요.');
    const code = $('code').value.replace(/[\s-]/g, '');
    if (!/^[a-z0-9]{26}$/i.test(code)) throw new Error('연결 코드 26자리를 확인해 주세요.');
    const packet = await file.text();
    if (!current()) return;
    $('code').value = '';
    await synchronize('connect', { packet, code });
  }));
};
// A closed panel saves network and keychain work. Opening it already forces a refresh.
let nextCheck = 0;
setInterval(() => {
  if (!state?.repo || syncing || Date.now() < nextCheck) return;
  nextCheck = Date.now() + (syncError ? 60000 : opened ? 10000 : 300000);
  run(synchronize('sync', { probe: true }));
}, 10000);

function displayClock() {
  const now = new Date();
  const pct = Math.floor((now.getHours() * 60 + now.getMinutes()) * 100 / 1440);
  $('miniTime').textContent = $('clock').textContent = clock(now);
  if (!recording) $('miniProgress').textContent = pct + '%';
  $('progress').innerHTML = pct + '<small>%</small>';
}
let minute = new Date().getMinutes(), lastDay = today();
setInterval(() => {
  const next = new Date().getMinutes();
  if (minute === next && today() === lastDay) return;
  if (lastDay !== today() && selected === lastDay) selected = today();
  lastDay = today();
  minute = next;
  displayClock();
  if (minute % 15 === 0 || !state) run(refresh());
}, 10000);

function noteRow(n, deleted = false) {
  const id = escapeHTML(n.id);
  const status = n.audio ? audioStatus(n) : '';
  const statusLabel = n.audio ? audioStatusLabel(status) : '';
  const preview = escapeHTML(n.text.trim() || (n.audio ? statusLabel || n.audioTranscript || '음성 메모' : '첨부 메모'));
  const time = deleted ? escapeHTML(n.day) : clock(new Date(n.date));
  const content = '<time>' + time + '</time><span class="truncate">' + preview + '</span>';
  const meta = [n.text.trim() && statusLabel, n.mediaCount && '첨부 ' + n.mediaCount,
    n.charCount && !statusLabel && n.charCount + '자'].filter(Boolean);
  if (deleted) return '<div class="row item"><div class="row entry">' + content + '</div>' +
    '<button data-restore="' + id + '">복원</button><button class="danger" data-purge="' + id + '">영구 삭제</button></div>';
  return '<div class="row item"><button class="entry" data-edit="' + id + '">' + content + '</button>' +
    (n.audio && n.audioDuration ? '<span class="audio-meta">' + durationLabel(n.audioDuration) + '</span>' : '') +
    (n.audio ? '<button class="icon" data-play="' + id + '" aria-label="녹음 재생">' + icon('play') + '</button>' : '') +
    (meta.length ? '<span class="meta">' + meta.join(' · ') + '</span>' : '') + '</div>';
}
function renderYear() {
  const day = today(), year = Number(day.slice(0,4));
  const notes = new Set(visibleNotes().map(n => n.day));
  const days = new Map(state.ddays.map(d => [d.day,d.title]));
  const start = Date.UTC(year,0,1), length = (Date.UTC(year+1,0,1) - start) / 86400000;
  const elapsed = (Date.parse(day + 'T00:00:00Z') - start) / 86400000;
  // Grid by weekday. A leap year that begins on Saturday occupies 54 columns.
  const offset = new Date(start).getUTCDay();
  const grid = $('yearGrid');
  grid.style.gridTemplateColumns = 'repeat(' + Math.ceil((offset + length)/7) + ',minmax(0,1fr))';
  let total = 0;
  grid.innerHTML = '<i></i>'.repeat(offset) + Array.from({length}, (_,i) => {
    const date = new Date(start + i * 86400000).toISOString().slice(0,10);
    const logged = notes.has(date);
    if (logged) total++;
    const label = date + (logged ? ' · 기록 있음' : '') + (days.has(date) ? ' · ' + days.get(date) : '');
    const cls = [date < day ? 'past' : date === day ? 'today' : '', logged ? 'written' : '',
      days.has(date) ? 'special' : ''].join(' ');
    return '<button data-date="' + date + '" title="' + escapeHTML(label) + '" aria-label="' +
      escapeHTML(label) + '" tabindex="' + (date === day ? 0 : -1) + '" class="' + cls + '"></button>';
  }).join('');
  $('yearHeading').textContent = year + '년';
  $('logged').textContent = total;
  $('remaining').textContent = length - elapsed - 1;
  $('yearStats').textContent = total + ' / ' + length + '일 기록';
  $('voiceStreak').textContent = state.stats.voiceStreak ? '녹음 ' + state.stats.voiceStreak + '일 연속' : '';
}
$('yearGrid').onkeydown = event => {
  const move = {ArrowLeft:-7,ArrowRight:7,ArrowDown:1,ArrowUp:-1}[event.key];
  if (!move) return;
  event.preventDefault();
  const days = all('#yearGrid button');
  const next = days[days.indexOf(event.target) + move];
  if (next) { event.target.tabIndex = -1; next.tabIndex = 0; next.focus(); }
};
function renderHome() {
  renderYear();
  const notes = visibleNotes().filter(n => n.day === today());
  const counts = new Array(96).fill(0);
  for (const note of notes) {
    const d = new Date(note.date);
    counts[4 * d.getHours() + Math.floor(d.getMinutes() / 15)]++;
  }
  const slot = state.stats.slot;
  $('slots').setAttribute('aria-label', '하루 96칸 중 ' + slot + '칸 경과, 메모 ' + notes.length + '개');
  $('slots').innerHTML = counts.map((n, i) => {
    const label = pad(Math.floor(i / 4)) + ':' + pad(i % 4 * 15) + (n ? ' · 메모 ' + n + '개' : '');
    return '<i class="' + (i < slot ? 'past' : i === slot ? 'now' : '') + (n ? ' written' : '') +
      '" title="' + label + '"></i>';
  }).join('');
  $('streak').textContent = state.stats.current;
  const next = state.ddays.find(d => d.day >= today()) || state.ddays[state.ddays.length - 1];
  $('nearest').innerHTML = next ? '<span class="truncate">' + escapeHTML(next.title) + '</span><strong>' +
    escapeHTML(next.label) + '</strong>' : icon('plus') + '기념일 추가';
  $('todayCount').innerHTML = '오늘의 메모 <span>' + notes.length + '</span>';
  $('latest').innerHTML = notes.length ? notes.slice(0, 2).map(n => noteRow(n)).join('') :
    '<div class="prompts">' +
    ['감사한 일','해낸 일','배운 것','지금 기분'].map(t => '<button data-prompt="' + t + '">' + t + '</button>').join('') + '</div>';
}
async function search() {
  const version = ++queryVersion;
  const query = $('query').value.trim();
  const results = query ? (await native('search', {query})).notes.filter(n => n.deletedAt == null) : visibleNotes();
  if (version !== queryVersion || query !== $('query').value.trim()) return;
  let day;
  $('results').innerHTML = results.map(n => {
    const heading = n.day !== day ? '<h2>' + dateLabel(n.day) + '</h2>' : '';
    day = n.day;
    return heading + noteRow(n);
  }).join('') || empty(query ? '일치하는 메모가 없어요.' : '아직 메모가 없어요.');
}
$('query').oninput = () => {
  clearTimeout(queryTimer);
  queryTimer = setTimeout(() => run(search()), 130);
};

function renderCalendar() {
  const date = dayDate(selected);
  const year = date.getFullYear(), month = date.getMonth();
  const offset = new Date(year, month, 1).getDay();
  const length = new Date(year, month + 1, 0).getDate();
  const notes = visibleNotes();
  const marked = new Set(notes.map(n => n.day));
  $('month').textContent = year + '년 ' + (month + 1) + '월';
  $('dates').innerHTML = [...'일월화수목금토'].map(w => '<span>' + w + '</span>').join('') +
    '<i></i>'.repeat(offset) + Array.from({length}, (_, i) => {
      const day = dayOf(new Date(year, month, i + 1));
      return '<button data-date="' + day + '" aria-pressed="' + (day === selected) + '" class="' +
        (day === today() ? 'today ' : '') + (marked.has(day) ? 'hasNote' : '') + '">' + (i + 1) + '</button>';
    }).join('');
  $('record').innerHTML = '<span>연속 ' + state.stats.current + '일</span><span>최장 ' + state.stats.longest + '일</span>';
  $('chosen').textContent = dateLabel(selected);
  $('onDay').innerHTML = notes.filter(n => n.day === selected).map(n => noteRow(n)).join('') || empty('이날 남긴 메모가 없어요.');
  updatePlaceholder();
}
function updatePlaceholder() {
  const narrow = size.open.width < 390;
  $('quick').placeholder = tab === 'calendar' ? dateLabel(selected) + (narrow ? ' 메모' : '에 메모 남기기') :
    narrow ? '메모 남기기' : '지금 떠오른 생각을 적어보세요';
}
function renderDays() {
  $('days').innerHTML = state.ddays.map(d => '<button class="dayItem" data-day="' + escapeHTML(d.id) +
    '" aria-pressed="' + (dayId === d.id) + '"><span class="truncate">' + escapeHTML(d.title) +
    '<small>' + escapeHTML(d.day) + '</small></span><b>' + escapeHTML(d.label) + '</b></button>').join('') ||
    empty('기억하고 싶은 날을 추가하세요.');
  $('dayHeading').textContent = dayId ? 'D-Day 수정' : 'D-Day 추가';
  $('dayCalendar').hidden = $('deleteDay').hidden = !dayId;
  $('dayForm').querySelector('[data-action="resetDay"]').hidden = !dayId;
  updateDaySave();
}
function selectDay(day) {
  dayId = day?.id;
  $('dayDate').value = day?.day || today();
  $('dayTitle').value = day?.title || '';
  renderDays();
  if (day) $('dayForm').scrollIntoView({block: 'nearest'});
}
function updateDaySave() {
  const form = $('dayForm');
  form.querySelector('[type=submit]').disabled = form.hasAttribute('aria-busy') ||
    !$('dayTitle').value.trim() || !$('dayDate').value;
}
$('dayForm').oninput = updateDaySave;
$('dayForm').onsubmit = event => {
  event.preventDefault();
  const button = $('dayForm').querySelector('[type=submit]');
  if (button.disabled) return;
  $('dayForm').setAttribute('aria-busy', 'true');
  button.disabled = true;
  const data = { dayId, day: $('dayDate').value, title: $('dayTitle').value };
  run(change('dday', data).then(() => {
    selectDay();
    notify('기념일을 저장했어요.');
  }).finally(() => {
    $('dayForm').removeAttribute('aria-busy');
    updateDaySave();
  }));
};

function render() {
  if (tab !== 'home') $('yearHeading').textContent = '';
  $('heading').textContent = {home: dateLabel(today()), notes: '메모', calendar: '달력',
    dday: 'D-Day', settings: '설정', trash: '휴지통'}[tab];
  if (!state) return;
  if (tab === 'home') renderHome();
  if (tab === 'notes') run(search());
  if (tab === 'calendar') renderCalendar();
  if (tab === 'dday') renderDays();
  if (tab === 'trash') $('deleted').innerHTML = state.notes.filter(n => n.deletedAt != null)
    .map(n => noteRow(n, true)).join('') || empty('휴지통이 비어 있어요.');
}
function navigate(name) {
  if (tab !== name) {
    clearTimeout(toastTimer);
    $('toast').hidden = true;
  }
  if (tab !== 'settings') previous = tab;
  if (tab === 'settings' && name !== tab) resetSetup();
  tab = name;
  for (const section of all('main section')) {
    section.hidden = section.id !== tab;
    section.classList.toggle('show', !section.hidden);
  }
  const nav = document.querySelector('nav');
  const index = all('nav button').findIndex(b => b.dataset.tab === name);
  nav.classList.toggle('off', index < 0);
  nav.style.setProperty('--active', index * 100 + '%');
  for (const button of all('nav button')) {
    if (button.dataset.tab === name) button.setAttribute('aria-current', 'page');
    else button.removeAttribute('aria-current');
  }
  $('menu').classList.toggle('active', tab === 'settings');
  $('menu').setAttribute('aria-expanded', String(tab === 'settings'));
  const composer = $('composer');
  composer.hidden = !['home','notes','calendar'].includes(tab);
  const main = document.querySelector('main');
  if (tab === 'home' && main.previousElementSibling !== composer) main.before(composer);
  else if (tab !== 'home' && main.nextElementSibling !== composer) main.after(composer);
  updatePlaceholder();
  main.scrollTop = 0;
  render();
}
$('menu').onclick = () => navigate(tab === 'settings' ? previous : 'settings');

function confirmAction(title, body, action) {
  const dialog = $('confirm');
  $('question').textContent = title;
  $('explanation').textContent = body;
  dialog.querySelector('[value=yes]').textContent = action;
  dialog.returnValue = 'no';
  dialog.showModal();
  return new Promise(resolve => {
    dialog.addEventListener('close', () => resolve(dialog.returnValue === 'yes'), {once: true});
  });
}
function newTimestamp() {
  const now = new Date();
  if (tab === 'calendar' && selected !== today()) {
    const chosen = dayDate(selected);
    now.setFullYear(chosen.getFullYear(), chosen.getMonth(), chosen.getDate());
  }
  return now.getTime();
}
// Keep uncommitted image bytes in the active draft. State and search replies
// contain IDs only. Opening a note requests each photo from its local cache.
const quickDraft = {items: [], busy: false};
let editDraft;
function updateQuick() {
  const field = $('quick');
  $('save').disabled = field.readOnly || quickDraft.busy || (!field.value.trim() && !quickDraft.items.length);
  field.rows = Math.min(3, field.value.split('\n').length);
}
function updateEditor() {
  $('commit').disabled = saving || editDraft.busy ||
    (!$('text').value.trim() && !editing.audio && !editDraft.items.length);
}
$('quick').oninput = updateQuick;
const dataPrefix = 'data:image/png;base64,';
function pictureData(draft) {
  const images = draft.items.filter(item => !item.id).map(item => item.image.slice(dataPrefix.length));
  if (draft === quickDraft) return {images};
  const ifPhotos = editing.photoIds || [];
  const removePhotos = ifPhotos.filter(id => !draft.items.some(item => item.id === id));
  return {images, removePhotos, ifPhotos};
}
function picturesChanged() {
  const changes = pictureData(editDraft);
  return !!(changes.images.length || changes.removePhotos.length);
}
function showPictures(draft) {
  const quick = draft === quickDraft;
  if (quick) updateQuick();
  else updateEditor();
  const strip = $(quick ? 'quickImages' : 'editImages');
  strip.replaceChildren();
  for (const item of draft.items) {
    const cell = document.createElement('div');
    cell.className = 'picture';
    const view = document.createElement('button');
    if (item.image) {
      const thumbnail = new Image();
      thumbnail.src = item.image;
      thumbnail.alt = '첨부 이미지 크게 보기';
      thumbnail.onerror = () => { view.textContent = '지원하지 않는 형식'; view.disabled = true; };
      view.append(thumbnail);
      view.onclick = () => {
        $('previewImage').src = item.image;
        $('preview').showModal();
      };
    } else {
      view.textContent = item.unavailable ? '미리보기 없음' : '불러오는 중…';
      view.disabled = true;
    }
    cell.append(view);
    if (item.image) {
      const remove = document.createElement('button');
      remove.className = 'remove';
      remove.setAttribute('aria-label', '이미지 제거');
      remove.innerHTML = icon('x');
      remove.onclick = () => {
        if (draft.busy || $(quick ? 'quick' : 'text').readOnly) return;
        draft.items = draft.items.filter(entry => entry !== item);
        showPictures(draft);
      };
      cell.append(remove);
    }
    strip.append(cell);
  }
}
$('preview').onclose = () => $('previewImage').removeAttribute('src');
async function loadPictures(draft, note) {
  showPictures(draft);
  for (const item of [...draft.items]) {
    if (editDraft !== draft) return;
    try {
      if (!note.availablePhotos?.includes(item.id)) throw new Error();
      item.image = (await native('photo', {noteId: note.id, photoId: item.id})).image;
    } catch { item.unavailable = true; }
    if (editDraft === draft) showPictures(draft);
  }
}
async function toPNG(src) {
  const image = new Image();
  image.src = src;
  try { await image.decode(); } catch { throw new Error('이미지를 열 수 없어요. PNG 또는 JPEG를 사용하세요.'); }
  const scale = Math.min(1, 2560 / Math.max(image.naturalWidth, image.naturalHeight));
  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(image.naturalWidth * scale));
  canvas.height = Math.max(1, Math.round(image.naturalHeight * scale));
  canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height);
  const png = canvas.toDataURL('image/png');
  if (!png.startsWith(dataPrefix)) throw new Error('이미지를 변환할 수 없어요.');
  return png;
}
async function pasteImages(quick, files) {
  const draft = quick ? quickDraft : editDraft;
  const field = $(quick ? 'quick' : 'text');
  if (!draft || field.readOnly || draft.busy) return;
  if (draft.items.length + (files?.length || 1) > 10) throw new Error('한 메모에 이미지 10장까지 첨부할 수 있어요.');
  const button = $(quick ? 'pasteQuick' : 'pasteEdit');
  draft.busy = button.disabled = true;
  if (quick) updateQuick();
  else {
    updateEditor();
    $('editError').hidden = true;
  }
  try {
    const added = [];
    // The native fallback reads the clipboard only after an explicit user action.
    const incoming = files || [(await native('pasteImage')).image];
    let length = pictureData(draft).images.join('').length;
    for (const file of incoming) {
      if (file.size > 32000000) throw new Error('이미지가 너무 커요.');
      const source = typeof file === 'string' ? file : await new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(reader.result);
        reader.onerror = () => reject(new Error('이미지를 읽을 수 없어요.'));
        reader.readAsDataURL(file);
      });
      const image = await toPNG(source);
      length += image.length;
      if (length > 16000000) throw new Error('이미지를 작게 줄이거나 나누어 저장하세요.');
      added.push({image});
    }
    draft.items.push(...added);
    showPictures(draft);
    field.focus();
  } finally {
    draft.busy = button.disabled = false;
    if (quick) updateQuick();
    else if (draft === editDraft) updateEditor();
  }
}
for (const quick of [true, false]) {
  $(quick ? 'pasteQuick' : 'pasteEdit').onclick = () => run(pasteImages(quick));
  $(quick ? 'quick' : 'text').addEventListener('paste', event => {
    const data = event.clipboardData;
    if (!data) return;
    let files = Array.from(data.files || []).filter(file => file.type.startsWith('image/'));
    if (!files.length) files = Array.from(data.items || [])
      .filter(item => item.kind === 'file' && item.type.startsWith('image/'))
      .map(item => item.getAsFile()).filter(Boolean);
    if (!files.length && !Array.from(data.types).some(t => t.startsWith('image/'))) return;
    event.preventDefault();
    run(pasteImages(quick, files.length ? files : null));
  });
}

async function quickSave() {
  const field = $('quick');
  if (field.readOnly || quickDraft.busy || (!field.value.trim() && !quickDraft.items.length)) return field.focus();
  field.readOnly = true;
  $('save').disabled = true;
  try {
    await change('save', {text: field.value, date: newTimestamp(), ...pictureData(quickDraft)});
    quickDraft.items = [];
    showPictures(quickDraft);
    field.value = '';
    notify('메모를 저장했어요.');
  } finally {
    field.readOnly = false;
    updateQuick();
    if (opened && !$('composer').hidden) field.focus({preventScroll: true});
  }
}
$('save').onclick = () => run(quickSave());

let editing, recording, recordTimer, recordStarted, unsaved, saving = false;
let take, switching = false, feedback, feedbackTimer;
const transcribing = new Set();
const editor = $('editor');
const record = (action, name) => native('record', {action, name});
const localCapture = window.teumHost?.platform === 'macOS';
const macBookSilence = '내장 마이크에 소리가 없어요. 덮개를 열거나 다른 입력을 선택하세요.';
const inputPicker = $('inputPicker');
$('inputMenu').hidden = !localCapture;
async function chooseInput() {
  if (!localCapture || inputPicker.open) return;
  const choices = $('inputChoices');
  choices.replaceChildren();
  $('inputWarning').hidden = true;
  inputPicker.showModal();
  try {
    const {inputs, selected} = await record('inputs');
    if (!inputPicker.open) return;
    if (!selected) {
      $('inputWarning').textContent = '선택했던 마이크가 연결되어 있지 않아요. 다른 입력을 선택하세요.';
      $('inputWarning').hidden = false;
    }
    for (const input of inputs) {
      const option = document.createElement('button');
      option.textContent = input.name;
      option.setAttribute('aria-pressed', String(selected === input.key));
      option.onclick = async () => {
        for (const item of choices.children) item.disabled = true;
        try {
          const result = await record('selectInput', input.key);
          $('inputMenu').title = '다음 녹음 · ' + result.name;
          inputPicker.close();
          if (!editor.open) notify('다음 녹음 · ' + result.name);
        } catch (error) {
          $('inputWarning').textContent = error.message;
          $('inputWarning').hidden = false;
          for (const item of choices.children) item.disabled = false;
        }
      };
      choices.append(option);
    }
  } catch (error) {
    $('inputWarning').textContent = error.message;
    $('inputWarning').hidden = false;
  }
}
const isListening = () => recording === 'active' || recording === 'paused';
const inEditor = note => editor.open && note.id === editing?.id && note.audio === editing.audio;
function currentNote(note) {
  return state?.notes.find(n => n.id === note.id && n.audio === note.audio && n.deletedAt == null);
}
function audioStatus(note) {
  if (note.audioReadOnly) return 'multiple';
  if (transcribing.has(note.audio)) return 'processing';
  // Only a live request can own a pending operation. After relaunch, offer to retry it.
  if (['queued', 'processing'].includes(note.audioStatus)) return 'interrupted';
  return note.audioStatus || (note.text.trim() ? 'done' : 'pending');
}
function audioStatusLabel(status) {
  return ({multiple:'복수 녹음', processing: '전사 중', done: '', silent: '입력이 약함', permission: '권한 필요',
    error: '전사 실패', pending: '전사 필요', interrupted: '전사 중단'})[status] || '';
}
function durationLabel(seconds) {
  const elapsed = Math.max(0, Math.floor(Number(seconds) || 0));
  const hours = Math.floor(elapsed / 3600);
  return (hours ? hours + ':' : '') + pad(Math.floor(elapsed / 60) % 60) + ':' + pad(elapsed % 60);
}
function showDuration(seconds) {
  $('voiceTime').textContent = $('miniProgress').textContent = durationLabel(seconds);
}
function feedbackFor(label, warning = false) {
  clearTimeout(feedbackTimer);
  feedback = {label, warning};
  feedbackTimer = setTimeout(() => {
    feedback = null;
    updateCaptureIndicator();
  }, warning ? 8000 : 3500);
  updateCaptureIndicator();
}
function updateCaptureIndicator() {
  const processing = transcribing.size > 0;
  const weak = recording === 'active' && take?.weak;
  const label = ({starting:'준비 중', active: weak ? '입력 약함' : '녹음 중', paused:'일시정지',
    stopping:'저장 중', retry:'저장 실패'})[recording] || (processing ? '전사 중' : feedback?.label || '');
  const tone = (recording ? weak || recording === 'retry' : !processing && feedback?.warning) ?
    'warning' : processing && !recording ? 'processing' : '';
  $('miniState').textContent = label || 'Teum';
  $('expand').setAttribute('aria-label', label ? '틈 열기 · ' + label : '틈 열기');
  compact.dataset.tone = tone;
  if ($('captureStatus').textContent !== label) $('captureStatus').textContent = label;
  $('captureStatus').className = tone;
  $('miniWaveform').hidden = $('captureLive').hidden = !localCapture || !isListening();
  $('pauseVoice').textContent = recording === 'paused' ? '계속 녹음' : '일시정지';
}
function showLevels(levels) {
  for (const [id, count] of [['miniWaveform', 11], ['liveWaveform', 96]]) {
    const host = $(id);
    if (!host.children.length) host.innerHTML = '<i></i>'.repeat(count);
    for (let i = 0; i < count; i++) {
      const db = levels[levels.length - count + i] ?? -96;
      const level = Math.max(0, Math.min(1, (db + 60) / 54));
      host.children[i].style.transform = 'scaleY(' + (0.055 + 0.945 * level * level) + ')';
    }
  }
}
function showPreview(status) {
  const output = $('liveTranscription');
  const partial = status.text || '';
  if (output.textContent !== partial) {
    output.textContent = partial;
    output.scrollTop = output.scrollHeight;
  }
  const hint = $('captureHint');
  const explanation = ({
    speechDenied: '음성 인식 권한이 없어 녹음만 저장해요.',
    speechUnavailable: '이 Mac에서 한국어 음성 인식을 사용할 수 없어 소리만 저장해요.',
    previewFailed: '실시간 전사가 멈췄어요. 저장한 뒤 다시 전사할게요.'
  })[status.preview];
  const settings = $('captureSettings');
  settings.hidden = !status.weak && status.preview !== 'speechDenied';
  const settingsLabel = status.weak ? '사운드 입력 설정' : '음성 인식 설정';
  if (settings.textContent !== settingsLabel) settings.textContent = settingsLabel;
  const message = status.weak ? (take.macBookMic ? macBookSilence : '소리가 거의 없어요. 입력 장치를 확인하세요.') :
    explanation || (partial ? '' : '말하면 이곳에 글이 나타납니다.');
  if (message !== hint.textContent) hint.textContent = message;
  hint.hidden = !message;
  hint.classList.toggle('warning', !!explanation || !!status.weak);
  if (!!take.weak !== !!status.weak) {
    take.weak = status.weak;
    updateCaptureIndicator();
  }
}
function pollRecording(session) {
  clearTimeout(recordTimer);
  recordTimer = setTimeout(async () => {
    if (session !== take || recording !== 'active' || switching) return;
    if (localCapture) {
      try {
        const status = await native('captureStatus', {name: session.name});
        if (take !== session || switching || recording !== 'active' || status.session !== session.name) return;
        if (status.interrupted) return run(stopRecording());
        showDuration(status.duration);
        showLevels(status.levels);
        showPreview(status);
      } catch {
        if (take !== session || switching || recording !== 'active') return;
        $('captureHint').hidden = false;
        $('captureHint').textContent = '마이크 상태를 확인할 수 없어요. 정지하고 녹음을 확인하세요.';
      }
    } else {
      showDuration((Date.now() - recordStarted) / 1000);
    }
    pollRecording(session);
  }, localCapture ? 90 : 500);
}
function voiceStatus(mode) {
  recording = mode;
  compact.classList.toggle('recording', !!mode);
  for (const button of all('.voice')) {
    button.classList.toggle('live', isListening());
    button.disabled = switching || mode === 'starting' || mode === 'stopping';
    button.title = mode === 'retry' ? '저장 재시도' : mode ? '정지하고 저장' : '녹음 시작';
    button.setAttribute('aria-label', button.title);
  }
  $('pauseVoice').disabled = switching;
  if (!mode) {
    $('voiceTime').textContent = '';
    displayClock();
  } else if (!isListening()) {
    $('voiceTime').textContent = $('miniProgress').textContent = mode === 'retry' ? '재시도' : '…';
  }
  updateCaptureIndicator();
}
async function togglePause() {
  if (!localCapture || !isListening() || switching) return;
  switching = true;
  clearTimeout(recordTimer);
  voiceStatus(recording);
  try {
    const result = await record(recording === 'paused' ? 'resume' : 'pause', take.name);
    recording = result.paused ? 'paused' : 'active';
    showDuration(result.duration);
  } finally {
    switching = false;
    // A previous status reply cannot update a resumed take.
    take = {...take};
    voiceStatus(recording);
    if (recording === 'active') pollRecording(take);
  }
}
async function saveAudioMetadata(note, audioStatus, audioError = '', audioTranscript) {
  const latest = currentNote(note);
  if (!latest) return;
  await change('save', {noteId:latest.id, text:latest.text, ifText:latest.text, ifAudio:note.audio,
    audioStatus, audioError, audioTranscript});
}
function openEditor(note) {
  editing = note;
  $('shareStatus').textContent = '';
  const d = new Date(note.date);
  $('editTitle').textContent = dateLabel(note.day) + ' · ' + clock(d);
  $('deleteNote').hidden = !note.id;
  $('editError').hidden = true;
  $('editExtras').setAttribute('aria-expanded','false');
  $('clearTranscript').hidden = true;
  editor.querySelector('.editBody').scrollTop = 0;
  $('text').value = note.text;
  $('charCount').textContent = note.charCount ? note.charCount + '자' : '';
  $('audio').hidden = !note.audio;
  if (note.audio) displayAudio();
  editor.showModal();
  editDraft = {items: (note.photoIds || []).map(id => ({id})), busy: false};
  run(loadPictures(editDraft, note));
  $('text').focus();
}
editor.onclose = () => {
  editDraft = null;
  $('editImages').replaceChildren();
};
function displayAudio() {
  const note = currentNote(editing) || editing;
  const status = audioStatus(note);
  const active = status === 'processing';
  const label = note.audioReadOnly ? '여러 녹음 · 모바일에서 전사 가능' : audioStatusLabel(status) || '전사 완료';
  const actionLabel = status === 'pending' ? '기기 전사' : '다시 전사';
  const detail = !active && note.audioError ? '<small class="audio-error">' + escapeHTML(note.audioError) + '</small>' : '';
  const transcript = note.audioReadOnly ? '' : note.audioTranscript?.trim();
  $('clearTranscript').hidden = !transcript || active;
  const showText = transcript && !$('text').value.includes(transcript);
  $('audio').innerHTML = '<span class="audio-copy">' + label +
    (note.audioDuration ? ' · ' + durationLabel(note.audioDuration) : '') + detail + '</span>' +
    (localCapture && status === 'permission' ? '<button data-action="speechSettings">권한 설정</button>' : '') +
    (localCapture && status === 'silent' ? '<button data-action="chooseInput">마이크 선택</button><button data-action="inputSettings">입력 설정</button>' : '') +
    (!note.audioReadOnly && !active && !recording ? '<button data-action="transcribe">' + actionLabel + '</button>' : '') +
    '<button data-action="play">' + icon('play') + '재생</button><button data-action="silence">정지</button>' +
    (showText ? '<details><summary>' + (status === 'done' ? '전사문 보기' : '임시 전사문 보기') +
      '</summary><p>' + escapeHTML(transcript) + '</p><button data-action="insertTranscript">본문에 추가</button></details>' : '');
}
$('editExtras').onclick = () => {
  const open = $('editExtras').getAttribute('aria-expanded') !== 'true';
  $('editExtras').setAttribute('aria-expanded', String(open));
  if (open) $('shareActions').scrollIntoView({block:'nearest'});
};
$('clearTranscript').onclick = () => run((async () => {
  const note = currentNote(editing);
  if (!editor.open || saving || note?.audioReadOnly || !note?.audioTranscript || transcribing.has(note.audio)) return;
  if (!await confirmAction('녹음에 저장된 전사문을 지울까요?', '녹음 파일과 메모 본문은 그대로 남아요.', '전사문 지우기')) return;
  if (!inEditor(note) || transcribing.has(note.audio)) return;
  await change('save', {noteId:note.id, text:note.text, ifText:note.text, ifAudio:note.audio,
    clearAudioTranscript:true});
  if (inEditor(note)) {
    displayAudio();
    $('shareStatus').textContent = '녹음에서 전사문을 지웠어요.';
  }
})());
function insertTranscript() {
  if (!editor.open || saving) return;
  const text = currentNote(editing)?.audioTranscript?.trim();
  const field = $('text');
  if (!text || field.value.includes(text)) return;
  field.value += (field.value ? '\n' : '') + text;
  field.dispatchEvent(new Event('input'));
  displayAudio();
  field.focus();
}
async function transcribe(note) {
  if (!note?.audio || note.audioReadOnly || transcribing.has(note.audio) || !currentNote(note)) return;
  transcribing.add(note.audio);
  updateCaptureIndicator();
  if (inEditor(note)) {
    $('editError').hidden = true;
    displayAudio();
  }
  try {
    await saveAudioMetadata(note, 'processing');
    if (!currentNote(note)) return;
    const result = await record('transcribe',note.audio);
    const text = result.text?.trim();
    if (!text) throw Object.assign(new Error('인식한 말이 없어요.'), {code: 'empty'});
    const latest = currentNote(note);
    if (!latest) return;
    // Never append to a draft or overwrite a saved edit. Persist the transcript alongside the take.
    if (latest.text || (inEditor(note) && ($('text').value || saving))) {
      await saveAudioMetadata(note, 'done', '', text);
    } else {
      await change('save', {noteId:note.id, text, ifText:'', transcribedAudio:note.audio});
      if (inEditor(note) && currentNote(note)) {
        editing = currentNote(note);
        if (!$('text').value && !saving) {
          $('text').value = text;
          $('charCount').textContent = editing.charCount + '자';
        }
      }
    }
    feedbackFor('전사 완료');
    if (inEditor(note)) $('shareStatus').textContent = '전사문을 저장했어요.';
  } catch (error) {
    if (!currentNote(note)) return;
    const status = error.code === 'empty' ? 'silent' : error.code === 'speechDenied' ? 'permission' : 'error';
    feedbackFor(audioStatusLabel(status), true);
    const reason = status === 'silent' && note.audioError === macBookSilence ? macBookSilence : error.message;
    await saveAudioMetadata(note, status, reason);
    if (!editor.open) notify(reason);
  } finally {
    transcribing.delete(note.audio);
    if (inEditor(note)) displayAudio();
    updateCaptureIndicator();
    render();
  }
}
// A take that a crash, a forced quit or a power cut interrupted. The host kept its sound; put it in a note.
async function recoverRecordings() {
  const {recordings = [], failed = 0} = await record('recover');
  const added = [];
  for (const {name, duration, date} of recordings) {
    // The app can also die after the note was saved. Then only the host's copy is left to remove.
    if (!state.notes.some(note => note.audio === name)) {
      await change('save', {date, text:'', audio:name, duration, audioStatus:'queued'});
      added.push(name);
    }
    await record('commit', name);
  }
  const told = [];
  if (added.length) told.push('Teum이 꺼지기 전까지의 녹음 ' + added.length + '개를 되살렸어요.');
  if (failed) told.push('녹음 ' + failed + '개를 아직 되살리지 못했어요. 저장 공간을 확인하고 Teum을 다시 켜세요.');
  if (told.length) {
    present(true, false); // Teum starts folded, and messages are inside the panel.
    notify(told.join(' '), true);
  }
  for (const name of added) run(transcribe(state.notes.find(note => note.audio === name)));
}
async function startRecording() {
  if (editor.open || switching) return;
  if (isListening() || recording === 'retry') return stopRecording();
  if (recording) return;
  clearTimeout(hoverTimer);
  clearTimeout(feedbackTimer);
  feedback = null;
  $('micRecovery').hidden = true;
  voiceStatus('starting');
  try {
    const started = await record('start');
    recordStarted = Date.now();
    take = {name: started.session, macBookMic: started.macBookMic};
    $('captureSource').querySelector('span').textContent = started.inputName || '시스템 입력';
    voiceStatus('active');
    showDuration(0);
    if (localCapture) {
      showLevels([]);
      showPreview(started);
    }
    pollRecording(take);
  } catch (error) {
    voiceStatus(null);
    feedbackFor(error.code === 'micDenied' ? '권한 필요' : '입력 확인', true);
    present(true);
    if (localCapture && ['micDenied','input','inputMissing'].includes(error.code)) showInputRecovery(error);
    else throw error;
  }
}
function showInputRecovery(error) {
  const denied = error.code === 'micDenied';
  const panel = $('micRecovery');
  panel.querySelector('span').textContent = denied ? 'Teum의 마이크 사용을 허용하세요.' : error.message;
  const button = panel.querySelector('button');
  button.dataset.action = denied ? 'micSettings' : 'chooseInput';
  button.textContent = denied ? '마이크 설정' : '마이크 선택';
  panel.hidden = false;
}
async function stopRecording() {
  if (switching || !(isListening() || recording === 'retry')) return;
  clearTimeout(recordTimer);
  voiceStatus('stopping');
  try {
    unsaved = unsaved || await record('stop', take?.name);
    if (!unsaved.name) throw new Error('녹음을 저장하지 못했어요.');
    const {name:audio, duration, silent, preview, text, interrupted} = unsaved;
    const denied = preview === 'speechDenied';
    const audioStatus = silent ? 'silent' : denied ? 'permission' : 'queued';
    const audioError = silent ? (unsaved.macBookMic || take?.macBookMic ? macBookSilence :
      '시스템 설정 → 사운드 → 입력에서 마이크를 확인하세요.') :
      denied ? '시스템 설정 → 개인정보 보호 및 보안 → 음성 인식에서 Teum을 허용하세요.' : '';
    await change('save', {date:recordStarted, text:'', audio, duration, audioStatus, audioError,
      audioTranscript: text || undefined});
    unsaved = null;
    take = null;
    await record('commit', audio);
    voiceStatus(null);
    $('liveTranscription').textContent = '';
    if (interrupted) {
      present(true);
      notify('마이크 입력이 중단되어 지금까지의 녹음을 저장했어요.');
    }
    if (silent || denied) {
      feedbackFor(audioStatusLabel(audioStatus), true);
      if (!interrupted) notify('녹음은 저장했어요. ' + audioError);
    } else {
      run(transcribe(state.notes.find(n => n.audio === audio)));
    }
  } catch (error) {
    voiceStatus(unsaved?.name ? 'retry' : null);
    if (!unsaved?.name) feedbackFor('녹음 실패', true);
    present(true);
    if (error.code === 'noMacBookInput') showInputRecovery(error);
    else throw error;
  }
}
async function cancelEditor() {
  if (saving || editDraft.busy) return;
  if ((editing.text !== $('text').value || picturesChanged()) &&
      !(await confirmAction('변경을 취소할까요?', '저장하지 않은 내용이 사라져요.', '버리기'))) return;
  if (editing.audio) await record('stopPlayback');
  editor.close();
}
editor.oncancel = event => { event.preventDefault(); run(cancelEditor()); };
$('text').oninput = () => {
  $('charCount').textContent = '';
  updateEditor();
};
async function commitEditor(remove = false) {
  if (saving || editDraft.busy || (!remove && $('commit').disabled)) return;
  saving = true;
  $('commit').disabled = true;
  $('text').readOnly = true;
  try {
    if (remove) {
      await change('trash', {noteId: editing.id});
    } else {
      await change('save', {noteId: editing.id, date: editing.date, text: $('text').value, ifText: editing.text, ...pictureData(editDraft)});
    }
    editor.close();
    notify(remove ? '휴지통으로 옮겼어요.' : '메모를 저장했어요.');
  } finally {
    saving = false;
    $('text').readOnly = false;
    if (editor.open) updateEditor();
  }
}
$('commit').onclick = () => run(commitEditor());
$('deleteNote').onclick = () => run(commitEditor(true));
$('deleteDay').onclick = () => run((async () => {
  if (!await confirmAction('기념일을 삭제할까요?', '이 일정은 복원할 수 없어요.', '삭제')) return;
  await change('removeDay', {dayId});
  selectDay();
})());

async function action(name) {
  switch (name) {
    case 'open': if (tab === 'home') $('quick').focus({preventScroll: true}); break;
    case 'new': navigate('home'); $('quick').focus(); break;
    case 'search': navigate('notes'); $('query').focus(); $('query').select(); break;
    case 'voice': await startRecording(); break;
    case 'stop': await stopRecording(); break;
    case 'cancel': await cancelEditor(); break;
    case 'play': await record('play', editing.audio); break;
    case 'transcribe': await transcribe(editing); break;
    case 'insertTranscript': insertTranscript(); break;
    case 'pauseVoice': await togglePause(); break;
    case 'chooseInput': await chooseInput(); break;
    case 'captureSettings': await record('settings', take?.weak ? 'input' : 'speech'); break;
    case 'micSettings': await record('settings','mic'); break;
    case 'speechSettings': await record('settings','speech'); break;
    case 'inputSettings': await record('settings','input'); break;
    case 'dismissMic': $('micRecovery').hidden = true; break;
    case 'silence': await record('stopPlayback'); break;
    case 'resetDay': selectDay(); $('dayTitle').focus(); break;
    case 'prev': case 'next': case 'today': {
      const d = dayDate(selected);
      d.setDate(1);
      d.setMonth(d.getMonth() + (name === 'prev' ? -1 : 1));
      selected = name === 'today' ? today() : dayOf(d);
      renderCalendar();
      break;
    }
    case 'sync': await synchronize(); break;
    case 'disconnect':
      if (await confirmAction('기기 연결을 해제할까요?', '이 기기의 메모는 남고 자동 동기화가 중단돼요.', '연결 해제')) {
        await synchronize('disconnect');
      }
      break;
    case 'githubAccount': await native('external', {action:'signup'}); break;
    case 'githubToken': await native('external', {action:'token'}); break;
    case 'githubTokenExisting': await native('external', {action:'tokenExisting'}); break;
    case 'hide': present(false); await native('window', {action: 'hide'}); break;
    case 'quit':
      if ((!$('quick').value && !quickDraft.items.length && !quickDraft.busy) || await confirmAction('Teum을 종료할까요?', '입력 중인 메모는 저장되지 않아요.', '종료')) {
        await native('window', {action: 'quit'});
      }
      break;
  }
}
async function handleButton(button) {
  const d = button.dataset;
  if (d.tab) navigate(d.tab);
  else if (d.action) await action(d.action);
  else if (d.prompt) {
    const quick = $('quick');
    quick.value += (quick.value ? '\n' : '') + d.prompt + ' — ';
    updateQuick();
    quick.focus();
  } else if (d.edit || d.play) {
    if (recording) return notify('녹음을 마친 뒤 메모를 열어 주세요.');
    const note = state.notes.find(n => n.id === (d.edit || d.play));
    if (d.edit) openEditor(note);
    else await record('play', note.audio);
  } else if (d.date) {
    selected = d.date;
    if (tab !== 'calendar') navigate('calendar'); else renderCalendar();
  } else if (d.day) selectDay(state.ddays.find(day => day.id === d.day));
  else if (d.restore) await change('restore', {noteId: d.restore});
  else if (d.purge && await confirmAction('메모를 영구 삭제할까요?', '이 메모는 복원할 수 없어요.', '영구 삭제')) {
    await change('purge', {noteId: d.purge});
  }
}
document.addEventListener('click', event => {
  const button = event.target.closest('button');
  if (button) run(handleButton(button));
});
window.teumShow = intent => {
  if (intent === 'close' || (intent === 'toggle' && opened)) return present(false);
  present(true);
  if (!document.querySelector('dialog[open]')) run(action(intent));
};
const modifier = window.teumHost?.platform === 'macOS' ? '⌘' : 'Ctrl+';
$('shortcuts').innerHTML = [
  ['새 메모', modifier + 'N'], ['메모 검색', modifier + 'F'], ['음성 메모', modifier + 'R'],
  ['메모 저장', modifier + 'Enter'], ['줄 바꿈', 'Shift+Enter'], ['접기', 'Esc']
].map(([label, key]) => '<dt>' + label + '</dt><dd>' + key + '</dd>').join('');
document.addEventListener('keydown', event => {
  if (inputPicker.open || event.isComposing || event.keyCode === 229 || $('confirm').open || $('preview').open) return;
  const command = event.metaKey || event.ctrlKey;
  const key = event.key;
  if (editor.open) {
    if (key === 'Enter' && command) { event.preventDefault(); run(commitEditor()); }
    return;
  }
  if (opened) pinned = true;
  if (key === 'Escape') {
    if (tab === 'notes' && $('query').value) { $('query').value = ''; run(search()); }
    else if (tab === 'settings') navigate(previous);
    else present(false);
  } else if (command && ['KeyN','KeyF','KeyR'].includes(event.code)) {
    event.preventDefault();
    if (!event.repeat) window.teumShow({KeyN: 'new', KeyF: 'search', KeyR: 'voice'}[event.code]);
  } else if (key === 'Enter' && event.target === $('quick') && !event.shiftKey) {
    event.preventDefault();
    if (!event.repeat) run(quickSave());
  } else if (event.target.closest('nav') && ['ArrowRight','ArrowLeft'].includes(key)) {
    event.preventDefault();
    const tabs = all('nav button');
    const next = tabs[(tabs.indexOf(event.target) + (key === 'ArrowRight' ? 1 : 3)) % 4];
    next.click();
    next.focus();
  }
});
$('dayDate').value = today();
setupScreen();
navigate('home');
displayClock();
run(refresh().then(recoverRecordings).finally(() => refresh(true)));

// Render locally. Never send a note to a network share target.
function cardPNG(text, stamp) {
  if (!text.trim()) throw new Error('이미지로 만들 내용을 입력하세요.');
  if (text.length > 12000) throw new Error('내용이 길어요. 나누어 복사해 주세요.');
  const canvas = document.createElement('canvas');
  const context = canvas.getContext('2d');
  if (!context) throw new Error('이미지를 만들 수 없어요.');
  const segmenter = typeof Intl.Segmenter === 'function' ? new Intl.Segmenter('ko') : null;
  const units = segmenter ? Array.from(segmenter.segment(text), x => x.segment) : [...text];
  const family = 'system-ui, "Apple SD Gothic Neo", "Noto Sans CJK KR", sans-serif';
  let font, lines;
  for (font of [62, 54, 45, 37, 32]) {
    context.font = '500 ' + font + 'px ' + family;
    lines = [''];
    for (const unit of units) {
      const current = lines.length - 1;
      if (unit.includes('\n')) lines.push('');
      else if (context.measureText(lines[current] + unit).width > 1010) lines.push(unit);
      else lines[current] += unit;
    }
    if (lines.length * font * 1.52 <= 1300) break;
  }
  const spacing = Math.ceil(font * 1.52);
  if (lines.length * spacing > 1300) throw new Error('이미지 한 장에 담기에는 글이 길어요. 나누어 복사해 주세요.');
  canvas.width = 1200;
  canvas.height = Math.max(720, 285 + lines.length * spacing);
  context.fillStyle = '#101010';
  context.fillRect(0,0,canvas.width,canvas.height);
  context.fillStyle = '#ffffff';
  context.fillRect(92,84,36,8);
  context.font = '650 30px ' + family;
  context.fillText('Teum', 145, 98);
  context.fillStyle = '#bbbbbb';
  context.textAlign = 'right';
  context.font = '400 27px ' + family;
  const date = new Date(stamp);
  context.fillText(dayOf(date) + '    ' + clock(date),1108,98);
  context.textAlign = 'left';
  context.textBaseline = 'middle';
  context.font = '500 ' + font + 'px ' + family;
  context.fillStyle = '#f8f8f8';
  const origin = (canvas.height - (lines.length - 1) * spacing) / 2 + 54;
  lines.forEach((line, i) => context.fillText(line,92,origin + i*spacing));
  return canvas.toDataURL('image/png').split(',')[1];
}

function eventICS(item) {
  const escape = value => value.replace(/\\/g, '\\\\').replace(/\r\n?|\n/g, '\\n')
    .replace(/([,;])/g, '\\$1').replace(/[\x00-\x1f\x7f]/g,' ');
  const stamp = date => date.toISOString().replace(/[-:]/g,'').replace(/\.\d{3}/,'');
  const allDay = item.date == null;
  const start = allDay ? new Date(item.day + 'T00:00:00Z') : new Date(item.date);
  const end = new Date(start.getTime() + (allDay ? 86400000 : 15 * 60000));
  const when = date => allDay ? ';VALUE=DATE:' + stamp(date).slice(0,8) : ':' + stamp(date);
  const text = allDay ? (item.title || 'Teum D-Day').trim() : 'Teum 메모';
  const title = [...text.split(/\r?\n/,1)[0]].slice(0,64).join('');
  const records = ['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//2lab.ai//Teum//KO','BEGIN:VEVENT',
    'UID:' + escape(item.id) + '@teum.2lab.ai', 'DTSTAMP:' + stamp(new Date()), 'CLASS:PRIVATE',
    'DTSTART' + when(start), 'DTEND' + when(end), 'SUMMARY:' + escape(title),
    ...(allDay ? [] : ['URL:teum://note?id=' + encodeURIComponent(item.id),
      'DESCRIPTION:teum://note?id=' + encodeURIComponent(item.id)]),
    'END:VEVENT', 'END:VCALENDAR'];
  const encoder = new TextEncoder();
  return records.map(line => {
    let out = '', size = 0;
    for (const ch of line) {
      const length = encoder.encode(ch).length;
      if (size + length > 75) { out += '\r\n '; size = 1; }
      out += ch; size += length;
    }
    return out;
  }).join('\r\n') + '\r\n';
}
async function calendar(item) {
  const result = await native('calendar', {ics: eventICS(item)});
  if (result.cancelled) return;
  const message = result.opened ? '캘린더에서 추가를 확인하세요.' : '일정 파일을 저장했어요.';
  if (editor.open) $('shareStatus').textContent = message;
  else notify(message);
}
$('shareNote').onclick = () => run((async () => {
  $('shareStatus').textContent = '';
  $('editError').hidden = true;
  const text = $('text').value;
  const photo = editDraft.items.find(item => item.image);
  const png = text.trim() || !photo
    ? cardPNG(text, editing.date)
    : (await toPNG(photo.image)).slice(dataPrefix.length);
  await native('copyImage', {png});
  $('shareStatus').textContent = '이미지 복사 완료';
})());
$('noteCalendar').onclick = () => run(calendar({...editing, text: $('text').value}));
$('dayCalendar').onclick = () => run(calendar({id:dayId, title:$('dayTitle').value, day:$('dayDate').value}));
