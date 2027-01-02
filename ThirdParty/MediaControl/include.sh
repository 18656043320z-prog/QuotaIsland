#!/bin/bash
# Sourced by build.sh with a private temporary stage and the target app.
if [[ "$(uname -m)" != arm64 ]]; then
    echo '音乐增强仅支持 Apple 芯片。可运行 bash build.sh 离线构建基础版。' >&2
    exit 1
fi
case "$(sw_vers -productVersion | cut -d. -f1)" in
    27) digest=15d8d463bfb11c304e4dc52dfc23019077c8dfa65318cc8332d83f6457d58a59 ;;
    26) digest=f89184ccb3585b3558fda4f14d35a31041917cfc6fd7d83ba1f9431114c6ca64 ;;
    15) digest=6d4157ae2d89e89e2e911a215b672b46d17e28ff38ee443f86c1def353af8e52 ;;
    *) echo '当前系统没有匹配的音乐组件。可运行 bash build.sh 构建基础版。' >&2; exit 1 ;;
esac
archive="$stage/media-control.tar.gz"
echo '正在下载并校验 Homebrew 的 media-control 0.9.1…'
# QQ== is the public anonymous pull marker for GHCR, not a user credential.
# Never forward the header to a redirected host.
curl -q --proto '=https' --proto-redir '=https' --fail --silent --show-error \
    --location --max-time 90 --retry 2 --header 'Authorization: Bearer QQ==' \
    "https://ghcr.io/v2/homebrew/core/media-control/blobs/sha256:$digest" -o "$archive"
actual="$(shasum -a 256 < "$archive" | awk '{print $1}')"
if [[ "$actual" != "$digest" ]]; then
    echo '音乐组件校验失败，已停止构建。' >&2
    exit 1
fi
tar -xzf "$archive" -C "$stage"
source_dir="$stage/media-control/0.9.1"
dest="$app/Contents/Resources/MediaControl"
mkdir -p "$dest"
for part in bin lib Frameworks; do
    ditto "$source_dir/$part" "$dest/$part"
done
cp -X ThirdParty/MediaControl/LICENSE ThirdParty/MediaControl/LICENSE-adapter "$dest/"
test -x "$dest/bin/media-control"
