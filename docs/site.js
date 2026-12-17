// The demo in the notch. Nothing here is saved or sent anywhere.
// Sizes and places are in the app's own points, as [left, top, width, height].
const tabs = { Capture: ['capture', 89, 40, 92, 28], Draw: ['draw', 185, 40, 80, 28], Clipboard: ['clipboard', 269, 40, 103, 28], Settings: ['settings', 376, 40, 95, 28] };
const tools = {
  Pens: ['pens', 16, 82, 32, 32], Laser: ['laser', 47, 82, 30, 32], Eraser: ['eraser', 78, 82, 30, 32], Shapes: ['shapes', 109, 82, 31, 32],
  Mouse: ['draw', 317, 82, 30, 32], Done: ['close', 488, 84, 56, 28],
};
const sections = { General: ['general', 16, 80, 126, 30], Appearance: ['appearance', 16, 114, 126, 30], About: ['about', 16, 148, 126, 30] };
const modes = { 'Entire screen': ['preview', 16, 80, 304, 34], Area: ['preview', 16, 116, 304, 34], 'Window or menu': ['preview', 16, 152, 304, 34] };
const links = { 'Check for Updates': ['https://github.com/AbdulRafay710/NotchSnip/releases', 397, 95, 147, 25], 'User Guide': ['guide.html', 173, 145, 182, 30], Privacy: ['privacy.html', 362, 145, 182, 30] };

const views = {
  capture: [560, 240, 'The Capture tab: entire screen, area, window or menu, a timer, and the last screenshot', { ...tabs, ...modes }],
  preview: [440, 144, 'The preview after a screenshot: Copied, with View, Save and Retake', {}],
  draw: [560, 131, 'The Draw tab, with the mouse selected', { ...tabs, ...tools }],
  pens: [560, 171, 'The Draw tab with six pens, colours and thickness', { ...tabs, ...tools }],
  laser: [560, 131, 'The Draw tab with the laser selected', { ...tabs, ...tools }],
  eraser: [560, 131, 'The Draw tab with the eraser selected', { ...tabs, ...tools }],
  shapes: [560, 171, 'The Draw tab with four shapes, colours and thickness', { ...tabs, ...tools }],
  clipboard: [560, 372, 'The Clipboard tab, with pinned and recent copies', tabs],
  settings: [560, 250, 'The Settings tab', { ...tabs, ...sections }],
  general: [560, 250, 'General settings: start at login, clipboard history and quit', { ...tabs, ...sections }],
  appearance: [560, 250, 'Appearance settings: camera outline, panel style and clipboard layout', { ...tabs, ...sections }],
  about: [560, 250, 'About NotchSnip, with its version and links', { ...tabs, ...sections, ...links }],
};

const notch = document.getElementById('notch');
const panel = document.getElementById('panel');
const cutout = document.getElementById('cutout');
let current = 'capture', pending, previewEnds;

for (const [name, [width, height, alt, spots]] of Object.entries(views)) {
  const view = document.createElement('div');
  view.className = 'view';
  view.id = `view-${name}`;
  view.style.cssText = `--w: ${width}; --h: ${height}`;
  const image = new Image(width, height);
  image.alt = alt;
  image.src = `images/demo-${name}.png`;
  view.append(image);
  for (const [label, [target, x, y, w, h]] of Object.entries(spots)) {
    const isLink = target.includes('.');
    const spot = document.createElement(isLink ? 'a' : 'button');
    spot.className = 'spot';
    spot.style.cssText = `--x: ${x}; --y: ${y}; --sw: ${w}; --sh: ${h}`;
    spot.setAttribute('aria-label', label);
    if (target.startsWith('https:')) { spot.target = '_blank'; spot.rel = 'noopener'; }
    if (isLink) spot.href = target;
    else spot.addEventListener('click', (event) => pick(target, label, event.detail === 0));
    view.append(spot);
  }
  panel.append(view);
}


function showView(name) {
  current = name;
  clearTimeout(previewEnds);
  for (const view of panel.children) view.classList.toggle('on', view.id === `view-${name}`);
  const [width, height] = views[name];
  notch.style.cssText = `--wide: ${width}; --high: ${height}`;
  document.body.style.setProperty('--height', notch.classList.contains('open') ? height : 0);
}

function pick(target, label, usedKeyboard) {
  if (target === 'close') return show(false);
  showView(target);
  if (target === 'preview') previewEnds = setTimeout(() => show(false), 3000);  // As long as in the app.
  if (usedKeyboard) document.querySelector(`#view-${target} [aria-label="${label}"]`)?.focus();
}

function show(open) {
  clearTimeout(pending);
  const isOpen = notch.classList.contains('open');
  notch.classList.toggle('open', open);
  panel.inert = !open;  // The keyboard can't reach its buttons while they're hidden.
  cutout.setAttribute('aria-expanded', open);
  if (open && !isOpen && current === 'preview') current = 'capture';
  showView(current);
}

// Like the app, it waits a moment, so passing over the notch doesn't open it.
function showSoon(open) {
  clearTimeout(pending);
  pending = setTimeout(() => show(open), open ? 90 : 260);
}

notch.addEventListener('pointerenter', (event) => { if (event.pointerType === 'mouse') showSoon(true); });
notch.addEventListener('pointerleave', (event) => { if (event.pointerType === 'mouse' && current !== 'preview') showSoon(false); });
cutout.addEventListener('click', (event) => {
  show(true);
  // Opened with the keyboard: go inside, because the panel comes before this button.
  if (event.detail === 0) panel.querySelector('.on .spot')?.focus();
});
document.addEventListener('click', (event) => { if (!notch.contains(event.target)) show(false); });
notch.addEventListener('focusout', (event) => {
  if (event.relatedTarget && !notch.contains(event.relatedTarget)) show(false);
});
document.addEventListener('keydown', (event) => { if (event.key === 'Escape') show(false); });
addEventListener('scroll', () => { if (scrollY > innerHeight / 3 && notch.classList.contains('open')) show(false); }, { passive: true });
panel.inert = true;
showView(current);
