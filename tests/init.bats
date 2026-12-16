bats_require_minimum_version 1.5.0
load helpers/common
setup() {
  common_setup
  make_repo "$WORK/repo"
  : > "$WORK/repo/.gitignore"
  git -C "$WORK/repo" commit -q -am empty-ignore
  cd "$WORK/repo"
}

# version_xy: the major.minor of the script's version.
version_xy() { devpin --version | cut -d. -f1,2; }

@test "creates .devpin, config and the gitignore line" {
  run --separate-stderr devpin init
  [ "$status" -eq 0 ]
  assert_contains "$output" "created .devpin/config"
  assert_contains "$output" "added .devpin/*local to .gitignore"
  [ "$(head -n1 .devpin/config)" = "# devpin — https://github.com/iruirc/devpin#config" ]
  grep -qx "requires $(version_xy)" .devpin/config
  grep -qx '# slot runner' .devpin/config
  grep -qx '# packages ../packages/\*' .devpin/config
  grep -qx '# check-ignore Docs/\*\*' .devpin/config
  [ "$(grep -cxF '.devpin/*local' .gitignore)" -eq 1 ]
  [ ! -e .devpin/default ]
  run --separate-stderr devpin get
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin use"
}

@test "appends the gitignore line on its own line" {
  printf 'build/' > .gitignore
  run --separate-stderr devpin init
  [ "$status" -eq 0 ]
  [ "$(cat .gitignore)" = "$(printf 'build/\n.devpin/*local')" ]
}

@test "--default writes a resolved default" {
  run --separate-stderr devpin init --default "Dev Phone"
  [ "$status" -eq 0 ]
  assert_contains "$output" "created .devpin/config, created .devpin/default"
  [ "$(cat .devpin/default)" = "$DEV,name=Dev Phone" ]
  run --separate-stderr devpin get
  [ "$status" -eq 0 ]
  [ "$output" = "$DEV,name=Dev Phone" ]
}

@test "--default refuses an ambiguous device before creating anything" {
  run --separate-stderr devpin init --default "Shared Phone"
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "'Shared Phone' names 2 devices"
  assert_contains "$stderr" "$SIM,name=Shared Phone"
  assert_contains "$stderr" "$DEV,name=Shared Phone"
  [ ! -e .devpin ]
  [ ! -s .gitignore ]
}

@test "never overwrites" {
  mkdir .devpin
  printf '# custom text\nslot runner\n' > .devpin/config
  printf '%s,id=OLDVALUE\n' "$DEV" > .devpin/default
  run --separate-stderr devpin init --default "Dev Phone"
  [ "$status" -eq 0 ]
  assert_contains "$output" "kept .devpin/default"
  refute_contains "$output" "created"
  [ "$(cat .devpin/config)" = "$(printf '# custom text\nslot runner')" ]
  [ "$(cat .devpin/default)" = "$DEV,id=OLDVALUE" ]
}

@test "does not duplicate the gitignore line" {
  run --separate-stderr devpin init
  [ "$status" -eq 0 ]
  run --separate-stderr devpin init
  [ "$status" -eq 0 ]
  assert_contains "$output" "nothing to do"
  [ "$(grep -cxF '.devpin/*local' .gitignore)" -eq 1 ]
}

@test "with packages in config initialises every package without config" {
  local app
  app=$(sibling_tree "$WORK/tree")
  rm -rf "$WORK/tree/packages/pkgA/.devpin" "$WORK/tree/packages/pkgB/.devpin"
  for p in pkgA pkgB; do
    : > "$WORK/tree/packages/$p/.gitignore"
  done
  cd "$app"
  run --separate-stderr devpin init --default "Dev Phone"
  [ "$status" -eq 0 ]
  assert_contains "$output" "pkgA"
  assert_contains "$output" "../packages/pkgB"
  for p in pkgA pkgB; do
    d="$WORK/tree/packages/$p"
    [ -d "$d/.devpin" ]
    [ "$(cat "$d/.devpin/default")" = "$DEV,name=Dev Phone" ]
    [ "$(grep -cxF '.devpin/*local' "$d/.gitignore")" -eq 1 ]
    [ ! -e "$d/.devpin/config" ]
  done
  [ ! -e "$WORK/tree/packages/notAPackage/.devpin" ]
  # the app's existing config is kept
  [ "$(cat .devpin/config)" = "packages ../packages/*" ]
}

