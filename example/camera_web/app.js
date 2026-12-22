'use strict';
const $ = (id) => document.getElementById(id);
let state,
  busy = false,
  filter = 'All',
  files = [],
  lastUrl,
  toastTimer;
let online = false,
  updated = 0,
  version = 0;
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
function notify(message) {
  clearTimeout(toastTimer);
  $('toast').textContent = message;
  $('toast').hidden = false;
  toastTimer = setTimeout(() => ($('toast').hidden = true), 3700);
}
async function api(url, data) {
  const res = await fetch(
    url,
    data
      ? {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'X-Picam': '1' },
          body: JSON.stringify(data),
        }
      : {}
  );
  const result = await res.json();
  if (!res.ok) throw Error(result.error || 'Request failed');
  return result;
}
function status(ok) {
  online = ok;
  $('connection').classList.toggle('online', ok);
  $('connection').querySelector('span').textContent = ok ? 'Connected' : 'Offline';
  lock();
}
function lock() {
  const disabled = busy || !online;
  const cam = state?.cameras.find((c) => c.index === state.active);
  $('refresh').disabled = busy || (online && !!state?.recording);
  $('cameras').disabled = disabled || !!state?.recording || !state?.cameras.length;
  $('settings').disabled = $('reset').disabled = disabled || !cam || state.recording;
  $('photo').disabled = disabled || !cam;
  $('record').disabled = disabled || !cam?.video;
  $('pause').disabled = disabled;
}
async function act(action, extra = {}) {
  if (busy) return;
  busy = true;
  version++;
  lock();
  try {
    const next = await api('/api/action', { action, generation: state.generation, ...extra });
    render(next, true);
    if (action === 'photo' || action === 'stop') {
      notify(action === 'photo' ? 'Photo saved' : 'Video saved');
      filter = 'All';
      await loadFiles();
    } else if (action === 'reset') notify('Controls reset');
  } catch (e) {
    notify(e.message);
    await sync(true);
  } finally {
    busy = false;
    lock();
  }
}

function controls() {
  $('sliders').replaceChildren();
  $('toggles').replaceChildren();
  const names = {
    Invert: 'Flip vertically',
    Mirror: 'Mirror horizontally',
    ExposureValue: 'Exposure (EV)',
  };
  for (const [key, spec] of Object.entries(state.controls)) {
    const toggle = ['Mirror', 'Invert'].includes(key);
    const label = document.createElement('label');
    label.className = toggle ? 'switch' : 'slider';
    label.textContent = names[key] || key;
    const input = document.createElement('input');
    input.type = toggle ? 'checkbox' : 'range';
    input.setAttribute('aria-label', label.textContent);
    if (toggle) input.checked = !!spec.value;
    else {
      const out = document.createElement('span');
      out.className = 'value';
      label.append(out);
      for (const k of ['min', 'max', 'step', 'value']) input[k] = spec[k];
      input.oninput = () =>
        (out.textContent = input.value + (key === 'Hue' ? '°' : key === 'Zoom' ? '×' : ''));
      input.oninput();
    }
    input.onchange = () =>
      act('control', { key, value: toggle ? Number(input.checked) : Number(input.value) });
    label.append(input);
    $(toggle ? 'toggles' : 'sliders').append(label);
  }
}
function render(next, force = false) {
  const old = state;
  state = next;
  updated = performance.now();
  if (old?.generation !== next.generation || old?.active !== next.active || force) {
    $('cameras').replaceChildren(
      ...state.cameras.map(
        (c) => new Option(String(c.index + 1).padStart(2, '0') + '  ·  ' + c.model, c.index)
      )
    );
    if (state.active == null) {
      const placeholder = new Option(state.cameras.length ? 'Select camera' : 'No camera', '');
      placeholder.disabled = true;
      $('cameras').prepend(placeholder);
    }
    $('cameras').value = state.active ?? '';
    for (const b of $('sizes').children) b.setAttribute('aria-pressed', b.dataset.size === state.size);
  }
  if (old?.generation !== next.generation || old?.active !== next.active) {
    $('live').hidden = true;
    $('waiting').hidden = false;
    $('waiting').textContent =
      next.active == null ? 'No live camera · Rescan to retry' : 'Starting camera…';
    $('format').textContent = '';
  }
  if (
    force ||
    old?.generation !== next.generation ||
    JSON.stringify(old?.controls) !== JSON.stringify(next.controls)
  )
    controls();
  $('warning').textContent = state.warning || '';
  $('warning').hidden = !state.warning;
  $('record').classList.toggle('stop', state.recording);
  $('record').querySelector('span').textContent = state.recording ? 'Stop' : 'Record video';
  $('pause').hidden = !state.recording;
  $('pause').textContent = state.paused ? 'Resume' : 'Pause';
  $('hint').textContent = state.recording
    ? 'Recording limit 5 minutes. Stop to change settings.'
    : 'Changes apply to the camera and saved files.';
  status(true);
  badge();
}
function badge() {
  if (!state) return;
  const rec = state.recording;
  $('badge').className = rec ? 'recording' : $('live').hidden ? '' : 'live';
  const elapsed = state.elapsed + (state.paused ? 0 : Math.floor((performance.now() - updated) / 1000));
  const pad = (x) => String(x).padStart(2, '0');
  $('badge').querySelector('span').textContent = rec
    ? (state.paused ? 'PAUSED ' : 'REC ') + pad(Math.floor(elapsed / 60)) + ':' + pad(elapsed % 60)
    : $('live').hidden
    ? 'WAIT'
    : 'LIVE';
}
let syncing = false;
async function sync(force = false) {
  if (!force && (busy || syncing || document.hidden)) return;
  const before = version;
  syncing = true;
  try {
    const next = await api('/api/state');
    if (version === before && (!busy || force)) render(next, force);
  } catch (e) {
    status(false);
  } finally {
    syncing = false;
  }
}
async function preview() {
  while (true) {
    if (state?.active == null || !online || document.hidden || $('detail').open) {
      await wait(300);
      continue;
    }
    const gen = state.generation;
    try {
      const res = await fetch('/preview.jpg');
      if (res.status === 204) {
        await wait(250);
        continue;
      }
      if (!res.ok) throw Error('Preview unavailable');
      const blob = await res.blob();
      if (gen !== state.generation) continue;
      const previous = lastUrl;
      $('live').src = lastUrl = URL.createObjectURL(blob);
      if (previous) URL.revokeObjectURL(previous);
      await $('live').decode();
      if (gen !== state.generation) continue;
      $('live').hidden = false;
      $('waiting').hidden = true;
      $('format').textContent = $('live').naturalWidth + ' × ' + $('live').naturalHeight;
      await wait(75);
    } catch (e) {
      $('live').hidden = true;
      $('waiting').hidden = false;
      $('waiting').textContent = 'Waiting for preview…';
      await wait(1100);
    }
  }
}

