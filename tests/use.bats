bats_require_minimum_version 1.5.0
load helpers/common
setup() {
  common_setup
  make_repo "$WORK/repo"
  mkdir "$WORK/repo/.devpin"
  cd "$WORK/repo"
}

# expect_written <value>: use succeeded and .devpin/local holds exactly the value.
expect_written() {
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/local)" = "$1" ]
}

# expect_refused: exit 1, nothing written, a reason on stderr, the working tree clean.
expect_refused() {
  [ "$status" -eq 1 ]
  [ ! -e .devpin/local ]
  [ -n "$stderr" ]
  [ -z "$(git status --porcelain)" ]
}

@test "a simulator name writes its UDID" {
  run --separate-stderr devpin use 'Test Phone (dup)'
  expect_written "$SIM,id=$SIM_ID"
  run --separate-stderr devpin get
  [ "$output" = "$SIM,id=$SIM_ID" ]
}

@test "an ambiguous name is refused with candidates" {
  run --separate-stderr devpin use 'Twin Phone'
  expect_refused
  assert_contains "$stderr" "'Twin Phone' names 2 devices"
  assert_contains "$stderr" "$SIM,id=$TWIN_ID_1"
  assert_contains "$stderr" "$SIM,id=$TWIN_ID_2"
}

@test "an unknown name is refused" {
  run --separate-stderr devpin use 'No Such Phone'
  expect_refused
  assert_contains "$stderr" "no available simulator or paired phone 'No Such Phone' — see devpin list"
}

@test "an unavailable simulator is refused" {
  run --separate-stderr devpin use 'Old Phone'
  expect_refused
  run --separate-stderr devpin use "$OLD_ID"
  expect_refused
}

@test "a simulator UDID" {
  run --separate-stderr devpin use "$TWIN_ID_2"
  expect_written "$SIM,id=$TWIN_ID_2"
}

@test "a phone identifier" {
  run --separate-stderr devpin use "$DEV_ID"
  expect_written "$DEV,id=$DEV_ID"
}

@test "a phone name" {
  run --separate-stderr devpin use 'Dev Phone'
  expect_written "$DEV,id=$DEV_ID"
}

@test "an unknown phone identifier is refused" {
  run --separate-stderr devpin use "${DEV_ID}9"
  expect_refused
}

@test "a destination string is written as is" {
  run --separate-stderr devpin use "$DEV,id=$DEV_ID,arch=arm64"
  expect_written "$DEV,id=$DEV_ID,arch=arm64"
}

@test "without devicectl a simulator still resolves" {
  export STUB_DEVICECTL=
  run --separate-stderr devpin use 'Test Phone (dup)'
  expect_written "$SIM,id=$SIM_ID"
}

@test "without devicectl a phone is refused naming devicectl" {
  export STUB_DEVICECTL=
  run --separate-stderr devpin use "$DEV_ID"
  expect_refused
  assert_contains "$stderr" "devicectl unavailable"
}

@test "a devicectl error refuses a phone naming the error" {
  export STUB_DEVICECTL_ERROR='ERROR: The device list is busy.'
  run --separate-stderr devpin use "$DEV_ID"
  expect_refused
  assert_contains "$stderr" "devpin: xcrun devicectl failed: The device list is busy. — paired phones were not searched"
  refute_contains "$stderr" "unavailable"
}

@test "an older Xcode resolves a phone through the Reality column" {
  export STUB_DEVICECTL_FIDELITY=Reality
  run --separate-stderr devpin use 'Dev Phone'
  expect_written "$DEV,id=$DEV_ID"
  [ -z "$stderr" ]
}

@test "a non-iOS device is refused" {
  local arg
  for arg in 'My Watch' "$WATCH_ID" 'Test Watch' "$WATCH_SIM_ID"; do
    run --separate-stderr devpin use "$arg"
    expect_refused
  done
}

@test "not a device is a wrong invocation" {
  local arg
  for arg in "" $'Test Phone\nx'; do
    run --separate-stderr devpin use "$arg"
    [ "$status" -eq 2 ]
    assert_contains "$stderr" "Usage:"
    [ ! -e .devpin/local ]
  done
}

