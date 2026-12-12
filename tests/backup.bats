#!/usr/bin/env bats

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export OPS_CONFIG=/nonexistent OPS_LOCK_DIR="$BATS_TEST_TMPDIR"
  SRC="$BATS_TEST_TMPDIR/src"
  DEST="$BATS_TEST_TMPDIR/dest"
  mkdir -p "$SRC/etc"
  echo "setting=1" > "$SRC/etc/app.conf"
}

@test "creates a verified archive with checksum" {
  run "$ROOT/bin/backup.sh" -s "$SRC" -d "$DEST" -n unit
  [ "$status" -eq 0 ]
  archive=$(ls "$DEST"/unit-*.tar.gz)
  (cd "$DEST" && sha256sum -c "$(basename "$archive").sha256")
  tar -tzf "$archive" | grep -q "etc/app.conf"
}

@test "archive restores the original content" {
  "$ROOT/bin/backup.sh" -s "$SRC" -d "$DEST" -n unit
  restore="$BATS_TEST_TMPDIR/restore"
  mkdir -p "$restore"
  tar -xzf "$DEST"/unit-*.tar.gz -C "$restore"
  diff -r "$SRC" "$restore${SRC}"
}

@test "old backups are removed by retention" {
  mkdir -p "$DEST"
  touch -d "30 days ago" "$DEST/unit-old.tar.gz"
  run "$ROOT/bin/backup.sh" -s "$SRC" -d "$DEST" -n unit -r 7
  [ "$status" -eq 0 ]
  [ ! -e "$DEST/unit-old.tar.gz" ]
}

@test "rejects a non-numeric retention" {
  run "$ROOT/bin/backup.sh" -s "$SRC" -d "$DEST" -r abc
  [ "$status" -ne 0 ]
}

@test "missing sources are skipped with a warning" {
  run "$ROOT/bin/backup.sh" -s "$SRC /does/not/exist" -d "$DEST" -n unit
  [ "$status" -eq 0 ]
  [[ "$output" == *"skipping missing source /does/not/exist"* ]]
}

@test "fails when no source exists" {
  run "$ROOT/bin/backup.sh" -s "/does/not/exist" -d "$DEST" -n unit
  [ "$status" -ne 0 ]
}

@test "--dry-run writes nothing and leaves the destination empty" {
  mkdir -p "$DEST"
  run "$ROOT/bin/backup.sh" -s "$SRC" -d "$DEST" -n unit --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"archive:     $DEST/unit-"*".tar.gz"* ]]
  [[ "$output" == *"sources:     $SRC"* ]]
  [ -z "$(ls -A "$DEST")" ]
}

@test "--dry-run does not create a missing destination" {
  run "$ROOT/bin/backup.sh" -s "$SRC" -d "$DEST" -n unit -N
  [ "$status" -eq 0 ]
  [ ! -e "$DEST" ]
}

@test "--dry-run lists expired backups but does not delete them" {
  mkdir -p "$DEST"
  touch -d "30 days ago" "$DEST/unit-old.tar.gz"
  run "$ROOT/bin/backup.sh" -s "$SRC" -d "$DEST" -n unit -r 7 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"$DEST/unit-old.tar.gz"* ]]
  [ -e "$DEST/unit-old.tar.gz" ]
  [ "$(ls -A "$DEST")" = "unit-old.tar.gz" ]
}
