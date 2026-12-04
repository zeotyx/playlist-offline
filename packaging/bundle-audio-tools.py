"""Stage pinned upstream desktop audio tools next to the app."""
import hashlib
from pathlib import Path, PurePosixPath
import shutil
import subprocess
import sys
import tarfile
import tempfile
from urllib.request import Request, urlopen
import zipfile

FFMPEG_TAG = "autobuild-2026-12-03-12-48"
RELEASES = {
    "linux": [
        ("BtbN/FFmpeg-Builds", FFMPEG_TAG, "ffmpeg-n8.1.4-linux64-gpl-8.1.tar.xz", "e832b4561680cc0980dbeac8f02c6dcdb5a1a5f97ae8f9ea689df280603bc826"),
        ("yt-dlp/yt-dlp", "2026.11.23", "yt-dlp_linux", "249ddb058234276bc449b9cd9492aad9f133bda5923c61a9e39983ae114ef17d"),
        ("denoland/deno", "v2.9.8", "deno-x86_64-unknown-linux-gnu.zip", "e890975bc2549807bbcc0b584ffafda72cc7c93349dd99c80483dd784f6c4609"),
    ],
    "windows": [
        ("BtbN/FFmpeg-Builds", FFMPEG_TAG, "ffmpeg-n8.1.4-win64-gpl-8.1.zip", "c20a76695d3f14e1a2fb5923782522d58ebda1937ec97c077ae39a5b388aa517"),
        ("yt-dlp/yt-dlp", "2026.11.23", "yt-dlp.exe", "622ed48023cac1daa52a3bf3a6ac38f03514de214b5f0fa069389fd0f6d17e5c"),
        ("denoland/deno", "v2.9.8", "deno-x86_64-pc-windows-msvc.zip", "cba84b26e0df5ae7f74fc66b86a95b866872a86292ebd84fa1e959927edd93bf"),
    ],
}


def download(url, path):
    with urlopen(Request(url, headers={"User-Agent": "Velocear CI"}), timeout=90) as response:
        with path.open("wb") as target:
            shutil.copyfileobj(response, target)


def extract(path, destination, selected):
    if path.suffix == ".zip":
        with zipfile.ZipFile(path) as archive:
            for member in archive.infolist():
                name = PurePosixPath(member.filename).name
                if name in selected and not member.is_dir():
                    with archive.open(member) as source, (destination / name).open("wb") as target:
                        shutil.copyfileobj(source, target)
    else:
        with tarfile.open(path, "r|xz") as archive:
            for member in archive:
                name = PurePosixPath(member.name).name
                if name in selected and member.isfile():
                    with archive.extractfile(member) as source, (destination / name).open("wb") as target:
                        shutil.copyfileobj(source, target)


def main(platform, bundle):
    tools = Path(bundle) / "audio-tools"
    tools.mkdir(parents=True, exist_ok=True)
    suffix = ".exe" if platform == "windows" else ""
    licenses = tools / "licenses"
    licenses.mkdir(exist_ok=True)
    root = Path(__file__).resolve().parents[1]
    shutil.copyfile(root / "LICENSE", licenses / "Velocear-GPL-3.0.txt")
    shutil.copyfile(root / "THIRD_PARTY_NOTICES.md", licenses / "Velocear-THIRD_PARTY_NOTICES.md")
    shutil.copyfile(root / "assets/fonts/OFL.txt", licenses / "DM-Sans-OFL.txt")
    sources = []
    with tempfile.TemporaryDirectory() as working:
        for repo, tag, name, expected in RELEASES[platform]:
            url = f"https://github.com/{repo}/releases/download/{tag}/{name}"
            asset = Path(working) / name
            download(url, asset)
            with asset.open("rb") as source:
                actual = hashlib.file_digest(source, "sha256").hexdigest()
            if actual != expected:
                raise RuntimeError(f"Unexpected checksum for {name}")
            sources.append(f"{repo} {tag}\nBinary: {url}\nSource: https://github.com/{repo}/tree/{tag}\n")
            if repo.startswith("BtbN"):
                extract(asset, tools, {"ffmpeg" + suffix, "ffprobe" + suffix})
                extract(asset, licenses, {"LICENSE.txt", "COPYING.GPLv3", "COPYING.LGPLv3"})
                sources.append("FFmpeg source: https://github.com/FFmpeg/FFmpeg/tree/n8.1.4\n")
            elif repo.startswith("yt-dlp"):
                shutil.move(asset, tools / ("yt-dlp" + suffix))
                download(f"https://raw.githubusercontent.com/{repo}/{tag}/LICENSE", licenses / "yt-dlp-LICENSE")
                download(f"https://raw.githubusercontent.com/{repo}/{tag}/THIRD_PARTY_LICENSES.txt", licenses / "yt-dlp-THIRD_PARTY_LICENSES.txt")
                sources.append("Bundled components: https://github.com/yt-dlp/yt-dlp/blob/2026.11.23/README.md#the-licenses")
            else:
                extract(asset, tools, {"deno" + suffix})
                download(f"https://raw.githubusercontent.com/{repo}/{tag}/LICENSE.md", licenses / "deno-LICENSE.md")

    (licenses / "Sources.txt").write_text("\n".join(sources), encoding="utf-8")
    for name in ("ffmpeg", "ffprobe", "yt-dlp", "deno"):
        binary = (tools / (name + suffix)).resolve()
        binary.chmod(0o755)
        subprocess.run(
            [str(binary), "-version" if name in ("ffmpeg", "ffprobe") else "--version"],
            check=True,
        )


if __name__ == "__main__":
    main(*sys.argv[1:])
