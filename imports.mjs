// Lay out one Finder selection together in the visible area, independent of board zoom.
export function arrangeFiles(files, {x, y, zoom}, {clientWidth, clientHeight}, point) {
  const columns = Math.min(files.length, Math.ceil(Math.sqrt(files.length * clientWidth / clientHeight)));
  const rows = Math.ceil(files.length / columns);
  const cellW = clientWidth * 0.88 / columns;
  const cellH = clientHeight * 0.88 / rows;
  const gap = Math.min(20, cellW / 8, cellH / 8);
  return files.map((item, index) => {
    const row = Math.floor(index / columns);
    const count = Math.min(columns, files.length - row * columns);
    const centerX = (point?.x ?? clientWidth / 2) + (index % columns - (count - 1) / 2) * cellW;
    const centerY = (point?.y ?? clientHeight / 2) + (row - (rows - 1) / 2) * cellH;
    const ratio = Math.min(1, Math.min(560, cellW - gap) / item.width, Math.min(420, cellH - gap) / item.height);
    const width = item.width * ratio / zoom;
    const height = item.height * ratio / zoom;
    return {...item, width, height, x: (centerX - x) / zoom - width / 2, y: (centerY - y) / zoom - height / 2};
  });
}
