#!/usr/bin/env python3
"""Add the iPhone and iPad app's UI test bundle, GenevaUITests, to the Xcode project
(docs/ACCESSIBILITY.md, "Tests").

    python3 -I tools/ui_test_target.py            # adds the target
    python3 -I tools/ui_test_target.py --check    # says whether it is there

One bundle, hosted by Geneva. The tests for Martin, Reina-Valera and Diodati launch those apps by
bundle id, so they run when the sibling app is installed on the simulator and are skipped when it
is not. Its code is the synchronized folder GenevaUITests/.

The object ids are fixed, so the script can be run again on a project file taken whole from
another branch (a merge that rewrote the file): it refuses to add the target twice and writes
nothing if a place it expects is missing. Afterwards: plutil -lint, and xcodebuild -list.
"""
import argparse
import hashlib
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from edition_common import ROOT, EditionError, check  # noqa: E402

NAME = "GenevaUITests"
HOST = "Geneva"
TEAM = "S5GJX4VXB5"


def oid(role):
    return hashlib.sha1(f"ui-test-target:{NAME}:{role}".encode()).hexdigest()[:24].upper()


def insert_before(text, marker, block):
    check(marker in text, f"cannot find {marker.strip()!r} in the project")
    return text.replace(marker, block + marker, 1)


def insert_at(text, pattern, block, what):
    found = re.search(pattern, text)
    check(found, f"cannot find {what} in the project")
    at = found.start(found.lastindex)
    return text[:at] + block + text[at:]


def section(text, isa, block):
    end = f"/* End {isa} section */\n"
    if end not in text:
        marker = "/* Begin PBXFileReference section */\n"
        text = text.replace(marker, f"/* Begin {isa} section */\n{end}\n" + marker)
    return insert_before(text, end, block)


def target_id(text, name):
    found = re.search(r"\t\t([0-9A-F]{24}) /\* " + re.escape(name) + r" \*/ = \{\n\t\t\tisa = PBXNativeTarget;", text)
    return found.group(1) if found else None


