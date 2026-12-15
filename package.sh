#!/bin/bash
set -euo pipefail
desktop_root="$(cd "$(dirname "$0")" && pwd)"
desktop_stage="$(mktemp -d)"
trap 'rm -rf "$desktop_stage"' EXIT
desktop_name='intel-mac-desktop-v0.2.0-macos-intel'
mkdir -p "$desktop_stage/$desktop_name" "$desktop_root/dist"
for desktop_file in server.py install.sh README.md LICENSE; do
  cp "$desktop_root/$desktop_file" "$desktop_stage/$desktop_name/$desktop_file"
done
/usr/bin/ditto "$desktop_root/电脑控制Intel版.app" "$desktop_stage/$desktop_name/电脑控制Intel版.app"
/usr/bin/ditto -c -k --keepParent "$desktop_stage/$desktop_name" "$desktop_root/dist/$desktop_name.zip"
/usr/bin/shasum -a 256 "$desktop_root/dist/$desktop_name.zip"
