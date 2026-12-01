import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';

const [upstream, destination] = process.argv.slice(2);
if (!upstream || !destination) {
  throw new Error('Usage: node prepare-model.mjs <upstream-model-folder> <bundled-model-folder>');
}

const manifest = JSON.parse(await readFile(join(upstream, 'model.json'), 'utf8'));
const specs = [];
const chunks = [];
const widths = {float32: 4, int32: 4, bool: 1};

for (const group of manifest.weightsManifest) {
  const data = Buffer.concat(await Promise.all(group.paths.map(path => readFile(join(upstream, path)))));
  let offset = 0;
  for (const spec of group.weights) {
    if (spec.quantization || !(spec.dtype in widths)) throw new Error('Unsupported weight: ' + spec.name);
    const count = spec.shape.reduce((total, dimension) => total * dimension, 1);
    const byteCount = count * widths[spec.dtype];
    if (offset + byteCount > data.length) throw new Error('Truncated weight: ' + spec.name);
    const bytes = data.subarray(offset, offset + byteCount);
    offset += byteCount;
    if (spec.dtype !== 'float32' || count < 128) {
      specs.push(spec);
      chunks.push(bytes);
      continue;
    }

    let minimum = 0;
    let maximum = 0;
    for (let index = 0; index < count; index++) {
      const value = bytes.readFloatLE(index * 4);
      if (!Number.isFinite(value)) throw new Error('Non-finite weight: ' + spec.name);
      minimum = Math.min(minimum, value);
      maximum = Math.max(maximum, value);
    }
    const scale = (maximum - minimum) / 255 || 1;
    const min = Math.round(minimum / scale) * scale;
    const quantized = Buffer.alloc(count);
    for (let index = 0; index < count; index++) {
      const value = bytes.readFloatLE(index * 4);
      quantized[index] = Math.max(0, Math.min(255, Math.round((value - min) / scale)));
    }
    specs.push({...spec, quantization: {dtype: 'uint8', scale, min}});
    chunks.push(quantized);
  }
  if (offset !== data.length) throw new Error('Weight manifest does not match the binary data.');
}

manifest.weightsManifest = [{paths: ['weights.bin'], weights: specs}];
await mkdir(destination, {recursive: true});
await writeFile(join(destination, 'model.json'), JSON.stringify(manifest) + '\n');
await writeFile(join(destination, 'weights.bin'), Buffer.concat(chunks));
