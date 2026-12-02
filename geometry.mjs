const grid = 16;

export function gridSpacing(zoom) {
  const size = grid * zoom;
  return size * 2 ** Math.max(0, Math.ceil(Math.log2(12 / size)));
}

function axisSnap(box, others, axis, zoom, direction = 0) {
  const size = axis === 'x' ? 'width' : 'height';
  const cross = axis === 'x' ? 'y' : 'x';
  const crossSize = axis === 'x' ? 'height' : 'width';
  const start = box[axis];
  const end = start + box[size];
  const range = 120 / zoom;
  const anchor = direction > 0 ? end : start;
  let best;

  function consider(from, to) {
    const delta = to - from;
    if (Math.abs(delta) <= 7 / zoom && (!best || Math.abs(delta) < Math.abs(best.delta))) {
      best = {delta, guide: to};
    }
  }

  for (const other of others) {
    if (box.id === other.id ||
        other[cross] > box[cross] + box[crossSize] + range ||
        other[cross] + other[crossSize] < box[cross] - range) continue;
    const edge = other[axis];
    const farEdge = edge + other[size];
    if (direction === 0) {
      consider(end, edge);
      consider(end, farEdge);
      consider(start, edge);
      consider(start, farEdge);
      consider(start + box[size] / 2, edge + other[size] / 2);
    } else {
      consider(anchor, edge);
      consider(anchor, farEdge);
    }
  }

  if (best) return best;
  const delta = Math.round(anchor / grid) * grid - anchor;
  if (Math.abs(delta) <= Math.min(4 / zoom, grid / 3)) return {delta};
  return {delta: 0};
}

export function moveImage(image, dx, dy, others, zoom, snap) {
  const box = {...image, x: image.x + dx, y: image.y + dy};
  if (!snap) return {box};
  const x = axisSnap(box, others, 'x', zoom);
  const y = axisSnap(box, others, 'y', zoom);
  return {box: {...box, x: box.x + x.delta, y: box.y + y.delta}, guides: {x: x.guide, y: y.guide}};
}

function anchoredBox(image, width, height, horizontal, vertical) {
  return {
    ...image, width, height,
    x: horizontal < 0 ? image.x + image.width - width : image.x,
    y: vertical < 0 ? image.y + image.height - height : image.y,
  };
}

function resizeSide(image, dx, dy, others, zoom, snap, horizontal, vertical) {
  const axis = horizontal ? 'x' : 'y';
  const dimension = horizontal ? 'width' : 'height';
  const direction = horizontal || vertical;
  const original = image[dimension];
  const min = Math.min(24, original);
  const max = Math.max(10000, original);
  const pixels = original + direction * (horizontal ? dx : dy);
  const length = Math.max(min, Math.min(max, pixels));
  const size = value => anchoredBox(image, horizontal ? value : image.width,
    vertical ? value : image.height, horizontal, vertical);
  const box = size(length);
  if (!snap) return {box};

  const edge = axisSnap(box, others, axis, zoom, direction);
  const adjusted = length + direction * edge.delta;
  return adjusted < min || adjusted > max ? {box} : {box: size(adjusted), guides: {[axis]: edge.guide}};
}

export function resizeImage(image, dx, dy, others, zoom, snap, edge = 'se') {
  const horizontal = edge.includes('w') ? -1 : edge.includes('e') ? 1 : 0;
  const vertical = edge.includes('n') ? -1 : edge.includes('s') ? 1 : 0;
  if (!horizontal || !vertical) return resizeSide(image, dx, dy, others, zoom, snap, horizontal, vertical);

  const {width, height} = image;
  const longest = Math.max(width, height);
  const min = Math.min(1, 24 / longest);
  const max = Math.max(1, 10000 / longest);
  const change = (horizontal * dx * width + vertical * dy * height) / (width ** 2 + height ** 2);
  const scale = Math.max(min, Math.min(max, 1 + change));
  const scaled = factor => anchoredBox(image, width * factor, height * factor, horizontal, vertical);
  const box = scaled(scale);
  if (!snap) return {box};

  const x = axisSnap(box, others, 'x', zoom, horizontal);
  const y = axisSnap(box, others, 'y', zoom, vertical);
  const choices = [
    {factor: scale + horizontal * x.delta / width, delta: x.delta, axis: 'x', guide: x.guide},
    {factor: scale + vertical * y.delta / height, delta: y.delta, axis: 'y', guide: y.guide},
  ].filter(choice => choice.factor >= min && choice.factor <= max
    && (choice.delta !== 0 || choice.guide !== undefined));
  choices.sort((a, b) => Number(b.guide !== undefined) - Number(a.guide !== undefined)
    || Math.abs(a.delta) - Math.abs(b.delta));
  const best = choices[0];
  return best ? {box: scaled(best.factor), guides: {[best.axis]: best.guide}} : {box};
}
