# linux-ops-kit

A personal toolkit for Linux server operations: **agent skills**, scripts and notes I reuse when
provisioning, hardening and maintaining servers.

## Contents

| Path | What it is |
|---|---|
| `skills/linux-server-baseline/` | Agent skill: bring a fresh Linux server to a standard hardened baseline |
| `skills/linux-server-baseline/scripts/baseline.sh` | Idempotent script that automates the same steps |
| `skills/linux-server-baseline/references/os-matrix.md` | Per-distro package/service/firewall details |

More tools and docs will be added here over time.

## skills/linux-server-baseline

Provisions and hardens a fresh Linux server (Debian/Ubuntu, RHEL family, Arch, openSUSE):

- creates the admin user **`sean`** with passwordless sudo (`NOPASSWD:ALL`);
- installs the SSH key, then — **only after you confirm a fresh `sean` login works** — disables root
  login and password authentication;
- sets a normalized hostname `<distro3>-<platform>-<region>` (e.g. `ubu-gcp-tw`);
- configures firewall (ufw/firewalld) and fail2ban;
- applies BBR + TCP/network sysctl tuning, adds swap and automatic security updates.

### Use it with an agent

The skill is a standard `SKILL.md` — copy or symlink the folder into your agent's skills directory:

~~~bash
git clone https://github.com/seanspfe/linux-ops-kit.git
# Claude Code
ln -s "$PWD/linux-ops-kit/skills/linux-server-baseline" ~/.claude/skills/linux-server-baseline
# Codex
ln -s "$PWD/linux-ops-kit/skills/linux-server-baseline" ~/.codex/skills/linux-server-baseline
# pi agent
ln -s "$PWD/linux-ops-kit/skills/linux-server-baseline" ~/.pi/skills/linux-server-baseline
~~~

Any agent with a `SKILL.md` convention can load the folder; agents without one can still follow
`SKILL.md` as a plain runbook.

### Or run the script directly

~~~bash
sudo bash skills/linux-server-baseline/scripts/baseline.sh \
    --ssh-port 22 \
    --app-ports "80 443" \
    --pubkey-file ~/.ssh/id_ed25519.pub \
    --platform gcp \
    --region tw
# then verify a fresh "sean" login, and re-run to finish hardening:
sudo bash skills/linux-server-baseline/scripts/baseline.sh --i-verified
~~~

`--i-verified` is the deliberate gate: hardening (disabling root/password login) will not run until
you say the new login works. `--dry-run` prints commands without executing.

## Placeholders

Everything host-specific has been stripped out. Where a value depends on your environment, the docs
use placeholders — replace them before use:

| Placeholder | Meaning |
|---|---|
| `<server>` / `<host-or-ip>` | the target server's SSH alias or address |
| `<server-alias>` | the `Host` name you use in `~/.ssh/config` |
| `<your-user>` | your local admin/login user |
| `<pubkey>` | path to your SSH public key |
| `<distro3>` / `<platform>` / `<region>` | hostname segments, see the skill |

No real hostnames, IP addresses, keys, credentials or ssh-config entries are committed here.
