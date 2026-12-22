// The public guide runs against a fake native boundary; no real token or network.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { mkdir, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const { webkit } = createRequire(import.meta.url)('playwright');
const out = resolve(process.argv[2] || 'build/github-ui');
await mkdir(out, {recursive:true});
const url = pathToFileURL(resolve('desktop/ui/index.html')).href;
const browser = await webkit.launch();
const positions = [];
try {
  for (const width of [280,320,390,662]) {
    const height = width === 280 ? 300 : 460;
    const page = await browser.newPage({viewport:{width,height}, locale:'ko-KR', reducedMotion:'reduce'});
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    await page.route(/^https?:/, r => { errors.push('network'); return r.abort(); });
    await page.addInitScript(({width,height}) => {
      window.teumHost = {platform:'macOS',maxWidth:width,maxHeight:height,detached:width < 390};
      const state = {notes:[],ddays:[],stats:{slot:30,current:0,longest:0,voiceStreak:0}};
      const repo = 'test-account/mono-backup-personal-photos-favourite-music-and-family-notes-archive-2026';
      window.calls = [];
      window.createFailed = false;
      window.webkit = {messageHandlers:{teum:{postMessage(raw) {
        const job = JSON.parse(raw);
        window.calls.push([job.op,job.action]);
        let result = {ok:true};
        if (job.op === 'state' || job.op === 'sync') result = state;
        if (job.op === 'sync' && window.expired)
          result = {error:'토큰이 올바르지 않거나 만료됐어요.',code:'githubTokenExpired'};
        if (job.op === 'githubToken') {
          if (!state.repo || Object.keys(job).sort().join() !== 'id,op,token') throw Error('invalid replacement');
          result = job.token === 'accepted' ? state :
            job.token === 'offline' ? {error:'토큰은 바꿨어요. 아직 동기화하지 못했어요.',code:'githubTokenReplaced'} :
            {error:'다른 계정의 토큰이에요.'};
          if (job.token === 'accepted') window.expired = false;
          if (job.token === 'late') {
            window.answer = () => window.teumReply(job.id,result);
            return;
          }
        }
        if (job.op === 'disconnect') { delete state.repo; result = state; }
        if (job.op === 'githubDiscover') {
          result = job.token === 'rejected' ? {error:'토큰을 확인하세요.'} :
            {login:'test-account',repositories:job.token === 'empty' ? [] : [repo],unavailable:0};
          if (job.token === 'slow') {
            window.answer = () => window.teumReply(job.id,result);
            return;
          }
        }
        if (job.op === 'githubPrepare') result = {name:'mono-backup-example',seed:'example '.repeat(20).trim()};
        if (job.op === 'githubConnect') result = {error:'복구 문구를 확인하세요.'};
        if (job.op === 'githubCreate') {
          if (!job.confirmed || job.repo !== 'test-account/mono-backup-example' || !job.token ||
              job.seed.split(' ').length !== 20) throw Error('invalid confirmation');
          if (job.token === 'waiting' || job.token === 'saved' || job.token === 'rate-limit') {
            result = job.token === 'waiting' ? {error:'저장소를 만들었지만 업로드가 남았어요.',code:'githubCreatePending'} :
              job.token === 'saved' ? {error:'기존 백업을 열어 주세요.',code:'githubCreateRecover'} :
              {error:'요청 한도에 도달했어요.'};
          } else if (job.token === 'retry' && !window.createFailed) {
            window.createFailed = true;
            result = {error:'저장소를 만들지 못했어요.'};
          } else { state.repo = job.repo; result = state; }
        }
        queueMicrotask(()=>window.teumReply(job.id,result));
      }}}};
    },{width,height});
    page.setDefaultTimeout(4000);
    const click = selector => page.locator(selector).click();
    const shot = async (name,selector) => {
      const el = page.locator(selector);
      await el.scrollIntoViewIfNeeded();
      const rect = await el.boundingBox();
      assert.ok(rect && rect.width && rect.height && rect.x >= 0 && rect.x+rect.width <= width + 1);
      assert.ok(await el.evaluate(e => {
        const r=e.getBoundingClientRect();
        return e.contains(document.elementFromPoint(r.x+r.width/2,r.y+r.height/2));
      }), 'control is covered: ' + selector);
      assert.ok(await page.locator('#backup').evaluate(e => e.scrollWidth <= e.clientWidth+1), 'setup overflow');
      positions.push({width,height,name,selector,rect});
      await page.screenshot({path:join(out,width+'-'+name+'.png'),omitBackground:true});
    };
    const search = async text => {
      await page.fill('#accessToken', text);
      await click('#findBackups button');
    };
    await page.goto(url);
    await click('#expand');
    await page.evaluate(() => {
      const d = new Date();
      const note = {id:'multiple',audio:'second.wav',audioReadOnly:true,text:'본문',date:d.getTime(),
        audioTranscript:'other recording',day:dayOf(d),charCount:2,mediaCount:0};
      state.notes=[note];
      render();
    });
    await click('#latest [data-edit]');
    assert.equal(await page.locator('#audio [data-action=transcribe]').count(),0);
    assert.equal(await page.locator('#audio [data-action=play]').count(),1);
    assert.equal(await page.locator('#clearTranscript').isVisible(),false);
    assert.equal(await page.inputValue('#text'),'본문');
    await click('#editor [data-action=cancel]');
    await click('#menu');
    await shot('start','[data-action=githubAccount]');
    await click('[data-action=githubAccount]');
    const opened = () => page.evaluate(()=>window.calls.filter(c=>c[0]==='external').map(c=>c[1]));
    assert.equal(await page.locator('#setupStart .primary[data-action]').count(),1);
    assert.equal(await page.locator('#tokenScope [data-action=githubTokenExisting]').isVisible(),false);
    await shot('token','#setupStart [data-action=githubToken]');
    await click('#setupStart [data-action=githubToken]');
    assert.deepEqual(await opened(),['signup','token']);
    assert.match(await page.locator('#setupStart .stepNote').innerText(), /Generate token/);
    await click('#tokenScope summary');
    assert.match(await page.locator('#tokenScope').innerText(), /모든 비공개 저장소/);
    await shot('scope','#tokenScope [data-action=githubTokenExisting]');
    await click('#tokenScope [data-action=githubTokenExisting]');
    assert.deepEqual(await opened(),['signup','token','tokenExisting']);
    assert.doesNotMatch(await page.locator('#backup').textContent(), /Administration|All repositories/);
    await click('#tokenScope summary');
    await click('#usePacket');
    await shot('device','#setupPacket button[type=submit]');
    await click('#setupPacket .setupBack');
    await search('rejected');
    await page.getByText('토큰을 확인하세요.', {exact:true}).waitFor();
    await search('slow');
    await click('#menu');
    await page.evaluate(()=>window.answer());
    await click('#menu');
    assert.equal(await page.inputValue('#accessToken'),'');
    await search('empty');
    await shot('empty','#createBackup');
    await click('#setupChoose .setupBack');
    const create = async token => {
      await search(token);
      await click('#createBackup');
      await click('#showWords');
      await page.check('#keptWords');
      await click('#setupCreate [type=submit]');
      await page.locator('#setupErrorActions').waitFor();
    };
    await create('rate-limit');
    assert.equal(await page.locator('#setupMessage').innerText(), '요청 한도에 도달했어요.');
    await click('#setupChangeToken');
    await create('saved');
    assert.equal(await page.locator('#setupRetry').isVisible(),false);
    assert.equal(await page.locator('#setupCreate [type=submit]').isDisabled(), true);
    await click('#setupChangeToken');
    await create('waiting');
    await click('#setupChangeToken');
    assert.equal(await page.locator('#pendingTokenForm').isVisible(),true);
    assert.equal(await page.locator('#createdWords').textContent(),'');
    assert.equal(await page.inputValue('#pendingToken'),'');
    await click('#pendingTokenForm [data-action=githubToken]');
    assert.equal((await opened()).at(-1),'token');
    await shot('pending','#pendingTokenForm button[type=submit]');
    await page.fill('#pendingToken','typed');
    await page.evaluate(()=>window.dispatchEvent(new Event('blur')));
    assert.equal(await page.inputValue('#pendingToken'),'');
    await page.fill('#pendingToken','retry');
    await click('#pendingTokenForm [type=submit]');
    await page.locator('#setupMessage').filter({hasText:'저장소를 만들지 못했어요.'}).waitFor();
    assert.equal(await page.inputValue('#pendingToken'),'');
    assert.equal(await page.locator('#setupRetry').isVisible(), true);
    await click('#setupChangeToken');
    await page.evaluate(()=>{window.createFailed=false;});
    await search('retry');
    await shot('choose','#backupList button');
    await click('#backupList button');
    await page.fill('#recoveryWords','invalid');
    await click('#setupRecover [type=submit]');
    await page.locator('#setupMessage').filter({hasText:'복구 문구를 확인하세요.'}).waitFor();
    await click('#setupRecover .setupBack');
    assert.equal(await page.inputValue('#recoveryWords'),'');
    await click('#createBackup');
    assert.equal(await page.locator('#keptWords').isDisabled(), true);
    assert.equal(await page.locator('#setupCreate [type=submit]').isDisabled(), true);
    assert.equal(await page.locator('#setupCreate h3').innerText(), '새 비공개 백업 만들기');
    assert.equal(await page.locator('#setupCreate .repoLabel').innerText(), '만들 저장소');
    assert.equal(await page.locator('#setupCreate [type=submit]').innerText(), '새 백업 만들고 동기화');
    await shot('save-words','#showWords');
    await click('#showWords');
    assert.equal(await page.locator('#createdWords').isVisible(),true);
    await page.evaluate(()=>window.dispatchEvent(new Event('blur')));
    assert.equal(await page.locator('#createdWords').textContent(),'');
    await page.check('#keptWords');
    await click('#setupCreate [type=submit]');
    await page.locator('#setupMessage').filter({hasText:'저장소를 만들지 못했어요.'}).waitFor();
    await click('#setupRetry');
    await page.locator('#connected [data-action=sync]').waitFor();
    await shot('connected','#connected [data-action=sync]');
    assert.equal(await page.evaluate(()=>window.calls.filter(c=>c[0]==='githubCreate').length),6);
    assert.equal(await page.locator('#createdWords').textContent(),'');

    const closed = async () => {
      assert.equal(await page.locator('#tokenForm').isVisible(),false);
      assert.equal(await page.inputValue('#newToken'),'');
      assert.equal(await page.locator('#tokenMessage').textContent(),'');
    };
    const replace = async token => {
      await page.fill('#newToken',token);
      await click('#tokenForm [type=submit]');
    };
    const status = await page.locator('#syncStatus').innerText();
    await closed();
    await click('#replaceToken');
    await click('#tokenForm [data-action=githubToken]');
    assert.equal((await opened()).at(-1),'token');
    await click('#tokenForm [data-action=githubTokenExisting]');
    assert.equal((await opened()).at(-1),'tokenExisting');
    await shot('replace','#tokenForm [type=submit]');
    // A refused token keeps the connection, its status and the form.
    await replace('other-account');
    await page.locator('#tokenMessage').filter({hasText:'다른 계정의 토큰이에요.'}).waitFor();
    assert.equal(await page.locator('#syncStatus').innerText(),status);
    assert.equal(await page.locator('#repository').innerText(),'test-account/mono-backup-example');
    await shot('refused','#tokenMessage');
    // Going to the browser for a token must not close the form.
    await page.evaluate(()=>window.dispatchEvent(new Event('blur')));
    assert.equal(await page.inputValue('#newToken'),'');
    assert.equal(await page.locator('#tokenForm').isVisible(),true);
    await page.fill('#newToken','typed');
    await click('#replaceToken');
    await closed();
    await click('#replaceToken');
    await page.fill('#newToken','typed');
    await click('#collapse');
    await page.locator('#compact').waitFor();
    await click('#expand');
    await closed();
    await click('#replaceToken');
    await replace('late');
    await click('#menu');
    await page.evaluate(()=>window.answer());
    await page.locator('#toast').filter({hasText:'다른 계정의 토큰이에요.'}).waitFor();
    await click('#menu');
    await closed();
    // The next expired sync offers the form without disconnecting.
    await page.evaluate(()=>{window.expired=true;});
    await click('#connected [data-action=sync]');
    await page.locator('#tokenForm').waitFor();
    assert.match(await page.locator('#syncStatus').innerText(),/만료/);
    await shot('expired','#tokenForm [data-action=githubToken]');
    await replace('accepted');
    await page.locator('#toast').filter({hasText:'토큰을 교체했어요.'}).waitFor();
    await closed();
    assert.match(await page.locator('#syncStatus').innerText(),/마지막 동기화/);
    // Saved, but the sync after it failed. Asking for the token again would be wrong.
    await click('#replaceToken');
    await replace('offline');
    await page.locator('#syncStatus').filter({hasText:'토큰은 바꿨어요.'}).waitFor();
    await closed();
    await click('#replaceToken');
    await page.fill('#newToken','typed');
    assert.equal(await page.evaluate(()=>window.calls.filter(c=>c[0]==='disconnect').length),0);
    await click('#connected [data-action=disconnect]');
    await click('#confirm button[value=yes]');
    await page.locator('#setupStart').waitFor();
    await closed();
    assert.deepEqual(errors,[]);
    await page.close();
  }
} finally {
  await browser.close();
  await writeFile(join(out,'positions.json'),JSON.stringify(positions,null,2));
}
console.log('GitHub setup WebKit: '+positions.length+' captures, four widths, late replies, denial, explicit create and token replacement passed');
