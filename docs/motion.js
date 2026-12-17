// Shared by every page: galleries, gentle motion, Copy buttons and the list on the left. The browser does the scrolling itself.
const isCalm = matchMedia('(prefers-reduced-motion: reduce)');
const icon = (path) => `<svg viewBox="0 0 16 16" aria-hidden="true"><path d="${path}"/></svg>`;
const icons = { back: icon('M10 3L5 8l5 5'), next: icon('M6 3l5 5-5 5'), pause: icon('M5.5 4v8M10.5 4v8'), play: icon('M5.5 3.5v9L12 8z') };

function button(name, picture, action) {
  const made = document.createElement('button');
  made.type = 'button';
  made.setAttribute('aria-label', name);
  if (picture) { made.innerHTML = icons[picture]; made.className = 'round'; }
  made.addEventListener('click', action);
  return made;
}

function setUpGallery(gallery) {
  const track = gallery.querySelector('.slides');
  const slides = [...track.children];
  let front = -1, isPlaying = false, isSeen = false, isPointedAt = false, timer;

  const place = (index) => slides[index].offsetLeft - slides[0].offsetLeft;
  const go = (index) => track.scrollTo({ left: place(index), behavior: isCalm.matches ? 'auto' : 'smooth' });
  const choose = (index) => { play(false); go(index); };

  const controls = document.createElement('div');
  const back = button('Previous picture', 'back', () => choose(front - 1));
  const next = button('Next picture', 'next', () => choose(front + 1));
  const dots = document.createElement('div');
  controls.className = 'controls';
  dots.className = 'dots';
  dots.append(...slides.map((slide, index) => button(slide.querySelector('b').textContent.replace(/\.$/, ''), null, () => choose(index))));
  controls.append(dots, back, next);

  // It plays through once, only while someone can see it, and stops for good when they take over.
  const playButton = button('Pause', 'pause', () => {
    const starts = !isPlaying;
    play(starts);
    if (starts) go(front === slides.length - 1 ? 0 : front + 1);
  });
  function play(plays) {
    isPlaying = plays;
    playButton.innerHTML = plays ? icons.pause : icons.play;
    playButton.setAttribute('aria-label', plays ? 'Pause' : 'Play');
    wait();
  }
  function wait() {
    clearTimeout(timer);
    if (isPlaying && isSeen && !isPointedAt && !document.hidden) timer = setTimeout(() => go(front + 1), 4500);
  }
  if ('plays' in gallery.dataset && !isCalm.matches) {
    controls.prepend(playButton);
    play(true);
    for (const kind of ['pointerdown', 'keydown']) track.addEventListener(kind, () => play(false));
    track.addEventListener('wheel', (event) => { if (Math.abs(event.deltaX) > Math.abs(event.deltaY)) play(false); }, { passive: true });
    track.addEventListener('pointerenter', (event) => { isPointedAt = event.pointerType === 'mouse'; wait(); });
    track.addEventListener('pointerleave', () => { isPointedAt = false; wait(); });
    document.addEventListener('visibilitychange', wait);
    new IntersectionObserver(([entry]) => { isSeen = entry.isIntersecting; wait(); }, { threshold: 0.6 }).observe(track);
  }

  function update() {
    const left = track.scrollLeft, isAtEnd = left >= track.scrollWidth - track.clientWidth - 2;
    let nearest = 0;
    for (let index = 1; index < slides.length; index += 1) {
      if (Math.abs(place(index) - left) < Math.abs(place(nearest) - left)) nearest = index;
    }
    if (isAtEnd && left > 2) nearest = slides.length - 1;
    if (nearest === front) return;
    front = nearest;
    slides.forEach((slide, index) => slide.classList.toggle('front', index === front));
    [...dots.children].forEach((dot, index) => dot.setAttribute('aria-current', index === front));
    back.disabled = front === 0;
    next.disabled = front === slides.length - 1;
    if (isPlaying && front === slides.length - 1) play(false);
    else wait();
  }
  track.addEventListener('scroll', update, { passive: true });
  track.addEventListener('keydown', (event) => {
    const step = { ArrowLeft: -1, ArrowRight: 1 }[event.key];
    if (!step) return;
    event.preventDefault();
    choose(Math.min(slides.length - 1, Math.max(0, front + step)));
  });
  addEventListener('resize', update);
  gallery.append(controls);
  gallery.classList.add('ready');
  update();
}
document.querySelectorAll('.gallery').forEach(setUpGallery);

