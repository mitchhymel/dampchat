"""Leaves an app extension out of a CI build.

Usage: python3 ios/ci/remove_extension.py <NotificationService|BroadcastExtension|ShareExtension> ...

Used when there's no provisioning profile for an extension, so the signed
build still works: the Runner target stops depending on and embedding it.
Edits ios/Runner.xcodeproj/project.pbxproj (and, for BroadcastExtension,
ios/Runner/Runner.entitlements) on the CI runner only, never committed.

- NotificationService (IOS_NSE_PROVISIONING_PROFILE_BASE64): pushes fall
  back to the generic "New message" text.
- BroadcastExtension (IOS_BROADCAST_PROVISIONING_PROFILE_BASE64): no screen
  sharing on iOS; the app hides its Share screen button when the extension
  is missing.
- ShareExtension (IOS_SHARE_PROVISIONING_PROFILE_BASE64): dampchat isn't in
  the iOS share sheet.

When both BroadcastExtension and ShareExtension are left out, nothing uses
the App Group, so it's dropped from the app's entitlements too and an app
profile made before the App Group existed still signs.
"""

import re
import sys

PROJECT = "ios/Runner.xcodeproj/project.pbxproj"
APP_ENTITLEMENTS = "ios/Runner/Runner.entitlements"

# Each extension's line in Runner's "Embed Foundation Extensions" phase and
# Runner's dependency on its target.
LINES = {
    "NotificationService": [
        "\t\t\t\t3D3599859D91375E653D1B32 /* NotificationService.appex in Embed Foundation Extensions */,\n",
        "\t\t\t\t07CB9E3D44D8D4A61505EDC4 /* PBXTargetDependency */,\n",
    ],
    "BroadcastExtension": [
        "\t\t\t\tB5C0A105D4A9C00000000005 /* BroadcastExtension.appex in Embed Foundation Extensions */,\n",
        "\t\t\t\tB5C0A114D4A9C00000000014 /* PBXTargetDependency */,\n",
    ],
    "ShareExtension": [
        "\t\t\t\tE5A4E105D4A9C00000000005 /* ShareExtension.appex in Embed Foundation Extensions */,\n",
        "\t\t\t\tE5A4E114D4A9C00000000014 /* PBXTargetDependency */,\n",
    ],
}

# Extensions that share the App Group with the app.
APP_GROUP_USERS = {"BroadcastExtension", "ShareExtension"}


def drop_app_group() -> None:
    text = open(APP_ENTITLEMENTS, encoding="utf-8").read()
    new = re.sub(
        r"\s*(<!--(?:(?!-->).)*-->\s*)?<key>com\.apple\.security\.application-groups</key>\s*<array>.*?</array>",
        "",
        text,
        flags=re.S,
    )
    if new == text:
        sys.exit(f"No App Group in {APP_ENTITLEMENTS}")
    open(APP_ENTITLEMENTS, "w", encoding="utf-8").write(new)


def main() -> None:
    names = sys.argv[1:]
    if not names or any(n not in LINES for n in names):
        sys.exit(f"Usage: remove_extension.py <{'|'.join(LINES)}> ...")
    text = open(PROJECT, encoding="utf-8").read()
    for name in names:
        for line in LINES[name]:
            if line not in text:
                sys.exit(f"Not found in {PROJECT}: {line.strip()}")
            text = text.replace(line, "")
        print(f"{name} left out of this build")
    if APP_GROUP_USERS <= set(names):
        drop_app_group()
        print("App Group left out of the app's entitlements")
    open(PROJECT, "w", encoding="utf-8").write(text)


if __name__ == "__main__":
    main()
