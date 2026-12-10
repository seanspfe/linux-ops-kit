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
- runs a **full system update** (kernel + security fixes) right before the final verification, so
  what you verified is what you ship — pass `--skip-update` to keep the image pinned and
  unpatched instead.
- installs the common tools: `curl`, `fastfetch` (`neofetch` as fallback) and the **official
  Ookla Speedtest CLI** — never the unofficial `speedtest-cli`.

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

### Example prompts — 示例 Prompt（中英对照）

Once the skill is installed, drive it in natural language — it works in any language.
安装好 skill 后，直接用自然语言下指令即可，中英文都行。

**Bootstrap a brand-new box — 初始化全新服务器**

> **中文**：用 linux-server-baseline skill 初始化这台新服务器：平台 `gcp`、地域 `tw`，公钥在 `~/.ssh/id_ed25519.pub`。先建好 `sean` 用户并停下，等我确认能登录后再继续硬化。
>
> **English**: Initialize this new server with the linux-server-baseline skill. Platform is `gcp`, region `tw`, my public key is `~/.ssh/id_ed25519.pub`. Create the `sean` user first and stop so I can verify the login, then continue with hardening.

**Audit an existing server — 审计已有服务器（只读）**

> **中文**：用 linux-server-baseline 检查 `<server>` 是否符合基线 —— sshd、防火墙、fail2ban、BBR/TCP 调优 —— 把不一致的地方列出来。
>
> **English**: Use linux-server-baseline to check `<server>` against the baseline — sshd, firewall, fail2ban, BBR/TCP tuning — and list anything that differs.

**Finish hardening after you have verified the login — 验证登录后收尾硬化**

> **中文**：我已确认 `ssh sean@<server>` 可用。用 linux-server-baseline 继续完成硬化：关闭 root 和密码登录，再配置防火墙、fail2ban、TCP 调优、swap 和自动更新。
>
> **English**: I have confirmed `ssh sean@<server>` works. Continue with linux-server-baseline: disable root and password login, then set up the firewall, fail2ban, TCP tuning, swap and auto-updates.

**Only set the hostname — 只改主机名**

> **中文**：用 linux-server-baseline 把 `<server>` 的主机名设为 `ubu-ali-hk`。
>
> **English**: Use linux-server-baseline to set the hostname on `<server>` to `ubu-ali-hk`.

**Preview changes first — 先预览改动**

> **中文**：用 linux-server-baseline 对 `<server>` 做一次 dry-run，把将要执行的命令给我看。
>
> **English**: Run linux-server-baseline on `<server>` in dry-run mode and show me the commands it would run.

**Fix the local SSH config — 修正本机 SSH 配置**

> **中文**：用 linux-server-baseline 把本机 `~/.ssh/config` 里 `<server-alias>` 条目的 User 改成 `sean`。
>
> **English**: Use linux-server-baseline to point the `<server-alias>` entry in my local `~/.ssh/config` at user `sean`.

**Run the script directly — 直接运行脚本**

> **中文**：运行 `skills/linux-server-baseline/scripts/baseline.sh --platform gcp --region tw --dry-run` 并总结输出。
>
> **English**: Run `skills/linux-server-baseline/scripts/baseline.sh --platform gcp --region tw --dry-run` and summarize the output.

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
# add --skip-update if you want a pinned, unpatched state instead of a full upgrade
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