@test "from a subdirectory initialises the git top" {
  mkdir Sources
  cd Sources
  run --separate-stderr devpin init
  [ "$status" -eq 0 ]
  [ -f "$WORK/repo/.devpin/config" ]
  [ ! -e "$WORK/repo/Sources/.devpin" ]
}

@test "--root names the directory to initialise" {
  cd "$WORK"
  run --separate-stderr devpin --root repo init
  [ "$status" -eq 0 ]
  [ -f "$WORK/repo/.devpin/config" ]
}

@test "outside git the working directory is the root" {
  mkdir "$WORK/plain"
  cd "$WORK/plain"
  run --separate-stderr devpin init
  [ "$status" -eq 0 ]
  [ -f "$WORK/plain/.devpin/config" ]
  [ "$(cat .gitignore)" = ".devpin/*local" ]
}

@test "wrong invocation" {
  run --separate-stderr devpin init extra
  [ "$status" -eq 2 ]
  run --separate-stderr devpin init --default
  [ "$status" -eq 2 ]
  run --separate-stderr devpin init --default ""
  [ "$status" -eq 2 ]
  run --separate-stderr devpin init --bogus
  [ "$status" -eq 2 ]
  [ ! -e .devpin ]
}

@test "--default booted is refused before creating anything" {
  run --separate-stderr devpin init --default booted
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: 'booted' is refused — with two simulators booted it would pick either; pass a name or UDID (see devpin list)"
  [ ! -e .devpin ]
  [ ! -s .gitignore ]
}

@test "--default writes a UDID by the simulator's name" {
  run --separate-stderr devpin init --default "$TWIN_ID_2"
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/default)" = "$SIM,name=Twin Phone" ]
}

@test "--default takes a lower-case UDID" {
  run --separate-stderr devpin init --default "$(printf '%s' "$SHARED_SIM_ID" | tr 'A-Z' 'a-z')"
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/default)" = "$SIM,name=Shared Phone" ]
}

@test "--default writes a phone UDID by the phone's name" {
  run --separate-stderr devpin init --default "$SHARED_DEV_ID"
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/default)" = "$DEV,name=Shared Phone" ]
}

@test "--default accepts one name on two runtimes" {
  run --separate-stderr devpin init --default "Twin Phone"
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/default)" = "$SIM,name=Twin Phone" ]
}

@test "--default refuses an id before creating anything" {
  run --separate-stderr devpin init --default "$SIM,id=$SIM_ID"
  [ "$status" -eq 1 ]
  [ "$stderr" = "devpin: .devpin/default is shared through git — write the device by name (platform=…,name=…), not by id; a simulator's id differs on every machine" ]
  [ ! -e .devpin ]
  [ ! -s .gitignore ]
}

@test "--default refuses a device whose name holds a comma" {
  run --separate-stderr devpin init --default "$COMMA_ID"
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: .devpin/default is shared through git — write the device by name"
  assert_contains "$stderr" "devpin: its name holds a comma — rename the device, or pass a platform= string"
  [ ! -e .devpin ]
}

@test "--default writes a platform= string by name as given" {
  export XCRUN_RECORD="$WORK/xcrun.log"
  run --separate-stderr devpin init --default "$SIM,name=iPhone 17 Pro"
  [ "$status" -eq 0 ]
  [ "$(cat .devpin/default)" = "$SIM,name=iPhone 17 Pro" ]
  [ "$(xcrun_calls simctl)" -eq 0 ]
}

@test "--default refuses an unknown device" {
  run --separate-stderr devpin init --default "No Such Phone"
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "no available simulator or paired phone 'No Such Phone' — see devpin list"
  [ ! -e .devpin ]
}

@test "--default refuses a generic destination with a reason" {
  run --separate-stderr devpin init --default 'generic/platform=iOS'
  [ "$status" -eq 1 ]
  [ "$stderr" = "devpin: 'generic/platform=iOS' names no device — pass a simulator or phone, or a platform=…,name=… string" ]
  [ ! -e .devpin ]
}
