# App Stores

Releases, downloads, crashes and reviews of all your App Store apps, in one terminal screen.

`appstores` is the command line tool. `AppStoresKit` is the library under it. The numbers in this example are invented.

```
2 apps in App Store Connect · last 7 days · 10:42:13

Acorn  com.example.acorn
  ✓ iOS 2.4.1 on the App Store · phased release, day 3 of 7
  ● iOS 2.5 in review
  ↑ build 2.5 (118) ready to test · uploaded 3h ago
  ↓ 1,652 downloads +26% ▅▆▆▇██▇ · 84 redownloads · 2,800 updates · $73.29, €41.86 · through Dec 22
  ✗ 152 App Store crashes ▂▂▃▇█▅▃ · 2.4.1: 118, 2.4: 34 · through Dec 22
  ✗ 2 TestFlight crashes · latest 2h ago in 2.5 (118) on iPhone17,1, iOS 27.2
  ★ 3.5 from 2 reviews · latest ★★☆☆☆ Sync broke, 1d ago

Harbor  com.example.harbor
  ✓ macOS 1.2 on the App Store
  ↓ 21 downloads 0% ▇█▇▇▆▇▇ · £146.79 · through Dec 22
  – App Store crash counts are off; to turn them on, run `appstores analytics enable com.example.harbor`
  ✓ no TestFlight crashes
  – no new reviews

API quota 3,412/3,500 an hour
```

## Contents