def settings(config):
    s = {
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "DEVELOPMENT_TEAM": TEAM,
        "GENERATE_INFOPLIST_FILE": "YES",
        "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
        "MARKETING_VERSION": "1.0",
        "PRODUCT_BUNDLE_IDENTIFIER": "com.manugames.geneva.uitests",
        "PRODUCT_NAME": "$(TARGET_NAME)",
        "SDKROOT": "iphoneos",
        "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
        "SWIFT_EMIT_LOC_STRINGS": "NO",
        "SWIFT_VERSION": "6.0",
        "TARGETED_DEVICE_FAMILY": "1,2",
        "TEST_TARGET_NAME": HOST,
    }
    if config == "Debug":
        s["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "DEBUG $(inherited)"
    return s


def quoted(value):
    return value if re.fullmatch(r"[A-Za-z0-9_./]+", value) else '"' + value.replace('"', '\\"') + '"'


def config_block(cid, config):
    lines = "".join(f"\t\t\t\t{quoted(k)} = {quoted(v)};\n" for k, v in sorted(settings(config).items()))
    return (f"\t\t{cid} /* {config} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n"
            f"{lines}\t\t\t}};\n\t\t\tname = {config};\n\t\t}};\n")


def add(text):
    check(target_id(text, NAME) is None, f"the project already has a target {NAME}")
    host = target_id(text, HOST)
    check(host, f"the project has no target {HOST}")
    ids = {r: oid(r) for r in ("product", "group", "sources", "frameworks", "resources", "target", "configs",
                                "debug", "release", "proxy", "dependency")}
    product = f"{NAME}.xctest"

    text = section(text, "PBXFileSystemSynchronizedRootGroup",
                   f"\t\t{ids['group']} /* {NAME} */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n"
                   f"\t\t\tpath = {NAME};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
    text = insert_at(text, r"\t\t\tchildren = \(\n(?:\t\t\t\t.*\n)*?(\t\t\t\t[0-9A-F]{24} /\* Products \*/,\n)",
                     f"\t\t\t\t{ids['group']} /* {NAME} */,\n", "the main group's Products entry")
    text = insert_before(text, "/* End PBXFileReference section */\n",
                         f"\t\t{ids['product']} /* {product} */ = {{isa = PBXFileReference; explicitFileType = "
                         f"wrapper.cfbundle; includeInIndex = 0; path = {product}; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
    text = insert_at(text, r"\t\t\t\t[0-9A-F]{24} /\* Geneva\.app \*/,\n(?:\t\t\t\t.*\n)*?(\t\t\t\);\n\t\t\tname = Products;\n)",
                     f"\t\t\t\t{ids['product']} /* {product} */,\n", "the Products group")
    for role, isa in (("sources", "PBXSourcesBuildPhase"), ("frameworks", "PBXFrameworksBuildPhase"),
                      ("resources", "PBXResourcesBuildPhase")):
        text = section(text, isa, f"\t\t{ids[role]} /* {role.capitalize()} */ = {{\n\t\t\tisa = {isa};\n"
                                  f"\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n"
                                  f"\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
    text = section(text, "PBXContainerItemProxy",
                   f"\t\t{ids['proxy']} /* PBXContainerItemProxy */ = {{\n\t\t\tisa = PBXContainerItemProxy;\n"
                   f"\t\t\tcontainerPortal = 6E0000000000000000000009 /* Project object */;\n\t\t\tproxyType = 1;\n"
                   f"\t\t\tremoteGlobalIDString = {host};\n\t\t\tremoteInfo = {HOST};\n\t\t}};\n")
    text = section(text, "PBXTargetDependency",
                   f"\t\t{ids['dependency']} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n"
                   f"\t\t\ttarget = {host} /* {HOST} */;\n\t\t\ttargetProxy = {ids['proxy']} /* PBXContainerItemProxy */;\n\t\t}};\n")
    text = insert_before(text, "/* End PBXNativeTarget section */\n",
                         f"\t\t{ids['target']} /* {NAME} */ = {{\n\t\t\tisa = PBXNativeTarget;\n"
                         f"\t\t\tbuildConfigurationList = {ids['configs']} /* Build configuration list for PBXNativeTarget \"{NAME}\" */;\n"
                         f"\t\t\tbuildPhases = (\n\t\t\t\t{ids['sources']} /* Sources */,\n\t\t\t\t{ids['frameworks']} /* Frameworks */,\n"
                         f"\t\t\t\t{ids['resources']} /* Resources */,\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n"
                         f"\t\t\tdependencies = (\n\t\t\t\t{ids['dependency']} /* PBXTargetDependency */,\n\t\t\t);\n"
                         f"\t\t\tfileSystemSynchronizedGroups = (\n\t\t\t\t{ids['group']} /* {NAME} */,\n\t\t\t);\n"
                         f"\t\t\tname = {NAME};\n\t\t\tpackageProductDependencies = (\n\t\t\t);\n"
                         f"\t\t\tproductName = {NAME};\n\t\t\tproductReference = {ids['product']} /* {product} */;\n"
                         f"\t\t\tproductType = \"com.apple.product-type.bundle.ui-testing\";\n\t\t}};\n")
    text = insert_at(text, r"\t\t\t\tTargetAttributes = \{\n(?:\t\t\t\t\t.*\n)*?(\t\t\t\t\};\n)",
                     f"\t\t\t\t\t{ids['target']} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 27.2;\n"
                     f"\t\t\t\t\t\tTestTargetID = {host};\n\t\t\t\t\t}};\n", "TargetAttributes")
    text = insert_at(text, r"\t\t\ttargets = \(\n(?:\t\t\t\t.*\n)*?(\t\t\t\);\n)",
                     f"\t\t\t\t{ids['target']} /* {NAME} */,\n", "the targets list")
    text = insert_before(text, "/* End XCBuildConfiguration section */\n",
                         config_block(ids["debug"], "Debug") + config_block(ids["release"], "Release"))
    text = insert_before(text, "/* End XCConfigurationList section */\n",
                         f"\t\t{ids['configs']} /* Build configuration list for PBXNativeTarget \"{NAME}\" */ = {{\n"
                         f"\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{ids['debug']} /* Debug */,\n"
                         f"\t\t\t\t{ids['release']} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n"
                         f"\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n")
    return text


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--project", default=os.path.join(ROOT, "Geneva.xcodeproj"))
    ap.add_argument("--check", action="store_true", help="only say whether the target is in the project")
    args = ap.parse_args()
    path = os.path.join(args.project, "project.pbxproj")
    try:
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        if args.check:
            there = target_id(text, NAME) is not None
            print(f"{NAME}: {'in' if there else 'not in'} {path}")
            return 0 if there else 1
        text = add(text)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
        lint = subprocess.run(["plutil", "-lint", path], capture_output=True, text=True)
        check(lint.returncode == 0, f"plutil -lint failed after the edit: {lint.stdout}{lint.stderr}")
        print(f"{NAME}: added to {path}")
        return 0
    except EditionError as err:
        print(f"ui_test_target: {err}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
