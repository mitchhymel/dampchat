"""Switches the app targets to manual signing for a CI release build.

Usage: python3 ios/ci/use_manual_signing.py <team id> <app profile name> [<extension profile name>]

Edits ios/Runner.xcodeproj/project.pbxproj in place (on the CI runner only,
never committed): only the Runner app target's build configurations (and the
NotificationService extension's, when its profile is given) get the team,
the "Apple Distribution" identity and the provisioning profile, so the
Swift package targets of the plugins stay unsigned as before.
"""

import re
import sys

PROJECT = "ios/Runner.xcodeproj/project.pbxproj"
APP_ID = "com.dampchat.dampchat"
EXTENSION_ID = "com.dampchat.dampchat.NotificationService"


def bundle_line(bundle_id: str) -> str:
    return f"\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {bundle_id};\n"


def sign(text: str, bundle_id: str, team: str, profile: str) -> str:
    line = bundle_line(bundle_id)
    if line not in text:
        sys.exit(f"Build settings for {bundle_id} not found in {PROJECT}")
    # Drop any signing settings the target's configs already have, then add
    # ours next to the bundle id (which only that target's configs have).
    blocks = text.split(line)
    for i in range(len(blocks) - 1):
        start = blocks[i].rfind("buildSettings = {")
        head, settings = blocks[i][:start], blocks[i][start:]
        settings = re.sub(
            r"\t\t\t\t\"?(CODE_SIGN_STYLE|DEVELOPMENT_TEAM|CODE_SIGN_IDENTITY"
            r"(\[sdk=iphoneos\*\])?|PROVISIONING_PROFILE_SPECIFIER)\"? = [^\n]*\n",
            "",
            settings,
        )
        blocks[i] = head + settings
    signing = (
        "\t\t\t\tCODE_SIGN_STYLE = Manual;\n"
        f"\t\t\t\tDEVELOPMENT_TEAM = {team};\n"
        '\t\t\t\t"CODE_SIGN_IDENTITY[sdk=iphoneos*]" = "Apple Distribution";\n'
        f'\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = "{profile}";\n'
    )
    print(f"{bundle_id}: manual signing, team {team}, profile '{profile}'")
    return (line + signing).join(blocks)


def main() -> None:
    team, profile = sys.argv[1], sys.argv[2]
    extension_profile = sys.argv[3] if len(sys.argv) > 3 else None
    text = open(PROJECT, encoding="utf-8").read()
    text = sign(text, APP_ID, team, profile)
    if extension_profile:
        text = sign(text, EXTENSION_ID, team, extension_profile)
    open(PROJECT, "w", encoding="utf-8").write(text)


if __name__ == "__main__":
    main()
