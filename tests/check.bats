bats_require_minimum_version 1.5.0
load helpers/common
setup() {
  common_setup
  OPT="-destination"   # built from parts: this suite must not trip a check run on devpin itself
  PLAT="platform="
  SIMVAR="SIMULA""TOR"
  # checkout: the sibling layout, every repository holding a default; files are planted and
  # left untracked.
  APP=$(sibling_tree "$WORK")
  put "$APP" default "$SIM,name=iPhone 17"
  put "$WORK/packages/pkgA" default "$SIM,name=iPhone 17"
  put "$WORK/packages/pkgB" default "$SIM,name=iPhone 17"
  cd "$APP"
}

# plant <file> <line>: appends two filler lines and <line> (the finding is on line 3).
plant() {
  mkdir -p "$(dirname "$1")"
  printf 'first\nsecond\n%s\n' "$2" >> "$1"
}

@test "a clean tree passes" {
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  assert_contains "$output" "in 3 repositories"
  [ -z "$stderr" ]
}

@test "finds a destination in Markdown" {
  line="xcodebuild test $OPT '$SIM,name=iPhone 17'"
  plant "$APP/Docs/Guide.md" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "✗ MyApp"
  assert_contains "$output" "Docs/Guide.md:3:$line"
  assert_contains "$stderr" "devpin: 1 hardcoded destinations"
  assert_contains "$stderr" "devpin get"
}

@test "finds one in a Makefile" {
  line=$(printf '\txcodebuild test %s "%s,name=iPhone 17"' "$OPT" "$SIM")
  plant "$APP/Makefile" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "Makefile:3:$line"
}

@test "finds one in a script" {
  line="  $OPT $SIM,id=ABC-123 \\"
  plant "$APP/run.sh" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "run.sh:3:$line"
}

@test "finds one in a package, under the package" {
  line="xcodebuild test $OPT '$DEV,id=00008120-XYZ'"
  plant "$WORK/packages/pkgA/CLAUDE.md" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "✗ ../packages/pkgA"
  assert_contains "$output" "../packages/pkgA/CLAUDE.md:3:"
  refute_contains "$output" "✗ MyApp"
}

@test "finds a device inside platform=" {
  line="MY_DESTINATION='$SIM,name=iPhone 17' make test"
  plant "$APP/ci.sh" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "ci.sh:3:$line"
}

@test "finds literal assignments" {
  plant "$APP/a.sh" "DESTINATION=\"$SIM,name=iPhone 17\""
  plant "$WORK/packages/pkgA/Makefile" "DEST ?= $SIM,name=iPhone 17"
  plant "$WORK/packages/pkgA/Other.mk" "${SIMVAR} := iPhone 17"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "a.sh:3:"
  assert_contains "$output" "../packages/pkgA/Makefile:3:"
  assert_contains "$output" "../packages/pkgA/Other.mk:3:"
  assert_contains "$stderr" "3 hardcoded destinations"
}

@test "passes a destination without a device" {
  f="$APP/Docs/Notes.md"
  plant "$f" "xcodebuild $OPT 'generic/${PLAT}iOS'"
  {
    printf '%s\n' "xcodebuild $OPT '${PLAT}macOS,arch=arm64'"
    printf '%s\n' "Measured on iPhone 17 Pro Max: 12 ms per frame."
    printf '%s\n' "xcodebuild $OPT \"\$(devpin get)\""
    printf '%s\n' "  $OPT \"\$DEST\" \\"
    printf '%s\n' "use writes a name as $SIM,id=<UDID>"
    printf '%s\n' "DEST := \$(RUNNER_DEST)"
    printf '%s\n' "DEST=… on the command line overrides it"
  } >> "$f"
  plant "$APP/App/Router.swift" "case .carried(destination: let destination):"
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  assert_contains "$output" "No hardcoded destination"
}

