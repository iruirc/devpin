bats_require_minimum_version 1.5.0
load helpers/common
setup() {
  common_setup
  D="$DEFAULT_DEST"
  GONE="$SIM,id=$GONE_ID"
  A="$SIM,id=$SIM_ID"
  R="$DEV,id=$DEV_ID"
}

# row <label> <slot> <source> <described>: one data row, as show prints it.
row() { printf '%-24s %-10s %-8s %s\n' "$1" "$2" "$3" "$4"; }
# note <label> <text>: one special line (no data).
note() { printf '%-24s %s\n' "$1" "$2"; }
# lines <line>...: joins its arguments with newlines, as bats holds $output.
lines() { local IFS=$'\n'; printf '%s' "$*"; }

# show_tree: the sibling layout with every kind of repository; prints the app path.
show_tree() {
  local app
  app=$(sibling_tree "$WORK")
  put "$app" config $'packages ../packages/*\nslot runner'
  put "$app" local "$GONE"
  put "$app" default "$D"
  put "$WORK/packages/pkgA" local "$A"
  put "$WORK/packages/pkgA" default "$D"
  put "$WORK/packages/pkgB" default "$D"
  put "$WORK/packages/pkgB" runner.local "$R"
  make_package "$WORK/packages/pkgC"
  printf '%s\n' "$app"
}

@test "show from the root and get in a package agree on an undeclared slot" {
  app=$(show_tree)
  cd "$app"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  assert_contains "$output" "$(row ../packages/pkgA runner main "$A (Test Phone (dup))")"
  cd "$WORK/packages/pkgA"
  run --separate-stderr devpin get --slot runner
  [ "$status" -eq 0 ]
  [ "$output" = "$A" ]
}

@test "reports every repository and slot" {
  app=$(show_tree)
  cd "$app"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  expected=$(lines \
    "$(row MyApp main local "$GONE (unknown id)")" \
    "$(row MyApp runner main "$GONE (unknown id)")" \
    "$(row ../packages/pkgA main local "$A (Test Phone (dup))")" \
    "$(row ../packages/pkgA runner main "$A (Test Phone (dup))")" \
    "$(row ../packages/pkgB main default "$D")" \
    "$(row ../packages/pkgB runner local "$R (Dev Phone)")" \
    "$(note ../packages/pkgC '(no .devpin/)')" \
    "$(note ../packages/notAPackage '(no Package.swift — skipped)')")
  [ "$output" = "$expected" ]
}

@test "env applies to every repository" {
  app=$(show_tree)
  cd "$app"
  export DEVPIN_DESTINATION="$R" DEVPIN_DESTINATION_RUNNER="$A"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  expected=$(lines \
    "$(row MyApp main env "$R (Dev Phone)")" \
    "$(row MyApp runner env "$A (Test Phone (dup))")" \
    "$(row ../packages/pkgA main env "$R (Dev Phone)")" \
    "$(row ../packages/pkgA runner env "$A (Test Phone (dup))")" \
    "$(row ../packages/pkgB main env "$R (Dev Phone)")" \
    "$(row ../packages/pkgB runner env "$A (Test Phone (dup))")" \
    "$(note ../packages/pkgC '(no .devpin/)')" \
    "$(note ../packages/notAPackage '(no Package.swift — skipped)')")
  [ "$output" = "$expected" ]
}

@test "without devicectl says so" {
  app=$(show_tree)
  cd "$app"
  export STUB_DEVICECTL=
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  assert_contains "$output" "$(row MyApp main local "$GONE (unknown to simctl, devicectl unavailable)")"
  assert_contains "$output" "$(row MyApp runner main "$GONE (unknown to simctl, devicectl unavailable)")"
  assert_contains "$output" "$(row ../packages/pkgA main local "$A (Test Phone (dup))")"
  assert_contains "$output" "$(row ../packages/pkgB runner local "$R (unknown to simctl, devicectl unavailable)")"
}

@test "a devicectl error is named" {
  app=$(show_tree)
  cd "$app"
  export STUB_DEVICECTL_ERROR='ERROR: The device list is busy.'
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  assert_contains "$output" "$(row MyApp main local "$GONE (unknown to simctl, devicectl failed: The device list is busy.)")"
  assert_contains "$output" "$(row ../packages/pkgB runner local "$R (unknown to simctl, devicectl failed: The device list is busy.)")"
}

@test "an older Xcode reads devicectl twice and names the phone" {
  app=$(show_tree)
  cd "$app"
  export STUB_DEVICECTL_FIDELITY=Reality XCRUN_RECORD="$WORK/xcrun.log"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  assert_contains "$output" "$(row ../packages/pkgB runner local "$R (Dev Phone)")"
  [ "$(xcrun_calls devicectl)" -eq 2 ]
}