@test "a platform= string naming no device is refused with a reason" {
  local arg
  for arg in xplatform=iOS platform=; do
    run --separate-stderr devpin use "$arg"
    [ "$status" -eq 1 ]
    [ "$stderr" = "devpin: '$arg' names no device — pass a simulator or phone, or a platform=…,name=… string" ]
    [ ! -e .devpin/local ]
  done
}

@test "use without an argument is a wrong invocation" {
  run --separate-stderr devpin use
  [ "$status" -eq 2 ]
  assert_contains "$stderr" "Usage:"
}

@test "works in a root whose path holds a space" {
  make_repo "$WORK/My Projects/MyApp"
  mkdir "$WORK/My Projects/MyApp/.devpin"
  cd "$WORK/My Projects/MyApp"
  run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/local)" = "$DEV,id=$DEV_ID" ]
  run --separate-stderr devpin get
  [ "$output" = "$DEV,id=$DEV_ID" ]
}

@test "use replaces an existing local" {
  put . local "$SIM,name=Test Phone"
  run --separate-stderr devpin use 'Dev Phone'
  expect_written "$DEV,id=$DEV_ID"
}

@test "a written file gets the mode the umask allows" {
  local mask mode
  for mask in 022 077 002; do
    rm -f .devpin/local
    (umask "$mask"; devpin use 'Dev Phone')
    case $mask in 022) mode=644 ;; 077) mode=600 ;; 002) mode=664 ;; esac
    [ "$(stat -f %Lp .devpin/local)" = "$mode" ]
  done
}

@test "a wrong invocation is exit 2 outside any .devpin" {
  mkdir "$WORK/bare"
  cd "$WORK/bare"
  run --separate-stderr devpin use
  [ "$status" -eq 2 ]
  assert_contains "$stderr" "Usage:"
  run --separate-stderr devpin use --bogus Dev
  [ "$status" -eq 2 ]
  run --separate-stderr devpin use --slot
  [ "$status" -eq 2 ]
  run --separate-stderr devpin use --reset Dev
  [ "$status" -eq 2 ]
}

# every_repo <tree-app> <file> <expected>: the file holds the value in app, pkgA, pkgB.
expect_everywhere() {
  local app=$1 file=$2 want=$3 d
  for d in "$app" "$app/../packages/pkgA" "$app/../packages/pkgB"; do
    [ "$(cat "$d/.devpin/$file")" = "$want" ]
  done
}

expect_clean_trees() {
  local d
  for d in "$@"; do
    [ -z "$(git -C "$d" status --porcelain)" ]
  done
}

# tree <root> [nested]: a tree whose app has its .devpin/config committed, so a clean status
# proves devpin wrote only ignored files.
tree() {
  local app
  if [ "${2:-}" = nested ]; then app=$(nested_tree "$1"); else app=$(sibling_tree "$1"); fi
  git -C "$app" add -A
  git -C "$app" commit -q -m config
  printf '%s\n' "$app"
}

R_DEV() { printf '%s,id=%s' "$DEV" "$DEV_ID"; }

@test "writes the root and every package" {
  local app; app=$(tree "$WORK/t")
  cd "$app"
  run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  expect_everywhere "$app" local "$(R_DEV)"
  [ ! -e "$WORK/t/packages/notAPackage/.devpin" ]
  expect_clean_trees "$app" "$WORK/t/packages/pkgA" "$WORK/t/packages/pkgB" "$WORK/t/packages/notAPackage"
  assert_contains "$output" ".devpin/local <- $(R_DEV) (Dev Phone):"
  assert_matches "$output" '^  MyApp +written$'
  assert_matches "$output" '^  \.\./packages/pkgA +written$'
}

@test "nested layout writes every package" {
  local app; app=$(tree "$WORK/t" nested)
  cd "$app"
  run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/local)" = "$(R_DEV)" ]
  [ "$(cat packages/pkgA/.devpin/local)" = "$(R_DEV)" ]
  [ "$(cat packages/pkgB/.devpin/local)" = "$(R_DEV)" ]
  expect_clean_trees "$app" "$app/packages/pkgA" "$app/packages/pkgB"
}

