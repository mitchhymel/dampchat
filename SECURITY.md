# Security policy

dampchat is an end-to-end encrypted Matrix client, so security reports are
very welcome.

## Reporting a problem

Please **don't** open a public issue for a security problem. Instead, report
it privately through GitHub:

1. Open the repository's **Security** tab.
2. Press **Report a vulnerability**.
3. Describe the problem, the platform and version (Settings > App info), and
   how to reproduce it. A diagnostic report (Settings > Diagnostics > Save
   diagnostic report) helps too; it has no message content or IDs in it.

You'll get an answer as soon as possible. Once a fix is released, the report
can be published with credit to you, if you like.

## What's in scope

- The dampchat app itself (everything in this repository), on any platform.
- The build and release workflows in `.github/workflows`.

Problems in the Matrix Dart SDK, vodozemac, or a homeserver are best reported
to those projects directly (for example
[famedly/matrix-dart-sdk](https://github.com/famedly/matrix-dart-sdk) and
the [Matrix.org security disclosure policy](https://matrix.org/security-disclosure-policy/)).
If you aren't sure where a problem belongs, report it here and it will be
passed on.

## Supported versions

Only the latest release gets security fixes. The desktop apps can update
themselves (Settings > App info > Updates).