@test "without simctl says so" {
  app=$(show_tree)
  cd "$app"
  export STUB_SIMCTL="$WORK/missing.txt"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  assert_contains "$output" "$(row MyApp main local "$GONE (unknown to devicectl, simctl unavailable)")"
  assert_contains "$output" "$(row ../packages/pkgB runner local "$R (Dev Phone)")"
}

@test "without simctl and devicectl says so" {
  app=$(show_tree)
  cd "$app"
  export STUB_SIMCTL="$WORK/missing.txt" STUB_DEVICECTL=
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  assert_contains "$output" "$(row MyApp main local "$GONE (simctl and devicectl unavailable)")"
  assert_contains "$output" "$(row ../packages/pkgA main local "$A (simctl and devicectl unavailable)")"
  assert_contains "$output" "$(row ../packages/pkgB main default "$D")"
}

@test "marks an unavailable simulator" {
  app=$(show_tree)
  put "$app" local "$SIM,id=$OLD_ID"
  put "$app" runner.local "$SIM,id=$OLD_ID"
  cd "$app"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  assert_contains "$output" "$(row MyApp main local "$SIM,id=$OLD_ID (Old Phone) (unavailable, runtime profile not found)")"
  assert_contains "$output" "$(row MyApp runner local "$SIM,id=$OLD_ID (Old Phone) (unavailable, runtime profile not found)")"
}

@test "shows a missing value as a dash" {
  make_repo "$WORK/repo"
  put "$WORK/repo" config 'slot runner'
  put "$WORK/repo" runner.default "$D"
  cd "$WORK/repo"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  expected=$(lines \
    "$(row repo main missing -)" \
    "$(row repo runner default "$D")")
  [ "$output" = "$expected" ]
}

@test "without packages shows the root" {
  make_repo "$WORK/repo"
  put "$WORK/repo" default "$D"
  cd "$WORK/repo"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  [ "$output" = "$(row repo main default "$D")" ]
}

@test "a packages glob matching nothing warns" {
  make_repo "$WORK/repo"
  put "$WORK/repo" config 'packages ../nowhere/*'
  put "$WORK/repo" default "$D"
  cd "$WORK/repo"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ "$output" = "$(row repo main default "$D")" ]
  [ "$stderr" = "devpin: warning: packages ../nowhere/* matches nothing" ]
}

@test "nested layout" {
  app=$(nested_tree "$WORK")
  put "$app" default "$D"
  put "$app/packages/pkgA" default "$D"
  put "$app/packages/pkgB" default "$D"
  cd "$app"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  expected=$(lines \
    "$(row MyApp main default "$D")" \
    "$(row packages/pkgA main default "$D")" \
    "$(row packages/pkgB main default "$D")")
  [ "$output" = "$expected" ]
}

@test "works from a subdirectory of the app" {
  app=$(show_tree)
  mkdir -p "$app/sub"
  cd "$app/sub"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  assert_contains "$output" "$(row ../packages/pkgA main local "$A (Test Phone (dup))")"
}

@test "loads each device list once and only for ids" {
  app=$(show_tree)
  cd "$app"
  export XCRUN_RECORD="$WORK/xcrun.log"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ "$(xcrun_calls simctl)" -eq 1 ]
  [ "$(xcrun_calls devicectl)" -eq 1 ]

  rm -f "$XCRUN_RECORD"
  make_repo "$WORK/plain"
  put "$WORK/plain" default "$D"
  cd "$WORK/plain"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ "$(xcrun_calls simctl)" -eq 0 ]
  [ "$(xcrun_calls devicectl)" -eq 0 ]
}

@test "show takes no argument" {
  make_repo "$WORK/repo"
  put "$WORK/repo" default "$D"
  cd "$WORK/repo"
  run --separate-stderr devpin show x
  [ "$status" -eq 2 ]
  assert_contains "$stderr" "Usage:"
}

# other_tree: the sibling layout plus a second clone's package, other/Core, beside it; prints the
# app path.
other_tree() {
  local app
  app=$(sibling_tree "$WORK")
  put "$app" default "$D"
  put "$WORK/packages/pkgA" default "$D"
  make_package "$WORK/other/Core"
  put "$WORK/other/Core" default "$D"
  printf '%s\n' "$app"
}

@test "--packages replaces the list and show names the source" {
  app=$(other_tree)
  cd "$app"
  run --separate-stderr devpin show --packages "$WORK/other/*"
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  expected=$(lines \
    "packages: --packages" \
    "$(row MyApp main default "$D")" \
    "$(row ../other/Core main default "$D")")
  [ "$output" = "$expected" ]
}

