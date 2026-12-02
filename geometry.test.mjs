import test from 'node:test';
import assert from 'node:assert/strict';
import {gridSpacing, moveImage, resizeImage} from './geometry.mjs';

const image = {id: 'image', x: 0, y: 0, width: 40, height: 24};
const neighbor = {id: 'neighbor', x: 100, y: 30, width: 40, height: 24};

test('moving aligns adjacent edges and uses a screen-space tolerance', () => {
  const close = moveImage(image, 56, 27, [image, neighbor], 1, true);
  assert.deepEqual(close.box, {...image, x: 60, y: 30});
  assert.deepEqual(close.guides, {x: 100, y: 54});

  const zoomedIn = moveImage(image, 56, 27, [neighbor], 3, true);
  assert.deepEqual(zoomedIn.box, {...image, x: 56, y: 27});
});

test('moving uses the grid without nearby neighbors and respects Snap off', () => {
  assert.deepEqual(moveImage(image, 14, -17, [], 1, true).box, {...image, x: 16, y: -16});
  assert.deepEqual(moveImage(image, 14, -17, [neighbor], 1, false).box, {...image, x: 14, y: -17});
  assert.deepEqual(moveImage(image, 56, 27, [{...neighbor, y: 500}], 1, true).box,
    {...image, x: 56, y: 27});
});

test('resizing keeps the opposite corner and aspect ratio', () => {
  const {box} = resizeImage({...image, x: 10, y: -10}, 40, 24, [], 1, false);
  assert.deepEqual(box, {...image, x: 10, y: -10, width: 80, height: 48});
  const tiny = resizeImage(image, -1000, -1000, [], 1, false).box;
  assert.equal(tiny.width, 24);
  assert.ok(Math.abs(tiny.height / tiny.width - image.height / image.width) < 1e-10);
});

test('resizing snaps the trailing edge without stretching the image', () => {
  const {box, guides} = resizeImage(image, 57, 34.2, [neighbor], 1, true);
  assert.equal(box.width, 100);
  assert.equal(box.height, 60);
  assert.deepEqual(guides, {x: 100});
});

test('resizing can snap to the grid when no image is nearby', () => {
  const {box} = resizeImage(image, 23, 13.8, [], 1, true);
  assert.equal(box.width, 64);
  assert.ok(Math.abs(box.height - 38.4) < 1e-10);
});

test('all four corner zones scale proportionally around the opposite corner', () => {
  const original = {...image, x: 10, y: 20};
  const cases = [
    ['nw', -40, -24, -30, -4],
    ['ne', 40, -24, 10, -4],
    ['sw', -40, 24, -30, 20],
    ['se', 40, 24, 10, 20],
  ];
  for (const [edge, dx, dy, x, y] of cases) {
    assert.deepEqual(resizeImage(original, dx, dy, [], 1, false, edge).box,
      {...original, x, y, width: 80, height: 48}, edge);
  }
});

test('each side resizes only its own axis and fixes the opposite edge', () => {
  const original = {...image, x: 10, y: 20};
  const cases = [
    ['n', 15, -12, {y: 8, height: 36}],
    ['e', 14, 16, {width: 54}],
    ['s', 15, 12, {height: 36}],
    ['w', -14, 16, {x: -4, width: 54}],
  ];
  for (const [edge, dx, dy, geometry] of cases) {
    assert.deepEqual(resizeImage(original, dx, dy, [], 1, false, edge).box,
      {...original, ...geometry}, edge);
  }
});

test('leading edges snap without moving their fixed opposite edge', () => {
  const nearby = {id: 'neighbor', x: -40, y: 0, width: 20, height: 22};
  const {box, guides} = resizeImage(image, -17, 0, [nearby], 1, true, 'w');
  assert.deepEqual(box, {...image, x: -20, width: 60});
  assert.deepEqual(guides, {x: -20});
});

test('grid stays square at canvas zoom and coarsens when lines would crowd', () => {
  assert.equal(gridSpacing(1), 16);
  assert.equal(gridSpacing(2), 32);
  assert.equal(gridSpacing(0.5), 16);
  assert.ok(gridSpacing(0.08) >= 12);
});
