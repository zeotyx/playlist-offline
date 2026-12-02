const state = document.querySelector('#release-state');
const assets = [
  ['linux-download', 'Velocear-linux-x86_64.tar.gz', 'Download for Linux ↓'],
  ['ios-download', 'Velocear.ipa', 'Download iPhone IPA ↓'],
  ['checksums', 'SHA256SUMS.txt'],
];
const origin = 'https://github.com/zeotyx/playlist-offline/releases/';
const bytes = (size) => `${(size / 1048576).toFixed(1)} MB`;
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
  state.textContent = release.tag_name.replace('velocear-', '') + (release.prerelease ? ' · Preview release' : '');
  document.querySelector('#release-notes').href = origin + 'tag/' + encodeURIComponent(release.tag_name);
}
// The page already links to a verified release if this check is unavailable.
loadRelease().catch(() => {});
