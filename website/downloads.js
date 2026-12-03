const state = document.querySelector('#release-state');
const assets = [
  ['linux-download', 'Velocear-linux-x86_64.tar.gz', 'Download for Linux ↓'],
  ['ios-download', 'Velocear.ipa', 'Download iPhone IPA ↓'],
  ['checksums', 'SHA256SUMS.txt'],
];
const origin = 'https://github.com/zeotyx/playlist-offline/releases/';
const bytes = (size) => `${(size / 1048576).toFixed(1)} MB`;
const platforms = {
  linux: {label: 'Download for Linux', install: 'Linux install steps'},
  android: {label: 'Download Android APK', install: 'Android install steps'},
  ios: {label: 'Download iPhone IPA', install: 'iPhone install steps'},
};

function identifyPlatform() {
  const agent = navigator.userAgent;
  const platform = navigator.userAgentData?.platform || navigator.platform;
  if (/android/i.test(platform + ' ' + agent)) return 'android';
  if (/iphone|ipad|ipod|ios/i.test(platform + ' ' + agent) ||
      (platform === 'MacIntel' && navigator.maxTouchPoints > 1)) return 'ios';
  if (/linux/i.test(platform) && !/cros|arm|aarch64/i.test(platform + ' ' + agent)) {
    return 'linux';
  }
  return null;
}

const device = identifyPlatform();

function syncDeviceDownload() {
  if (!device) return;
  const file = document.getElementById(`${device}-download`);
  if (!file || file.hidden) return;
  const primary = document.getElementById('device-download');
  const install = document.getElementById('device-install');
  primary.href = file.href;
  primary.textContent = platforms[device].label;
  install.href = `#install-${device}`;
  install.textContent = platforms[device].install;
  document.querySelector(`[data-platform="${device}"]`)?.setAttribute('data-current-device', '');
}

function openInstallPanel(fragment) {
  const panel = document.getElementById(fragment.slice(1));
  if (panel?.tagName === 'DETAILS' && panel.closest('#install')) panel.open = true;
}

if (device && device !== 'linux') {
  document.getElementById('install-linux').open = false;
  openInstallPanel(`#install-${device}`);
}
openInstallPanel(location.hash);
addEventListener('hashchange', () => openInstallPanel(location.hash));
document.addEventListener('click', (event) => {
  const link = event.target.closest('a[href^="#install-"]');
  if (link) openInstallPanel(link.hash);
});
syncDeviceDownload();

async function loadRelease() {
  const revalidate = Math.floor(Date.now() / 300000);
  const response = await fetch(`https://api.github.com/repos/zeotyx/playlist-offline/releases?per_page=20&refresh=${revalidate}`, {cache: 'no-store'});
  if (!response.ok) throw new Error('Release lookup failed');
  const releases = await response.json();
  const release = releases.find((item) =>
    !item.draft && /^velocear-v[\w.-]+$/.test(item.tag_name) &&
    assets.every(([, name]) => item.assets.some((asset) =>
      asset.name === name && asset.browser_download_url.startsWith(origin + 'download/')
    ))
  );
  if (!release) return;
  for (const [id, name, label] of assets) {
    const asset = release.assets.find((entry) => entry.name === name);
    const link = document.getElementById(id);
    link.href = asset.browser_download_url;
    if (label) link.textContent = `${label} · ${bytes(asset.size)}`;
    link.hidden = false;
  }
  const android = release.assets.find((asset) =>
    asset.name === 'Velocear.apk' && asset.browser_download_url.startsWith(origin + 'download/')
  );
  if (android) {
    const link = document.getElementById('android-download');
    link.href = android.browser_download_url;
    link.textContent = `Download Android APK ↓ · ${bytes(android.size)}`;
    link.hidden = false;
    document.getElementById('android-state').hidden = true;
  }
  syncDeviceDownload();
  state.textContent = release.tag_name.replace('velocear-', '') + (release.prerelease ? ' · Preview release' : '');
  document.querySelector('#release-notes').href = origin + 'tag/' + encodeURIComponent(release.tag_name);
}
// The page already links to a verified release if this check is unavailable.
loadRelease().catch(() => {});
