function midnight(date) {
  const start = new Date(date);
  start.setHours(0, 0, 0, 0);
  return start;
}

function offsetDays(date, days) {
  const next = new Date(date);
  next.setDate(next.getDate() + days);
  return next.getTime();
}

function parseDay(value) {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  if (!match) return null;
  const [year, month, day] = match.slice(1).map(Number);
  const date = midnight(0);
  date.setFullYear(year, month - 1, day);
  return date.getFullYear() === year && date.getMonth() === month - 1 && date.getDate() === day
    ? date : null;
}

export function dateRange(mode, from = '', through = '', now = Date.now()) {
  const today = midnight(now);
  switch (mode) {
    case 'today':
      return {start: today.getTime(), end: offsetDays(today, 1)};
    case 'yesterday':
      return {start: offsetDays(today, -1), end: today.getTime()};
    case 'last7':
      return {start: offsetDays(today, -6), end: offsetDays(today, 1)};
    case 'month':
      return {
        start: new Date(today.getFullYear(), today.getMonth(), 1).getTime(),
        end: new Date(today.getFullYear(), today.getMonth() + 1, 1).getTime(),
      };
    case 'custom': {
      if (!from && !through) return null;
      const first = from && parseDay(from);
      const last = through && parseDay(through);
      if ((from && !first) || (through && !last) || (first && last && first > last)) return undefined;
      return {start: first ? first.getTime() : -Infinity, end: last ? offsetDays(last, 1) : Infinity};
    }
    default:
      return null;
  }
}

export function matchesPasteDate(image, range) {
  if (range === null) return true;
  return Boolean(range && Number.isFinite(image.pastedAt)
    && range.start <= image.pastedAt && image.pastedAt < range.end);
}

export function nextLocalMidnight(now = Date.now()) {
  return offsetDays(midnight(now), 1);
}
