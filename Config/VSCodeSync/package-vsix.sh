#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=${1:?Usage: package-vsix.sh OUTPUT.vsix}
case "$out" in /*) ;; *) out="$OLDPWD/$out";; esac
scratch=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/paper-vsix.XXXXXXXX")
trap '/bin/rm -rf -- "$scratch"' EXIT
mkdir "$scratch/extension"
cp package.json extension.cjs README.md "$scratch/extension/"
cp ../../LICENSE "$scratch/extension/LICENSE"
cp -R tex "$scratch/extension/"
esbuild=${ESBUILD:-esbuild}
command -v "$esbuild" >/dev/null || { printf 'Install esbuild or set ESBUILD to its executable.\n' >&2; exit 1; }
upstream_revision=09767b57309f8c26685c924385e70cd77bbb0d77
if [[ -n ${RTEX_UPSTREAM_SOURCE:-} ]]; then
    source_dir=$(cd "$RTEX_UPSTREAM_SOURCE" && pwd)
    [[ $(git -C "$source_dir" rev-parse HEAD) = "$upstream_revision" && -z $(git -C "$source_dir" status --porcelain --untracked-files=no) ]]
else
    source_dir="$scratch/source"
    git init -q "$source_dir"
    git -C "$source_dir" fetch -q --depth=1 https://github.com/HenryXiaoYang/realtime-tex-vsc-plugin.git "$upstream_revision"
    git -C "$source_dir" checkout -q --detach FETCH_HEAD
    [[ $(git -C "$source_dir" rev-parse HEAD) = "$upstream_revision" ]]
fi
mkdir "$scratch/upstream" "$scratch/extension/media"
cp -R "$source_dir/src" "$source_dir/webview" "$scratch/upstream/"
cp "$source_dir"/media/gutter-*.svg "$scratch/extension/media/"
cp "$source_dir/LICENSE" "$scratch/extension/LICENSE-RealtimeTeX.txt"
cp rtex-backend.ts "$scratch/"
(cd "$scratch/upstream"; git apply "$OLDPWD/rtex-session.patch")
"$esbuild" "$scratch/rtex-backend.ts" --bundle --platform=node --target=node18 --format=cjs \
    --external:vscode --legal-comments=inline --outfile="$scratch/extension/rtex-backend.cjs"
version=$(/usr/bin/plutil -extract version raw -o - package.json)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
/usr/bin/sed "s/@VERSION@/$version/g" extension.vsixmanifest.in >"$scratch/extension.vsixmanifest"
cp vsix-content-types.xml "$scratch/[Content_Types].xml"
(cd "$scratch"; /usr/bin/zip -q -r paper.vsix extension extension.vsixmanifest '[Content_Types].xml')
mv -f "$scratch/paper.vsix" "$out"
