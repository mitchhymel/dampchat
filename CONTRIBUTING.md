# Contributing to dampchat

Thanks for helping! Bug reports, ideas and pull requests are all welcome.

## Before you start

- For a bug, open an issue with the platform, the app version (Settings >
  App info) and the steps to reproduce it. If it crashed or misbehaved,
  attach a diagnostic report (Settings > Diagnostics > Save diagnostic
  report): it has the last crash's call stack and the app log, with
  message content and IDs taken out. Read it first if you like.
- For a bigger change or a new feature, open an issue first so we can agree
  on the approach before you spend time on it.
- Security problems go through [SECURITY.md](SECURITY.md), not a public issue.

## Building and testing

How to build and run on each platform is in the
[Running](README.md#running) section of the README. Before sending a pull
request, run:

```sh
dart format .
flutter analyze
flutter test
```

Build-time keys (`KLIPY_API_KEY`, `PUSH_GATEWAY_URL` and so on) are optional:
the app builds and runs without them, with those features turned off. Never
commit keys, `google-services.json`, `GoogleService-Info.plist`, keystores or
Apple signing files; `.gitignore` already excludes them.

## Pull requests

- Keep each pull request to one change, and describe what it does and how
  you tested it (screenshots help for anything visible).
- Bump the PATCH version in `pubspec.yaml` (for example `1.4.3+0` to
  `1.4.4+0`) and leave the `+build` number alone. Releases bump the MINOR
  version themselves. If `main` moves on before your pull request is merged,
  rebase and bump again.
- If the change adds a notable feature or makes the README out of date,
  update [README.md](README.md) in the same pull request.
- New settings must be registered with settings search (see
  `lib/settings/settings_registry.dart` and `SettingAnchor`), so they can be found from the search box.

The release workflows only run when a maintainer starts them, so pull
requests don't build release binaries or have access to any secrets.

## License of contributions

dampchat is licensed under the [GNU AGPL v3 or later](LICENSE). By sending a
pull request you agree that your contribution is licensed under the same
terms. Please sign off your commits (`git commit -s`) to confirm you wrote the
change or have the right to submit it under this license, as described by
the [Developer Certificate of Origin](https://developercertificate.org/).