function download(link, url, name) {
  link.href = url + '?download=1';
  link.download = name;
  link.setAttribute('aria-label', 'Download ' + name);
}
function showFiles() {
  $('count').textContent = files.length;
  for (const b of $('filters').children) b.setAttribute('aria-pressed', b.textContent === filter);
  const items = [];
  for (const file of files) {
    const video = file.name.endsWith('.mp4');
    if (filter !== 'All' && (filter === 'Videos') !== video) continue;
    const url = '/media/' + encodeURIComponent(file.name);
    const card = document.createElement('article');
    card.className = 'card';
    card.innerHTML =
      '<button class="tile"></button><div class="row"><div><strong></strong><small></small></div><a><svg><use href="#download"/></svg></a></div>';
    const tile = card.querySelector('button');
    const date = new Date(file.time);
    const title = date.toLocaleTimeString([], {
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    });
    tile.setAttribute('aria-label', 'Open ' + file.name);
    card.querySelector('strong').textContent = title;
    card.querySelector('small').textContent =
      date.toLocaleDateString([], { month: 'short', day: 'numeric', year: 'numeric' }) +
      ' · ' +
      (file.bytes < 1048576
        ? Math.ceil(file.bytes / 1024) + ' KB'
        : (file.bytes / 1048576).toFixed(1) + ' MB');
    const thumb = document.createElement(video ? 'video' : 'img');
    if (video) {
      thumb.muted = true;
      thumb.preload = 'metadata';
      thumb.playsInline = true;
      tile.innerHTML = '<svg><use href="#video"/></svg><span>MP4</span>';
    } else {
      thumb.alt = '';
      thumb.loading = 'lazy';
      tile.innerHTML = '<span>JPEG</span>';
    }
    thumb.src = url;
    tile.prepend(thumb);
    tile.onclick = () => {
      const media = document.createElement(video ? 'video' : 'img');
      media.src = url;
      if (video) {
        media.controls = true;
        media.playsInline = true;
        media.autoplay = true;
      } else media.alt = file.name;
      $('media').replaceChildren(media);
      $('filename').textContent = file.name;
      download($('save'), url, file.name);
      $('detail').showModal();
    };
    download(card.querySelector('a'), url, file.name);
    items.push(card);
  }
  $('files').replaceChildren(...items);
  $('empty').hidden = !!items.length;
  $('empty').querySelector('strong').textContent =
    'No ' + (filter === 'All' ? 'captures' : filter.toLowerCase()) + ' yet';
}
async function loadFiles() {
  const next = await api('/api/files');
  if (next.length !== files.length || next[0]?.name !== files[0]?.name) {
    files = next;
    showFiles();
  }
}
$('refresh').onclick = () => (state && online ? act('refresh') : sync(true));
$('cameras').onchange = (e) => act('select', { index: Number(e.target.value) });
$('photo').onclick = () => act('photo');
$('record').onclick = () => act(state.recording ? 'stop' : 'record');
$('pause').onclick = () => act(state.paused ? 'resume' : 'pause');
$('reset').onclick = () => act('reset');
for (const b of $('sizes').children)
  b.onclick = () => {
    if (b.dataset.size !== state.size) act('size', { size: b.dataset.size });
  };
for (const b of $('filters').children)
  b.onclick = () => {
    filter = b.textContent;
    showFiles();
  };
$('closeBtn').onclick = () => $('detail').close();
$('detail').onclose = () => $('media').replaceChildren();
$('guidesBtn').onclick = () => {
  $('guides').hidden = !$('guides').hidden;
  $('guidesBtn').setAttribute('aria-pressed', !$('guides').hidden);
};
$('full').hidden = !document.fullscreenEnabled;
$('full').onclick = () =>
  document.fullscreenElement ? document.exitFullscreen() : $('screen').requestFullscreen();
sync();
preview();
setInterval(sync, 2000);
setInterval(badge, 250);
const refreshFiles = () => {
  if (!document.hidden) loadFiles().catch(() => status(false));
};
refreshFiles();
setInterval(refreshFiles, 6000);