@test "writes the packages when run from a subdirectory" {
  local app; app=$(tree "$WORK/t")
  mkdir -p "$app/Sources"
  cd "$app/Sources"
  run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  expect_everywhere "$app" local "$(R_DEV)"
  [ ! -e "$WORK/t/packages/notAPackage/.devpin" ]
  expect_clean_trees "$app" "$WORK/t/packages/pkgA" "$WORK/t/packages/pkgB"
}

@test "--only-root writes the root alone" {
  local app; app=$(tree "$WORK/t")
  cd "$app"
  run --separate-stderr devpin use --only-root 'Dev Phone'
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/local)" = "$(R_DEV)" ]
  [ ! -e "$WORK/t/packages/pkgA/.devpin/local" ]
  [ ! -e "$WORK/t/packages/pkgB/.devpin/local" ]
}

@test "a package without .devpin gets one" {
  local app; app=$(tree "$WORK/t")
  rm -rf "$WORK/t/packages/pkgB/.devpin"
  cd "$app"
  run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  [ "$(cat "$WORK/t/packages/pkgB/.devpin/local")" = "$(R_DEV)" ]
}

@test "reports a repository it cannot write" {
  local app; app=$(tree "$WORK/t")
  mkdir "$WORK/t/packages/pkgA/.devpin"
  cd "$app"
  chmod a-w "$WORK/t/packages/pkgA/.devpin"
  run --separate-stderr devpin use 'Dev Phone'
  chmod u+w "$WORK/t/packages/pkgA/.devpin"
  [ "$status" -eq 1 ]
  [ "$(cat .devpin/local)" = "$(R_DEV)" ]
  [ "$(cat "$WORK/t/packages/pkgB/.devpin/local")" = "$(R_DEV)" ]
  [ ! -e "$WORK/t/packages/pkgA/.devpin/local" ]
  assert_matches "$output" '^  \.\./packages/pkgA +FAILED to write$'
  assert_contains "$stderr" "devpin: 1 repositories not updated"
  expect_clean_trees "$WORK/t/packages/pkgA"
}

@test "warns where git does not ignore the file" {
  local app; app=$(tree "$WORK/t")
  make_package "$WORK/t/packages/pkgLoose"
  : > "$WORK/t/packages/pkgLoose/.gitignore"
  git -C "$WORK/t/packages/pkgLoose" commit -qam loose
  cd "$app"
  run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c WARNING)" -eq 1 ]
  assert_matches "$output" '^  \.\./packages/pkgLoose +written, WARNING: git does not ignore \.devpin/local here — add \.devpin/\*local to \.gitignore$'
}

@test "use again keeps every tree clean" {
  local app; app=$(tree "$WORK/t")
  cd "$app"
  run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  expect_everywhere "$app" local "$(R_DEV)"
  expect_clean_trees "$app" "$WORK/t/packages/pkgA" "$WORK/t/packages/pkgB"
  [ -z "$(find "$WORK/t" -name '.local.*' -o -name '.*.local.*')" ]
}

@test "an interrupted write leaves no temporary file" {
  local app; app=$(tree "$WORK/t")
  mkdir "$WORK/killbin"
  printf '#!/bin/bash\nkill -TERM "$PPID"\nexit 1\n' > "$WORK/killbin/mv"
  chmod +x "$WORK/killbin/mv"
  cd "$app"
  PATH="$WORK/killbin:$PATH" run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -ne 0 ]
  [ -z "$(find "$WORK/t" -path '*/.devpin/*' -name '*.local.*' -o -path '*/.devpin/*' -name '.local.*')" ]
  [ ! -e .devpin/local ]
  [ ! -e "$WORK/t/packages/pkgA/.devpin/local" ]
  expect_clean_trees "$app" "$WORK/t/packages/pkgA" "$WORK/t/packages/pkgB"
}

@test "in a package without config a slot needs no declaration" {
  make_package "$WORK/pkg"
  put "$WORK/pkg" default "$DEFAULT_DEST"
  cd "$WORK/pkg"
  run --separate-stderr devpin use --slot runner 'Dev Phone'
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/runner.local)" = "$(R_DEV)" ]
  run --separate-stderr devpin use --slot runner --reset
  [ "$status" -eq 0 ]
  [ ! -e .devpin/runner.local ]
  run --separate-stderr devpin get --slot runner
  [ "$status" -eq 0 ]
  [ "$output" = "$DEFAULT_DEST" ]
  [ "$stderr" = "devpin: slot 'runner' is not declared in this repository — using the main device; the project root declares its slots" ]
}

