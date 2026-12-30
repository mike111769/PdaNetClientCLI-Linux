# PdaNet Linux CLI

A standalone Linux client for PdaNet+ Wi-Fi proxy and USB tethering modes.
It does not use Android's built-in tethering APIs.

**Test status:** Exercised on Fedora Linux 43 and the author's Ubuntu system. A
fresh installation in an Ubuntu Live session was also tested successfully,
including a real PdaNet+ USB connection and Internet access. The package tables
describe intended dependencies; they do not claim that every distribution
release has been tested.

## Install

Run:

```bash
./install.sh
```

The installer:

- installs the required packages with DNF, APT, or Pacman;
- installs root-owned `pdanet` to `/usr/local/bin` and the USB tunnel helper to
  `/usr/local/libexec`;
- installs nftables, redsocks, dnscrypt-proxy, and systemd configuration
  under `/etc`;
- configures a scoped `/etc/sudoers.d/pdanet` rule (validated with `visudo`) so
  `pdanet` can toggle Wi-Fi and USB modes without prompting for your password
  every time (pass `--no-passwordless` to skip this);
- uses `sudo` (or runs directly as root) for privileged installation steps;
- validates the CLI and USB protocol codec.

The systemd services are installed but are not enabled at boot. The CLI
starts and stops them as needed.

The systemd units resolve `dnscrypt-proxy` and `redsocks` through an explicit PATH that includes both `/usr/bin` and `/usr/sbin`. This accommodates distribution-specific executable locations.

## Ubuntu DNS and Redsocks notes

On the Ubuntu development system, the distribution's own
`redsocks.service` uses `/etc/redsocks.conf`, including a `dnstc` UDP
listener on port 5300. PdaNet's DNSCrypt listener therefore uses port
5301 in both Wi-Fi and USB modes.

Keep Ubuntu's `redsocks.service` and `/etc/redsocks.conf` separate from
PdaNet's services and configuration. The PdaNet installer installs its
own `/etc/redsocks-pdanet.conf`; it does not replace Ubuntu's
`/etc/redsocks.conf`.

The existing DNS redirect entries in
`system/etc/nftables-pdanet.nft` targeting port 5300 are intentionally
preserved in this source recovery. They are not the DNSCrypt listener
setting and must not be changed as part of the 5301 repair.

## Dependencies

The installer checks the native package database and installs only missing
packages. The exact package names are:

| Distribution                      | Packages                                                                                                                   |
| --------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| Fedora / DNF                      | `android-tools bash coreutils curl dnscrypt-proxy gawk glibc grep iproute nftables python3 redsocks sudo systemd util-linux` |
| Debian / Ubuntu / Linux Mint / APT | `adb bash coreutils curl dnscrypt-proxy gawk grep iproute2 libc-bin nftables python3 redsocks sudo systemd util-linux`     |
| Arch / Pacman                     | `android-tools bash coreutils curl dnscrypt-proxy gawk glibc grep iproute2 nftables python redsocks sudo systemd util-linux` |

The main components are ADB for the USB transport, Python for the USB
tunnel helper, iproute and nftables for routing, redsocks for Wi-Fi proxy
mode, dnscrypt-proxy for encrypted DNS in both modes, systemd/resolvectl for
service and DNS management, and `sudo` for privileged operations. Curl and the
standard shell utilities are used for connection checks and lifecycle
management.

For development-only user-local installation (`~/.local`) without package or
system changes:

```bash
./install.sh --skip-packages --skip-system
```

## How it connects

In Wi-Fi Direct mode, the computer joins the network created by the PdaNet
phone app. The CLI sends TCP traffic to the phone's HTTP proxy at
`192.168.49.1:8000`: nftables redirects local TCP connections into
redsocks, while dnscrypt-proxy supplies DNS. The phone then makes the
outbound Internet connections on the computer's behalf.

In USB mode, ADB forwards a dynamically selected localhost port to the
PdaNet service listening on the phone. The USB helper performs PdaNet's
binary handshake, creates the `pdanet0` TUN interface at `10.1.19.2`, and
encapsulates raw IPv4 packets into PdaNet frames. The CLI installs routes
for that interface and runs a local DNS-over-HTTPS resolver whose TCP
connection crosses the tunnel. The phone decapsulates the packets, performs
userspace forwarding, and sends response packets back through the same ADB
connection.