@test "skips git-ignored, .git and .devpin files" {
  printf '.build/\nDerivedData/\n' >> "$APP/.gitignore"
  printf '.build/\n' >> "$WORK/packages/pkgA/.gitignore"
  line="xcodebuild $OPT '$SIM,name=iPhone 17'"
  plant "$APP/.build/x.md" "$line"
  plant "$APP/DerivedData/x.md" "$line"
  plant "$APP/.git/notes.md" "$line"
  plant "$WORK/packages/pkgA/.build/checkouts/x.md" "$line"
  put "$APP" local "$DEV,id=$DEV_ID"
  put "$WORK/packages/pkgA" runner.local "$DEV,id=$DEV_ID"
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
}

@test "reads tracked and untracked files alike" {
  line="xcodebuild $OPT '$SIM,name=iPhone 17'"
  plant "$APP/tracked.md" "$line"
  git -C "$APP" add tracked.md
  git -C "$APP" commit -q -m tracked
  plant "$APP/untracked.md" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "tracked.md:3:"
  assert_contains "$output" "untracked.md:3:"
  assert_contains "$stderr" "2 hardcoded destinations"
}

@test "skips binary files" {
  printf 'first\0second\nxcodebuild test %s "%s,name=iPhone 17"\n' "$OPT" "$SIM" > "$APP/blob.bin"
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
}

@test "honours check-ignore, relative to the root even into a package" {
  put "$APP" config $'packages ../packages/*\ncheck-ignore Docs/**\ncheck-ignore ../packages/pkgA/Docs/**'
  line="xcodebuild $OPT '$SIM,name=iPhone 17'"
  plant "$APP/Docs/x.md" "$line"
  plant "$APP/Docs/sub/y.md" "$line"
  plant "$WORK/packages/pkgA/Docs/x.md" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  plant "$WORK/packages/pkgB/Docs/x.md" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "../packages/pkgB/Docs/x.md:3:"
  assert_contains "$stderr" "1 hardcoded destinations"
}

@test "a directory without Package.swift is not read" {
  plant "$WORK/packages/notAPackage/README.md" "xcodebuild $OPT '$SIM,name=iPhone 17'"
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
}

@test "outside git walks the tree, skipping build directories" {
  plain="$WORK/plain"
  mkdir -p "$plain/.devpin"
  cd "$plain"
  line="xcodebuild $OPT '$SIM,name=iPhone 17'"
  plant "$plain/.build/x.md" "$line"
  plant "$plain/DerivedData/x.md" "$line"
  plant "$plain/App.xcodeproj/x.md" "$line"
  plant "$plain/.git/x.md" "$line"
  plant "$plain/.devpin/x.md" "$line"
  run --separate-stderr devpin --root "$plain" check
  [ "$status" -eq 0 ]
  assert_contains "$output" "in 1 repositories"
  plant "$plain/Docs/x.md" "$line"
  run --separate-stderr devpin --root "$plain" check
  [ "$status" -eq 1 ]
  assert_contains "$output" "Docs/x.md:3:"
}

@test "nested layout reports a package finding once, under the package" {
  app=$(nested_tree "$WORK/n")
  cd "$app"
  plant "$app/packages/pkgA/x.md" "xcodebuild $OPT '$SIM,name=iPhone 17'"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | grep -c 'x.md:3:')" -eq 1 ]
  assert_contains "$output" "✗ packages/pkgA"
  assert_contains "$output" "packages/pkgA/x.md:3:"
  refute_contains "$output" "✗ MyApp"
  # without the ignore line, git lists packages/pkgA/ as an embedded-repository entry
  grep -vx '/packages/' .gitignore > .gitignore.new
  mv .gitignore.new .gitignore
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | grep -c 'x.md:3:')" -eq 1 ]
  assert_contains "$output" "✗ packages/pkgA"
  refute_contains "$output" "✗ MyApp"
  [ "$(printf '%s\n' "$stderr" | grep -c '1 hardcoded destinations')" -eq 1 ]
}

@test "finds a destination in a file whose path holds a space" {
  line="xcodebuild $OPT '$SIM,name=iPhone 17'"
  plant "$APP/Docs/My Guide.md" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "Docs/My Guide.md:3:$line"
}