@test "slot and reset" {
  local app; app=$(tree "$WORK/t")
  put "$app" config $'packages ../packages/*\nslot runner'
  git -C "$app" commit -qam slot
  cd "$app"
  local A="$SIM,id=$SIM_ID"
  run --separate-stderr devpin use 'Test Phone (dup)'
  [ "$status" -eq 0 ]
  run --separate-stderr devpin use --slot runner 'Dev Phone'
  [ "$status" -eq 0 ]
  assert_contains "$output" ".devpin/runner.local <- $(R_DEV) (Dev Phone):"
  expect_everywhere "$app" runner.local "$(R_DEV)"
  expect_everywhere "$app" local "$A"
  run --separate-stderr devpin get --slot runner
  [ "$output" = "$(R_DEV)" ]

  run --separate-stderr devpin use --slot runner 'Twin Phone'
  [ "$status" -eq 1 ]
  expect_everywhere "$app" runner.local "$(R_DEV)"

  run --separate-stderr devpin use --slot runner --reset
  [ "$status" -eq 0 ]
  assert_contains "$output" ".devpin/runner.local removed:"
  assert_matches "$output" '^  MyApp +removed$'
  [ ! -e .devpin/runner.local ]
  [ ! -e "$WORK/t/packages/pkgA/.devpin/runner.local" ]
  [ ! -e "$WORK/t/packages/pkgB/.devpin/runner.local" ]
  expect_everywhere "$app" local "$A"
  run --separate-stderr devpin get --slot runner
  [ "$output" = "$A" ]

  run --separate-stderr devpin use --slot runner --reset
  [ "$status" -eq 0 ]
  assert_matches "$output" '^  MyApp +absent$'
  assert_matches "$output" '^  \.\./packages/pkgB +absent$'
}

@test "reset of the main slot" {
  local app; app=$(tree "$WORK/t")
  put "$app" default "$DEFAULT_DEST"
  cd "$app"
  run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  run --separate-stderr devpin use --reset
  [ "$status" -eq 0 ]
  [ ! -e .devpin/local ]
  [ ! -e "$WORK/t/packages/pkgA/.devpin/local" ]
  run --separate-stderr devpin get
  [ "$output" = "$DEFAULT_DEST" ]
}

@test "an undeclared slot is refused" {
  local app; app=$(tree "$WORK/t")
  put "$app" config $'packages ../packages/*\nslot runner'
  git -C "$app" commit -qam slot
  cd "$app"
  run --separate-stderr devpin use --slot runer 'Dev Phone'
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: unknown slot 'runer' — known: runner; check the spelling, or declare it with 'slot runer' in .devpin/config"
  [ -z "$(find "$WORK/t" -name '*local' -path '*/.devpin/*')" ]
}

@test "wrong invocation writes nothing" {
  local app; app=$(tree "$WORK/t")
  put "$app" config $'packages ../packages/*\nslot runner'
  git -C "$app" commit -qam slot
  cd "$app"
  local -a inv=( "" "--reset Dev" "--slot runner --reset Dev" "Dev Phone" "--bogus Dev" "--slot" "--slot Bad_Slot Dev" "--slot --only-root Dev" "--slot -x Dev" )
  local a
  for a in "${inv[@]}"; do
    # shellcheck disable=SC2086
    run --separate-stderr devpin use $a
    [ "$status" -eq 2 ]
    assert_contains "$stderr" "Usage:"
  done
  [ -z "$(find "$WORK/t" -name '*local' -path '*/.devpin/*')" ]
}

@test "booted is refused with its own message" {
  local msg="devpin: 'booted' is refused — with two simulators booted it would pick either; pass a name or UDID (see devpin list)"
  run --separate-stderr devpin use booted
  expect_refused
  assert_contains "$stderr" "$msg"
  local app; app=$(tree "$WORK/t")
  put "$app" config $'packages ../packages/*\nslot runner'
  git -C "$app" commit -qam slot
  cd "$app"
  run --separate-stderr devpin use --slot runner booted
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "$msg"
  [ -z "$(find "$WORK/t" -name '*local' -path '*/.devpin/*')" ]
}