// The home page's sections glide in once, the first time they're scrolled to.
const arriving = document.querySelectorAll('.feature > *, .private .wrap > *');
const watcher = new IntersectionObserver((entries) => {
  for (const entry of entries) {
    if (!entry.isIntersecting) continue;
    entry.target.classList.remove('waiting');
    watcher.unobserve(entry.target);
  }
}, { rootMargin: '0px 0px -12% 0px' });
for (const part of arriving) {
  part.classList.add('arrives', 'waiting');
  part.classList.toggle('later', part.matches(':nth-child(2)'));
  watcher.observe(part);
}

// Tells separate swipes apart. A trackpad keeps sending movement after the fingers lift, always slower and slower,
// so only a pause, a turn or a clear speed-up is a new swipe. `read` returns -1, 0 or 1: the sections to move.
function swipeReader() {
  let recent = [], last = -Infinity, lastGap, lastSize, way = 0, hasMoved, isFading, total, peak, low, movedAt = -Infinity;
  const begin = (sign) => { way = sign; hasMoved = isFading = false; total = peak = 0; low = Infinity; };

  return function read(time, delta, page) {
    const gap = time - last, sign = Math.sign(delta);
    // A mouse wheel turned step by step has a pause before every event, and the steps don't get smaller.
    const isStep = gap > 120 && lastGap > 120 && Math.abs(delta) > lastSize * 0.9;
    if (gap > 300 || isStep || sign !== way) { recent = []; begin(sign); }
    [last, lastGap, lastSize] = [time, gap, Math.abs(delta)];
    // Over a few events, because a busy browser joins several into a large one.
    recent.push({ size: Math.abs(delta), span: Math.min(300, Math.max(1, gap)) });
    let size = 0, span = 0;
    for (let index = recent.length - 1; index >= 0 && span < 45; index -= 1) { size += recent[index].size; span += recent[index].span; }
    if (recent.length > 60) recent.shift();
    const speed = size / Math.max(span, 45);

    if (isFading && speed > low * 1.5 + 0.35) begin(way);
    total += Math.abs(delta);
    peak = Math.max(peak, speed);
    if (speed < peak * 0.5) isFading = true;
    if (isFading) low = Math.min(low, speed);
    // A mouse wheel that keeps turning doesn't slow down.
    const keepsTurning = hasMoved && !isFading && speed > peak * 0.85 && total > page * 0.9 && time - movedAt > 550;
    if ((hasMoved && !keepsTurning) || total < 4) return 0;
    [hasMoved, total, movedAt] = [true, 0, time];
    return sign;
  };
}

