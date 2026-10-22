#!/bin/bash
set -euo pipefail
desktop_source="$(cd "$(dirname "$0")" && pwd)"
desktop_dest="$HOME/.codex/tools/intel-mac-desktop"
desktop_codex="${CODEX_BIN:-}"
if [[ -z "$desktop_codex" ]]; then
  desktop_codex="$(command -v codex || true)"
fi
if [[ -z "$desktop_codex" ]]; then
  for desktop_candidate in \
    '/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex' \
    '/Applications/Codex.app/Contents/Resources/codex-cli/bin/codex'; do
    if [[ -x "$desktop_candidate" ]]; then desktop_codex="$desktop_candidate"; break; fi
  done
fi
if [[ -z "$desktop_codex" || ! -x "$desktop_codex" ]]; then
  echo 'Codex CLI not found. Install it or set CODEX_BIN to its executable path.' >&2
  exit 1
fi
if [[ ! -x "$desktop_source/电脑控制Intel版.app/Contents/MacOS/intel-desktop" ]]; then
  echo 'Helper not built. Run bash build.sh first, or use the release package.' >&2
  exit 1
fi
/usr/bin/python3 --version >/dev/null
if [[ "$desktop_source" != "$desktop_dest" ]]; then
  mkdir -p "$desktop_dest"
  for desktop_file in server.py README.md LICENSE; do
    cp "$desktop_source/$desktop_file" "$desktop_dest/$desktop_file"
  done
  /usr/bin/ditto "$desktop_source/电脑控制Intel版.app" "$desktop_dest/电脑控制Intel版.app"
fi
mkdir -p "$HOME/.codex/intel-mac-desktop"
if [[ -f "$HOME/.codex/config.toml" ]]; then
  cp "$HOME/.codex/config.toml" "$HOME/.codex/intel-mac-desktop/config-before-install-$(date +%Y%m%d-%H%M%S).toml"
fi
"$desktop_codex" mcp add intel_mac_desktop -- /usr/bin/python3 "$desktop_dest/server.py"
"$desktop_codex" mcp get intel_mac_desktop
