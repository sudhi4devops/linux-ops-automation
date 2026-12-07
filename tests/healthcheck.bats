#!/usr/bin/env bats

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export OPS_CONFIG=/nonexistent
}

@test "healthcheck exits with a Nagios-style code" {
  run "$ROOT/bin/healthcheck.sh"
  [[ "$status" -le 2 ]]
  [[ "$output" =~ ^(OK|WARNING|CRITICAL): ]]
}

@test "healthcheck --json emits valid JSON" {
  run "$ROOT/bin/healthcheck.sh" --json
  echo "$output" | python3 -m json.tool >/dev/null
}

@test "impossible disk threshold raises CRITICAL" {
  DISK_WARN=0 DISK_CRIT=0 run "$ROOT/bin/healthcheck.sh"
  [ "$status" -eq 2 ]
  [[ "$output" == CRITICAL* ]]
}