@test "a slot name starting with a hyphen is a wrong invocation" {
  run --separate-stderr devpin use --slot --only-root 'Dev Phone'
  [ "$status" -eq 2 ]
  assert_contains "$stderr" "Usage:"
  [ ! -e .devpin/local ]
}

@test "warns when an environment variable overrides what was written" {
  DEVPIN_DESTINATION="$SIM,name=Other" run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/local)" = "$DEV,id=$DEV_ID" ]
  assert_contains "$stderr" "devpin: warning: DEVPIN_DESTINATION is set and overrides .devpin/local — unset it for the written value to apply"
  # the slot variable of the slot written, not another
  put . config 'slot runner'
  DEVPIN_DESTINATION_RUNNER="$SIM,name=Other" run --separate-stderr devpin use --slot runner 'Dev Phone'
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/runner.local)" = "$DEV,id=$DEV_ID" ]
  assert_contains "$stderr" "devpin: warning: DEVPIN_DESTINATION_RUNNER is set and overrides .devpin/runner.local — unset it for the written value to apply"
  DEVPIN_DESTINATION="$SIM,name=Other" run --separate-stderr devpin use --slot runner 'Dev Phone'
  refute_contains "$stderr" "warning"
  # an empty variable reads as absent; --reset removes, so it has nothing to warn about
  DEVPIN_DESTINATION="" run --separate-stderr devpin use 'Dev Phone'
  refute_contains "$stderr" "warning"
  DEVPIN_DESTINATION="$SIM,name=Other" run --separate-stderr devpin use --reset
  refute_contains "$stderr" "warning"
}

@test "use --packages writes there and leaves config's packages alone" {
  local app; app=$(tree "$WORK/t")
  make_package "$WORK/t/other/Core"
  make_package "$WORK/t/my pkgs/Core"
  cd "$app"
  run --separate-stderr devpin use --packages "$WORK/t/other/*" 'Dev Phone'
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/local)" = "$(R_DEV)" ]
  [ "$(cat "$WORK/t/other/Core/.devpin/local")" = "$(R_DEV)" ]
  [ ! -e "$WORK/t/packages/pkgA/.devpin/local" ]
  [ ! -e "$WORK/t/packages/pkgB/.devpin/local" ]
  assert_contains "$stderr" "devpin: packages: --packages"
  assert_matches "$output" '^  \.\./other/Core +written'
  DEVPIN_PACKAGES="$WORK/t/my pkgs/*" run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  [ "$(cat "$WORK/t/my pkgs/Core/.devpin/local")" = "$(R_DEV)" ]
  [ ! -e "$WORK/t/packages/pkgA/.devpin/local" ]
  assert_contains "$stderr" "devpin: packages: DEVPIN_PACKAGES"
  run --separate-stderr devpin use --packages "$WORK/t/my pkgs/*" --reset
  [ "$status" -eq 0 ]
  [ ! -e "$WORK/t/my pkgs/Core/.devpin/local" ]
  [ -e "$WORK/t/other/Core/.devpin/local" ]
}

@test "use with the list from config says nothing of it" {
  local app; app=$(tree "$WORK/t")
  cd "$app"
  run --separate-stderr devpin use 'Dev Phone'
  [ "$status" -eq 0 ]
  refute_contains "$stderr" "packages:"
}

@test "use --only-root with --packages is a wrong invocation" {
  local app; app=$(tree "$WORK/t")
  make_package "$WORK/t/other/Core"
  cd "$app"
  run --separate-stderr devpin use --only-root --packages "$WORK/t/other/*" 'Dev Phone'
  [ "$status" -eq 2 ]
  assert_contains "$stderr" "Usage:"
  run --separate-stderr devpin use --packages "$WORK/t/other/*" --only-root --reset
  [ "$status" -eq 2 ]
  [ -z "$(find "$WORK/t" -name '*local' -path '*/.devpin/*')" ]
}

# ---------------------------------------------------------------- use --default