@test "works in a root whose path holds a space" {
  sp="$WORK/My Projects"
  app=$(sibling_tree "$sp")
  put "$app" default "$SIM,name=iPhone 17"
  cd "$app"
  line="xcodebuild $OPT '$SIM,name=iPhone 17'"
  plant "$sp/packages/pkgB/My Notes.md" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "../packages/pkgB/My Notes.md:3:"
}

@test "no colour when stdout is not a terminal" {
  plant "$APP/Docs/Guide.md" "xcodebuild $OPT '$SIM,name=iPhone 17'"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  case $output$stderr in *$'\033['*) false ;; esac
  rm "$APP/Docs/Guide.md"
  run --separate-stderr devpin check
  case $output in *$'\033['*) false ;; esac
}

@test "a glob matching nothing checks the root and warns" {
  put "$APP" config 'packages ../nowhere/*'
  plant "$APP/Docs/Guide.md" "xcodebuild $OPT '$SIM,name=iPhone 17'"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "matches nothing"
  assert_contains "$output" "Docs/Guide.md:3:"
}

@test "check takes no arguments" {
  run --separate-stderr devpin check extra
  [ "$status" -eq 2 ]
  assert_contains "$stderr" "Usage"
}

# every line of a "passes" test is its own case: one finding anywhere fails the test, so the
# case is named in the failing output.
pass_line() {
  rm -f "$APP/Docs/Case.md"
  plant "$APP/Docs/Case.md" "$1"
  run --separate-stderr devpin check
  if [ "$status" -ne 0 ]; then
    printf 'expected to pass: %s\n%s\n' "$1" "$output" >&2
    return 1
  fi
}

@test "the macOS and generic exemptions hold for assigned values" {
  pass_line "DESTINATION=generic/${PLAT}iOS"
  pass_line "DESTINATION=\"${PLAT}macOS\""
  pass_line "DEST := ${PLAT}macOS,arch=arm64"
  pass_line "DEST ?= 'generic/${PLAT}iOS Simulator'"
}

@test "a key whose value is a variable or a placeholder passes after the option" {
  pass_line "xcodebuild test $OPT \"id=\$UDID\""
  pass_line "xcodebuild test $OPT id=\${UDID}"
  pass_line "xcodebuild test $OPT 'name=<device>'"
}

@test "a device value that is interpolation, a format or a template passes" {
  pass_line "let d = \"${SIM},id=\\(udid)\""
  pass_line "printf '${SIM},name=%s' \"\$1\""
  pass_line "dest: ${SIM},name={{device}}"
}

@test "a plain literal assigned to DEST or SIMULATOR is still a finding" {
  plant "$APP/a.mk" "DEST=dist"
  plant "$APP/b.mk" "DEST := build/Release"
  plant "$APP/c.mk" "${SIMVAR} := iPhone 17"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "a.mk:3:DEST=dist"
  assert_contains "$output" "b.mk:3:DEST := build/Release"
  assert_contains "$output" "c.mk:3:"
  assert_contains "$stderr" "3 hardcoded destinations"
}

@test "a repository git cannot read is not reported clean" {
  line="xcodebuild $OPT '$SIM,name=iPhone 17'"
  plant "$APP/Docs/Guide.md" "$line"
  printf 'garbage\n' > "$APP/.git/HEAD"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: git cannot read $APP"
  refute_contains "$output" "No hardcoded destination"
}

@test "a GIT_DIR pointing nowhere is not reported clean" {
  GIT_DIR="$WORK/nowhere" run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: git cannot read $APP"
  refute_contains "$output" "No hardcoded destination"
}

@test "an unreadable package is named" {
  printf 'garbage\n' > "$WORK/packages/pkgA/.git/HEAD"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: git cannot read $WORK/packages/pkgA"
}

# ---- undeclared slots

# declare_runner: the root's config declares slot runner.
declare_runner() {
  put "$APP" config $'packages ../packages/*\nslot runner'
}