@test "DEVPIN_PACKAGES does the same; the flag wins" {
  app=$(other_tree)
  cd "$app"
  DEVPIN_PACKAGES="$WORK/other/*" run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  expected=$(lines \
    "packages: DEVPIN_PACKAGES" \
    "$(row MyApp main default "$D")" \
    "$(row ../other/Core main default "$D")")
  [ "$output" = "$expected" ]
  DEVPIN_PACKAGES="$WORK/other/*" run --separate-stderr devpin show --packages "$WORK/packages/pkgA"
  [ "$status" -eq 0 ]
  expected=$(lines \
    "packages: --packages" \
    "$(row MyApp main default "$D")" \
    "$(row ../packages/pkgA main default "$D")")
  [ "$output" = "$expected" ]
  local v
  for v in "" ":" "::"; do
    DEVPIN_PACKAGES="$v" run --separate-stderr devpin show
    [ "$status" -eq 0 ]
    [ -z "$stderr" ]
    [ "${lines[0]}" = "$(row MyApp main default "$D")" ]
    assert_contains "$output" "$(row ../packages/pkgA main default "$D")"
    refute_contains "$output" "packages:"
    refute_contains "$output" "other"
  done
}

@test "DEVPIN_PACKAGES skips empty elements" {
  app=$(other_tree)
  cd "$app"
  DEVPIN_PACKAGES=":$WORK/other/*::$WORK/packages/pkgA:" run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  expected=$(lines \
    "packages: DEVPIN_PACKAGES" \
    "$(row MyApp main default "$D")" \
    "$(row ../other/Core main default "$D")" \
    "$(row ../packages/pkgA main default "$D")")
  [ "$output" = "$expected" ]
}

@test "two flags join and the variable is ignored" {
  app=$(other_tree)
  cd "$app"
  DEVPIN_PACKAGES="$WORK/packages/pkgB" run --separate-stderr devpin show \
    --packages "$WORK/other/*" --packages "$WORK/packages/pkgA"
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  expected=$(lines \
    "packages: --packages" \
    "$(row MyApp main default "$D")" \
    "$(row ../other/Core main default "$D")" \
    "$(row ../packages/pkgA main default "$D")")
  [ "$output" = "$expected" ]
}

@test "a relative --packages is taken from the working directory" {
  app=$(other_tree)
  cd "$WORK"
  run --separate-stderr devpin --root MyApp show --packages 'other/*'
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  expected=$(lines \
    "packages: --packages" \
    "$(row MyApp main default "$D")" \
    "$(row ../other/Core main default "$D")")
  [ "$output" = "$expected" ]
  cd "$app"
  DEVPIN_PACKAGES='../other/*' run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  assert_contains "$output" "$(row ../other/Core main default "$D")"
}

@test "a list from config prints no header" {
  app=$(other_tree)
  cd "$app"
  run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  [ "${lines[0]}" = "$(row MyApp main default "$D")" ]
  refute_contains "$output" "packages:"
}

@test "the root matched by --packages is not a package" {
  app=$(other_tree)
  cd "$app"
  run --separate-stderr devpin show --packages "$app" --packages "$WORK/MyApp/../MyApp"
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  expected=$(lines \
    "packages: --packages" \
    "$(row MyApp main default "$D")")
  [ "$output" = "$expected" ]
  DEVPIN_PACKAGES="$WORK/*" run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c '^MyApp ')" -eq 1 ]
}

@test "a package path with a space" {
  app=$(other_tree)
  make_package "$WORK/my pkgs/Core"
  put "$WORK/my pkgs/Core" default "$D"
  cd "$app"
  expected=$(lines \
    "$(row MyApp main default "$D")" \
    "$(row "../my pkgs/Core" main default "$D")")
  run --separate-stderr devpin show --packages "$WORK/my pkgs/*"
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  [ "$output" = "$(lines "packages: --packages" "$expected")" ]
  DEVPIN_PACKAGES="$WORK/my pkgs/*" run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  [ "$output" = "$(lines "packages: DEVPIN_PACKAGES" "$expected")" ]
}

@test "an overriding glob matching nothing warns" {
  app=$(other_tree)
  cd "$app"
  run --separate-stderr devpin show --packages '/nonexistent/*'
  [ "$status" -eq 0 ]
  [ "$stderr" = "devpin: warning: --packages /nonexistent/* matches nothing" ]
  [ "$output" = "$(lines "packages: --packages" "$(row MyApp main default "$D")")" ]
  DEVPIN_PACKAGES='nowhere/*' run --separate-stderr devpin show
  [ "$status" -eq 0 ]
  [ "$stderr" = "devpin: warning: DEVPIN_PACKAGES nowhere/* matches nothing" ]
}

@test "an overriding match without Package.swift is skipped and named" {
  app=$(other_tree)
  cd "$app"
  run --separate-stderr devpin show --packages "$WORK/packages/*"
  [ "$status" -eq 0 ]
  assert_contains "$output" "$(note ../packages/notAPackage '(no Package.swift — skipped)')"
}
