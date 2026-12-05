"""Switches the Runner target to manual signing for a CI release build.

Usage: python3 ios/ci/use_manual_signing.py <team id> <profile name>

Edits ios/Runner.xcodeproj/project.pbxproj in place (on the CI runner only,
never committed): only the Runner app target's build configurations get the
team, the "Apple Distribution" identity and the provisioning profile, so the
Swift package targets of the plugins stay unsigned as before.
"""

import re
import sys

PROJECT = "ios/Runner.xcodeproj/project.pbxproj"
APP_ID_LINE = "\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.dampchat.dampchat;\n"


def main() -> None:
    team, profile = sys.argv[1], sys.argv[2]
    text = open(PROJECT, encoding="utf-8").read()
    if APP_ID_LINE not in text:
        sys.exit("Runner build settings not found in " + PROJECT)
    # Drop any signing settings the Runner configs already have, then add ours
    # next to the bundle id (which only the Runner configs have).
    blocks = text.split(APP_ID_LINE)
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
    text = (APP_ID_LINE + signing).join(blocks)
    open(PROJECT, "w", encoding="utf-8").write(text)
    print(f"Runner: manual signing, team {team}, profile '{profile}'")


if __name__ == "__main__":
    main()
