import test from 'node:test';
import assert from 'node:assert/strict';
import {applyEdit} from './history.mjs';

const images = ['a','b','c'].map((id, x) => ({id, x, y: 1, width: 20, height: 30}));
for (const edit of [
  {type: 'remove', ids: ['a','c']},
  {type: 'geometry', id: 'b', geometry: {x: 2, y: 9, width: 12, height: 18}},
  {type: 'restore', entries: [{image: {id: 'd'}, index: 1}]},
]) {
  test(edit.type + ' round trips after saving and reopening', () => {
    const {next, inverse} = applyEdit(images, edit);
    const redo = applyEdit(next, JSON.parse(JSON.stringify(inverse)));
    assert.deepEqual(redo.next, images);
    assert.deepEqual(applyEdit(images, redo.inverse).next, next);
  });
}
