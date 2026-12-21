'use strict';

(function () {
  const bottomRadius = reveal => 14 + 10 * reveal;

  const floatingRadius = reveal => 19 + 5 * reveal;
  const gutter = 6;

  function shapePath(width, height, reveal, detached = false) {
    if (detached) {
      const radius = floatingRadius(reveal);
      const left = gutter + radius, right = width - left, bottom = height - radius;
      const arc = ' A' + radius + ' ' + radius + ' 0 0 1 ';
      return 'M' + left + ' 0 H' + right + arc + (width - gutter) + ' ' + radius +
        ' V' + bottom + arc + right + ' ' + height + ' H' + left + arc + gutter + ' ' + bottom +
        ' V' + radius + arc + left + ' 0 Z';
    }

    const a = 6 + 13 * reveal, b = bottomRadius(reveal);
    return 'M0 0 Q' + a + ' 0 ' + a + ' ' + a + ' V' + (height - b) +
      ' Q' + a + ' ' + height + ' ' + (a + b) + ' ' + height + ' H' + (width - a - b) +
      ' Q' + (width - a) + ' ' + height + ' ' + (width - a) + ' ' + (height - b) +
      ' V' + a + ' Q' + (width - a) + ' 0 ' + width + ' 0 Z';
  }

  function panelClip(openWidth, openHeight, width, height, reveal, detached = false) {
    const inset = (openWidth - width) / 2 + (detached ? gutter : 0);
    const top = 6 + 13 * reveal;
    const b = bottomRadius(reveal);
    const corners = detached ? floatingRadius(reveal) + 'px' :
      top + 'px ' + top + 'px ' + b + 'px ' + b + 'px';
    return 'inset(0 ' + inset + 'px ' + (openHeight - height) + 'px round ' + corners + ')';
  }

  const geometry = { shapePath, panelClip };
  if (typeof module === 'object' && module.exports) module.exports = geometry;
  else globalThis.TeumIslandGeometry = geometry;
}());
