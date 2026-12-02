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
    scene.style.setProperty('--scene-shift', `${offset * 12}px`);
    scene.style.setProperty('--scene-lift', `${offset * -26}px`);
    scene.style.setProperty('--scene-turn', `${offset * -8}deg`);
  }
}

function schedule() {
  if (!frame) frame = requestAnimationFrame(paint);
}
addEventListener('scroll', schedule, {passive: true});
addEventListener('resize', schedule);
reducedMotion.addEventListener('change', schedule);
schedule();
