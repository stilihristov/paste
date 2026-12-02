import {readFile, writeFile} from 'node:fs/promises';

const [input, output] = process.argv.slice(2);
const worker = JSON.stringify(await readFile(input, 'utf8'));
await writeFile(output, `window.createPasteDetectorWorker = () => {
  const url = URL.createObjectURL(new Blob([${worker}], {type: 'text/javascript'}));
  const worker = new Worker(url);
  const release = () => URL.revokeObjectURL(url);
  worker.addEventListener('message', release, {once: true});
  worker.addEventListener('error', release, {once: true});
  setTimeout(release, 10000);
  return worker;
};\n`);
