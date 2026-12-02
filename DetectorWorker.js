import * as tf from '@tensorflow/tfjs-core';
import '@tensorflow/tfjs-backend-cpu';
import {load} from '@tensorflow-models/coco-ssd';
import {minimumConfidence, suggestedName} from './naming.mjs';

let detector;

function bytes(base64) {
  const binary = atob(base64);
  const buffer = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index++) buffer[index] = binary.charCodeAt(index);
  return buffer;
}

async function prepare({manifest, weights}) {
  await tf.setBackend('cpu');
  const graph = JSON.parse(manifest);
  const address = 'paste-coco-ssd';
  let artifacts = {
    modelTopology: graph.modelTopology,
    weightSpecs: graph.weightsManifest.flatMap(group => group.weights),
    weightData: bytes(weights).buffer,
  };
  tf.io.registerLoadRouter(url => url === address && artifacts ? {
    load: async () => {
      const current = artifacts;
      artifacts = undefined;
      return current;
    },
  } : null);
  detector = await load({modelUrl: address});
}

async function nameImage({width, height, rgba}) {
  const pixels = bytes(rgba);
  const rgb = new Int32Array(width * height * 3);
  for (let src = 0, dest = 0; src < pixels.length; src += 4, dest += 3) {
    rgb[dest] = pixels[src];
    rgb[dest + 1] = pixels[src + 1];
    rgb[dest + 2] = pixels[src + 2];
  }
  const input = tf.tensor3d(rgb, [height, width, 3], 'int32');
  try {
    return suggestedName(await detector.detect(input, 10, minimumConfidence));
  } finally {
    input.dispose();
  }
}

self.onmessage = async ({data}) => {
  try {
    if (data.type === 'prepare') {
      await prepare(data.value);
      self.postMessage({value: true});
    } else {
      self.postMessage({value: await nameImage(data.value)});
    }
  } catch (error) {
    self.postMessage({error: error instanceof Error ? error.message : String(error)});
  }
};
