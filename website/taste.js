const notice = document.querySelector('#cookie-notice');
const rail = document.querySelector('.album-rail');
const buttons = [...document.querySelectorAll('.taste-options button')];
const genres = buttons.map(button => button.textContent.trim());
const preferenceKey = 'velocear_taste';
const consentKey = 'velocear_consent';
const readCookie = name => document.cookie.split('; ').find(part => part.startsWith(name + '='))?.slice(name.length + 1);
const writeCookie = (name, value, lifetime) => {
  document.cookie = `${name}=${value}; Max-Age=${lifetime}; Path=/; SameSite=Lax; Secure`;
};
let consent = readCookie(consentKey);
let scores = {};
let selected = null;
let albums = [];
if (consent === 'allow') {
  try {
    scores = JSON.parse(decodeURIComponent(readCookie(preferenceKey) || '%7B%7D'));
  } catch {
    scores = {};
  }
}
function remember() {
  if (consent === 'allow') {
    writeCookie(preferenceKey, encodeURIComponent(JSON.stringify(scores)), 180 * 86400);
  }
}
function chooseConsent(choice) {
  consent = choice;
  writeCookie(consentKey, choice, 180 * 86400);
  if (choice === 'allow') remember();
  else {
    scores = {};
    selected = null;
    writeCookie(preferenceKey, '', 0);
    render();
  }
  notice.hidden = true;
}
notice.hidden = consent === 'allow' || consent === 'reject';
document.querySelector('#cookie-decline').addEventListener('click', () => chooseConsent('reject'));
document.querySelector('#cookie-accept').addEventListener('click', () => chooseConsent('allow'));
document.querySelector('#cookie-settings').addEventListener('click', () => {
  notice.hidden = false;
  document.querySelector('#cookie-decline').focus();
});

function render() {
  buttons.forEach(button => button.setAttribute('aria-pressed', String(button.textContent.trim() === selected)));
  if (!albums.length) return;
  const rank = album => (Number(scores[album.genre]) || 0) +
    (album.genre === selected ? 100 : 0);
  const ranked = [...albums].sort((a, b) => rank(b) - rank(a));
  const personalized = selected || genres.some(genre => scores[genre] > 0);
  const picks = personalized ? ranked.slice(0, 4) :
    genres.map(genre => ranked.find(album => album.genre === genre)).filter(Boolean);
  rail.replaceChildren(...picks.map(album => {
    const figure = document.createElement('figure');
    figure.className = 'album';
    const link = document.createElement('a');
    link.href = album.url;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    link.addEventListener('click', () => {
      scores[album.genre] = (Number(scores[album.genre]) || 0) + 1;
      remember();
    });
    const img = document.createElement('img');
    img.src = album.image;
    img.alt = '';
    img.width = img.height = 250;
    const caption = document.createElement('figcaption');
    const title = document.createElement('strong');
    title.textContent = album.title;
    const artist = document.createElement('span');
    artist.textContent = album.artist;
    caption.append(title, artist);
    figure.append(link);
    link.append(img, caption);
    return figure;
  }));
}
buttons.forEach(button => button.addEventListener('click', () => {
  const genre = button.textContent.trim();
  selected = genre;
  scores[genre] = (Number(scores[genre]) || 0) + 2;
  remember();
  render();
}));
fetch('catalog.json').then(response => {
  if (!response.ok) throw new Error('Catalog unavailable');
  return response.json();
}).then(data => {
  albums = data;
  render();
}).catch(() => {
  buttons.forEach(button => { button.disabled = true; });
  document.querySelector('#music-note').textContent = 'Album picks are temporarily unavailable.';
});
