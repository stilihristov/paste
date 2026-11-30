import React, {memo, useEffect, useRef, useState} from 'react';
import {createRoot} from 'react-dom/client';
import {Pressable, Text, View} from 'react-native';
import './style.css';

const defaultBoard = {camera: {x: 0, y: 0, zoom: 1}, images: []};
const clampZoom = value => Math.min(8, Math.max(0.08, value));
const send = (type, board) => window.webkit.messageHandlers.board.postMessage({type, board});

function Tool({label, children, onPress, variant = '', disabled = false}) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={label}
      title={label}
      disabled={disabled}
      onPress={onPress}
      style={({hovered, pressed}) => ({
        flexDirection: 'row', alignItems: 'center', justifyContent: 'center',
        height: 32, minWidth: 32, paddingHorizontal: variant === 'paste' ? 11 : 8,
        gap: 8, borderRadius: 7, cursor: disabled ? 'default' : 'pointer',
        opacity: disabled ? 0.35 : pressed ? 0.72 : 1,
        backgroundColor: variant === 'paste' ? (hovered ? '#25483e' : '#173a31')
          : hovered && !disabled ? '#e5e9e2' : 'transparent',
      })}>
      <Text style={{color: variant === 'paste' ? '#fff' : '#27332d',
        fontSize: variant === 'symbol' ? 18 : 12, fontWeight: '600'}}>
        {children}
      </Text>
      {variant === 'paste' && <Text style={{color: '#c9dbd1', fontSize: 11}}>⌘V</Text>}
    </Pressable>
  );
}

const Tiles = memo(function Tiles({images, selected, select}) {
  return images.map(image => (
    <div key={image.id} data-image-id={image.id} tabIndex={0} role="button"
      aria-label="Select screenshot" aria-pressed={selected === image.id}
      onFocus={() => select(image.id)}
      className={selected === image.id ? 'tile selected' : 'tile'}
      style={{left: image.x, top: image.y, width: image.width, height: image.height}}>
      <img src={'/image/' + image.id} alt="" draggable="false" decoding="async" loading={selected === image.id ? 'eager' : 'lazy'} />
    </div>
  ));
});

