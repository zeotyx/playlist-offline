const gallery = document.querySelector('.album-section');
const stage = gallery.querySelector('.album-stage');
const viewport = gallery.querySelector('.album-window');
const albums = [...gallery.querySelectorAll('.album')];
const counter = gallery.querySelector('.album-counter');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
let frame = 0;
const clamp = (value) => Math.min(1, Math.max(0, value));
const pad = (value) => String(value).padStart(2, '0');

function paint() {
  frame = 0;
  const animated = !reducedMotion.matches && innerHeight >= 450 && innerWidth >= 300;
  gallery.classList.toggle('is-animated', animated);
  if (!animated) return;

  const rect = gallery.getBoundingClientRect();
  const travel = Math.max(1, rect.height - stage.offsetHeight);
  const progress = clamp(-rect.top / travel);
  const camera = progress * (albums.length * 410 + 280);
  const aisle = Math.max(82, Math.min(212, viewport.clientWidth * .22));
  gallery.style.setProperty('--progress', progress);
  counter.textContent = pad(Math.min(albums.length, 1 + Math.floor(camera / 410))) + ' / ' + pad(albums.length);

  albums.forEach((album, index) => {
    const side = index % 2 === 0 ? -1 : 1;
    const depth = camera - 280 - index * 410;
    const fade = clamp((530 - depth) / 270);
    album.style.setProperty('--x', `${side * aisle}px`);
    album.style.setProperty('--y', `${side * 16}px`);
    album.style.setProperty('--z', `${Math.min(depth, 530)}px`);
    album.style.setProperty('--angle', `${-side * 19}deg`);
    album.style.setProperty('--visibility', fade * (.47 + .53 * clamp((depth + 1400) / 1150)));
  });
}

function schedule() {
  if (!frame) frame = requestAnimationFrame(paint);
}
addEventListener('scroll', schedule, {passive: true});
addEventListener('resize', schedule);
reducedMotion.addEventListener('change', schedule);
schedule();
