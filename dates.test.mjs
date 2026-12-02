import {test} from 'node:test';
import assert from 'node:assert/strict';
import {dateRange, matchesPasteDate, nextLocalMidnight} from './dates.mjs';

process.env.TZ = 'America/New_York';
const at = (year, month, day, hour = 0) => new Date(year, month - 1, day, hour).getTime();

test('today and yesterday use local midnights across a daylight saving transition', () => {
  const now = at(2026, 3, 8, 12);
  const today = dateRange('today', '', '', now);
  assert.deepEqual(today, {start: at(2026, 3, 8), end: at(2026, 3, 9)});
  assert.equal(today.end - today.start, 23 * 60 * 60 * 1000);
  assert.equal(nextLocalMidnight(now), today.end);
  assert.deepEqual(dateRange('yesterday', '', '', now), {start: at(2026, 3, 7), end: today.start});
});

test('quick date ranges use calendar days and handle a new year', () => {
  const now = at(2027, 1, 3, 12);
  assert.deepEqual(dateRange('last7', '', '', now), {start: at(2026, 12, 28), end: at(2027, 1, 4)});
  assert.deepEqual(dateRange('month', '', '', now), {start: at(2027, 1, 1), end: at(2027, 2, 1)});
});

test('custom dates include both days and allow an open end', () => {
  const sameDay = dateRange('custom', '2026-12-01', '2026-12-01');
  assert.equal(matchesPasteDate({pastedAt: at(2026, 12, 1)}, sameDay), true);
  assert.equal(matchesPasteDate({pastedAt: at(2026, 12, 2) - 1}, sameDay), true);
  assert.equal(matchesPasteDate({pastedAt: at(2026, 12, 2)}, sameDay), false);
  assert.equal(dateRange('custom', '', '2026-12-01').start, -Infinity);
  assert.equal(dateRange('custom', '2026-12-01', '').end, Infinity);
});

test('invalid ranges and images without dates are handled explicitly', () => {
  assert.equal(dateRange('custom', '2026-02-29', ''), undefined);
  assert.equal(dateRange('custom', '2026-12-02', '2026-12-01'), undefined);
  assert.equal(dateRange('custom'), null);
  assert.equal(matchesPasteDate({}, dateRange('today')), false);
  assert.equal(matchesPasteDate({}, dateRange('all')), true);
});
