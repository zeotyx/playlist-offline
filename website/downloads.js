const state = document.querySelector('#release-state');
const assets = [
  ['linux-download', 'Velocear-linux-x86_64.tar.gz', 'Download for Linux ↓'],
  ['windows-download', 'Velocear-Setup.exe', 'Download Windows installer ↓'],
  ['android-download', 'Velocear.apk', 'Download Android APK ↓'],
  ['ios-download', 'Velocear.ipa', 'Download iPhone IPA ↓'],
  ['checksums', 'SHA256SUMS.txt'],
];
const origin = 'https://github.com/zeotyx/playlist-offline/releases/';
const bytes = (size) => `${(size / 1048576).toFixed(1)} MB`;
const platforms = {
  linux: {label: 'Download for Linux', install: 'Linux install steps'},
  windows: {label: 'Download Windows installer', install: 'Windows install steps'},
  android: {label: 'Download Android APK', install: 'Android install steps'},
  ios: {label: 'Download iPhone IPA', install: 'iPhone install steps'},
};

function identifyPlatform() {
  const agent = navigator.userAgent;
  const platform = navigator.userAgentData?.platform || navigator.platform;
  if (/android/i.test(platform + ' ' + agent)) return 'android';
  if (/iphone|ipad|ipod|ios/i.test(platform + ' ' + agent) ||
      (platform === 'MacIntel' && navigator.maxTouchPoints > 1)) return 'ios';
  if (/windows|^win32$/i.test(platform)) return 'windows';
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

function syncReleaseDetails(release) {
  const version = release.tag_name.replace('velocear-', '');
  const releaseUrl = `${origin}tag/${encodeURIComponent(release.tag_name)}`;
  document.querySelector('#comparison-release').textContent = `Features in the published ${version} builds.`;
  document.querySelectorAll('[data-release-version]').forEach((item) => {
    item.textContent = version;
  });

  const upcoming = document.querySelector('#upcoming');
  upcoming.querySelector('h3').textContent = `New in ${version}`;
  const summary = (release.body || '')
      .replace(/```[\s\S]*?```/g, '')
      .split('\n')
      .map((line) => line.replace(/^\s*(?:[-*#>]\s*)+/, '').trim())
      .find((line) => line && !/^download from supported catalogs/i.test(line));
  if (summary) upcoming.querySelector('p').textContent = summary.slice(0, 280);

  const history = document.querySelector('.release-history');
  let latest = history.querySelector('[data-latest-release]');
  if (latest?.dataset.releaseTag !== release.tag_name) {
    latest = document.createElement('li');
    latest.dataset.latestRelease = '';
    latest.dataset.releaseTag = release.tag_name;
    const heading = document.createElement('h3');
    const link = document.createElement('a');
    link.href = releaseUrl;
    link.textContent = `Velocear ${version}`;
    heading.append(link);
    const time = document.createElement('time');
    time.dateTime = release.published_at.slice(0, 10);
    time.textContent = new Intl.DateTimeFormat(undefined, {
      dateStyle: 'long', timeZone: 'UTC',
    }).format(new Date(release.published_at));
    const description = document.createElement('p');
    description.textContent = summary || 'See the release notes for this update.';
    latest.append(heading, time, description);
    history.prepend(latest);
  }
}

function releaseVersion(tag) {
  const match = tag.match(/^velocear-v(\d+)\.(\d+)\.(\d+)(?:-beta\.(\d+))?$/);
  if (!match) return null;
  return [
    Number(match[1]), Number(match[2]), Number(match[3]),
    match[4] === undefined ? 1 : 0,
    match[4] === undefined ? 0 : Number(match[4]),
  ];
}

function compareReleaseVersions(left, right) {
  const a = releaseVersion(left);
  const b = releaseVersion(right);
  if (!a) return b ? 1 : 0;
  if (!b) return -1;
  for (let index = 0; index < a.length; index += 1) {
    if (a[index] !== b[index]) return b[index] - a[index];
  }
  return 0;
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
  const release = releases.filter((item) =>
    !item.draft && /^velocear-v[\w.-]+$/.test(item.tag_name) &&
    assets.every(([, name]) => item.assets.some((asset) =>
      asset.name === name && asset.browser_download_url.startsWith(origin + 'download/')
    ))
  ).sort((left, right) => compareReleaseVersions(left.tag_name, right.tag_name))[0];
  if (!release) return;
  for (const [id, name, label] of assets) {
    const asset = release.assets.find((entry) => entry.name === name);
    const link = document.getElementById(id);
    link.href = asset.browser_download_url;
    if (label) link.textContent = `${label} · ${bytes(asset.size)}`;
    link.hidden = false;
  }
  const arm64 = release.assets.find((asset) =>
    asset.name === 'Velocear-android-arm64.apk' &&
    asset.browser_download_url.startsWith(origin + 'download/')
  );
  const arm64Link = document.getElementById('android-arm64-download');
  if (arm64 && arm64Link) {
    arm64Link.href = arm64.browser_download_url;
    arm64Link.textContent = `Download smaller ARM64 APK · ${bytes(arm64.size)}`;
    arm64Link.hidden = false;
  }
  syncDeviceDownload();
  state.textContent = release.tag_name.replace('velocear-', '') + (release.prerelease ? ' · Preview release' : '');
  document.querySelector('#release-notes').href = origin + 'tag/' + encodeURIComponent(release.tag_name);
  syncReleaseDetails(release);
}
// The page already links to a verified release if this check is unavailable.
loadRelease().catch(() => {});
