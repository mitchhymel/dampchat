"""Leaves the notification service extension out of a CI build.

Usage: python3 ios/ci/remove_notification_extension.py

Used when there's no provisioning profile for the extension
(IOS_NSE_PROVISIONING_PROFILE_BASE64), so the signed build still works:
the Runner target stops depending on and embedding it. Notifications for
pushes then fall back to the generic "New message" text. Edits
ios/Runner.xcodeproj/project.pbxproj on the CI runner only.
"""

import sys

PROJECT = "ios/Runner.xcodeproj/project.pbxproj"
# Runner's "Embed Foundation Extensions" phase and its dependency on the
# NotificationService target.
LINES = [
    "\t\t\t\tEFBF71CCA96809AAC11FA1D4 /* Embed Foundation Extensions */,\n",
    "\t\t\t\t07CB9E3D44D8D4A61505EDC4 /* PBXTargetDependency */,\n",
]


def main() -> None:
    text = open(PROJECT, encoding="utf-8").read()
    for line in LINES:
        if line not in text:
            sys.exit(f"Not found in {PROJECT}: {line.strip()}")
        text = text.replace(line, "")
    open(PROJECT, "w", encoding="utf-8").write(text)
    print("Notification service extension left out of this build")


if __name__ == "__main__":
    main()
