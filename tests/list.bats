bats_require_minimum_version 1.5.0
load helpers/common
setup() {
  common_setup
  make_repo "$WORK/repo"
  mkdir "$WORK/repo/.devpin"
  cd "$WORK/repo"
}

row() { printf '  %-36s %s\n' "$1" "$2"; }

@test "lists iOS simulators and phones" {
  run --separate-stderr devpin list
  [ "$status" -eq 0 ]
  expected="$(printf '%s\n' \
    'Simulators:' \
    "$(row 'Test Phone (dup)' "$SIM_ID")" \
    "$(row 'Twin Phone' "$TWIN_ID_1")" \
    "$(row 'Shared Phone' "$SHARED_SIM_ID")" \
    "$(row 'Comma, Phone' "$COMMA_ID")" \
    "$(row 'Twin Phone' "$TWIN_ID_2")" \
    'Devices:' \
    "$(row 'Other Phone' "$OTHER_DEV_ID")" \
    "$(row 'Dev Phone' "$DEV_ID")" \
    "$(row 'Shared Phone' "$SHARED_DEV_ID")")"
  [ "$output" = "$expected" ]
  [ -z "$stderr" ]
  refute_contains "$output" "My Watch"
  refute_contains "$output" "Test Watch"
  refute_contains "$output" "Old Phone"
  refute_contains "$output" "$GONE_ID"
}

@test "without devicectl lists simulators and warns" {
  export STUB_DEVICECTL=
  run --separate-stderr devpin list
  [ "$status" -eq 0 ]
  expected="$(printf '%s\n' \
    'Simulators:' \
    "$(row 'Test Phone (dup)' "$SIM_ID")" \
    "$(row 'Twin Phone' "$TWIN_ID_1")" \
    "$(row 'Shared Phone' "$SHARED_SIM_ID")" \
    "$(row 'Comma, Phone' "$COMMA_ID")" \
    "$(row 'Twin Phone' "$TWIN_ID_2")")"
  [ "$output" = "$expected" ]
  assert_contains "$stderr" "devicectl unavailable"
  refute_contains "$output" "Devices:"
}

@test "an older Xcode lists phones through the Reality column" {
  export STUB_DEVICECTL_FIDELITY=Reality XCRUN_RECORD="$WORK/rec"
  run --separate-stderr devpin list
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  assert_contains "$output" "$(row 'Dev Phone' "$DEV_ID")"
  [ "$(xcrun_calls devicectl)" -eq 2 ]
}

@test "Xcode 27 lists phones with one devicectl call" {
  export XCRUN_RECORD="$WORK/rec"
  run --separate-stderr devpin list
  [ "$status" -eq 0 ]
  assert_contains "$output" "$(row 'Dev Phone' "$DEV_ID")"
  [ "$(xcrun_calls devicectl)" -eq 1 ]
}

@test "a devicectl error is named in the warning" {
  export STUB_DEVICECTL_ERROR=$'ERROR: The device list is busy.\n  more detail'
  run --separate-stderr devpin list
  [ "$status" -eq 0 ]
  refute_contains "$output" "Devices:"
  [ "$stderr" = "devpin: warning: xcrun devicectl failed: The device list is busy. — paired phones are not listed" ]
}

@test "list takes no argument" {
  run --separate-stderr devpin list extra
  [ "$status" -eq 2 ]
  assert_contains "$stderr" "Usage:"
}

@test "list fails when simctl cannot be read" {
  export STUB_SIMCTL=/nonexistent
  run --separate-stderr devpin list
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: "
}
