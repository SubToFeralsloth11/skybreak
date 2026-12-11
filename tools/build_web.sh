#!/usr/bin/env bash
# Builds the phone/browser version into build/web (index.html + pck + wasm), and with --deploy
# publishes it to the gh-pages branch that GitHub Pages serves.
#
# Single-threaded export (no SharedArrayBuffer, so no special server headers). The game switches to
# Lite mode on the web feature tag: fixed-height 3D render, short shadows, touch controls.
#
# Usage: tools/build_web.sh [--deploy]   (runs Godot through ~/.agents/bin/gt)
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(pwd)
out="$root/build/web"
gt="$HOME/.agents/bin/gt"

mkdir -p "$out"
touch "$root/build/.gdignore"
rm -f "$out"/index.*
"$gt" godot "$root" --no-cache --timeout 900 -- --headless --export-release Web "$out/index.html"
ls -la "$out"

if [[ "${1:-}" == "--deploy" ]]; then
	remote=$(git remote get-url origin)
	tmp=$(mktemp -d)
	cp -R "$out"/. "$tmp"/
	touch "$tmp/.nojekyll"
	(
		cd "$tmp"
		git init -q -b gh-pages
		git add -A
		git commit -q -m "Publish web build $(git -C "$root" rev-parse --short HEAD)"
		git push -q -f "$remote" gh-pages
	)
	rm -rf "$tmp"
	echo "Pushed to gh-pages"
fi
