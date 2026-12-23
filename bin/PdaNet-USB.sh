#!/usr/bin/env bash
set -Eeuo pipefail

if pdanet_command="$(command -v pdanet 2>/dev/null)" \
  && [[ -n "$pdanet_command" ]]; then
  :
elif [[ -x "$HOME/.local/bin/pdanet" ]]; then
  pdanet_command="$HOME/.local/bin/pdanet"
else
  printf 'ERROR: pdanet was not found in PATH or %s\n' \
    "$HOME/.local/bin/pdanet" >&2
  exit 127
fi

"$pdanet_command" usb

printf '\n'
read -r -p "Press Enter to close this window..." || true