- [Install](#install)
  - [Shell completions](#shell-completions)
- [Set up](#set-up)
- [Use](#use)
- [Configuration](#configuration)
- [What the numbers mean](#what-the-numbers-mean)
- [Privacy](#privacy)
- [Library](#library)
- [Develop](#develop)

## Install

You need Swift 6.4, on macOS 27 or on Linux. On Linux, you also need the `zlib1g-dev` package, which the `swift` Docker images include.

```bash
swift build -c release
```

```bash
cp .build/release/appstores /usr/local/bin/
```

### Shell completions

With completions, the Tab key fills in commands and options. Run the command for your shell. After an update of the tool, run it again.

#### fish

```bash
mkdir -p ~/.config/fish/completions && appstores --generate-completion-script fish > ~/.config/fish/completions/appstores.fish
```

#### zsh

```bash
mkdir -p ~/.zsh/completions && appstores --generate-completion-script zsh > ~/.zsh/completions/_appstores
```

Add these lines to `~/.zshrc`, then open a new shell. If the file already runs `compinit`, add only the `fpath` line, above it.

```zsh
fpath=(~/.zsh/completions $fpath)
autoload -Uz compinit && compinit
```

#### bash

```bash
mkdir -p ~/.bash_completions && appstores --generate-completion-script bash > ~/.bash_completions/appstores.bash
```

Add this line to `~/.bashrc`, or to `~/.bash_profile` on macOS. Then open a new shell.

```bash
source ~/.bash_completions/appstores.bash
```

## Set up

### 1. Make an API key

1. In App Store Connect, open Users and Access, then Integrations.
2. Make a team key. The key's role decides what the tool can read.
3. Download the key file. Apple lets you download it one time only.
4. Put the file in `~/.appstoreconnect/private_keys`, with its name unchanged (`AuthKey_<key ID>.p8`).

The Admin role is necessary to turn on App Store crash counts. To read downloads and crash counts after that, the Sales and Reports role is enough. If a key cannot read a part, that part shows Apple's message and the other parts still show.

### 2. Write the configuration

Create `~/.appstores` with your own values:

```ini
asc.key_id=ABC1234567
asc.issuer_id=00000000-0000-0000-0000-000000000000
asc.vendor_number=80000000
```

The issuer ID is above the list of keys. An individual key has no issuer ID, so omit that line. The vendor number is in App Store Connect, under Payments and Financial Reports. Downloads need it.

### 3. Turn on App Store crash counts

Apple counts App Store crashes only for apps that ask for analytics reports. This command asks for one app:

```bash
appstores analytics enable com.example.acorn
```

This command adds a report request to the app in your App Store Connect account. Use `--all` in place of a name to ask for every app. Apple makes the first reports in one to two days.

TestFlight crashes do not need this step.

## Use

```bash
appstores                        # every app, last 7 days
appstores Acorn --days 30        # one app, last 30 days
appstores --watch                # refresh every 5 minutes
appstores downloads Acorn        # downloads and proceeds, day by day
appstores crashes Acorn          # crashes by version, device and system
appstores crash-log <id>         # the full log of a TestFlight crash
appstores reviews                # what customers wrote
appstores analytics              # which apps have analytics reports
```

Name an app by its name, its bundle ID or its Apple ID. A part of the name is enough, except in `analytics enable`, which changes your account.

| Option                | Effect                                    |
| --------------------- | ----------------------------------------- |
| `-d`, `--days`        | days to show, 1 to 90                     |
| `-w`, `--watch`       | refresh until you stop it                 |
| `-i`, `--interval`    | seconds between refreshes, 60 to 86400    |
| `-c`, `--concurrency` | apps to read at the same time, 1 to 16    |
| `--json`              | print JSON                                |
| `--no-color`          | plain text                                |
| `--no-cache`          | keep no reports on disk                   |
| `--no-program-status` | send no status to the terminal            |
| `--config`            | a file to read in place of `./.appstores` |

In JSON, a part that the tool cannot read is `{"unavailable": "the reason"}`.

### Watch

A watch lists what is new since it began: TestFlight crashes, reviews, builds, and versions that move to another state. Press `r` to clear this list. Press `q` to stop.

If a refresh fails, the last screen stays and the error shows below it. The next refresh tries again.

The tool also sends its status to terminals that know the Program Status Protocol (OSC 7501). While a version waits for you, the status is "blocked". This occurs when Apple rejects a version, or approves one that you must release.

## Configuration

The first source that sets a value wins:

1. the command line
2. the environment
3. `.env` in the current folder
4. `.appstores` in the current folder, or the file that you give with `--config`
5. `~/.appstores`

| Name in a file      | Name in the environment    | Default                                    |
| ------------------- | -------------------------- | ------------------------------------------ |
| `asc.key_id`        | `ASC_KEY_ID`               | none, necessary                            |
| `asc.issuer_id`     | `ASC_ISSUER_ID`            | none, necessary for a team key             |
| `asc.key_path`      | `ASC_KEY_PATH`             | the folders where Apple's tools look       |
| none                | `ASC_KEY`                  | the text of the key file                   |
| `asc.vendor_number` | `ASC_VENDOR_NUMBER`        | none                                       |
| `apps`              | `APPSTORES_APPS`           | all apps                                   |
| `days`              | `APPSTORES_DAYS`           | `7`                                        |
| `interval`          | `APPSTORES_INTERVAL`       | `300`                                      |
| `concurrency`       | `APPSTORES_CONCURRENCY`    | `4`                                        |
| `color`             | `APPSTORES_COLOR`          | on in a terminal, unless `NO_COLOR` is set |
| `program_status`    | `APPSTORES_PROGRAM_STATUS` | `true`                                     |
| `cache`             | `APPSTORES_CACHE`          | `true`                                     |

`apps` is a list with commas: `apps=Acorn, Harbor`. An unknown name in a file is an error. A file cannot hold the key text, only the path to the key file.

## What the numbers mean

### Downloads

- Downloads are first-time downloads. Redownloads and updates have their own counts.
- A day starts and ends at midnight Pacific Time. Apple publishes its report the next morning.
- The percentage compares the days on show with the same number of days before them.
- Proceeds are in the currencies that Apple reports. The tool does not convert them.

### App Store crashes

- Apple counts only customers who agreed to share data with developers.
- Apple omits a row that has fewer than five users, so a small app can show fewer crashes than it had, or no reports.
- Apple can report a day again when late data arrives. The tool then replaces the numbers of that day.
- These reports have counts, not crash logs. Open the Xcode Organizer for App Store crash logs.

### Requests

Apple usually permits approximately 3,500 requests an hour for each key. The last line of the status shows your limit. A refresh uses approximately 7 requests for each app. If you watch more than 35 apps, name fewer apps or set a longer interval.

The tool keeps the reports that it downloaded in `~/Library/Caches/appstores` (`~/.cache/appstores` on Linux). It does not download them again.

## Privacy

- The tool sends requests only to App Store Connect and to the storage links that App Store Connect gives.
- The storage links do not get your API token.
- Only your user account can read the report files on disk.
- The tool does not ask Apple for the email addresses of testers.
- Text from customers and testers cannot send control codes to your terminal.
- Only `analytics enable` changes your App Store Connect account.

## Library

```swift
import AppStoresKit

let monitor = APIKey.read(id: keyID, issuerID: issuerID, pem: pem)
    .map { StoreMonitor(connect: AppStoreConnect(key: $0, vendorNumber: "80000000")) }

if case .success(let monitor) = monitor {
    let snapshot = await monitor.snapshot(StatusQuery(apps: ["Acorn"]))
    // Result<StatusSnapshot, StoreError>
}
```

`watch` is an async sequence of snapshots. A failure is an element of the sequence and does not end it:

```swift
let log = ChangeLog()
for await status in monitor.watch(StatusQuery(), every: .seconds(300), keeping: log) {
    // Result<WatchedStatus, StoreError>
}
```

`TextReport` renders a snapshot as the tool does. `snapshot.json()` encodes it. All requests go through `HTTPTransport`, so you can replace the network in tests.

The folders in `Sources/AppStoresKit`:

- `Domain`: apps, versions, builds, sales, crashes, reviews and errors
- `HTTP`: requests, gzip and the quota
- `Connect`: the App Store Connect API
- `Reports`: Apple's report files and the cache
- `Monitor`: snapshots, and what changed between them
- `Render`: text for the terminal

## Develop

```bash
swift test
```

```bash
swift format lint --strict --recursive --configuration .swift-format Package.swift Sources Tests
```

The property tests in `Tests/AppStoresKitPropertyTests` use [Hegel](https://hegel.dev), which draws many inputs for each test. When a test fails, Hegel finds the smallest input that shows the failure. This command tries more inputs, and new ones each time:

```bash
HEGEL_DEFAULT_PROFILE=nightly HEGEL_TEST_CASES_SCALE=50 swift test --filter AppStoresKitPropertyTests
```

CI (tests that GitHub runs) starts on each push to `main` and on each pull request. It runs the lint, then builds and tests on macOS 27 and on Linux (x86_64 and aarch64). [zizmor](https://zizmor.sh) audits each change to the workflows.

### Release a version

1. Write the release notes in `release.md`, and commit the file to `main`.
2. Tag that commit with the version, for example `git tag 0.1.0`.
3. Push the commit and the tag, for example `git push origin main 0.1.0`.

The release workflow then does these steps:

- It tests the commit of the tag.
- It builds for Apple silicon and for Linux. The Linux programs are static, so they need only CA certificates (the list of authorities that HTTPS trusts).
- It publishes a GitHub release with the archives and their `.sha256` files.
- It removes `release.md` from `main`. Pull before you write the next notes.

A tag without a `release.md` releases nothing. A tag with a suffix, such as `0.2.0-beta.1`, makes a pre-release. If you change the Swift version of the Linux job, change the image, `SDK_URL` and `SDK_SHA256` together.
