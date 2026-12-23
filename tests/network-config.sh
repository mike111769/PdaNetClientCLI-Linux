#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

require_line() {
  local file="$1"
  local expected="$2"
  grep -Fqx -- "$expected" "$file" \
    || fail "Missing expected line in $file: $expected"
}

# PdaNet DNSCrypt listener is separate from Ubuntu's UDP 5300 listener.
require_line "$PROJECT_DIR/bin/pdanet" \
  'readonly PDANET_DNS_PORT="${PDANET_DNS_PORT:-5301}"'

for config in \
  "$PROJECT_DIR/system/etc/dnscrypt-proxy-pdanet.toml" \
  "$PROJECT_DIR/system/etc/dnscrypt-proxy-pdanet-usb.toml"; do
  require_line "$config" \
    "listen_addresses = ['127.0.0.1:5301', '[::1]:5301']"
done

# Preserve the existing nftables redirect configuration at port 5300.
require_line "$PROJECT_DIR/system/etc/nftables-pdanet.nft" \
  '    udp dport 53 redirect to :5300'
require_line "$PROJECT_DIR/system/etc/nftables-pdanet.nft" \
  '    tcp dport 53 redirect to :5300'

service_path='Environment=PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin'

require_line \
  "$PROJECT_DIR/system/etc/systemd/system/pdanet-dnscrypt.service" \
  "$service_path"
require_line \
  "$PROJECT_DIR/system/etc/systemd/system/pdanet-dnscrypt.service" \
  'ExecStart=/usr/bin/env dnscrypt-proxy -config /etc/dnscrypt-proxy-pdanet.toml -syslog'

require_line \
  "$PROJECT_DIR/system/etc/systemd/system/pdanet-usb-dnscrypt.service" \
  "$service_path"
require_line \
  "$PROJECT_DIR/system/etc/systemd/system/pdanet-usb-dnscrypt.service" \
  'ExecStart=/usr/bin/env dnscrypt-proxy -config /etc/dnscrypt-proxy-pdanet-usb.toml -syslog'

require_line \
  "$PROJECT_DIR/system/etc/systemd/system/pdanet-redsocks.service" \
  "$service_path"
require_line \
  "$PROJECT_DIR/system/etc/systemd/system/pdanet-redsocks.service" \
  'ExecStart=/usr/bin/env redsocks -c /etc/redsocks-pdanet.conf'

# The PdaNet installer must not replace Ubuntu's own Redsocks config.
if grep -Fq '/etc/redsocks.conf' "$PROJECT_DIR/install.sh"; then
  fail "Installer unexpectedly references Ubuntu's Redsocks config."
fi

# Verify launcher and desktop entry.
[[ -x "$PROJECT_DIR/bin/PdaNet-USB.sh" ]] \
  || fail "USB launcher script is not executable."

require_line "$PROJECT_DIR/desktop/PdaNet-USB.desktop" \
  "Exec=bash -lc 'bash \"\$HOME/.local/bin/PdaNet-USB.sh\"'"
require_line "$PROJECT_DIR/desktop/PdaNet-USB.desktop" \
  'Terminal=true'

# Exercise PATH resolution.
tmp_dir="$(mktemp -d)"
trap 'rm -rf -- "$tmp_dir"' EXIT

mkdir -p "$tmp_dir/preferred-bin" "$tmp_dir/preferred-home"
cat > "$tmp_dir/preferred-bin/pdanet" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$PDANET_TEST_LOG"
MOCK
chmod +x "$tmp_dir/preferred-bin/pdanet"

printf '\n' | env \
  HOME="$tmp_dir/preferred-home" \
  PATH="$tmp_dir/preferred-bin:/usr/bin:/bin" \
  PDANET_TEST_LOG="$tmp_dir/preferred.log" \
  bash "$PROJECT_DIR/bin/PdaNet-USB.sh" >/dev/null 2>&1

[[ "$(cat "$tmp_dir/preferred.log")" == "usb" ]] \
  || fail "Launcher did not use the PATH-installed pdanet command."

# Exercise the legacy ~/.local/bin fallback with an isolated PATH.
mkdir -p "$tmp_dir/fallback-home/.local/bin" "$tmp_dir/fallback-bin"
ln -s "$(command -v bash)" "$tmp_dir/fallback-bin/bash"

cat > "$tmp_dir/fallback-home/.local/bin/pdanet" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$PDANET_TEST_LOG"
MOCK
chmod +x "$tmp_dir/fallback-home/.local/bin/pdanet"

printf '\n' | /usr/bin/env -i \
  HOME="$tmp_dir/fallback-home" \
  PATH="$tmp_dir/fallback-bin" \
  PDANET_TEST_LOG="$tmp_dir/fallback.log" \
  /bin/bash "$PROJECT_DIR/bin/PdaNet-USB.sh" >/dev/null 2>&1

[[ "$(cat "$tmp_dir/fallback.log")" == "usb" ]] \
  || fail "Launcher did not use the legacy user-local pdanet fallback."

printf 'Network configuration and launcher tests passed.\n'
