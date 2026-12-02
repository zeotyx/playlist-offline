const state = document.querySelector('#release-state');
const assets = [
  ['linux-download', 'Velocear-linux-x86_64.tar.gz'],
  ['ios-download', 'Velocear.ipa'],
  ['checksums', 'SHA256SUMS.txt'],
];
const origin = 'https://github.com/zeotyx/playlist-offline/releases/';
const bytes = (size) => `${(size / 1048576).toFixed(1)} MB`;
async function loadRelease() {
  const response = await fetch('https://api.github.com/repos/zeotyx/playlist-offline/releases?per_page=20');
  if (!response.ok) throw new Error('Release lookup failed');
  const releases = await response.json();
  const release = releases.find((item) =>
    !item.draft && /^velocear-v[\w.-]+$/.test(item.tag_name) &&
    assets.every(([, name]) => item.assets.some((asset) =>
      asset.name === name && asset.browser_download_url.startsWith(origin + 'download/')
    ))
  );
  if (!release) {
    state.textContent = 'The first Velocear build is on its way.';
    return;
  }
  for (const [id, name] of assets) {
    const asset = release.assets.find((entry) => entry.name === name);
    const link = document.getElementById(id);
    link.href = asset.browser_download_url;
    if (id !== 'checksums') link.textContent += ` · ${bytes(asset.size)}`;
    link.hidden = false;
  }
  state.textContent = release.tag_name.replace('velocear-', '') + (release.prerelease ? ' · Preview release' : '');
  document.querySelector('#release-notes').href = origin + 'tag/' + encodeURIComponent(release.tag_name);
}
loadRelease().catch(() => {
  state.textContent = 'Download status is unavailable. Check Releases below.';
});
