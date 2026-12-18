import React, {memo, useEffect, useMemo, useRef, useState} from 'react';
import {createRoot} from 'react-dom/client';
import {Pressable, Text, View} from 'react-native';
import {moveImage, resizeImage} from './geometry.mjs';
import {detectName} from './detector-client.mjs';
import {dateRange, matchesPasteDate, nextLocalMidnight} from './dates.mjs';
import {arrangeFiles} from './imports.mjs';
import {Squeeze} from './Squeeze.jsx';
import {applyEdit} from './history.mjs';
import './style.css';

const defaultBoard = {camera: {x: 0, y: 0, zoom: 1}, images: [], snapping: true};
const resizeEdges = ['nw', 'n', 'ne', 'e', 'se', 's', 'sw', 'w'];
const imageGeometry = ({x, y, width, height}) => ({x, y, width, height});
const clampZoom = value => Math.min(8, Math.max(0.08, value));
const send = (type, value) => window.webkit.messageHandlers.board.postMessage({type, value});

function Tool({label, children, onPress, toggled}) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={label}
      onPress={onPress}
      aria-pressed={toggled}
      style={({hovered, pressed}) => ({
        alignItems: 'center', justifyContent: 'center', height: 27, minWidth: 27,
        paddingHorizontal: 6, borderRadius: 4, cursor: 'var(--cursor-action)',
        backgroundColor: pressed ? 'var(--pressed)' : hovered ? 'var(--hover)' : 'transparent',
      })}>
      <Text style={{color: toggled ? 'var(--accent)' : 'var(--text)', fontSize: 12}}>{children}</Text>
    </Pressable>
  );
}

const Tiles = memo(function Tiles({images, selected, select}) {
  return images.map(image => (
    <div key={image.id} data-image-id={image.id} tabIndex={0} role="button"
      aria-label={image.name ? 'Select ' + image.name : 'Select screenshot'} aria-pressed={selected === image.id}
      onFocus={() => select(image.id)}
      className={selected === image.id ? 'tile selected' : 'tile'}
      style={{left: image.x, top: image.y, width: image.width, height: image.height}}>
      {image.noPreview ? (
        <svg className="file-card" viewBox="0 0 288 176" aria-hidden="true">
          <path fill="var(--bar)" stroke="var(--line)" d="M1 1H287V175H1Z" />
          <path fill="var(--canvas)" stroke="var(--muted)" strokeWidth="2" d="M120 32H153L168 47V94H120Z" />
          <path fill="var(--line)" stroke="var(--muted)" strokeWidth="2" d="M153 32V47H168" />
          <rect x="109" y="58" width="70" height="25" rx="4" fill="var(--accent)" />
          <text x="144" y="75" textAnchor="middle" fill="var(--canvas)" fontWeight="bold" fontSize="13">
            {(image.originalExtension || 'file').slice(0, 7).toUpperCase()}
          </text>
          <foreignObject x="16" y="116" width="256" height="40">
            <div className="file-title">{image.name || 'Untitled'}</div>
          </foreignObject>
        </svg>
      ) : <img src={'/image/' + image.id} alt="" draggable="false" decoding="async" loading={selected === image.id ? 'eager' : 'lazy'} />}
      {resizeEdges.map(edge => <span key={edge} className="resize-handle" data-resize={edge}
        aria-hidden="true" />)}
    </div>
  ));
});

