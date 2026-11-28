"""Shrink the build: every images/*.png becomes a lossy WebP with alpha, and
audio/music.wav becomes an MP3 (needs ffmpeg). The asset paths in scene.rml
are repointed by a find-and-replace of the file= attribute only.

Run it after any tool that writes images/*.png (cut_layers, hero_side,
enemies, creatures, queen, colossus) or audio (sounds).

usage: python tools/compress_assets.py
"""
import os
import shutil
import subprocess

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMG = os.path.join(ROOT, "images")
SCENE = os.path.join(ROOT, "scene.rml")


def main():
    src = open(SCENE, encoding="utf-8").read()
    before = after = 0
    for name in sorted(os.listdir(IMG)):
        if not name.endswith(".png"):
            continue
        png = os.path.join(IMG, name)
        webp = png[:-4] + ".webp"
        Image.open(png).save(webp, "WEBP", quality=86, method=6)
        before += os.path.getsize(png)
        after += os.path.getsize(webp)
        os.remove(png)
        src = src.replace(f'file="images/{name}"', f'file="images/{name[:-4]}.webp"')
    print(f"images: {before // 1024} KB png -> {after // 1024} KB webp")

    wav = os.path.join(ROOT, "audio", "music.wav")
    ff = shutil.which("ffmpeg")
    if os.path.exists(wav) and ff:
        mp3 = wav[:-4] + ".mp3"
        subprocess.run([ff, "-y", "-loglevel", "error", "-i", wav, "-codec:a", "libmp3lame", "-b:a", "96k", mp3], check=True)
        print(f"music: {os.path.getsize(wav) // 1024} KB wav -> {os.path.getsize(mp3) // 1024} KB mp3")
        os.remove(wav)
        src = src.replace('file="audio/music.wav"', 'file="audio/music.mp3"')
    open(SCENE, "w", encoding="utf-8", newline="\n").write(src)


if __name__ == "__main__":
    main()
