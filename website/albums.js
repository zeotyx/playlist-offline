const scenes = [...document.querySelectorAll('.scroll-scene')];
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
let frame = 0;

function paint() {
  frame = 0;
  document.documentElement.classList.toggle('has-scroll-motion', !reducedMotion.matches);
  if (reducedMotion.matches) return;
  const height = innerHeight;
  const offsets = scenes.map(scene => {
    const rect = scene.getBoundingClientRect();
    const relative = (rect.top + rect.height / 2 - height / 2) / height;
    return Math.max(-1, Math.min(1, relative));
  });
  for (const [index, scene] of scenes.entries()) {
    const offset = offsets[index];
    const depth = -Math.abs(offset) * 135;
    scene.style.setProperty('--scene-depth', `${depth}px`);
    scene.style.setProperty('--scene-lift', `${offset * 16}px`);
    scene.style.setProperty('--scene-tilt', `${offset * -9}deg`);
    scene.style.setProperty('--scene-side', `${offset * -13}deg`);
    scene.style.setProperty('--scene-progress', `${offset}`);
  }

  const width = document.documentElement.clientWidth;
  for (const cover of document.querySelectorAll('.album')) {
    const rect = cover.getBoundingClientRect();
    const x = Math.max(-1, Math.min(1, (rect.left + rect.width / 2 - width / 2) / (width * .58)));
    const y = Math.max(-1, Math.min(1, (rect.top + rect.height / 2 - height * .54) / (height * .8)));
    cover.style.setProperty('--album-yaw', `${-x * 15}deg`);
    cover.style.setProperty('--album-z', `${(1 - Math.abs(x)) * 38 - Math.abs(y) * 18}px`);
    cover.style.setProperty('--album-y', `${Math.abs(x) * 8}px`);
  }
}

function schedule() {
  if (!frame) frame = requestAnimationFrame(paint);
}
addEventListener('scroll', schedule, {passive: true});
addEventListener('resize', schedule);
reducedMotion.addEventListener('change', schedule);
schedule();

const albumRail = document.querySelector('.album-rail');
const revealObserver = !reducedMotion.matches && 'IntersectionObserver' in window
  ? new IntersectionObserver(entries => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        entry.target.classList.add('is-visible');
        revealObserver.unobserve(entry.target);
      }
    }, {threshold: 0.12, rootMargin: '0px 0px -5% 0px'})
  : null;

function prepareReveals(root = document) {
  if (!revealObserver) return;
  const targets = root.querySelectorAll('.section-head, .platforms article, .install h2, .install details, .tour-heading, .tour-copy, .tour-screen, .album-heading, .album');
  targets.forEach((target, index) => {
    if (target.classList.contains('reveal-ready')) return;
    target.style.setProperty('--reveal-delay', `${Math.min(index % 4, 3) * 70}ms`);
    target.classList.add('reveal-ready');
    revealObserver.observe(target);
  });
}

prepareReveals();
if (albumRail) {
  new MutationObserver(() => {
    schedule();
    prepareReveals(albumRail);
  }).observe(albumRail, {childList: true});
}

if (matchMedia('(hover: hover) and (pointer: fine)').matches) {
  const tilt = (surface, event) => {
    if (reducedMotion.matches) return;
    const bounds = surface.getBoundingClientRect();
    const x = (event.clientX - bounds.left) / bounds.width - .5;
    const y = (event.clientY - bounds.top) / bounds.height - .5;
    surface.style.setProperty('--pointer-yaw', `${x * 8}deg`);
    surface.style.setProperty('--pointer-pitch', `${y * -6}deg`);
  };
  const reset = surface => {
    surface.style.removeProperty('--pointer-yaw');
    surface.style.removeProperty('--pointer-pitch');
  };
  for (const surface of document.querySelectorAll('.tour-screen, .platforms article')) {
    surface.addEventListener('pointermove', event => tilt(surface, event));
    surface.addEventListener('pointerleave', () => reset(surface));
  }
  albumRail?.addEventListener('pointermove', event => {
    const cover = event.target.closest('.album');
    if (cover) tilt(cover, event);
  });
  albumRail?.addEventListener('pointerout', event => {
    const cover = event.target.closest('.album');
    if (cover && !cover.contains(event.relatedTarget)) reset(cover);
  });
}