# default_tree [dir]: the sibling layout under <dir> (default $WORK/t); cd into the app.
default_tree() {
  T=${1:-$WORK/t}
  APP=$(sibling_tree "$T")
  PA="$T/packages/pkgA"; PB="$T/packages/pkgB"
  cd "$APP"
}

TWIN="platform=iOS Simulator,name=Twin Phone"

@test "use --default writes the root and every package by name" {
  default_tree
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  for d in "$APP" "$PA" "$PB"; do [ "$(cat "$d/.devpin/default")" = "$TWIN" ]; done
  [ ! -e "$T/packages/notAPackage/.devpin" ]
  [ "$(printf '%s\n' "$output" | head -n1)" = ".devpin/default <- $TWIN:" ]
  assert_matches "$output" '^  MyApp +written$'
  assert_matches "$output" '^  \.\./packages/pkgA +written$'
  [ "$(printf '%s\n' "$output" | tail -n1)" = "commit .devpin/default in: MyApp, ../packages/pkgA, ../packages/pkgB" ]
  [ -z "$stderr" ]
}

@test "use --default creates a missing .devpin/ in a package" {
  default_tree
  [ ! -e "$PA/.devpin" ]
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  [ "$(cat "$PA/.devpin/default")" = "$TWIN" ]
}

@test "use --default again is unchanged and touches nothing" {
  default_tree
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  touch -t 202001010000 "$APP/.devpin/default" "$PA/.devpin/default" "$PB/.devpin/default"
  before=$(stat -f %m "$APP/.devpin/default")
  run --separate-stderr devpin use --default "$TWIN_ID_2"
  [ "$status" -eq 0 ]
  assert_matches "$output" '^  MyApp +unchanged$'
  assert_matches "$output" '^  \.\./packages/pkgB +unchanged$'
  refute_contains "$output" "written"
  refute_contains "$output" "commit "
  for d in "$APP" "$PA" "$PB"; do
    [ "$(stat -f %m "$d/.devpin/default")" = "$before" ]
    [ "$(cat "$d/.devpin/default")" = "$TWIN" ]
  done
}

@test "a file whose first value matches but holds more lines is unchanged" {
  default_tree
  printf '%s\n# note\n' "$TWIN" > "$APP/.devpin/default"
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  assert_matches "$output" '^  MyApp +unchanged$'
  [ "$(cat "$APP/.devpin/default")" = "$(printf '%s\n# note' "$TWIN")" ]
}

@test "a CRLF default holding the value is unchanged" {
  default_tree
  printf '%s  \r\n' "$TWIN" > "$APP/.devpin/default"
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  assert_matches "$output" '^  MyApp +unchanged$'
}

@test "use --default --slot runner writes runner.default" {
  default_tree
  put "$APP" config $'packages ../packages/*\nslot runner'
  put "$APP" default "$DEFAULT_DEST"
  run --separate-stderr devpin use --default --slot runner 'Twin Phone'
  [ "$status" -eq 0 ]
  for d in "$APP" "$PA" "$PB"; do [ "$(cat "$d/.devpin/runner.default")" = "$TWIN" ]; done
  [ "$(cat "$APP/.devpin/default")" = "$DEFAULT_DEST" ]
  [ ! -e "$PA/.devpin/default" ]
  [ "$(printf '%s\n' "$output" | tail -n1)" = "commit .devpin/runner.default in: MyApp, ../packages/pkgA, ../packages/pkgB" ]
}

@test "use --default writes a UDID and a phone by name" {
  default_tree
  run --separate-stderr devpin use --default "$TWIN_ID_2"
  [ "$status" -eq 0 ]
  [ "$(cat "$PA/.devpin/default")" = "$TWIN" ]
  run --separate-stderr devpin use --default "$DEV_ID"
  [ "$status" -eq 0 ]
  [ "$(cat "$PA/.devpin/default")" = "$DEV,name=Dev Phone" ]
}

@test "use --default refuses an id and writes nothing" {
  default_tree
  git -C "$APP" add -A && git -C "$APP" commit -q -m tree
  for arg in "$SIM,id=$SIM_ID" "$COMMA_ID"; do
    run --separate-stderr devpin use --default "$arg"
    [ "$status" -eq 1 ]
    assert_contains "$stderr" "devpin: .devpin/default is shared through git — write the device by name (platform=…,name=…), not by id; a simulator's id differs on every machine"
    [ -z "$output" ]
    for d in "$APP" "$PA" "$PB"; do [ -z "$(git -C "$d" status --porcelain)" ]; done
  done
}

