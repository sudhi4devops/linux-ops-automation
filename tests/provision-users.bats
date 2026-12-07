#!/usr/bin/env bats

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  CSV="$BATS_TEST_TMPDIR/users.csv"
  cat > "$CSV" <<CSV
username,full_name,groups,ssh_public_key,state
newuser_bats,New User,opsbats,ssh-ed25519 AAAATEST new@x,present
9invalid,Bad Name,,,present
CSV
}

@test "dry run plans the user without changing the system" {
  run "$ROOT/bin/provision-users.sh" "$CSV" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY-RUN: useradd"*"newuser_bats"* ]]
  ! id newuser_bats
}

@test "invalid usernames are skipped with a warning" {
  run "$ROOT/bin/provision-users.sh" "$CSV" --dry-run
  [[ "$output" == *"skipping invalid username '9invalid'"* ]]
}

@test "missing CSV fails" {
  run "$ROOT/bin/provision-users.sh" /nonexistent.csv --dry-run
  [ "$status" -ne 0 ]
}
