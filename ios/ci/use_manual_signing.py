"""Switches the app targets to manual signing for a CI release build.

Usage: python3 ios/ci/use_manual_signing.py <team id> <app profile name> [<bundle id>=<profile name> ...]

Edits ios/Runner.xcodeproj/project.pbxproj in place (on the CI runner only,
never committed): only the Runner app target's build configurations (and
each extension given as bundle id=profile, e.g. the NotificationService
and BroadcastExtension targets) get the team, the "Apple Distribution"
identity and the provisioning profile, so the Swift package targets of the
plugins stay unsigned as before.
"""

import re
import sys

PROJECT = "ios/Runner.xcodeproj/project.pbxproj"
APP_ID = "com.dampchat.dampchat"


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
    text = open(PROJECT, encoding="utf-8").read()
    text = sign(text, APP_ID, team, profile)
    for arg in sys.argv[3:]:
        bundle_id, _, extension_profile = arg.partition("=")
        if not extension_profile:
            sys.exit(f"Expected <bundle id>=<profile name>, got {arg}")
        text = sign(text, bundle_id, team, extension_profile)
    open(PROJECT, "w", encoding="utf-8").write(text)


if __name__ == "__main__":
    main()
