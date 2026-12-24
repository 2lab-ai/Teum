// Run after building the desktop engine. Requires the same Playwright/WebKit install as island-webkit.mjs.
// The native microphone and Speech responses are synthetic. The UI and local journal engine are real.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { mkdtemp, mkdir, writeFile, rm } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const { webkit } = createRequire(import.meta.url)('playwright');
const root = fileURLToPath(new URL('../..', import.meta.url));
const engine = resolve(process.argv[2] || join(root, 'build/engines/macos/teum-engine'));
const output = resolve(process.argv[3] || await mkdtemp(join(tmpdir(), 'teum-capture-ui-')));
await mkdir(output, {recursive: true});
const url = pathToFileURL(join(root, 'desktop/ui/index.html')).href;
const report = [];
const browser = await webkit.launch();
try {
  for (const [width,height,notch,scheme,platform] of [
    [662,460,0,'dark','macOS'], [662,460,180,'light','macOS'], [420,460,180,'dark','macOS'],
    [390,460,0,'dark','macOS'], [280,300,0,'light','macOS'], [662,460,0,'dark','Linux']
  ]) await exercise(width, height, notch, scheme, platform);
} finally {
  await browser.close();
  await writeFile(join(output, 'capture.json'), JSON.stringify(report, null, 2));
}
console.log('Teum capture UI verified ' + report.length + ' states at ' + output);