## USB tethering

### Prepare and authorize the phone

The installer includes ADB (`adb`) as a dependency. Before the first USB
connection:

1. On the Android phone, enable **Developer options** and **USB debugging**.
2. Open PdaNet+ and enable **USB Tether**.
3. Connect the unlocked phone to the computer with a USB data cable.
4. When Android displays **Allow USB debugging?**, select **Always allow from
   this computer** (if this is a trusted computer) and tap **Allow**.

Verify that ADB can see an authorized device:

```bash
adb devices -l
```

The phone should appear with the state `device`, for example:

```text
List of devices attached
YOUR_DEVICE_SERIAL    device
```

If the state is `unauthorized`, unlock the phone and accept the USB debugging
authorization prompt on the phone, then run `adb devices -l` again. If no
authorization prompt appears, reconnect the USB cable and check that USB
debugging is still enabled. You can restart ADB and check again with:

```bash
adb kill-server
adb start-server
adb devices -l
```

If it remains unauthorized and the phone still does not show the prompt,
use **Revoke USB debugging authorizations** in Android Developer options,
reconnect the phone, and accept the new prompt. If no device is listed at all,
check the USB cable (it must support data), the USB connection, and USB
debugging.

### Test and connect

Once `adb devices -l` shows the phone as `device`, run the isolated test:

```bash
pdanet usb test
```

This checks the local USB protocol, the ADB connection to the phone's PdaNet
service, and a DNS request through the tunnel. It does not change the
computer's default routes.

After the isolated test passes, enable the USB tunnel:

```bash
pdanet usb
pdanet usb status
```

To disconnect and restore the computer's normal DNS and routes:

```bash
pdanet usb off
```

**Important:** `pdanet usb` changes the host's Internet routes and DNS, so it
can interrupt existing network sessions. Use `pdanet usb off` to disconnect.

If more than one authorized ADB device is connected, running `pdanet usb`
or `pdanet usb test` in a terminal opens an on-screen selection menu showing
each device's model and ADB serial. Choose the phone running PdaNet+ USB Tether;
enter `q` to cancel. This avoids accidentally selecting another connected
Android device, such as an Android TV box. For non-interactive use, a
zero-based index can still be supplied (for example, `pdanet usb 1` or
`pdanet usb test 1`). Indexes can change when devices connect or disconnect,
so check the list again if your devices change. You can also set
`PDANET_ADB_SERIAL` to the phone's ADB serial; an explicit index takes
precedence.

## Wi-Fi Direct proxy

Connect the computer to the phone's PdaNet Wi-Fi Direct network, then run:

```bash
pdanet on
pdanet status
pdanet test
pdanet off
```

The Wi-Fi mode transparently carries TCP and DNS through PdaNet's HTTP
proxy. It does not carry ICMP or arbitrary UDP, so use `pdanet test`
instead of `ping`.

## Desktop USB launcher

The repository includes `bin/PdaNet-USB.sh` and
`desktop/PdaNet-USB.desktop`. The wrapper starts `pdanet usb`, keeps the
terminal open until Enter is pressed, resolves a system-wide `pdanet` from
PATH first, and falls back to `~/.local/bin/pdanet`.

The desktop entry expects the wrapper at
`~/.local/bin/PdaNet-USB.sh`. Copy the repository assets there and to the
Desktop or applications directory when ready to adopt them. Back up any
existing launcher files before replacing them. The installer does not
overwrite existing Desktop launchers.

## Source tests

Run the non-installing source checks from the project root:

- `bash tests/usb-selection.sh`
- `bash tests/network-config.sh`
- `python3 libexec/pdanet-usb-helper --self-test`

These checks do not install files or start/stop system services.

## Files

- `bin/pdanet`: lifecycle CLI for Wi-Fi and USB modes
- `libexec/pdanet-usb-helper`: Linux TUN to PdaNet protocol bridge
- `system/etc`: nftables, redsocks, dnscrypt-proxy, and systemd files
- `install.sh`: dependency and file installer
