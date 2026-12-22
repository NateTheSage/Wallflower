#!/bin/sh
# Build Wallflower's page, which .github/workflows/site.yml puts on GitHub Pages.
#   sh site/build.sh <out dir> [site url]
set -eu
out=${1:?usage: build.sh <out dir> [site url]}
url=${2:-https://natethesage.github.io/Wallflower}
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$out"
for f in style.css flower.svg pattern.svg fraunces.woff2 inter.woff2 Fraunces-OFL.txt Inter-OFL.txt; do
  cp "$here/$f" "$out/$f"
done
cp "$here/../Images/brand/icon.svg" "$here/../Images/brand/social-preview.png" "$out/"
sed "s#@URL@#${url%/}#g" "$here/index.html" > "$out/index.html"