@test "an undeclared slot in a package's Markdown is a finding" {
  declare_runner
  plant "$WORK/packages/pkgA/README.md" 'DEST="$(devpin get --slot runer)"'
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "✗ ../packages/pkgA"
  assert_contains "$output" "README.md:3:"
  assert_contains "$stderr" "devpin: 1 undeclared slot (runer) — declare it with 'slot runer' in MyApp/.devpin/config, or fix the spelling"
  refute_contains "$stderr" "hardcoded"
}

@test "a declared slot is clean" {
  declare_runner
  plant "$APP/Docs/Guide.md" 'DEST="$(devpin get --slot runner)"'
  plant "$APP/Docs/Other.md" 'DEST="$(devpin get --slot=runner)"'
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

@test "a placeholder slot is clean" {
  declare_runner
  plant "$APP/Docs/Guide.md" 'devpin get --slot <slot>'
  plant "$APP/Docs/Other.md" 'devpin get --slot $SLOT'
  plant "$APP/Docs/Third.md" 'echo "${DEVPIN_DESTINATION_${name}}"'
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

@test "--slot=X and a quoted X are findings too" {
  declare_runner
  plant "$APP/Docs/Equals.md" 'devpin get --slot=runer'
  plant "$APP/Docs/Quoted.md" 'devpin get --slot "runer"'
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "Docs/Equals.md:3:devpin get --slot=runer"
  assert_contains "$output" 'Docs/Quoted.md:3:devpin get --slot "runer"'
  assert_contains "$stderr" "devpin: 1 undeclared slot (runer) — declare it with 'slot runer'"
}

@test "an undeclared slot variable is a finding" {
  declare_runner
  plant "$APP/ci.sh" 'DEVPIN_DESTINATION_RUNER=x make test'
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "ci.sh:3:DEVPIN_DESTINATION_RUNER=x make test"
  assert_contains "$stderr" "devpin: 1 undeclared slot (runer)"
  refute_contains "$stderr" "hardcoded"
}

@test "a declared slot variable read is clean" {
  declare_runner
  plant "$APP/ci.sh" 'echo "$DEVPIN_DESTINATION_RUNNER"'
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

@test "the main variable is not a slot finding" {
  declare_runner
  plant "$APP/ci.sh" 'DEVPIN_DESTINATION=foo'
  run --separate-stderr devpin check
  refute_contains "$stderr" "undeclared slot"
}

@test "a slot default in the root declares it" {
  put "$APP" default "$SIM,name=iPhone 17"
  put "$APP" runner.default "$SIM,name=iPhone 17"
  plant "$APP/Docs/Guide.md" 'devpin get --slot runner'
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

@test "a slot local in the root does not" {
  put "$APP" runner.local "$SIM,name=iPhone 17"
  plant "$APP/Docs/Guide.md" 'devpin get --slot runner'
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: 1 undeclared slot (runner)"
}

@test "--slot of another tool is not a finding" {
  declare_runner
  plant "$APP/Docs/Guide.md" 'mytool --slot runer'
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

@test "a line with both kinds prints once and counts in both" {
  declare_runner
  line="xcodebuild $OPT '$SIM,name=iPhone 17' # devpin get --slot runer"
  plant "$APP/Docs/Guide.md" "$line"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Guide.md:3:')" -eq 1 ]
  assert_contains "$output" "Docs/Guide.md:3:$line"
  assert_contains "$stderr" "devpin: 1 hardcoded destinations"
  assert_contains "$stderr" "devpin: 1 undeclared slot (runer)"
}

@test "two undeclared slots are named in one line" {
  declare_runner
  plant "$APP/Docs/Guide.md" 'devpin get --slot runer'
  plant "$APP/Docs/Guide.md" 'devpin get --slot ui-test'
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: 2 undeclared slots (runer, ui-test) — declare it with 'slot runer'"
  [ "$(printf '%s\n' "$stderr" | grep -c 'undeclared slot')" -eq 1 ]
}

@test "the clean line names both classes" {
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  assert_contains "$output" "No hardcoded destination, undeclared slot or differing default in 3 repositories."
}

@test "from a repository without config slots are not checked" {
  make_repo "$WORK/solo"
  put "$WORK/solo" default "$SIM,name=iPhone 17"
  plant "$WORK/solo/README.md" 'devpin get --slot anything'
  cd "$WORK/solo"
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  [ "$stderr" = "$(printf '%s\n%s' "devpin: slots are not checked here — no .devpin/config; run devpin check from the project root" "devpin: .devpin/default is not compared here — no package list; run devpin check from the project root")" ]
}

@test "a slot in Markdown inline code is read without the backtick" {
  declare_runner
  plant "$APP/Docs/Guide.md" 'Run `devpin get --slot runner` here'
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  plant "$APP/Docs/Other.md" 'Run `devpin get --slot runer` here'
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: 1 undeclared slot (runer) — declare it with 'slot runer'"
}

@test "a slot ends at a character no slot name holds" {
  declare_runner
  plant "$APP/run.sh" 'devpin get --slot runner;'
  plant "$APP/more.sh" 'devpin get --slot \'
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

@test "check --packages reads the given packages, not config's" {
  make_package "$WORK/other/Core"
  line="xcodebuild test $OPT '$SIM,name=iPhone 17'"
  plant "$WORK/other/Core/Run.md" "$line"
  plant "$WORK/packages/pkgA/Run.md" "$line"
  run --separate-stderr devpin check --packages "$WORK/other/*"
  [ "$status" -eq 1 ]
  assert_contains "$output" "✗ ../other/Core"
  assert_contains "$output" "../other/Core/Run.md:3:$line"
  refute_contains "$output" "packages/pkgA"
  assert_contains "$stderr" "devpin: packages: --packages"
  assert_contains "$stderr" "devpin: 1 hardcoded destinations"
  DEVPIN_PACKAGES="$WORK/other/*" run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  refute_contains "$output" "packages/pkgA"
  assert_contains "$stderr" "devpin: packages: DEVPIN_PACKAGES"
}

@test "check reads a package whose path holds a space, from either source" {
  make_package "$WORK/my pkgs/Core"
  line="xcodebuild test $OPT '$SIM,name=iPhone 17'"
  plant "$WORK/my pkgs/Core/Run.md" "$line"
  run --separate-stderr devpin check --packages "$WORK/my pkgs/*"
  [ "$status" -eq 1 ]
  assert_contains "$output" "../my pkgs/Core/Run.md:3:$line"
  DEVPIN_PACKAGES="$WORK/my pkgs/*" run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "../my pkgs/Core/Run.md:3:$line"
}

@test "with an overridden list check-ignore inside packages is not applied and says so" {
  put "$APP" config $'packages ../packages/*\ncheck-ignore ../packages/pkgA/Docs/**\ncheck-ignore Docs/**'
  line="xcodebuild $OPT '$SIM,name=iPhone 17'"
  plant "$APP/Docs/x.md" "$line"
  plant "$WORK/packages/pkgA/Docs/x.md" "$line"
  run --separate-stderr devpin check --packages "$WORK/packages/pkgA"
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: check-ignore paths inside packages (../packages/pkgA/Docs/**) are not applied to packages from --packages"
  assert_contains "$output" "../packages/pkgA/Docs/x.md:3:"
  refute_contains "$output" "✗ MyApp"
  DEVPIN_PACKAGES="$WORK/packages/pkgA" run --separate-stderr devpin check
  assert_contains "$stderr" "are not applied to packages from DEVPIN_PACKAGES"
  # the list from config: the patterns apply and nothing is said
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  refute_contains "$stderr" "check-ignore"
}

@test "a root-only check-ignore gives no line under an overridden list" {
  put "$APP" config $'packages ../packages/*\ncheck-ignore Docs/**'
  plant "$APP/Docs/x.md" "xcodebuild $OPT '$SIM,name=iPhone 17'"
  run --separate-stderr devpin check --packages "$WORK/packages/pkgA"
  [ "$status" -eq 0 ]
  refute_contains "$stderr" "check-ignore"
}

@test "a check-ignore under the label of a nested package is named" {
  nest=$(nested_tree "$WORK/n")
  put "$nest" config $'packages packages/*\ncheck-ignore packages/pkgA/Docs/**\ncheck-ignore Docs/**'
  cd "$nest"
  run --separate-stderr devpin check --packages "$WORK/n/MyApp/packages/pkgB"
  [ "$status" -eq 0 ]
  assert_contains "$stderr" "devpin: check-ignore paths inside packages (packages/pkgA/Docs/**) are not applied to packages from --packages"
}

# ---------------------------------------------------------------- package defaults

V17="$SIM,name=iPhone 17"

@test "1: packages sharing the root's default are clean" {
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  refute_contains "$output" ".devpin/default:"
  [ -z "$stderr" ]
}

@test "2: a package default that differs is a finding" {
  put "$WORK/packages/pkgB" default "$SIM,name=iPhone 16"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "✗ ../packages/pkgB"
  assert_contains "$output" ".devpin/default: $SIM,name=iPhone 16 — the root has $V17"
  refute_contains "$output" "✗ ../packages/pkgA"
  refute_contains "$output" "✗ MyApp"
  [ "$stderr" = "devpin: 1 package differs from MyApp/.devpin/default — run devpin use --default '$V17' from the root, then commit each repository" ]
  refute_contains "$output" "No hardcoded"
}

@test "3: a package without default, or without .devpin/, is a finding" {
  put "$WORK/packages/pkgA" default ABSENT
  rm -rf "$WORK/packages/pkgB/.devpin"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "$(printf '✗ ../packages/pkgA\n.devpin/default: missing — the root has %s' "$V17")"
  assert_contains "$output" "$(printf '✗ ../packages/pkgB\n.devpin/default: missing — the root has %s' "$V17")"
  assert_contains "$stderr" "devpin: 2 packages differ from MyApp/.devpin/default"
}

@test "4: a package's local is not compared" {
  put "$WORK/packages/pkgA" local "$SIM,name=iPhone 16"
  put "$WORK/packages/pkgA" runner.local "$SIM,name=iPhone 16"
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
}

@test "7: a written device and a differing default in one run" {
  declare_runner
  put "$WORK/packages/pkgB" default "$SIM,name=iPhone 16"
  line="xcodebuild $OPT '$SIM,name=iPhone 17'"
  plant "$WORK/packages/pkgB/run.sh" "$line"
  plant "$APP/Docs/Guide.md" 'devpin get --slot runer'
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "$(printf '✗ ../packages/pkgB\n.devpin/default: %s — the root has %s\n../packages/pkgB/run.sh:3:%s' "$SIM,name=iPhone 16" "$V17" "$line")"
  [ "$(printf '%s\n' "$stderr" | wc -l | tr -d ' ')" -eq 3 ]
  assert_contains "$(printf '%s\n' "$stderr" | sed -n 1p)" "devpin: 1 hardcoded destinations"
  assert_contains "$(printf '%s\n' "$stderr" | sed -n 2p)" "undeclared slot"
  assert_contains "$(printf '%s\n' "$stderr" | sed -n 3p)" "1 package differs from MyApp/.devpin/default"
}

@test "the comparison takes the list from --packages, DEVPIN_PACKAGES and config" {
  make_package "$WORK/other/Core"
  run --separate-stderr devpin check --packages "$WORK/other/*"
  [ "$status" -eq 1 ]
  assert_contains "$output" "$(printf '✗ ../other/Core\n.devpin/default: missing')"
  DEVPIN_PACKAGES="$WORK/other/*" run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "$(printf '✗ ../other/Core\n.devpin/default: missing')"
  put "$WORK/packages/pkgA" default ABSENT
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "✗ ../packages/pkgA"
}

@test "a root without config compares a list from --packages" {
  rm "$APP/.devpin/config"
  put "$WORK/packages/pkgA" default "$SIM,name=iPhone 16"
  run --separate-stderr devpin check --packages "$WORK/packages/*"
  [ "$status" -eq 1 ]
  assert_contains "$output" "✗ ../packages/pkgA"
  refute_contains "$stderr" "not compared here"
}

@test "a package with its own config is compared; a match without Package.swift is not" {
  put "$WORK/packages/pkgA" config 'slot runner'
  put "$WORK/packages/pkgA" default "$SIM,name=iPhone 16"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "✗ ../packages/pkgA"
  refute_contains "$output" "notAPackage"
}

@test "the root without default compares nothing" {
  put "$APP" default ABSENT
  put "$WORK/packages/pkgA" default "$SIM,name=iPhone 16"
  put "$WORK/packages/pkgB" default ABSENT
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
}

@test "a root default of whitespace alone compares nothing" {
  printf '  \n\n' > "$APP/.devpin/default"
  put "$WORK/packages/pkgA" default ABSENT
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
}

@test "a slot default: missing in a package is clean, different is a finding" {
  put "$APP" runner.default "$V17"
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  put "$WORK/packages/pkgB" runner.default "$SIM,name=iPhone 16"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "$(printf '✗ ../packages/pkgB\n.devpin/runner.default: %s — the root has %s' "$SIM,name=iPhone 16" "$V17")"
  refute_contains "$output" "pkgA"
  [ "$stderr" = "devpin: 1 package differs from MyApp/.devpin/runner.default — run devpin use --default --slot runner '$V17' from the root, then commit each repository" ]
}

@test "a package's slot default the root lacks is not compared" {
  put "$WORK/packages/pkgA" runner.default "$SIM,name=iPhone 16"
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
}

@test "a # first line in a package default differs" {
  printf '# main device\n%s\n' "$V17" > "$WORK/packages/pkgA/.devpin/default"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" ".devpin/default: # main device — the root has $V17"
}

@test "a CRLF package default equals the root's" {
  printf '%s \r\n' "$V17" > "$WORK/packages/pkgA/.devpin/default"
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
}

@test "a root value holding an id gives the <device> fix" {
  put "$APP" default "$SIM,id=$SIM_ID"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$stderr" "devpin: 2 packages differ from MyApp/.devpin/default — run devpin use --default <device> from the root (the root's value is an id; write it by name), then commit each repository"
}

@test "the nested layout is compared" {
  nest=$(nested_tree "$WORK/n")
  put "$nest" default "$V17"
  put "$nest/packages/pkgA" default "$V17"
  put "$nest/packages/pkgB" default "$SIM,name=iPhone 16"
  cd "$nest"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "$(printf '✗ packages/pkgB\n.devpin/default: %s' "$SIM,name=iPhone 16")"
  refute_contains "$output" "✗ packages/pkgA"
}

@test "a package path holding a space is compared" {
  sp="$WORK/My Projects"
  app=$(sibling_tree "$sp")
  put "$app" default "$V17"
  put "$sp/packages/pkgA" default "$V17"
  cd "$app"
  run --separate-stderr devpin check
  [ "$status" -eq 1 ]
  assert_contains "$output" "$(printf '✗ ../packages/pkgB\n.devpin/default: missing')"
  refute_contains "$output" "✗ ../packages/pkgA"
}

@test "a root with config and no packages prints no not-compared line" {
  put "$APP" config 'slot runner'
  run --separate-stderr devpin check
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

@test "an unreadable package default is a finding named as such, without a shell error" {
  chmod 000 "$WORK/packages/pkgA/.devpin/default"
  run --separate-stderr devpin check
  chmod 644 "$WORK/packages/pkgA/.devpin/default"
  [ "$status" -eq 1 ]
  assert_contains "$output" "$(printf '✗ ../packages/pkgA\n.devpin/default: unreadable — the root has %s' "$V17")"
  refute_contains "$stderr" "permission denied"
  refute_contains "$stderr" "read_value"
  assert_contains "$stderr" "devpin: 1 package differs from MyApp/.devpin/default"
}
