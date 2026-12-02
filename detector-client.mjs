let script;
let worker;
let idleTimer;
let queue = Promise.resolve();

function loadScript() {
  script ??= new Promise((resolve, reject) => {
    const element = document.createElement('script');
    element.src = '/detector.js';
    element.addEventListener('load', resolve, {once: true});
    element.addEventListener('error', () => {
      element.remove();
      script = undefined;
      reject(new Error('Could not load object recognition.'));
    }, {once: true});
    document.head.append(element);
  });
  return script;
}

function request(type, value) {
  return new Promise((resolve, reject) => {
    const active = worker;
    const finish = (error, value) => {
      clearTimeout(timeout);
      active.removeEventListener('message', received);
      active.removeEventListener('error', crashed);
      if (error) reject(new Error(error));
      else resolve(value);
    };
    const received = ({data}) => finish(data.error, data.value);
    const crashed = event => finish(event.message || 'The object recognition worker closed.');
    const timeout = setTimeout(() => finish('Object recognition timed out.'), 45000);
    active.addEventListener('message', received);
    active.addEventListener('error', crashed);
    try {
      active.postMessage({type, value});
    } catch (error) {
      finish(error.message);
    }
  });
}

function releaseWorker() {
  worker?.terminate();
  worker = undefined;
}

export function detectName(id) {
  const bridge = window.webkit.messageHandlers.vision;
  const job = queue.then(async () => {
    clearTimeout(idleTimer);
    try {
      if (!worker) {
        await loadScript();
        worker = window.createPasteDetectorWorker();
        await request('prepare', await bridge.postMessage({type: 'model'}));
      }
      const pixels = await bridge.postMessage({type: 'pixels', id});
      return await request('detect', pixels);
    } catch (error) {
      releaseWorker();
      throw error;
    } finally {
      if (worker) idleTimer = setTimeout(releaseWorker, 30000);
    }
  });
  queue = job.catch(() => {});
  return job;
}
