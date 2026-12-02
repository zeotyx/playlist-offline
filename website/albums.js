const gallery = document.querySelector('.album-section');
const stage = gallery.querySelector('.album-stage');
const windowEl = gallery.querySelector('.album-window');
const rail = gallery.querySelector('.album-rail');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
let frame = 0;
function paint() {
  frame = 0;
  const travel = Math.max(0, rail.scrollWidth - windowEl.clientWidth);
  const animated = travel > 0 && !reducedMotion.matches && stage.offsetHeight < innerHeight;
  gallery.classList.toggle('is-animated', animated);
  if (!animated) {
    gallery.style.setProperty('--pan', '0px');
    return;
  }
  windowEl.scrollLeft = 0;
  const rect = gallery.getBoundingClientRect();
  const length = Math.max(1, rect.height - stage.offsetHeight);
  const progress = Math.min(1, Math.max(0, -rect.top / length));
  gallery.style.setProperty('--pan', `${-travel * progress}px`);
  gallery.style.setProperty('--progress', progress);
}
function schedule() {
  if (!frame) frame = requestAnimationFrame(paint);
}
addEventListener('scroll', schedule, {passive: true});
addEventListener('resize', schedule);
reducedMotion.addEventListener('change', schedule);
schedule();
