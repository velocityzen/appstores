The first release of `appstores`: releases, downloads, crashes and reviews of all your App Store apps, in one terminal screen.

## Every app at a glance

Run `appstores` to see these parts for each app:

- the version on the App Store, the day of its phased release, and any newer version with its state, such as "in review"
- the newest build
- downloads, redownloads, updates and proceeds, with a small chart and the change against the days before
- App Store crashes by version, and the latest TestFlight crash
- the average rating of new reviews, and the latest review

The tool shows the last 7 days. Use `--days` for 1 to 90 days, and give a name to see one app, for example `appstores Acorn --days 30`.

If your API key cannot read a part, that part shows the reason and the other parts still show.

## Details

- `appstores downloads` shows downloads and proceeds day by day, and the countries with the most downloads.
- `appstores crashes` counts App Store crashes by version, device and system, and lists each TestFlight crash.
- `appstores crash-log <id>` prints the full log of a TestFlight crash.
- `appstores reviews` prints what customers wrote, newest first.
- `appstores analytics` shows which apps have the analytics reports that App Store crash counts come from.

Apple counts App Store crashes only for apps that ask for analytics reports. `appstores analytics enable` asks for the apps that you name. It needs a key with the Admin role, and the first reports come within two days.

## Watch mode

`appstores --watch` refreshes every 5 minutes. It lists each new TestFlight crash, review, build and version state since the watch began. Press `r` to clear the list, and `q` to stop.

Terminals that know the Program Status Protocol (OSC 7501) also show the status of the tool. The status is "blocked" while a version waits for you, for example after Apple rejects it.

## Scripts and configuration

- `--json` prints the status, downloads, crashes or reviews as JSON.
- Configuration comes from the command line, the environment, `.env`, `.appstores` in the current folder, and `~/.appstores`. The first source that sets a value wins.
- The tool can write completions for fish, zsh and bash. With completions, the Tab key fills in commands and options.

## Privacy

- The tool sends requests only to App Store Connect and to the storage links that App Store Connect gives. The storage links do not get your API token.
- Only `appstores analytics enable` changes your App Store Connect account.
- The tool keeps downloaded reports on disk, where only your user account can read them. `--no-cache` keeps none.

## Install

The tool is for Macs with Apple silicon and macOS 27 or later, and for Linux on x86_64 and aarch64.

With Homebrew:

```bash
brew install velocityzen/tap/appstores
```

With Nix:

```bash
nix profile install github:velocityzen/nix#appstores
```

Without a package manager, on a Mac:

```bash
curl -fsSLO https://github.com/velocityzen/appstores/releases/latest/download/appstores-macos-arm64.tar.gz
tar -xzf appstores-macos-arm64.tar.gz && mv appstores /usr/local/bin/
```

Without a package manager, on Linux:

```bash
curl -fsSLO https://github.com/velocityzen/appstores/releases/latest/download/appstores-linux-$(uname -m).tar.gz
tar -xzf appstores-linux-$(uname -m).tar.gz && mv appstores /usr/local/bin/
```

The Linux program is static. It needs only CA certificates, the list of authorities that HTTPS trusts.

Then make an App Store Connect API key and write `~/.appstores`. The [README](https://github.com/velocityzen/appstores#set-up) shows how.

`AppStoresKit`, the Swift library under the tool, is in the same package.