@test "use --default --slot names the slot file in the refusal" {
  default_tree
  put "$APP" config $'packages ../packages/*\nslot runner'
  run --separate-stderr devpin use --default --slot runner "$SIM,id=$SIM_ID"
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: .devpin/runner.default is shared through git"
}

@test "use --default writes a platform= string as given" {
  default_tree
  run --separate-stderr devpin use --default "$SIM,name=iPhone 17 Pro"
  [ "$status" -eq 0 ]
  [ "$(cat "$PB/.devpin/default")" = "$SIM,name=iPhone 17 Pro" ]
}

@test "use --default --only-root and --packages pick the list as use does" {
  default_tree
  run --separate-stderr devpin use --default --only-root 'Twin Phone'
  [ "$status" -eq 0 ]
  [ -e "$APP/.devpin/default" ]
  [ ! -e "$PA/.devpin/default" ]
  run --separate-stderr devpin use --default --packages "$PB" 'Twin Phone'
  [ "$status" -eq 0 ]
  [ -e "$PB/.devpin/default" ]
  [ ! -e "$PA/.devpin/default" ]
  assert_contains "$stderr" "devpin: packages: --packages"
}

@test "use --default warns when this machine overrides the value" {
  default_tree
  put "$APP" config $'packages ../packages/*\nslot runner'
  put "$APP" local "$DEFAULT_DEST"
  DEVPIN_DESTINATION=x run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  assert_contains "$stderr" "devpin: warning: DEVPIN_DESTINATION is set and overrides .devpin/default on this machine — unset it for the written value to apply"
  assert_contains "$stderr" "devpin: warning: .devpin/local in the root overrides .devpin/default on this machine — devpin use --reset for the written value to apply"
  [ "$(cat "$PA/.devpin/default")" = "$TWIN" ]
  put "$APP" runner.local "$DEFAULT_DEST"
  DEVPIN_DESTINATION_RUNNER=x run --separate-stderr devpin use --default --slot runner 'Twin Phone'
  [ "$status" -eq 0 ]
  assert_contains "$stderr" "devpin: warning: DEVPIN_DESTINATION_RUNNER is set and overrides .devpin/runner.default on this machine"
  assert_contains "$stderr" "devpin: warning: .devpin/runner.local in the root overrides .devpin/runner.default on this machine — devpin use --slot runner --reset for the written value to apply"
}

@test "use --default warns where git ignores the file" {
  default_tree
  printf '.devpin/default\n' >> "$PA/.gitignore"
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  assert_matches "$output" '^  \.\./packages/pkgA +written, WARNING: git ignores \.devpin/default here — no other clone will see it$'
  assert_matches "$output" '^  MyApp +written$'
}

@test "use --default makes no commit" {
  default_tree
  local -a heads
  for d in "$APP" "$PA" "$PB"; do heads+=( "$(git -C "$d" rev-parse HEAD)" ); done
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  i=0
  for d in "$APP" "$PA" "$PB"; do
    [ "$(git -C "$d" rev-parse HEAD)" = "${heads[$i]}" ]
    assert_contains "$(git -C "$d" status --porcelain --untracked-files=all)" ".devpin/default"
    i=$((i + 1))
  done
}

@test "use --default with one unwritable package" {
  default_tree
  mkdir -p "$PB/.devpin"
  chmod a-w "$PB/.devpin"
  run --separate-stderr devpin use --default 'Twin Phone'
  chmod u+w "$PB/.devpin"
  [ "$status" -eq 1 ]
  assert_matches "$output" '^  \.\./packages/pkgB +FAILED to write$'
  [ "$(cat "$PA/.devpin/default")" = "$TWIN" ]
  [ "$(printf '%s\n' "$output" | tail -n1)" = "commit .devpin/default in: MyApp, ../packages/pkgA" ]
  assert_contains "$stderr" "devpin: 1 repositories not updated"
}