function App() {
  const [board, setBoard] = useState(defaultBoard);
  const [ready, setReady] = useState(false);
  const [selected, setSelected] = useState(null);
  const [grabbing, setGrabbing] = useState(false);
  const [spaceHeld, setSpaceHeld] = useState(false);
  const [notice, setNotice] = useState('');
  const viewport = useRef(null);
  const current = useRef(defaultBoard);
  const drag = useRef(null);
  const pinch = useRef(null);
  const saveTimer = useRef(null);
  const noticeTimer = useRef(null);
  const undo = useRef(null);
  const focusIsOnControl = () => document.activeElement?.getAttribute('role') === 'button'
    && !document.activeElement?.hasAttribute('data-image-id');

  function update(next) {
    current.current = next;
    setBoard(next);
  }

  function save() {
    clearTimeout(saveTimer.current);
    send('save', current.current);
  }

  function changeCamera(camera, persist = true) {
    update({...current.current, camera});
    if (persist) {
      clearTimeout(saveTimer.current);
      saveTimer.current = setTimeout(save, 160);
    }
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
    const {images} = current.current;
    const {clientWidth: width, clientHeight: height} = viewport.current;
    if (!images.length) {
      changeCamera({...defaultBoard.camera});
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
      const overlaps = images.some(item => Math.abs(item.x - x) < step / 2
        && Math.abs(item.y - y) < step / 2);
      if (!overlaps) break;
      x += step;
      y += step;
    }
    update({...current.current, images: [...images, {...image, width, height, x, y}]});
    setSelected(image.id);
    viewport.current.focus({preventScroll: true});
    save();
  }

  function removeImage() {
    const {images} = current.current;
    const index = images.findIndex(image => image.id === selected);
    if (index < 0) return;
    undo.current = {image: images[index], index};
    update({...current.current, images: images.filter(image => image.id !== selected)});
    setSelected(null);
    viewport.current.focus({preventScroll: true});
    save();
    show('Image removed · ⌘Z to undo');
  }

  function undoRemoval() {
    if (!undo.current) return;
    const {image, index} = undo.current;
    undo.current = null;
    const images = current.current.images.slice();
    images.splice(index, 0, image);
    update({...current.current, images});
    setSelected(image.id);
    save();
    show('Image restored');
  }

  const handlers = useRef({});
  handlers.current = {
    loaded({board: saved, warning}) {
      update(saved);
      setReady(true);
      viewport.current.focus({preventScroll: true});
      if (warning) show(warning);
    },
    pasted({image}) { addImage(image); },
    notice({message}) { show(message); },
    'zoom-in'() { zoomTo(current.current.camera.zoom * 1.25); },
    'zoom-out'() { zoomTo(current.current.camera.zoom / 1.25); },
    'zoom-reset'() { zoomTo(1); },
    fit, undo: undoRemoval,
    snapshot() { return current.current; },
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
      if (event.ctrlKey || event.metaKey) {
        zoomTo(camera.zoom * Math.exp(-event.deltaY * units * 0.008), at(event));
      } else {
        const x = event.shiftKey && !event.deltaX ? event.deltaY : event.deltaX;
        const y = event.shiftKey && !event.deltaX ? 0 : event.deltaY;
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
    };
  }, []);

  useEffect(() => {
    const down = event => {
      if (!ready) return;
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

  function pointerDown(event) {
    if (!ready || drag.current || (event.button !== 0 && event.button !== 1)) return;
    const id = !spaceHeld && event.button === 0 && event.target.closest('[data-image-id]')?.dataset.imageId;
    const image = current.current.images.find(item => item.id === id);
    const {camera} = current.current;
    if (image) setSelected(image.id);
    else if (!spaceHeld && event.button === 0) setSelected(null);
    drag.current = {id: event.pointerId, image, camera, x: event.clientX, y: event.clientY};
    setGrabbing(true);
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
      const {id, x, y} = action.image;
      const images = current.current.images.map(item => item.id === id
        ? {...item, x: x + dx / action.camera.zoom, y: y + dy / action.camera.zoom} : item);
      update({...current.current, images});
    } else {
      changeCamera({...action.camera, x: action.camera.x + dx, y: action.camera.y + dy}, false);
    }
  }

  function pointerEnd(event) {
    if (drag.current?.id !== event.pointerId) return;
    const {moved} = drag.current;
    drag.current = null;
    setGrabbing(false);
    if (moved) save();
  }

  const {camera, images} = board;
  const dotStep = 24 * camera.zoom * 2 ** Math.max(0, Math.ceil(Math.log2(0.54 / camera.zoom)));
  return (
    <View style={{flex: 1, overflow: 'hidden'}}>
      <View style={{height: 54, flexShrink: 0, paddingHorizontal: 18, flexDirection: 'row',
        alignItems: 'center', justifyContent: 'space-between', backgroundColor: '#f8faf6',
        borderBottomWidth: 1, borderBottomColor: '#dce4db'}}>
        <View style={{flexDirection: 'row', alignItems: 'center', gap: 9}}>
          <span className="brand-icon" aria-hidden="true"><i /></span>
          <Text style={{fontWeight: '650', fontSize: 15, color: '#1e3127'}}>Paste Desk</Text>
        </View>
        <View style={{flexDirection: 'row', alignItems: 'center', gap: 8}}>
          {selected && <Tool label="Remove selected image" onPress={removeImage}>Remove</Tool>}
          <Tool label="Paste screenshot (Command V)" variant="paste"
            disabled={!ready} onPress={() => send('paste')}>Paste image</Tool>
        </View>
      </View>
      <main className={grabbing ? 'board grabbing' : spaceHeld ? 'board hand' : 'board'}
        ref={viewport} tabIndex={0} aria-label="Screenshot board"
        onPointerDown={pointerDown} onPointerMove={pointerMove} onPointerUp={pointerEnd}
        onPointerCancel={pointerEnd} onLostPointerCapture={pointerEnd}
        style={{backgroundSize: dotStep + 'px ' + dotStep + 'px',
          backgroundPosition: (camera.x % dotStep) + 'px ' + (camera.y % dotStep) + 'px'}}>
        <div className="world" style={{transform: 'translate(' + camera.x + 'px,' + camera.y
          + 'px) scale(' + camera.zoom + ')', '--outline-width': 2 / camera.zoom + 'px'}}>
          <Tiles images={images} selected={selected} select={setSelected} />
        </div>
        {ready && images.length === 0 && <div className="empty">
          <div className="empty-icon" aria-hidden="true"><span>+</span></div>
          <Text accessibilityRole="header" style={{color: '#21372c', fontSize: 25,
            fontWeight: '650', letterSpacing: -0.5}}>Paste a screenshot</Text>
          <Text style={{color: '#52665a', fontSize: 13, marginTop: 8}}>
            Copy any image, then press <kbd>⌘ V</kbd> here.
          </Text>
        </div>}
      </main>
      <footer>
        <span className="board-status" role="status">{notice || (ready
          ? images.length + (images.length === 1 ? ' image' : ' images') : 'Opening board…')}</span>
        <span className="board-hint">Drag the background to pan · Pinch to zoom</span>
        <View style={{flexDirection: 'row', alignItems: 'center', gap: 2, marginLeft: 'auto'}}>
          <Tool label="Zoom out" variant="symbol" onPress={() => handlers.current['zoom-out']()}>−</Tool>
          <Tool label="Reset zoom to 100%" onPress={() => handlers.current['zoom-reset']()}>
            {Math.round(camera.zoom * 100)}%
          </Tool>
          <Tool label="Zoom in" variant="symbol" onPress={() => handlers.current['zoom-in']()}>+</Tool>
          <span className="divider" />
          <Tool label="Fit all screenshots" onPress={fit}>Fit</Tool>
        </View>
      </footer>
    </View>
  );
}

createRoot(document.getElementById('root')).render(<App />);
