const tourCaptions = {
  search: {title: 'Search', alt: 'Velocear Search showing a list of playlist results'},
  library: {title: 'Library', alt: 'Velocear Library showing saved playlists'},
  'now-playing': {title: 'Now Playing', alt: 'Velocear Now Playing with transport controls'},
};

async function loadTourScreens() {
  const response = await fetch('media/screens.json');
  if (!response.ok) return;
  const screenshots = await response.json();

  for (const figure of document.querySelectorAll('.tour-screen[data-screen]')) {
    const key = figure.dataset.screen;
    const filename = screenshots[key];
    // Match the exact, local capture name for each supported screen.
    if (filename !== `${key}-390.png` || !Object.hasOwn(tourCaptions, key)) {
      continue;
    }
    const capture = new Image();
    capture.src = `media/${filename}`;
    capture.decode().then(() => {
      const screenshot = figure.querySelector('img');
      screenshot.src = capture.src;
      screenshot.alt = tourCaptions[key].alt;
      screenshot.width = capture.naturalWidth;
      screenshot.height = capture.naturalHeight;
      figure.querySelector('figcaption').textContent = tourCaptions[key].title;
      figure.hidden = false;
    }).catch(() => {
      // Keep the existing screenshot or current text-only section.
    });
  }
}

loadTourScreens().catch(() => {});