@test "use --default in a package path holding a space" {
  default_tree "$WORK/My Projects"
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  for d in "$APP" "$PA" "$PB"; do [ "$(cat "$d/.devpin/default")" = "$TWIN" ]; done
}

@test "use --default from a package writes that package alone" {
  default_tree
  mkdir "$PA/.devpin"
  cd "$PA"
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  [ "$(cat "$PA/.devpin/default")" = "$TWIN" ]
  [ ! -e "$APP/.devpin/default" ]
  [ "$(printf '%s\n' "$output" | tail -n1)" = "commit .devpin/default in: pkgA" ]
}

@test "9: after use --default and a commit in each repository check is clean" {
  default_tree
  put "$APP" default "$TWIN"
  put "$PB" default "$SIM,name=iPhone 16"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  for d in "$APP" "$PA" "$PB"; do
    git -C "$d" add .devpin/default && git -C "$d" commit -q -m "main device"
    [ -z "$(git -C "$d" status --porcelain -- .devpin/default)" ]
  done
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  assert_contains "$output" "No hardcoded destination, undeclared slot or differing default in 3 repositories."
}

@test "use --default with a padded platform= string writes it trimmed and repeats as unchanged" {
  default_tree
  run --separate-stderr devpin use --default " $SIM,name=iPhone 17 Pro  "
  [ "$status" -eq 0 ]
  [ "$(cat "$PA/.devpin/default")" = "$SIM,name=iPhone 17 Pro" ]
  run --separate-stderr devpin use --default "$SIM,name=iPhone 17 Pro "
  [ "$status" -eq 0 ]
  refute_contains "$output" "written"
}

@test "use --default refuses an id part after a space" {
  default_tree
  run --separate-stderr devpin use --default "$SIM, id=$SIM_ID"
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "is shared through git"
  [ ! -e "$APP/.devpin/default" ]
}

@test "use --default takes a lower-case UDID" {
  default_tree
  run --separate-stderr devpin use --default "$(printf '%s' "$TWIN_ID_2" | tr 'A-Z' 'a-z')"
  [ "$status" -eq 0 ]
  [ "$(cat "$PA/.devpin/default")" = "$TWIN" ]
}

@test "use --default refuses a name a simulator and a phone share" {
  default_tree
  run --separate-stderr devpin use --default 'Shared Phone'
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "'Shared Phone' names 2 devices"
  assert_contains "$stderr" "$SIM,name=Shared Phone"
  assert_contains "$stderr" "$DEV,name=Shared Phone"
  [ -z "$output" ]
  for d in "$APP" "$PA" "$PB"; do [ ! -e "$d/.devpin/default" ]; done
}

@test "use --default warns where git ignores a file already holding the value" {
  default_tree
  put "$PA" default "$TWIN"
  printf '.devpin/default\n' >> "$PA/.gitignore"
  run --separate-stderr devpin use --default 'Twin Phone'
  [ "$status" -eq 0 ]
  assert_matches "$output" '^  \.\./packages/pkgA +unchanged, WARNING: git ignores \.devpin/default here — no other clone will see it$'
}

@test "use --default replaces an unreadable default without a shell error" {
  default_tree
  put "$PA" default "$TWIN"
  chmod 000 "$PA/.devpin/default"
  run --separate-stderr devpin use --default 'Twin Phone'
  chmod 644 "$PA/.devpin/default" 2>/dev/null || true
  [ "$status" -eq 0 ]
  refute_contains "$stderr" "permission denied"
  refute_contains "$stderr" "read_value"
  assert_matches "$output" '^  \.\./packages/pkgA +written$'
  [ "$(cat "$PA/.devpin/default")" = "$TWIN" ]
}

@test "a generic destination is refused with a reason, by use and use --default" {
  default_tree
  for opt in "" "--default"; do
    run --separate-stderr devpin use $opt 'generic/platform=iOS'
    [ "$status" -eq 1 ]
    [ "$stderr" = "devpin: 'generic/platform=iOS' names no device — pass a simulator or phone, or a platform=…,name=… string" ]
    [ -z "$output" ]
  done
  for d in "$APP" "$PA" "$PB"; do [ ! -e "$d/.devpin/local" ] && [ ! -e "$d/.devpin/default" ]; done
}
