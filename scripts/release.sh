#!/bin/bash
# 从已跟踪文件构建，避免带入本地配置和开发目录。
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(uname -m) == arm64 ]] || { echo "请在 Apple Silicon 原生终端构建"; exit 1; }
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
mkdir -p build
out=$(mktemp -d "$PWD/build/release.XXXXXXXX")
tmp=$(mktemp -d /tmp/duolife.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
git archive HEAD | tar -x -C "$tmp"
cd "$tmp"
[[ $(plutil -extract CFBundleShortVersionString raw Resources/Info.plist) == "$version" ]]
bash scripts/package.sh release
app=build/DuoLife.app
codesign --verify --deep --strict "$app"
lipo -verify_arch arm64 "$app/Contents/MacOS/DuoLife"
if grep -aq '/Users/' "$app/Contents/MacOS/DuoLife"; then
    echo "二进制含用户目录，请检查"
    exit 1
fi
zip="$out/DuoLife-$version-arm64.zip"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$zip"
sha=$(shasum -a 256 "$zip" | cut -d' ' -f1)
mkdir "$out/Casks"
cat > "$out/Casks/duolife.rb" <<RUBY
cask "duolife" do
  version "$version"
  sha256 "$sha"

  url "https://github.com/xcaiii/DuoLife/releases/download/v#{version}/DuoLife-#{version}-arm64.zip"
  name "DuoLife"
  desc "Calendar and reminder planner with work and personal modes"
  homepage "https://github.com/xcaiii/DuoLife"

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "DuoLife.app"
end
RUBY
echo "$out"