// The home page moves one section per swipe or turn of the wheel, and quick swipes add up. CSS locks it to the sections,
// but springs back after a light swipe, so it's off while this moves. Touch screens and the keyboard are left to the browser.
const stops = [...document.querySelectorAll('.locks :is(.intro, .feature, .private)')];
if (stops.length) {
  const locks = matchMedia('(min-height: 520px)'), read = swipeReader();
  const page = document.documentElement;
  let goal = null, place, speed, lastFrame;  // `goal` is the section it's on its way to.

  const end = () => Math.min(stops[goal].offsetTop, page.scrollHeight - innerHeight);
  const jump = (top) => scrollTo({ top, behavior: 'instant' });
  function stop() {
    if (goal === null) return;
    goal = null;
    page.style.scrollSnapType = '';
  }
  function step(time) {
    if (goal === null) return;
    // A spring without a bounce. It keeps its speed when the goal changes.
    const passed = Math.min(0.05, Math.max(0, time - lastFrame) / 1000), pull = 10, left = place - end();
    const fade = Math.exp(-pull * passed), push = speed + pull * left;
    place = end() + (left + push * passed) * fade;
    speed = (speed - pull * push * passed) * fade;
    lastFrame = time;
    const isThere = Math.abs(place - end()) < 0.5 && Math.abs(speed) < 20;
    jump(isThere ? end() : place);
    if (isThere) stop();
    else requestAnimationFrame(step);
  }
  function move(way) {
    const nearest = stops.reduce((best, stop, index) =>
      Math.abs(stop.offsetTop - scrollY) < Math.abs(stops[best].offsetTop - scrollY) ? index : best, 0);
    const next = (goal ?? nearest) + way;
    if (!stops[next]) return;
    // The demo makes the first section taller while it's open.
    if (document.querySelector('.notch.open')) show(false);  // In site.js.
    const isMoving = goal !== null;
    goal = next;
    if (isMoving) return;
    page.style.scrollSnapType = 'none';
    if (isCalm.matches) { jump(end()); return stop(); }
    [place, speed, lastFrame] = [scrollY, 0, performance.now()];
    requestAnimationFrame(step);
  }

  addEventListener('wheel', (event) => {
    const isSideways = Math.abs(event.deltaX) > Math.abs(event.deltaY);
    if (event.ctrlKey || isSideways || !event.deltaY || !locks.matches) return;
    const isTooTall = stops.some((stop) => stop.offsetHeight > innerHeight + 2);
    if (goal === null && isTooTall && !document.querySelector('.notch.open')) return;  // It has to scroll as usual.
    event.preventDefault();
    const way = read(event.timeStamp, event.deltaY * (event.deltaMode ? 30 : 1), innerHeight);
    if (way) move(way);
  }, { passive: false });
  // Anything else the reader does with the page comes first.
  for (const kind of ['pointerdown', 'keydown', 'touchstart']) addEventListener(kind, stop, { passive: true });
}

// The list on the left shows which section is being read.
const contents = document.querySelector('.contents');
if (contents) {
  const links = [...contents.querySelectorAll('a')];
  const sections = links.map((link) => document.querySelector(link.hash));
  let clicked = null;

  const mark = () => {
    // A line a quarter of the way down the window. Near the end it moves to the bottom, so the last short sections get a turn.
    const left = document.documentElement.scrollHeight - innerHeight - scrollY;
    const line = innerHeight - Math.min(innerHeight * 0.75, Math.max(0, left));
    const passed = sections.filter((section) => section.getBoundingClientRect().top <= line).length;
    const now = clicked ?? links[Math.max(0, passed - 1)];
    if (now.hasAttribute('aria-current')) return;
    links.forEach((link) => link.removeAttribute('aria-current'));
    now.setAttribute('aria-current', 'true');
    const place = now.offsetTop - contents.offsetTop;
    if (place < contents.scrollTop || place + now.offsetHeight > contents.scrollTop + contents.clientHeight) contents.scrollTop = place - 40;
  };
  // A clicked section stays marked until the reader scrolls, even if the page is too short to bring it to the top.
  const follow = () => { clicked = links.find((link) => link.hash === location.hash) ?? null; mark(); };
  links.forEach((link) => link.addEventListener('click', () => { clicked = link; mark(); }));
  for (const kind of ['wheel', 'touchmove', 'keydown', 'pointerdown']) {
    addEventListener(kind, (event) => { if (!contents.contains(event.target)) clicked = null; }, { passive: true });
  }
  addEventListener('hashchange', follow);
  addEventListener('scroll', mark, { passive: true });
  addEventListener('resize', mark);
  follow();
}

// Links within a page glide too. A link from another page still lands at once.
addEventListener('load', () => setTimeout(() => document.documentElement.classList.add('ready'), 300));

for (const copy of document.querySelectorAll('.command button')) {
  copy.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(copy.previousElementSibling.textContent);
      copy.textContent = 'Copied';
    } catch {
      copy.textContent = 'Select it';
    }
    setTimeout(() => { copy.textContent = 'Copy'; }, 1500);
  });
}
