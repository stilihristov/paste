const grid = 32;

export function gridStep(zoom) {
  return grid * 2 ** Math.max(0, Math.ceil(Math.log2(12 / (grid * zoom))));
}

export function gridSpacing(zoom) {
  return gridStep(zoom) * zoom;
}

function imageAlignment(box, others, axis, zoom, side = 0) {
  const size = axis === 'x' ? 'width' : 'height';
  const cross = axis === 'x' ? 'y' : 'x';
  const crossSize = axis === 'x' ? 'height' : 'width';
  const start = box[axis];
  const end = start + box[size];
  const range = 120 / zoom;
  let best;

  function consider(from, guide) {
    const delta = guide - from;
    if (Math.abs(delta) <= 7 / zoom && (!best || Math.abs(delta) < Math.abs(best.delta))) {
      best = {delta, guide};
    }
  }

  for (const other of others) {
    if (other.id === box.id ||
        other[cross] > box[cross] + box[crossSize] + range ||
        other[cross] + other[crossSize] < box[cross] - range) continue;
    const edge = other[axis];
    const farEdge = edge + other[size];
    if (side >= 0) {
      consider(end, edge);
      consider(end, farEdge);
    }
    if (side <= 0) {
      consider(start, edge);
      consider(start, farEdge);
    }
    if (!side) consider(start + box[size] / 2, edge + other[size] / 2);
  }

  return best;
}

export function moveImage(image, dx, dy, others, zoom, snap) {
  const box = {...image, x: image.x + dx, y: image.y + dy};
  if (!snap) return {box};
  const x = imageAlignment(box, others, 'x', zoom);
  const y = imageAlignment(box, others, 'y', zoom);
  return {box: {...box, x: box.x + (x?.delta ?? 0), y: box.y + (y?.delta ?? 0)},
    guides: {x: x?.guide, y: y?.guide}};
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
  const length = Math.max(min, Math.min(max, original + direction * (horizontal ? dx : dy)));
  const size = value => anchoredBox(image, horizontal ? value : image.width,
    vertical ? value : image.height, horizontal, vertical);
  const box = size(length);
  if (!snap) return {box};
  const edge = imageAlignment(box, others, axis, zoom, direction);
  const adjusted = length + direction * (edge?.delta ?? 0);
  return edge && adjusted >= min && adjusted <= max
    ? {box: size(adjusted), guides: {[axis]: edge.guide}} : {box};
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
  const size = factor => anchoredBox(image, width * factor, height * factor, horizontal, vertical);
  const box = size(scale);
  if (!snap) return {box};

  const x = imageAlignment(box, others, 'x', zoom, horizontal);
  const y = imageAlignment(box, others, 'y', zoom, vertical);
  const choices = [
    x && {factor: scale + horizontal * x.delta / width, axis: 'x', guide: x.guide},
    y && {factor: scale + vertical * y.delta / height, axis: 'y', guide: y.guide},
  ].filter(choice => choice && choice.factor >= min && choice.factor <= max);
  choices.sort((a, b) => Math.abs(a.factor - scale) - Math.abs(b.factor - scale));
  const nearest = choices[0];
  return nearest ? {box: size(nearest.factor), guides: {[nearest.axis]: nearest.guide}} : {box};
}
