// Store inverse operations, so changing one tile never copies the whole board.
export function applyEdit(images, edit) {
  switch (edit.type) {
    case 'remove': {
      const ids = new Set(edit.ids);
      const entries = [];
      const next = images.filter((image, index) => {
        if (!ids.has(image.id)) return true;
        entries.push({image, index});
        return false;
      });
      return {next, inverse: {type: 'restore', entries}};
    }
    case 'restore': {
      const next = images.slice();
      for (const {image, index} of edit.entries) next.splice(index, 0, image);
      return {next, inverse: {type: 'remove', ids: edit.entries.map(entry => entry.image.id)}};
    }
    case 'geometry': {
      const {x, y, width, height} = images.find(image => image.id === edit.id);
      const next = images.map(image => image.id === edit.id ? {...image, ...edit.geometry} : image);
      return {next, inverse: {type: 'geometry', id: edit.id, geometry: {x, y, width, height}}};
    }
    default: throw new Error('Unsupported edit');
  }
}
