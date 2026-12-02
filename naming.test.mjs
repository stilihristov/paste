import {test} from 'node:test';
import assert from 'node:assert/strict';
import {suggestedName} from './naming.mjs';

const detection = (label, score, width, height) => ({class: label, score, bbox: [0, 0, width, height]});

test('maps COCO phone and book labels to a readable subject filename', () => {
  assert.equal(suggestedName([detection('cell phone', .93, 180, 90), detection('book', .9, 100, 100)]), 'phone-and-book');
});

test('uses distinct prominent objects and drops uncertain detections', () => {
  assert.equal(suggestedName([
    detection('book', .9, 50, 50),
    detection('book', .92, 60, 55),
    detection('cell phone', .34, 400, 300),
    detection('potted plant', .71, 20, 20),
    detection('cup', .7, 5, 5),
  ]), 'book-and-potted-plant');
});

test('uses a neutral fallback for images outside the known categories', () => {
  assert.equal(suggestedName([]), 'image');
  assert.equal(suggestedName([detection('book', .2, 200, 200)]), 'image');
});
