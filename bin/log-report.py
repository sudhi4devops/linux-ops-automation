#!/usr/bin/env python3
"""Summarise SSH authentication activity from /var/log/secure (RHEL) or /var/log/auth.log (Ubuntu).

Shows failed logins by source IP and by username, and successful logins, so brute-force attempts
and unexpected access stand out.

    log-report.py [--log FILE] [--top 10] [--threshold 20] [--json]
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path

FAILED = re.compile(r"Failed (?:password|publickey) for (?:invalid user )?(?P<user>\S+) from (?P<ip>[\d.:a-f]+)")
INVALID = re.compile(r"Invalid user (?P<user>\S+) from (?P<ip>[\d.:a-f]+)")
ACCEPTED = re.compile(r"Accepted (?P<method>\S+) for (?P<user>\S+) from (?P<ip>[\d.:a-f]+)")


def parse(lines):
    failed_ip, failed_user, accepted = Counter(), Counter(), Counter()
    for line in lines:
        if m := FAILED.search(line) or INVALID.search(line):
            failed_ip[m["ip"]] += 1
            failed_user[m["user"]] += 1
        elif m := ACCEPTED.search(line):
            accepted[(m["user"], m["ip"], m["method"])] += 1
    return failed_ip, failed_user, accepted


def default_log() -> Path:
    for candidate in ("/var/log/secure", "/var/log/auth.log"):
        if Path(candidate).exists():
            return Path(candidate)
    return Path("/var/log/secure")


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--log", type=Path, default=None)
    ap.add_argument("--top", type=int, default=10)
    ap.add_argument("--threshold", type=int, default=20, help="failed attempts from one IP that count as an attack")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args(argv)

    log = args.log or default_log()
    with log.open(errors="replace") as fh:
        failed_ip, failed_user, accepted = parse(fh)
    suspects = [ip for ip, n in failed_ip.items() if n >= args.threshold]

    if args.json:
        print(json.dumps({
            "failed_by_ip": dict(failed_ip.most_common(args.top)),
            "failed_by_user": dict(failed_user.most_common(args.top)),
            "accepted": [{"user": u, "ip": ip, "method": m, "count": n} for (u, ip, m), n in accepted.items()],
            "suspected_brute_force": suspects,
        }, indent=2))
    else:
        print(f"SSH report for {log}")
        print(f"\nFailed logins by source IP (top {args.top}):")
        for ip, n in failed_ip.most_common(args.top):
            print(f"  {n:6d}  {ip}{'   <-- brute force?' if ip in suspects else ''}")
        print(f"\nFailed logins by username (top {args.top}):")
        for user, n in failed_user.most_common(args.top):
            print(f"  {n:6d}  {user}")
        print("\nSuccessful logins:")
        for (user, ip, method), n in sorted(accepted.items()):
            print(f"  {n:6d}  {user} from {ip} ({method})")
    return 1 if suspects else 0


if __name__ == "__main__":
    sys.exit(main())
