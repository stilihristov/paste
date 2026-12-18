import test from 'node:test';
import assert from 'node:assert/strict';
import {arrangeFiles} from './imports.mjs';

for (const n of [1, 2, 5, 24]) {
  test('place ' + n + ' files together without overlap at arbitrary zoom', () => {
    const files = Array.from({length: n}, (_, i) => ({
      id: String(i), width: i % 2 ? 40 : 2560, height: i % 3 ? 800 : 1440, originalExtension: 'tiff',
    }));
    for (const zoom of [0.08, 1, 8]) {
      const c = {x: -802, y: 536, zoom};
      const items = arrangeFiles(files, c, {clientWidth: 560, clientHeight: 344});
      assert.equal(items.length, n);
      for (const [i, a] of items.entries()) {
        assert.equal(a.id, files[i].id);
        assert.equal(a.originalExtension, 'tiff');
        assert.ok(a.x * zoom + c.x >= 0 && a.y * zoom + c.y >= 0);
        assert.ok((a.x + a.width) * zoom + c.x <= 560 && (a.y + a.height) * zoom + c.y <= 344);
        assert.ok(Math.abs(a.width / a.height - files[i].width / files[i].height) < 1e-8);
        for (const b of items.slice(i + 1)) {
          assert.ok(a.x + a.width <= b.x || b.x + b.width <= a.x ||
                    a.y + a.height <= b.y || b.y + b.height <= a.y);
        }
      }
    }
  });
}

test('drop coordinates follow the pointer across pan and zoom', () => {
  for (const zoom of [0.08, 1, 8]) {
    const camera = {x: 42, y: -70, zoom};
    const [item] = arrangeFiles([{width: 80, height: 60}], camera,
      {clientWidth: 900, clientHeight: 600}, {x: 0, y: 140});
    assert.equal((item.x + item.width / 2) * zoom + camera.x, 0);
    assert.equal((item.y + item.height / 2) * zoom + camera.y, 140);
  }
});