async function exercise(width, height, notchWidth, colorScheme, platform) {
  const home = await mkdtemp(join(tmpdir(), 'teum-voice-journal-'));
  const label = [platform, width, notchWidth, colorScheme].join('-');
  const page = await browser.newPage({viewport:{width,height}, colorScheme, reducedMotion:'reduce', locale:'ko-KR'});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.route(/^https?:/, route => { errors.push('Unexpected network request'); return route.abort(); });
  page.setDefaultTimeout(5000);
  const call = args => JSON.parse(execFileSync(engine, {input:JSON.stringify(args), env:{TEUM_HOME:home}}).toString());
  const notes = () => call({op:'state'}).notes;
  const host = {platform, maxWidth:width, maxHeight:height, notchWidth, detached:width < 390};
  const session = randomUUID().toUpperCase() + '.wav';
  const click = selector => page.locator(selector).click();
  const until = (id,text) => page.waitForFunction(([id,v]) => document.getElementById(id).textContent.includes(v), [id,text]);
  const shot = async (state, selectors) => {
    const rects = await page.evaluate(selectors => Object.fromEntries(selectors.map(selector => {
      const r = document.querySelector(selector).getBoundingClientRect();
      const el = document.querySelector(selector);
      if (el.id === 'captureHint' && el.scrollHeight > el.clientHeight + 1) throw Error('Clipped input warning');
      if (el.matches('button') && !el.contains(document.elementFromPoint(r.x+r.width/2,r.y+r.height/2))) {
        throw Error('Obscured recording control ' + selector);
      }
      return [selector, [r.x,r.y,r.width,r.height]];
    })), selectors);
    for (const [selector,[x,y,w,h]] of Object.entries(rects)) {
      const detail = label + '/' + state + ' ' + selector + ' ' + JSON.stringify(rects);
      assert.ok(w > 0 && h > 0 && x >= 0 && y >= 0 && x+w <= width+1 && y+h <= height+1, detail);
      if (notchWidth && y < 32) assert.ok(x+w <= (width-notchWidth)/2 || x >= (width+notchWidth)/2, detail);
    }
    report.push({label, state, rects});
    await page.screenshot({path:join(output, label + '-' + state + '.png'), omitBackground:true});
  };
  try {
    await mkdir(join(home, 'attachments'));
    // A valid silent WAV for the storage boundary. No system microphone is opened.
    const data = Buffer.alloc(32044);
    data.write('RIFF'); data.writeUInt32LE(32036,4); data.write('WAVEfmt ',8);
    data.writeUInt32LE(16,16); data.writeUInt16LE(1,20); data.writeUInt16LE(1,22);
    data.writeUInt32LE(16000,24); data.writeUInt32LE(32000,28);
    data.writeUInt16LE(2,32); data.writeUInt16LE(16,34); data.write('data',36); data.writeUInt32LE(32000,40);
    await writeFile(join(home,'attachments',session), data);
    await page.exposeFunction('journal', message => {
      assert.ok(['state','search','save','trash'].includes(message.op));
      return call(message);
    });
    await page.addInitScript(({host,session}) => {
      window.teumHost = host;
      window.testAudio = {
        preview:'onDevice', weak:false, text:'', duration:1, levels:Array(96).fill(-96),
        stops:0, starts:0, polls:0, decodes:0, errors:[], selected:'default',
        inputName:'MacBook Pro 마이크', macBookMic:true
      };
      const fixture = window.testAudio;
      window.webkit = {messageHandlers:{teum:{async postMessage(raw) {
        const message = JSON.parse(raw);
        let result = {ok:true};
        try {
          if (message.op === 'captureStatus') {
            fixture.polls++;
            if (host.platform !== 'macOS' || message.name !== session) fixture.errors.push('Unexpected poll');
            result = {...fixture, session};
          } else if (message.op === 'record') {
            switch (message.action) {
              case 'start':
                fixture.starts++;
                result = fixture.denied ? {error:'마이크를 허용하세요.',code:'micDenied'} :
                  {session,preview:fixture.preview, inputName:fixture.inputName, macBookMic:fixture.macBookMic};
                break;
              case 'pause': case 'resume':
                if (message.name !== session) fixture.errors.push('Wrong pause target');
                result = {paused:message.action==='pause',duration:fixture.duration};
                break;
              case 'stop':
                if (host.platform === 'macOS' && message.name !== session) fixture.errors.push('Wrong stop target');
                fixture.stops++;
                result = {name:session, duration:fixture.duration, text:fixture.text, preview:fixture.preview,
                  silent:fixture.weak, interrupted:fixture.interrupted};
                break;
              case 'transcribe':
                fixture.decodes++;
                window.resolveTranscript = response => window.teumReply(message.id,response);
                return;
              case 'inputs':
                result = {inputs:[{key:'default',name:'시스템 기본값 · MacBook Pro 마이크'},
                  {key:'2',name:'MacBook Pro 마이크'}, {key:'3',name:'USB 마이크'}], selected:fixture.selected};
                break;
              case 'selectInput':
                fixture.selected = message.name;
                result = {name:'USB 마이크'};
                break;
              case 'settings': fixture.openedPane = message.name; break;
              case 'recover': result = {recordings:fixture.lost || [], failed:fixture.failed || 0}; break;
              case 'commit': (fixture.commits ||= []).push(message.name); break;
              case 'play': case 'stopPlayback': break;
              default: fixture.errors.push('Unsupported record action');
            }
          } else if (message.op !== 'window') {
            if (fixture.failSave && message.op === 'save' && message.audio) {
              fixture.failSave = false;
              result = {error:'메모를 저장하지 못했어요.'};
            } else result = await window.journal(message);
          }
        } catch (e) {
          fixture.errors.push(e.message);
          result = {error:'journal unavailable'};
        }
        queueMicrotask(() => window.teumReply(message.id,result));
      }}}};
    },{host,session});
    await page.goto(url);
    await until('todayCount','오늘');
    const set = options => page.evaluate(o => Object.assign(window.testAudio,o), options);
    const complete = result => page.evaluate(r => window.resolveTranscript(r), result);
    const simultaneous = selector => page.evaluate(s => {
      const el = document.querySelector(s);
      el.click(); el.click();
    },selector);
    const current = () => page.evaluate(() => window.testAudio);
    const compact = ['#miniState','#miniWaveform','#miniProgress','#compact .voice'];
    const expanded = ['#captureStatus','#voiceTime','header .voice','#liveWaveform','#pauseVoice','#liveTranscription'];
    await simultaneous('#compact .voice');
    await until('miniState','녹음 중');
    assert.equal((await current()).starts,1);
    if (platform === 'Linux') {
      assert.equal(await page.locator('#captureLive').isVisible(), false);
      await until('miniProgress','00:01');
      assert.equal((await current()).polls,0);
      await click('#compact .voice');
      await until('miniState','전사 중');
      await complete({text:'오프라인 메모'});
      await until('miniState','전사 완료');
      assert.equal(notes()[0].text,'오프라인 메모');
      assert.deepEqual((await current()).errors,[]);
      return;
    }
    await page.waitForFunction(() => window.testAudio.polls > 0);
    await shot('quiet',compact);
    const levels = Array.from({length:96}, (_,i) => [-96,-54,-41,-36,-20,-9,-12,-26,-34,-55][i%10]);
    await set({levels,text:'오늘은',duration:3});
    await until('liveTranscription','오늘은');
    await shot('compact',compact);
    await page.locator('#expand .row').click();
    await until('voiceTime','00:03');
    await until('captureSource','MacBook Pro 마이크');
    await shot('listening',expanded.concat('#captureSource'));
    const heights = await page.evaluate(() => [...document.querySelectorAll('#liveWaveform i')].map(b => b.getBoundingClientRect().height));
    assert.ok(Math.max(...heights) > 20 && Math.min(...heights) < 3);
    const preview = '오늘은 창밖으로 눈이 내려요 ❄️';
    await set({text:preview,duration:5});
    await until('liveTranscription',preview);
    await shot('partial',expanded);
    await set({text:preview.repeat(9) + ' 🍎',duration:3605});
    await until('liveTranscription','🍎');
    await until('voiceTime','1:00:05');
    await shot('long',expanded);
    await set({text:preview,duration:5});
    await page.waitForFunction(() => document.getElementById('voiceTime').textContent === '00:05');
    await simultaneous('#pauseVoice');
    await until('captureStatus','일시정지');
    await set({text:'paused text',duration:12});
    await shot('pause',expanded);
    assert.equal(await page.locator('#voiceTime').innerText(),'00:05');
    assert.equal(await page.locator('#liveTranscription').innerText(),preview);
    await set({text:preview,duration:6});
    await click('#pauseVoice');
    await until('voiceTime','00:06');
    if (width === 280) {
      await set({weak:true,text:'',levels:Array(96).fill(-96),failSave:true});
      await until('captureSettings','사운드');
      await until('captureHint','덮개를 열거나 다른 입력을 선택하세요.');
      await shot('weak',['#captureStatus','#pauseVoice','#captureHint','#captureSettings','#captureSource','header .voice']);
      await click('#captureSource');
      await until('inputChoices','USB 마이크');
      await shot('choose-input',['#inputChoices button:first-child','#inputChoices button:last-child']);
      await click('#inputChoices button:last-child');
      await page.locator('#inputPicker').waitFor({state:'hidden'});
      assert.equal((await current()).selected,'3');
      assert.equal((await current()).stops,0);
      assert.equal(await page.locator('#captureSource span').innerText(),'MacBook Pro 마이크');
      await click('#captureSettings');
      assert.equal((await current()).openedPane,'input');
      await simultaneous('header .voice');
      await until('captureStatus','저장 실패');
      assert.equal(notes().length,0);
      await click('header .voice');
      await until('latest','입력이 약함');
      assert.equal(notes()[0].audioStatus,'silent');
      assert.ok(notes()[0].audioError.includes('덮개'));
      assert.ok(!JSON.stringify(notes()).includes('MacBook Pro'));
      assert.equal((await current()).decodes,0);
      await click('#latest [data-edit]');
      await until('audio','덮개');
      await shot('silent-help',['#audio [data-action="chooseInput"]','#audio [data-action="inputSettings"]','#audio [data-action="transcribe"]']);
      await click('#audio [data-action="chooseInput"]');
      await until('inputChoices','USB 마이크');
      await click('#inputPicker button.icon');
      await click('#audio [data-action="transcribe"]');
      await page.waitForFunction(() => !!window.resolveTranscript);
      await complete({error:'인식한 말이 없어요.',code:'empty'});
      await until('audio','덮개');
      assert.ok(notes()[0].audioError.includes('덮개'));
      await click('#editor [data-action="cancel"]');
    } else if (width === 390) {
      await set({preview:'speechDenied', text:''});
      await until('captureHint','음성 인식');
      await shot('denied',['#captureStatus','#pauseVoice','#captureHint','#captureSettings','header .voice']);
      await click('#captureSettings');
      assert.equal((await current()).openedPane,'speech');
      await simultaneous('header .voice');
      await until('latest','권한 필요');
      assert.equal(notes()[0].audioStatus,'permission');
      assert.equal((await current()).decodes,0);
    } else {
      if (width === 420) {
        await set({preview:'previewFailed'});
        await until('captureHint','실시간 전사가 멈췄어요.');
        await shot('preview-failed',expanded.concat('#captureHint'));
        await set({interrupted:true});
      } else await simultaneous('header .voice');
      await until('captureStatus','전사 중');
      await page.waitForFunction(() => !!window.resolveTranscript);
      assert.equal(notes()[0].audioTranscript,preview);
      if (width === 420) {
        await complete({error:'로컬 인식기를 사용할 수 없어요.',code:'speechUnavailable'});
        await until('latest','전사 실패');
        assert.equal(notes()[0].audioStatus,'error');
        assert.equal(notes()[0].audioTranscript,preview);
        assert.equal(notes()[0].text,'');
        await click('#latest [data-edit]');
        await click('#audio summary');
        await until('audio',preview);
        await shot('retained-preview',['#audio [data-action="transcribe"]','#audio details p']);
        await click('#audio [data-action="transcribe"]');
        await page.waitForFunction(() => window.testAudio.decodes === 2);
        await complete({text:preview});
        await until('audio','전사 완료');
        assert.equal(notes()[0].text,preview);
        assert.equal(await page.locator('#audio details').count(),0);
      } else if (notchWidth && width === 662) {
        await click('#latest [data-edit]');
        await page.locator('#text').fill('직접 쓴 글');
        await complete({text:preview + ' 즐거운 오후.'});
        await until('audio','전사 완료');
        assert.equal(await page.locator('#text').inputValue(),'직접 쓴 글');
        await click('#commit');
        await until('latest','직접 쓴 글');
        assert.equal(notes()[0].text,'직접 쓴 글');
        assert.equal(notes()[0].audioTranscript,preview + ' 즐거운 오후.');
        await click('#latest [data-edit]');
        await click('#clearTranscript');
        await click('#confirm [value=no]');
        assert.equal(notes()[0].audioTranscript,preview + ' 즐거운 오후.');
        await click('#clearTranscript');
        await click('#confirm [value=yes]');
        await until('shareStatus','전사문을 지웠어요');
        assert.equal(notes()[0].audioTranscript,'');
        assert.equal(notes()[0].text,'직접 쓴 글');
        assert.equal(notes()[0].audio,session);
        await click('#editor [data-action="cancel"]');
      } else {
        await complete({text:preview + ' 즐거운 오후.'});
        await until('latest','즐거운 오후.');
        assert.equal(notes()[0].text,preview + ' 즐거운 오후.');
        await until('captureStatus','전사 완료');
        await shot('completed',['#captureStatus','#latest .entry','#latest [data-play]']);
      }
    }
    assert.equal((await current()).stops,1);
    assert.equal(notes().length,1);
    assert.deepEqual((await current()).errors,[]);
    if (width === 390 || width === 280) {
      // Simulate teardown while the final recognition task owns a work item.
      const [old] = notes();
      call({op:'save',noteId:old.id,text:old.text,ifText:old.text,ifAudio:session,audioStatus:'processing'});
      await page.reload();
      await until('latest','전사 중단');
      await page.evaluate(() => document.getElementById('expand').click());
      await click('#latest [data-edit]');
      await shot('retry',['#audio [data-action="transcribe"]','#audio [data-action="play"]','#commit']);
      await simultaneous('#audio [data-action="transcribe"]');
      await page.waitForFunction(() => !!window.resolveTranscript);
      await complete({text:'다시 전사한 문장'});
      await until('audio','전사 완료');
      assert.equal(notes()[0].audioTranscript,'다시 전사한 문장');
      assert.equal(notes()[0].text,'다시 전사한 문장');
      assert.equal((await current()).decodes,1);
      assert.equal(await page.locator('#text').inputValue(),'다시 전사한 문장');
      await click('#editor [data-action="cancel"]');
      await set({denied:true});
      await click('header .voice');
      await until('captureStatus','권한 필요');
      assert.equal(await page.locator('header .voice').isEnabled(),true);
      await shot('mic-denied',['#micRecovery button','#micRecovery .icon']);
      await click('#micRecovery [data-action="micSettings"]');
      assert.equal((await current()).openedPane,'mic');
    }
    if (width === 662 && !notchWidth && platform === 'macOS') {
      // The app was killed twice: once with a take the journal does not know, once right after its note was saved.
      const lost = randomUUID().toUpperCase() + '.wav';
      await writeFile(join(home,'attachments',lost), data);
      const began = Date.now() - 3600_000;
      await page.addInitScript(lost => { window.testAudio.lost = lost; },
        [{name:lost,duration:61.5,date:began}, {name:session,duration:5,date:began}]);
      await page.reload();
      await page.waitForFunction(() => !!window.resolveTranscript);
      // Teum starts folded, and the message is inside the panel. It has to open and wait to be read.
      await page.waitForTimeout(4500);
      assert.equal(await page.locator('#toast').isVisible(),true);
      assert.match(await page.locator('#toast').textContent(),/녹음 1개를 되살렸어요/);
      await shot('recovered',['#toast']);
      // Working in another app folds the panel. The click that opens it again is not a sign that it was read.
      const folded = () => page.waitForFunction(() => document.getElementById('panel').hidden);
      await page.evaluate(() => window.dispatchEvent(new Event('blur')));
      await folded();
      await click('#expand');
      assert.equal(await page.locator('#toast').isVisible(),true);
      await click('#panel nav [data-tab="home"]');
      assert.equal(await page.locator('#toast').isVisible(),false);
      await click('#collapse');
      await folded();
      await complete({text:'꺼지기 전에 한 말'});
      // It is an hour old, so it is not the latest note.
      for (let i = 0; i < 50 && !notes().find(n => n.audio === lost)?.text; i++) await page.waitForTimeout(100);
      const back = notes().find(n => n.audio === lost);
      assert.equal(notes().length,2);
      assert.equal(notes().filter(n => n.audio === session).length,1);
      assert.equal(back.text,'꺼지기 전에 한 말');
      assert.ok(Math.abs(new Date(back.date) - began) < 1000, back.date);
      assert.deepEqual((await current()).commits,[lost,session]);
      assert.deepEqual((await current()).errors,[]);
      // A copy that could not be rebuilt is kept on disk. Say so, in the same place.
      await page.addInitScript(() => { Object.assign(window.testAudio, {lost:[], failed:1}); });
      await page.reload();
      await page.waitForTimeout(4500);
      assert.equal(await page.locator('#toast').isVisible(),true);
      assert.match(await page.locator('#toast').textContent(),/녹음 1개를 아직 되살리지 못했어요/);
      await shot('not-recovered',['#toast']);
      // Teum opened by itself, so it folds like after a glance, without a click.
      await page.evaluate(() => document.getElementById('island').dispatchEvent(new MouseEvent('mouseleave')));
      await folded();
      // One take came back, another did not, and transcription fails while that is still unread. Say all of it.
      const second = randomUUID().toUpperCase() + '.wav';
      await writeFile(join(home,'attachments',second), data);
      await page.addInitScript(lost => { Object.assign(window.testAudio, {lost, failed:1}); }, [{name:second,duration:5,date:began}]);
      await page.reload();
      await page.waitForFunction(() => !!window.resolveTranscript);
      await complete({ok:false, error:'음성 인식을 사용할 수 없어요.'});
      await until('toast','음성 인식을 사용할 수 없어요.');
      await page.waitForTimeout(4500);
      assert.equal(await page.locator('#toast').isVisible(),true);
      assert.match(await page.locator('#toast').textContent(),/녹음 1개를 되살렸어요.*녹음 1개를 아직 되살리지 못했어요.*음성 인식을 사용할 수 없어요/);
      await shot('recovered-not-transcribed',['#toast']);
      // Recording goes on from the folded bar. The unread message stays, with only the latest news behind it.
      await page.evaluate(() => { for (let i = 1; i < 6; i++) notify('다음 소식 ' + i + '.'); });
      assert.match(await page.locator('#toast').textContent(),/녹음 1개를 되살렸어요.*녹음 1개를 아직 되살리지 못했어요.* 다음 소식 5\.$/);
      assert.doesNotMatch(await page.locator('#toast').textContent(),/다음 소식 4|음성 인식을/);
      // Once it was read, messages are ordinary again: alone, and gone after a few seconds.
      await click('#panel nav [data-tab="home"]');
      assert.equal(await page.locator('#toast').isVisible(),false);
      await page.evaluate(() => notify('평소 소식.'));
      assert.equal(await page.locator('#toast').textContent(),'평소 소식.');
      await page.waitForTimeout(4500);
      assert.equal(await page.locator('#toast').isVisible(),false);
    }
    assert.deepEqual(errors,[]);
  } finally {
    await page.close();
    await rm(home,{recursive:true,force:true});
  }
}
