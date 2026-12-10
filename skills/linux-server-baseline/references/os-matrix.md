# OS matrix

Per-family details the agent needs when running the baseline. Read this when the detected family is
not `debian`, or when a command in `SKILL.md` does not apply verbatim.

## Package names

| tool | debian/ubuntu | rhel/fedora | arch | suse |
|---|---|---|---|---|
| shell | `zsh` | `zsh` | `zsh` | `zsh` |
| core | `git curl wget vim htop jq` | same | same | same |
| fail2ban | `fail2ban` | `fail2ban` (**EPEL**) | `fail2ban` | `fail2ban` |
| firewall | `ufw` | `firewalld` | `nftables`/`ufw` | `firewalld` |
| time | `chrony` | `chrony` | `chrony` | `chrony` |
| auto-updates | `unattended-upgrades` | `dnf-automatic` | distro timer | `zypper` timer |
| docker | `docker.io` or `docker-ce` | `docker-ce` (from repo) | `docker` | `docker` |

## Admin group

- debian/ubuntu: `sudo`
- rhel/arch/suse: `wheel`

## sshd

- service unit: `ssh` on debian/ubuntu, `sshd` elsewhere.
- drop-in dir `/etc/ssh/sshd_config.d/` is included by default on Ubuntu 22.04+, Debian 12+,
  RHEL 9+, Fedora. On RHEL/EL8 check `grep -R 'sshd_config.d' /etc/ssh/sshd_config` first; if absent,
  append the same directives to `/etc/ssh/sshd_config`.
- SELinux (rhel) with a non-default SSH port: `semanage port -a -t ssh_port_t -p tcp <port>`
  (package `policycoreutils-python-utils`).

## fail2ban

- RHEL/Fedora needs EPEL (`dnf install epel-release`) before `fail2ban`.
- `backend = systemd` works on any systemd host.
- Ban action: `nftables` where nftables is the firewall; on firewalld hosts use
  `firewallcmd-ipset` (or `firewallcmd-rich-rules`).
- If Step 8 masks `systemd-timesyncd`, that unit only exists on Debian/Ubuntu.

## Time sync

Install and enable `chrony`; on Debian/Ubuntu mask `systemd-timesyncd` so it does not fight chrony.

## SELinux / AppArmor

- rhel: SELinux is enforcing by default — check ports and file contexts after moving services.
- debian/ubuntu: AppArmor — no action needed for this baseline.

## Extras by family

- debian: `apt update` before installing; `needrestart` may prompt.
- rhel: enable `epel-release` and `dnf-plugins-core`; use `systemctl` for timers.
- arch: `pacman -Sy` then install; no separate auto-update daemon by default.
- suse: `zypper --non-interactive`; services under `firewalld`.

## Common tools (Step 1c)

| tool | debian | rhel | arch | suse |
|---|---|---|---|---|
| system info | `fastfetch`, else `neofetch` | `fastfetch`, else `neofetch` | `fastfetch`, else `neofetch` | `fastfetch`, else `neofetch` |
| speed test | official `speedtest` (packagecloud deb repo) | official `speedtest` (packagecloud rpm repo) | official tarball → `/usr/local/bin/speedtest` | official tarball → `/usr/local/bin/speedtest` |

- `neofetch` was archived in 2024 — it is a fallback only; prefer `fastfetch`.
- `curl` is part of the base packages (Step 1) and is required by the Ookla repo script.
- Never install `speedtest-cli` (the Python client): unofficial, different servers, different
  numbers. Remove any old/unofficial binary before installing the official one.
- Ookla ships official builds for Linux (x86_64 / i386 / aarch64 / armhf / armel), macOS, Windows
  and FreeBSD — there is no official Arch or SUSE repo, so use the tarball. The pin `1.2.0` is the
  current official build (2026-12); check <https://www.speedtest.net/apps/cli> for newer ones.
- First run needs `--accept-license`; the binary is proprietary and must not be redistributed or
  baked into images.

## System update (Step 10)

Run the full upgrade after the baseline steps, right before the final verify. The index refresh
happens early (Step 1 on debian).

| family | upgrade command | reboot indicator |
|---|---|---|
| debian | `apt-get update && DEBIAN_FRONTEND=noninteractive apt-get -y full-upgrade` | `/var/run/reboot-required` exists; `needrestart` lists services |
| rhel | `dnf -y upgrade` | `dnf needs-restarting -r` exits non-zero |
| arch | `pacman -Syu --noconfirm` | kernel change → reboot (compare `uname -r` before/after) |
| suse | `zypper --non-interactive update` | `zypper ps -s` lists services on deleted files |

A kernel/glibc update needs a reboot. Never reboot silently — agree with the user first, reboot
once, then run the final verification on the post-reboot state.

## Hostname distro codes (`distro3`)

Used by the `<distro3>-<platform>-<region>` hostname format.

| code | distro |
|---|---|
| `ubu` | Ubuntu |
| `deb` | Debian / Raspbian |
| `cen` | CentOS |
| `roc` | Rocky |
| `alm` | AlmaLinux |
| `fed` | Fedora |
| `arc` | Arch |
| `sus` | openSUSE / SLES |

Unknown distros fall back to the first three characters of `$ID`. Map explicitly — do not rely on
string slicing for the known ones.
