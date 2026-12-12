# Linux Ops Automation — Bash & Python Toolkit with systemd Timers

![ci](https://github.com/sudhi4devops/linux-ops-automation/actions/workflows/ci.yml/badge.svg)
![Bash](https://img.shields.io/badge/Bash-shellcheck%20clean-4EAA25?logo=gnubash)
![systemd](https://img.shields.io/badge/systemd-timers-30D475)

Everyday Linux operations automated and tested: **health checks**, **verified backups with retention and
off-site copy to Azure**, **idempotent user provisioning**, and an **SSH security report**, scheduled with
hardened **systemd timers** instead of cron. CI installs the toolkit on a real systemd host and runs it.

## Tools

| Script | What it does |
|---|---|
| `bin/healthcheck.sh` | Disk & inode usage, memory, load per CPU, **failed systemd units**, NTP sync. Nagios-style exit codes (0/1/2), `--json` output, Teams/Slack alert on CRITICAL |
| `bin/backup.sh` | tar.gz backup → **sha256 checksum → integrity verification** → optional **azcopy to Azure Blob with managed identity** → retention cleanup. `flock` prevents overlapping runs. `--dry-run` (`-N`) previews sources, archive name and expired files |
| `bin/provision-users.sh` | Creates/locks users and installs SSH keys from a CSV. **Idempotent**, input-validated, `--dry-run` mode, leavers are locked (not deleted) for audit |
| `bin/log-report.py` | Parses `/var/log/secure` or `auth.log`: failed logins by IP and user, successful logins, **brute-force detection** (non-zero exit for automation) |
| `lib/common.sh` | Shared logging (stderr + syslog), locking, webhook alerts, config loading |

## Scheduling with systemd

```mermaid
flowchart LR
  T1[ops-healthcheck.timer<br/>every 5 min] --> S1[ops-healthcheck.service<br/>ProtectSystem=strict · NoNewPrivileges]
  T2[ops-backup.timer<br/>01:30 nightly · Persistent] --> S2[ops-backup.service<br/>Nice=19 · idle I/O]
  S1 -->|CRITICAL| W[Teams / Slack webhook]
  S2 --> B[(/backup)] -->|azcopy + managed identity| AZ[(Azure Blob)]
  S1 & S2 --> J[journald / syslog]
```

Why timers over cron: logs land in the journal, `Persistent=true` catches up on missed runs after a reboot,
`RandomizedDelaySec` spreads load across a fleet, and the units are **sandboxed**.

## Install

```bash
sudo ./install.sh                     # copies to /opt/ops-automation, enables timers
sudo vi /etc/ops-automation.conf      # thresholds, backup sources, webhook
systemctl list-timers 'ops-*'
```

Ad hoc:

```bash
/opt/ops-automation/bin/healthcheck.sh --json
sudo /opt/ops-automation/bin/backup.sh -s "/etc /var/www" -d /backup -r 14 --dry-run   # preview, writes nothing
sudo /opt/ops-automation/bin/backup.sh -s "/etc /var/www" -d /backup -r 14
sudo /opt/ops-automation/bin/provision-users.sh users.csv --dry-run
sudo /opt/ops-automation/bin/log-report.py --threshold 20
```

## Testing

- **shellcheck** on every script.
- **bats** tests: backup creates, verifies, **restores** and expires archives, and dry run leaves the destination untouched; health check exit codes and JSON;
  user provisioning dry run and validation.
- **pytest** for the log parser.
- An **integration job** runs `install.sh` on an Ubuntu runner, verifies the unit files with
  `systemd-analyze verify`, starts both services and checks the backup checksum.

## License

MIT
