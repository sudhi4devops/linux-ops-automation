import importlib.util
from pathlib import Path

spec = importlib.util.spec_from_file_location("log_report", Path(__file__).parents[1] / "bin" / "log-report.py")
log_report = importlib.util.module_from_spec(spec)
spec.loader.exec_module(log_report)

LINES = [
    "Dec  7 10:00:01 h sshd[1]: Failed password for root from 203.0.113.9 port 51234 ssh2",
    "Dec  7 10:00:02 h sshd[1]: Failed password for invalid user admin from 203.0.113.9 port 51235 ssh2",
    "Dec  7 10:00:03 h sshd[1]: Invalid user test from 198.51.100.7 port 4000",
    "Dec  7 10:00:04 h sshd[1]: Accepted publickey for sudheesh from 10.0.0.5 port 52000 ssh2",
    "Dec  7 10:00:05 h systemd[1]: Started Session 4 of user sudheesh.",
]


def test_parse_counts():
    failed_ip, failed_user, accepted = log_report.parse(LINES)
    assert failed_ip == {"203.0.113.9": 2, "198.51.100.7": 1}
    assert failed_user["admin"] == 1
    assert accepted == {("sudheesh", "10.0.0.5", "publickey"): 1}


def test_exit_code_flags_brute_force(tmp_path, capsys):
    log = tmp_path / "secure"
    log.write_text("\n".join(LINES))
    assert log_report.main(["--log", str(log), "--threshold", "2"]) == 1
    assert "brute force" in capsys.readouterr().out
    assert log_report.main(["--log", str(log), "--threshold", "50", "--json"]) == 0
