import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const read = file => readFileSync(new URL('../../' + file, import.meta.url), 'utf8');
const geometry = createRequire(import.meta.url)('../../desktop/ui/island-geometry.js');

test('the outline and the panel clip keep their radii through the reveal', () => {
  assert.equal(geometry.shapePath(240, 38, 0),
    'M0 0 Q6 0 6 6 V24 Q6 38 20 38 H220 Q234 38 234 24 V6 Q234 0 240 0 Z');
  assert.equal(geometry.shapePath(451, 246, .5),
    'M0 0 Q12.5 0 12.5 12.5 V227 Q12.5 246 31.5 246 H419.5 Q438.5 246 438.5 227 V12.5 Q438.5 0 451 0 Z');
  assert.equal(geometry.shapePath(662, 454, 1),
    'M0 0 Q19 0 19 19 V430 Q19 454 43 454 H619 Q643 454 643 430 V19 Q643 0 662 0 Z');
  assert.equal(geometry.panelClip(662, 454, 451, 246, .5),
    'inset(0 105.5px 208px round 12.5px 12.5px 19px 19px)');
});

test('the clip stays centered at each host width', () => {
  for (const [width, inset] of [[390, 75], [440, 100], [520, 140], [662, 211]]) {
    assert.equal(geometry.panelClip(width, 454, 240, 38, 0),
      'inset(0 ' + inset + 'px 416px round 6px 6px 14px 14px)');
    assert.equal(geometry.panelClip(width, 454, width, 454, 1),
      'inset(0 0px 0px round 19px 19px 24px 24px)');
  }
});

test('the panel clip follows the silhouette top corners during reveal', () => {
  for (const reveal of [0, .25, .5, .75, 1]) {
    const top = 6 + 13 * reveal;
    const bottom = 14 + 10 * reveal;
    const clip = geometry.panelClip(662, 454, 451, 246, reveal);
    assert.match(clip, new RegExp('round ' + top + 'px ' + top + 'px ' + bottom + 'px ' + bottom + 'px\\)$'));
  }
});

test('the black silhouette is the only panel surface and dialog corners stay clear', () => {
  const style = read('desktop/ui/style.css');
  assert.doesNotMatch(style, /#panel::?before\s*\{[^}]*background(?:-color)?\s*:/);
  assert.match(style, /dialog::backdrop\s*\{[^}]*background(?:-color)?\s*:\s*transparent/);
  assert.match(style, /#island\s*\{[^}]*color-scheme:\s*dark/);
  assert.doesNotMatch(style, /@media\s*\(prefers-color-scheme:\s*light\)\s*\{\s*:root/);
});

test('both desktop packages load the browser geometry before drawing', () => {
  const scripts = [...read('desktop/ui/index.html').matchAll(/<script src="([^"]+)" defer>/g)]
    .map(match => match[1]);
  assert.ok(scripts.includes('island-geometry.js'));
  assert.ok(scripts.indexOf('island-geometry.js') < scripts.indexOf('app.js'));
  const context = {};
  runInNewContext(read('desktop/ui/island-geometry.js'), context);
  assert.equal(context.TeumIslandGeometry.shapePath(240, 38, 0), geometry.shapePath(240, 38, 0));
  assert.equal(context.TeumIslandGeometry.panelClip(662, 454, 240, 38, 0), geometry.panelClip(662, 454, 240, 38, 0));
  for (const script of ['tools/desktop-hosts.sh', 'tools/verify-packages.sh']) {
    assert.match(read(script), /for \w+ in [^;]*\bisland-geometry\.js\b/);
  }
});

test('floating islands round all four corners in compact and expanded windows', () => {
  assert.equal(geometry.shapePath(240, 38, 0, true),
    'M25 0 H215 A19 19 0 0 1 234 19 V19 A19 19 0 0 1 215 38 H25 A19 19 0 0 1 6 19 V19 A19 19 0 0 1 25 0 Z');
  assert.equal(geometry.shapePath(294, 294, 1, true),
    'M30 0 H264 A24 24 0 0 1 288 24 V270 A24 24 0 0 1 264 294 H30 A24 24 0 0 1 6 270 V24 A24 24 0 0 1 30 0 Z');
  for (const width of [280, 294, 330, 374, 389, 662]) {
    assert.equal(geometry.panelClip(width, 294, width, 294, 1, true),
      'inset(0 6px 0px round 24px)');
  }
});