function App() {
  const [board, setBoard] = useState(defaultBoard);
  const [storageError, setStorageError] = useState(null);
  const [ready, setReady] = useState(false);
  const [selected, setSelected] = useState(null);
  const [dateMode, setDateMode] = useState('all');
  const [fromDate, setFromDate] = useState('');
  const [throughDate, setThroughDate] = useState('');
  const [clock, setClock] = useState(Date.now);
  const range = useMemo(() => dateRange(dateMode, fromDate, throughDate, clock),
    [dateMode, fromDate, throughDate, clock]);
  const visibleImages = useMemo(() =>
    range === null ? board.images : board.images.filter(image => matchesPasteDate(image, range)),
  [board.images, range]);
  const [grabbing, setGrabbing] = useState(false);
  const [spaceHeld, setSpaceHeld] = useState(false);
  const [guides, setGuides] = useState(null);
  const [notice, setNotice] = useState('');
  const [upload, setUpload] = useState(null);
  const uploadTimer = useRef(null);
  const batch = useRef(null);
  const [pendingNames, setPendingNames] = useState(() => new Set());
  const viewport = useRef(null);
  const current = useRef(defaultBoard);
  const drag = useRef(null);
  const pinch = useRef(null);
  const saveTimer = useRef(null);
  const noticeTimer = useRef(null);
  const history = useRef({undo: [], redo: []});

  function snapshot() {
    return {...current.current, edits: JSON.stringify(history.current)};
  }
  const focusIsOnControl = () => document.activeElement?.getAttribute('role') === 'button'
    && !document.activeElement?.hasAttribute('data-image-id');

  function update(next) {
    current.current = next;
    setBoard(next);
  }

  function save() {
    clearTimeout(saveTimer.current);
    send('save', snapshot());
  }

  function scheduleSave() {
    clearTimeout(saveTimer.current);
    saveTimer.current = setTimeout(save, 160);
  }

  function changeCamera(camera, persist = true) {
    update({...current.current, camera});
    if (persist) scheduleSave();
  }

  function renameImage(id, name, automatic = false) {
    const {images} = current.current;
    const image = images.find(item => item.id === id);
    if (!image || (automatic && image.name !== undefined)) return;
    update({...current.current, images: images.map(item => item.id === id ? {...item, name} : item)});
    if (automatic) save();
    else scheduleSave();
  }

  function exportImage() {
    const image = current.current.images.find(item => item.id === selected);
    if (image && matchesPasteDate(image, range)) send('export', {id: image.id, name: image.name ?? ''});
  }

  function toggleSnap() {
    update({...current.current, snapping: current.current.snapping === false});
    save();
  }

  function remember(edit) {
    history.current = {undo: [...history.current.undo.slice(-49), edit], redo: []};
  }

  function show(message) {
    clearTimeout(noticeTimer.current);
    setNotice(message);
    noticeTimer.current = setTimeout(() => setNotice(''), 3200);
  }

  function zoomTo(zoom, point, from = current.current.camera) {
    const rect = viewport.current.getBoundingClientRect();
    const x = point?.x ?? rect.width / 2;
    const y = point?.y ?? rect.height / 2;
    const scale = clampZoom(zoom);
    const ratio = scale / from.zoom;
    changeCamera({zoom: scale, x: x - (x - from.x) * ratio, y: y - (y - from.y) * ratio});
  }

  function fit() {
    const images = visibleImages;
    const {clientWidth: width, clientHeight: height} = viewport.current;
    if (!images.length) {
      if (range === null) changeCamera({...defaultBoard.camera});
      return;
    }
    const bounds = images.reduce((box, item) => ({
      left: Math.min(box.left, item.x), top: Math.min(box.top, item.y),
      right: Math.max(box.right, item.x + item.width),
      bottom: Math.max(box.bottom, item.y + item.height),
    }), {left: Infinity, top: Infinity, right: -Infinity, bottom: -Infinity});
    const zoom = clampZoom(Math.min(1, (width - 100) / (bounds.right - bounds.left),
      (height - 100) / (bounds.bottom - bounds.top)));
    changeCamera({zoom, x: (width - (bounds.left + bounds.right) * zoom) / 2,
      y: (height - (bounds.top + bounds.bottom) * zoom) / 2});
  }

  function addImage(image) {
    const {images, camera} = current.current;
    const {clientWidth, clientHeight} = viewport.current;
    const ratio = Math.min(1, 560 / image.width, 420 / image.height,
      clientWidth * 0.72 / (camera.zoom * image.width),
      clientHeight * 0.72 / (camera.zoom * image.height));
    const width = image.width * ratio;
    const height = image.height * ratio;
    let x = (clientWidth / 2 - camera.x) / camera.zoom - width / 2;
    let y = (clientHeight / 2 - camera.y) / camera.zoom - height / 2;
    // Keep an edge of recent images exposed when several are pasted in place.
    const step = Math.min(26 / camera.zoom, width / 5, height / 5);
    for (let attempt = 0; attempt < 8; attempt++) {
      const overlaps = visibleImages.some(item => Math.abs(item.x - x) < step / 2
        && Math.abs(item.y - y) < step / 2);
      if (!overlaps) break;
      x += step;
      y += step;
    }
    update({...current.current, images: [...images, {...image, width, height, x, y}]});
    remember({type: 'remove', ids: [image.id]});
    if (matchesPasteDate(image, range)) {
      setSelected(image.id);
      viewport.current.focus({preventScroll: true});
    } else {
      show('Image pasted outside the selected dates.');
    }
    save();
    setPendingNames(ids => new Set([...ids, image.id]));
    detectName(image.id).then(name => {
      renameImage(image.id, name, true);
    }).catch(error => {
      console.warn('Automatic image naming:', error.message);
    }).finally(() => {
      setPendingNames(ids => {
        const next = new Set(ids);
        next.delete(image.id);
        return next;
      });
    });
  }

  function startImport(large) {
    clearTimeout(uploadTimer.current);
    batch.current = {large, start: performance.now()};
    setUpload(large ? 'squeezing' : 'importing');
  }

  function addFiles(files, warning, drop) {
    const board = current.current;
    const rect = viewport.current.getBoundingClientRect();
    const point = drop && {x: drop.x - rect.left, y: drop.y - rect.top};
    const additions = arrangeFiles(files, board.camera, viewport.current, point);
    const ids = additions.map(file => file.id);
    batch.current.warning = warning;
    update({...board, images: [...board.images, ...additions]});
    remember({type: 'remove', ids});
    if (matchesPasteDate(files[0], range)) {
      setSelected(ids.at(-1));
      viewport.current.focus({preventScroll: true});
    } else {
      show('Files imported outside the selected dates.');
    }
    clearTimeout(saveTimer.current);
    send('save-import', snapshot());
  }

  function finishImport(error) {
    const {large, start, warning} = batch.current;
    const issue = error || warning;
    batch.current = null;
    // Leave time for one full squeeze even when the file is fast to decode.
    const delay = large && !issue ? Math.max(0, 1550 - (performance.now() - start)) : 0;
    uploadTimer.current = setTimeout(() => {
      setUpload(issue ? {issue} : large ? 'squeezed' : 'done');
      uploadTimer.current = setTimeout(() => setUpload(null), issue ? 4500 : large ? 2900 : 1550);
    }, delay);
  }

  function removeImage() {
    const {images} = current.current;
    const index = images.findIndex(image => image.id === selected);
    if (index < 0) return;
    remember({type: 'restore', entries: [{image: images[index], index}]});
    update({...current.current, images: images.filter(image => image.id !== selected)});
    setSelected(null);
    viewport.current.focus({preventScroll: true});
    save();
    show('Item removed · ⌘Z to undo');
  }

  function replay(from, to) {
    if (drag.current) return;
    const edit = history.current[from].pop();
    if (!edit) return;
    const {next, inverse} = applyEdit(current.current.images, edit);
    history.current[to].push(inverse);
    update({...current.current, images: next});
    const restored = edit.entries?.at(-1)?.image;
    if (restored && matchesPasteDate(restored, range)) setSelected(restored.id);
    else setSelected(id => next.some(item => item.id === id) ? id : null);
    save();
    show(from === 'undo' ? 'Edit undone' : 'Edit redone');
  }

  const handlers = useRef({});
  handlers.current = {
    loaded({board: {edits, ...saved}, warning}) {
      try {
        const previous = edits && JSON.parse(edits);
        if (Array.isArray(previous?.undo) && Array.isArray(previous?.redo)) history.current = previous;
      } catch {
        show('The saved edit history could not be read.');
      }
      update(saved);
      setReady(true);
      viewport.current.focus({preventScroll: true});
      if (warning) show(warning);
    },
    'storage-error'({message}) { setStorageError(message); },
    'restore-items'({board: {images}}) {
      const currentIds = new Set(current.current.images.map(item => item.id));
      const removed = images.filter(item => !currentIds.has(item.id));
      if (!removed.length) return;
      history.current = {undo: [], redo: []};
      remember({type: 'remove', ids: removed.map(item => item.id)});
      update({...current.current, images: [...current.current.images, ...removed]});
      setDateMode('all');
      save();
      show('Items restored');
    },
    importing() { startImport(false); },
    squeezing() { startImport(true); },
    imported({files, warning, drop}) { addFiles(files, warning, drop); },
    'import-saved'() { finishImport(); },
    'import-failed'({message}) { finishImport(message); },
    pasted({image}) { addImage(image); },
    notice({message}) { show(message); },
    'zoom-in'() { zoomTo(current.current.camera.zoom * 1.25); },
    'zoom-out'() { zoomTo(current.current.camera.zoom / 1.25); },
    'zoom-reset'() { zoomTo(1); },
    fit, undo: () => replay('undo', 'redo'), redo: () => replay('redo', 'undo'), 'remove-image': removeImage, 'export-image': exportImage,
    snapshot,
  };

  useEffect(() => {
    window.pasteDeskReceive = event => handlers.current[event.type]?.(event);
    send('ready');
    const element = viewport.current;
    const at = event => {
      const rect = element.getBoundingClientRect();
      if (!(event.clientX || event.clientY)) return null;
      return {x: event.clientX - rect.left, y: event.clientY - rect.top};
    };
    const wheel = event => {
      event.preventDefault();
      if (drag.current || pinch.current) return;
      const {camera} = current.current;
      const units = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? element.clientHeight : 1;
      const modifierZoom = event.ctrlKey || event.metaKey;
      const verticalScroll = !event.shiftKey && Math.abs(event.deltaY) >= Math.abs(event.deltaX);
      if (event.deltaY && (modifierZoom || verticalScroll)) {
        const step = Math.max(-160, Math.min(160, event.deltaY * units));
        const rate = modifierZoom ? 0.008 : 0.0025;
        zoomTo(camera.zoom * Math.exp(-step * rate), at(event));
      } else {
        const horizontalPan = event.shiftKey && !event.deltaX;
        const x = horizontalPan ? event.deltaY : event.deltaX;
        const y = horizontalPan ? 0 : event.deltaY;
        changeCamera({...camera, x: camera.x - x * units, y: camera.y - y * units});
      }
    };
    const beginPinch = event => {
      event.preventDefault();
      if (!drag.current) pinch.current = current.current.camera;
    };
    const movePinch = event => {
      event.preventDefault();
      if (pinch.current) zoomTo(pinch.current.zoom * event.scale, at(event), pinch.current);
    };
    const endPinch = event => {
      event.preventDefault();
      pinch.current = null;
    };
    const listeners = {wheel, gesturestart: beginPinch, gesturechange: movePinch, gestureend: endPinch};
    for (const [name, listener] of Object.entries(listeners)) {
      element.addEventListener(name, listener, {passive: false});
    }
    return () => {
      for (const [name, listener] of Object.entries(listeners)) element.removeEventListener(name, listener);
      delete window.pasteDeskReceive;
      clearTimeout(saveTimer.current);
      clearTimeout(noticeTimer.current);
      clearTimeout(uploadTimer.current);
    };
  }, []);

  useEffect(() => {
    const down = event => {
      if (ready && event.ctrlKey && !event.metaKey && !event.altKey && !event.shiftKey && event.code === 'KeyI') {
        event.preventDefault();
        if (!event.repeat) send('import');
        return;
      }
      if (!ready || event.target instanceof HTMLInputElement || event.target instanceof HTMLSelectElement) return;
      if (event.ctrlKey && !event.metaKey && !event.altKey && !event.shiftKey && event.key.toLowerCase() === 'z') {
        event.preventDefault();
        handlers.current.undo();
        return;
      }
      if (event.code === 'Space' && !focusIsOnControl()) {
        event.preventDefault();
        setSpaceHeld(true);
      }
      if (!drag.current && (event.key === 'Backspace' || event.key === 'Delete') && selected) {
        event.preventDefault();
        removeImage();
      }
      if (event.key === 'Escape') setSelected(null);
    };
    const up = event => { if (event.code === 'Space') setSpaceHeld(false); };
    const blur = () => setSpaceHeld(false);
    window.addEventListener('keydown', down);
    window.addEventListener('keyup', up);
    window.addEventListener('blur', blur);
    return () => {
      window.removeEventListener('keydown', down);
      window.removeEventListener('keyup', up);
      window.removeEventListener('blur', blur);
    };
  }, [ready, selected]);

  useEffect(() => {
    if (dateMode === 'all' || dateMode === 'custom') return;
    const refresh = () => setClock(Date.now());
    const timer = setTimeout(refresh, Math.max(100, nextLocalMidnight(clock) - Date.now() + 100));
    window.addEventListener('focus', refresh);
    return () => {
      clearTimeout(timer);
      window.removeEventListener('focus', refresh);
    };
  }, [dateMode, clock]);

  useEffect(() => {
    if (selected && !visibleImages.some(image => image.id === selected)) setSelected(null);
  }, [selected, visibleImages]);

  function pointerDown(event) {
    if (!ready || drag.current || (event.button !== 0 && event.button !== 1)) return;
    const id = !spaceHeld && event.button === 0 && event.target.closest('[data-image-id]')?.dataset.imageId;
    const image = current.current.images.find(item => item.id === id);
    const {camera} = current.current;
    if (image) setSelected(image.id);
    else if (!spaceHeld && event.button === 0) setSelected(null);
    const resizing = image && event.target.closest('[data-resize]')?.dataset.resize;
    drag.current = {id: event.pointerId, image, resizing, camera, x: event.clientX, y: event.clientY};
    setGrabbing(resizing ? 'resize-' + resizing : 'grabbing');
    event.preventDefault();
    event.currentTarget.focus({preventScroll: true});
    event.currentTarget.setPointerCapture(event.pointerId);
  }

  function pointerMove(event) {
    const action = drag.current;
    if (!action || action.id !== event.pointerId) return;
    const dx = event.clientX - action.x;
    const dy = event.clientY - action.y;
    if (!action.moved && Math.abs(dx) + Math.abs(dy) < 3) return;
    action.moved = true;
    if (action.image) {
      const {images, snapping} = current.current;
      const {zoom} = action.camera;
      const transform = action.resizing ? resizeImage : moveImage;
      const result = transform(action.image, dx / zoom, dy / zoom, visibleImages, zoom,
        snapping !== false && !event.altKey, action.resizing);
      setGuides(result.guides ?? null);
      update({...current.current, images: images.map(item => item.id === result.box.id
        ? {...item, ...imageGeometry(result.box)} : item)});
    } else {
      changeCamera({...action.camera, x: action.camera.x + dx, y: action.camera.y + dy}, false);
    }
  }

  function pointerEnd(event) {
    if (drag.current?.id !== event.pointerId) return;
    const {moved, image} = drag.current;
    if (moved && image) {
      const currentImage = current.current.images.find(item => item.id === image.id);
      const geometry = imageGeometry(image);
      if (currentImage && Object.keys(geometry).some(key => geometry[key] !== currentImage[key])) {
        remember({type: 'geometry', id: image.id, geometry});
      }
    }
    drag.current = null;
    setGrabbing(false);
    setGuides(null);
    if (moved) save();
  }

  const {camera, images} = board;
  const selectedImage = visibleImages.find(image => image.id === selected);
  return (
    <View style={{flex: 1, overflow: 'hidden'}}>
      <main className={'board ' + (grabbing || (spaceHeld ? 'hand' : ''))}
        ref={viewport} tabIndex={0} aria-label="Screenshot board"
        onPointerDown={pointerDown} onPointerMove={pointerMove} onPointerUp={pointerEnd}
        onPointerCancel={pointerEnd} onLostPointerCapture={pointerEnd}>
        <div className="world" style={{transform: 'translate(' + camera.x + 'px,' + camera.y
          + 'px) scale(' + camera.zoom + ')', '--outline-width': 2 / camera.zoom + 'px', '--handle-size': 14 / camera.zoom + 'px'}}>
          <Tiles images={visibleImages} selected={selected} select={setSelected} />
        </div>
        {guides?.x !== undefined && <div className="snap-guide vertical" style={{left: camera.x + guides.x * camera.zoom}} />}
        {guides?.y !== undefined && <div className="snap-guide horizontal" style={{top: camera.y + guides.y * camera.zoom}} />}
        {storageError && <div role="alert" className="empty">{storageError}</div>}
        {ready && visibleImages.length === 0 && (
          <div className="empty">
            {range === null ? <>Press <kbd>⌘V</kbd> to paste or <kbd>⌃I</kbd> to import files</>
              : range === undefined ? 'Choose a valid date range' : 'No images in this date range'}
          </div>
        )}
        {upload && <Squeeze state={upload} />}
      </main>
      {dateMode === 'custom' && (
        <div className="date-range">
          <label>From <input type="date" aria-label="From date" value={fromDate}
            onChange={event => setFromDate(event.target.value)} /></label>
          <label>Through <input type="date" aria-label="Through date" value={throughDate}
            onChange={event => setThroughDate(event.target.value)} /></label>
          {range === undefined && <span role="alert">From must be on or before Through.</span>}
        </div>
      )}
      <footer>
        <div className="image-info">
          {selectedImage && <>
            <input className="image-name" aria-label="Filename" maxLength={96}
              value={selectedImage.name ?? ''}
              placeholder={pendingNames.has(selectedImage.id) ? 'Naming…' : 'image'}
              onChange={event => renameImage(selectedImage.id, event.target.value)}
              onKeyDown={event => { if (event.key === 'Enter' || event.key === 'Escape') event.currentTarget.blur(); }} />
            {selectedImage.originalExtension && <span className="file-ext">.{selectedImage.originalExtension}</span>}
            <code className="image-id" title={selected}>{selected}</code>
            <Tool label="Copy image UUID" onPress={() => send('copy-id', selected)}>{notice === 'ID copied' ? 'Copied' : 'Copy ID'}</Tool>
          </>}
          {!selectedImage && <span role="status">{notice || (range && visibleImages.length + ' of ' + images.length + ' images')}</span>}
          {selected && notice && <span className={notice === 'ID copied' ? 'sr-only' : 'notice'} role="status">{notice}</span>}
        </div>
        <div className="zoom">
          <Tool label="Import files (Control-I)" onPress={() => send('import')}>Import</Tool>
          <select className="date-filter" aria-label="Filter by paste date" value={dateMode}
            onChange={event => { setClock(Date.now()); setDateMode(event.target.value); setNotice(''); }}>
            <option value="all">All dates</option>
            <option value="today">Today</option>
            <option value="yesterday">Yesterday</option>
            <option value="last7">Last 7 days</option>
            <option value="month">This month</option>
            <option value="custom">Custom dates</option>
          </select>
          {selectedImage && <Tool label="Export selected file" onPress={exportImage}>Export</Tool>}
          <Tool label="Snap" toggled={board.snapping !== false} onPress={toggleSnap}>Snap</Tool>
          <Tool label="Zoom out" onPress={() => handlers.current['zoom-out']()}>−</Tool>
          <Tool label="Reset zoom to 100%" onPress={() => handlers.current['zoom-reset']()}>
            {Math.round(camera.zoom * 100)}%
          </Tool>
          <Tool label="Zoom in" onPress={() => handlers.current['zoom-in']()}>+</Tool>
          <Tool label="Fit all images" onPress={fit}>Fit</Tool>
        </div>
      </footer>
    </View>
  );
}

createRoot(document.getElementById('root')).render(<App />);
