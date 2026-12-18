# Changelog

All notable changes to devpin are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project follows
[semantic versioning](https://semver.org/).

## Unreleased

## 1.2.1 — 2026-12-18

### Fixed

- Paired phones are found again with Xcode 27, where `xcrun devicectl` renamed the column holding
  `physical`/`simulated` from `Reality` to `Fidelity` and refused the old name. devpin took the refusal
  for a missing `devicectl`: `devpin list` showed no phones, `devpin use <phone>` refused, `devpin get`
  passed a phone's id unchecked. devpin now asks for `Fidelity` and, on an older Xcode that does not know
  it, for `Reality`.
- When `xcrun devicectl` answers with an error, the warnings of `list`, `use` and `get` and the
  description in `show` name it (`devicectl failed: <first line of the error>`) instead of saying
  `devicectl unavailable`, which now means only that Xcode has no `devicectl`.

## 1.2.0 — 2026-12-16

### Upgrading

- `devpin check` with packages now fails for a project whose package `.devpin/default` differs from the
  app's or is missing. Fix it with `devpin use --default <device>` from the app and a commit in each
  repository. A project that relies on the check sets `requires 1.2` in its `config`.

### Added

- `devpin use --default <device>` writes the project's main device, by name, into `.devpin/default`
  (or `S.default` with `--slot S`) of the app and every package, leaves a file that already holds it
  untouched, and names the repositories to commit; it makes no commit.
- `devpin check` compares every package's `.devpin/default`, and each `S.default` the app has, with the
  app's, and reports a package whose value differs or whose main default is missing.

### Changed

- `devpin init --default` writes the device by name (`platform=…,name=…`) and refuses an `id=`, since
  `default` is shared through git and a simulator's UDID differs on every machine.
- `devpin check` prints `✓ No hardcoded destination, undeclared slot or differing default in N
  repositories.` when clean.
- `devpin use`, `use --default` and `init --default` refuse a string that holds `platform=` but has
  no part beginning with it, such as `generic/platform=iOS`, with a reason and exit 1, instead of the
  usage text and exit 2.

## 1.1.0 — 2026-11-27

### Added

- `devpin check` finds a slot the project root does not declare: `--slot X` on a line that names
  `devpin`, and `DEVPIN_DESTINATION_X`, in the files of the app and of its packages.
- `--packages <glob>` on `show`, `use` and `check`, and `DEVPIN_PACKAGES`, replace the list of packages
  of `config`; a relative glob is taken from the working directory.

### Changed

- A slot in a repository without `.devpin/config`, a package for one, falls back to the main device,
  with a warning from `get`, instead of being refused as unknown.
- `devpin check` prints `✓ No hardcoded destination or undeclared slot in N repositories.` when clean,
  and a second total line when slots are found.
- `devpin check` reads a slot as declared only from a `slot` line or an `S.default` in the app's
  `.devpin/`; a slot known only from `S.local` there is now reported.

## 1.0.0 — 2026-11-26

### Added

- `devpin get [--slot S]` prints the destination for `xcodebuild -destination`, refusing an `id=` that
  no simulator or paired phone answers to and a simulator that `simctl` marks unavailable.
- `devpin show` lists, for the app and every package of its `config`, each slot with its value, where
  the value came from and the device it names.
- `devpin list` lists the available simulators and the paired phones with their UDIDs.
- `devpin use [--slot S] [--only-root] <device>` and `--reset` write or remove this machine's choice,
  atomically, in the app and in every package of its `config`.
- `devpin init [--default <device>]` creates `.devpin/` in the app and in its packages, with a `config`
  skeleton and the `.gitignore` line, and never overwrites a file.
- `devpin check` fails on a device written into a command, in every file git counts as part of the
  repository.
- Named slots, declared with `slot` in `.devpin/config`, falling back to the main device.
- `.devpin/config` entries `requires`, `slot`, `packages` and `check-ignore`.
- `--root <dir>` and `--version`.
- `scripts/release.sh`, which cuts a version and feeds the Homebrew tap.
