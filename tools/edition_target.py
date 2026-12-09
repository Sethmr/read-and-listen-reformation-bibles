#!/usr/bin/env python3
"""Add an edition's app target to the Xcode project (docs/SIBLINGS.md, step 8).

    python3 -I tools/edition_target.py <id>                      # edits Geneva.xcodeproj/project.pbxproj
    python3 -I tools/edition_target.py <id> --project <dir.xcodeproj>   # another copy of the project
    python3 -I tools/edition_target.py <id> --check              # says whether the target is there

Reads Editions/<id>/edition.json: "ios" (target, bundleId, displayName) and "language".

What the target is: the same code as the Geneva target (the synchronized folder Geneva/), without
Geneva/Resources and Geneva/AppIcon.icon, plus the synchronized folder Editions/<id>/Bundle. Its
own bundle id, name, version 1.0 (1) and development language. The Geneva target is not changed.

How the English files are left out, found by building (2026-12-08, Xcode 27.2):
  - a folder named in a synchronized group's membership exceptions is NOT left out (every file in
    Geneva/Resources was still copied and clashed with the edition's own);
  - EXCLUDED_SOURCE_FILE_NAMES with path patterns is honoured, and its * does not cross a slash,
    so Resources/* and Resources/*/* are both listed. A third level of folders under
    Geneva/Resources would need a third pattern;
  - AppIcon.icon (a package, one item to Xcode) is left out by both means.

The script refuses to run twice for one edition, and writes nothing if any place it expects in the
project file is missing. Afterwards: plutil -lint, and xcodebuild -list must show the target and a
scheme for it.
"""
import argparse
import hashlib
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from edition_common import ROOT, EditionError, check, load  # noqa: E402

GENEVA_GROUP = re.compile(
    r"(\t\t[0-9A-F]{24} /\* Geneva \*/ = \{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n)"
    r"(\t\t\texceptions = \(\n(?:\t\t\t\t.*\n)*?\t\t\t\);\n)?"
    r"(\t\t\tpath = Geneva;\n)")


def oid(ident, role):
    """A stable 24-digit object id for one object of one edition's target."""
    return hashlib.sha1(f"edition-target:{ident}:{role}".encode()).hexdigest()[:24].upper()


def quoted(value):
    return value if re.fullmatch(r"[A-Za-z0-9_./]+", value) else '"' + value.replace('"', '\\"') + '"'


def add(text, ident, cfg):
    ios = cfg.get("ios") or {}
    target, bundle, shown = ios.get("target"), ios.get("bundleId"), ios.get("displayName")
    language = cfg.get("language")
    check(target and bundle and shown and language,
          'edition.json needs "language" and "ios": {"target", "bundleId", "displayName"}')
    check(re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", target), f"ios.target {target!r}: letters and digits only")
    check(f"/* {target} */ = {{\n\t\t\tisa = PBXNativeTarget;" not in text, f"the project already has a target {target}")
    folder = f"Editions/{ident}/Bundle"
    check(os.path.isdir(os.path.join(ROOT, folder)), f"{folder} is not there: build the text first")

    ids = {r: oid(ident, r) for r in ("app", "group", "exceptions", "sources", "frameworks", "target", "resources",
                                      "buildfile", "dependency", "configs", "debug", "release")}
    for value in ids.values():
        check(value not in text, f"object id {value} is already in the project")
    geneva = GENEVA_GROUP.search(text)
    check(geneva, "cannot find the synchronized group for the Geneva folder")
    geneva_id = geneva.group(1).split()[0]

    def before(marker, block):
        nonlocal text
        check(text.count(marker) == 1, f"expected one {marker!r} in the project, found {text.count(marker)}")
        text = text.replace(marker, block + marker)

    def within(pattern, block, what):
        """Insert block just before the closing line matched by the pattern's last group."""
        nonlocal text
        found = re.search(pattern, text)
        check(found, f"cannot find {what} in the project")
        text = text[:found.start(found.lastindex)] + block + text[found.start(found.lastindex):]

    before("/* End PBXBuildFile section */\n",
           f"\t\t{ids['buildfile']} /* GenevaCore in Frameworks */ = {{isa = PBXBuildFile; "
           f"productRef = {ids['dependency']} /* GenevaCore */; }};\n")
    before("/* End PBXFileReference section */\n",
           f"\t\t{ids['app']} /* {target}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; "
           f"includeInIndex = 0; path = {target}.app; sourceTree = BUILT_PRODUCTS_DIR; }};\n")

    exception_set = (f"\t\t{ids['exceptions']} /* Exceptions for \"Geneva\" folder in \"{target}\" target */ = {{\n"
                     f"\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;\n"
                     f"\t\t\tmembershipExceptions = (\n\t\t\t\tAppIcon.icon,\n\t\t\t);\n"
                     f"\t\t\ttarget = {ids['target']} /* {target} */;\n\t\t}};\n")
    end_sets = "/* End PBXFileSystemSynchronizedBuildFileExceptionSet section */\n"
    if end_sets in text:
        before(end_sets, exception_set)
    else:
        marker = "/* End PBXFileReference section */\n"
        text = text.replace(marker, marker + "\n/* Begin PBXFileSystemSynchronizedBuildFileExceptionSet section */\n"
                            + exception_set + end_sets)

    entry = f"\t\t\t\t{ids['exceptions']} /* Exceptions for \"Geneva\" folder in \"{target}\" target */,\n"
    geneva = GENEVA_GROUP.search(text)
    listed = geneva.group(2)
    listed = listed[:-len("\t\t\t);\n")] + entry + "\t\t\t);\n" if listed else "\t\t\texceptions = (\n" + entry + "\t\t\t);\n"
    text = text[:geneva.start()] + geneva.group(1) + listed + geneva.group(3) + text[geneva.end():]

    before("/* End PBXFileSystemSynchronizedRootGroup section */\n",
           f"\t\t{ids['group']} /* {folder} */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n"
           f"\t\t\tname = \"{target} edition\";\n\t\t\tpath = {folder};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
    before("/* End PBXFrameworksBuildPhase section */\n",
           f"\t\t{ids['frameworks']} /* Frameworks */ = {{\n\t\t\tisa = PBXFrameworksBuildPhase;\n"
           f"\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n"
           f"\t\t\t\t{ids['buildfile']} /* GenevaCore in Frameworks */,\n\t\t\t);\n"
           f"\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
    within(r"\t\t\t\t" + geneva_id + r" /\* Geneva \*/,\n(?:\t\t\t\t.*\n)*?(\t\t\t\t[0-9A-F]{24} /\* Products \*/,\n)",
           f"\t\t\t\t{ids['group']} /* {folder} */,\n", "the main group's Products entry")
    within(r"\t\t\t\t[0-9A-F]{24} /\* Geneva\.app \*/,\n(?:\t\t\t\t.*\n)*?(\t\t\t\);\n\t\t\tname = Products;\n)",
           f"\t\t\t\t{ids['app']} /* {target}.app */,\n", "the Products group")
    before("/* End PBXNativeTarget section */\n",
           f"\t\t{ids['target']} /* {target} */ = {{\n\t\t\tisa = PBXNativeTarget;\n"
           f"\t\t\tbuildConfigurationList = {ids['configs']} /* Build configuration list for PBXNativeTarget \"{target}\" */;\n"
           f"\t\t\tbuildPhases = (\n\t\t\t\t{ids['sources']} /* Sources */,\n\t\t\t\t{ids['frameworks']} /* Frameworks */,\n"
           f"\t\t\t\t{ids['resources']} /* Resources */,\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n"
           f"\t\t\tdependencies = (\n\t\t\t);\n\t\t\tfileSystemSynchronizedGroups = (\n"
           f"\t\t\t\t{geneva_id} /* Geneva */,\n\t\t\t\t{ids['group']} /* {folder} */,\n\t\t\t);\n"
           f"\t\t\tname = {target};\n\t\t\tpackageProductDependencies = (\n\t\t\t\t{ids['dependency']} /* GenevaCore */,\n"
           f"\t\t\t);\n\t\t\tproductName = {target};\n\t\t\tproductReference = {ids['app']} /* {target}.app */;\n"
           f"\t\t\tproductType = \"com.apple.product-type.application\";\n\t\t}};\n")
    within(r"\t\t\t\tTargetAttributes = \{\n(?:\t\t\t\t\t.*\n)*?(\t\t\t\t\};\n)",
           f"\t\t\t\t\t{ids['target']} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 27.2;\n\t\t\t\t\t}};\n", "TargetAttributes")
    regions = re.search(r"\t\t\tknownRegions = \(\n((?:\t\t\t\t.*\n)*?)(\t\t\t\);\n)", text)
    check(regions, "cannot find knownRegions in the project")
    if f"\t\t\t\t{language},\n" not in regions.group(1):
        text = text[:regions.start(2)] + f"\t\t\t\t{language},\n" + text[regions.start(2):]
    within(r"\t\t\ttargets = \(\n(?:\t\t\t\t.*\n)*?(\t\t\t\);\n)", f"\t\t\t\t{ids['target']} /* {target} */,\n", "the targets list")
    for role in ("resources", "sources"):
        isa = "PBXResourcesBuildPhase" if role == "resources" else "PBXSourcesBuildPhase"
        before(f"/* End {isa} section */\n",
               f"\t\t{ids[role]} /* {role.capitalize()} */ = {{\n\t\t\tisa = {isa};\n\t\t\tbuildActionMask = 2147483647;\n"
               f"\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")

    def configuration(name):
        return (f"\t\t{ids[name.lower()]} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n"
                "\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;\n"
                "\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;\n"
                "\t\t\t\tCODE_SIGN_ENTITLEMENTS = Config/Geneva.entitlements;\n"
                "\t\t\t\tCODE_SIGN_STYLE = Automatic;\n"
                "\t\t\t\tCURRENT_PROJECT_VERSION = 1;\n"
                f"\t\t\t\tDEVELOPMENT_LANGUAGE = {language};\n"
                "\t\t\t\tDEVELOPMENT_TEAM = S5GJX4VXB5;\n"
                "\t\t\t\tENABLE_PREVIEWS = YES;\n"
                "\t\t\t\tEXCLUDED_SOURCE_FILE_NAMES = (\n"
                "\t\t\t\t\t\"$(SRCROOT)/Geneva/Resources/*\",\n"
                "\t\t\t\t\t\"$(SRCROOT)/Geneva/Resources/*/*\",\n"
                "\t\t\t\t\t\"$(SRCROOT)/Geneva/AppIcon.icon\",\n"
                "\t\t\t\t);\n"
                "\t\t\t\tGENERATE_INFOPLIST_FILE = YES;\n"
                "\t\t\t\tINFOPLIST_FILE = Config/Info.plist;\n"
                f"\t\t\t\tINFOPLIST_KEY_CFBundleDisplayName = {quoted(shown)};\n"
                "\t\t\t\tINFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO;\n"
                "\t\t\t\tINFOPLIST_KEY_LSApplicationCategoryType = \"public.app-category.books\";\n"
                "\t\t\t\tINFOPLIST_KEY_UILaunchScreen_Generation = YES;\n"
                "\t\t\t\tINFOPLIST_KEY_UISupportedInterfaceOrientations = \"UIInterfaceOrientationPortrait "
                "UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft "
                "UIInterfaceOrientationLandscapeRight\";\n"
                "\t\t\t\tINFOPLIST_KEY_UISupportedInterfaceOrientations_iPad = \"UIInterfaceOrientationPortrait "
                "UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft "
                "UIInterfaceOrientationLandscapeRight\";\n"
                "\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (\n\t\t\t\t\t\"$(inherited)\",\n"
                "\t\t\t\t\t\"@executable_path/Frameworks\",\n\t\t\t\t);\n"
                "\t\t\t\tMARKETING_VERSION = 1.0;\n"
                f"\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {bundle};\n"
                "\t\t\t\tPRODUCT_NAME = \"$(TARGET_NAME)\";\n"
                "\t\t\t\tSUPPORTS_XR_DESIGNED_FOR_IPHONE_IPAD = NO;\n"
                "\t\t\t\tSWIFT_APPROACHABLE_CONCURRENCY = YES;\n"
                "\t\t\t\tSWIFT_DEFAULT_ACTOR_ISOLATION = MainActor;\n"
                "\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;\n"
                "\t\t\t\tSWIFT_VERSION = 6.0;\n"
                "\t\t\t\tTARGETED_DEVICE_FAMILY = \"1,2\";\n"
                f"\t\t\t}};\n\t\t\tname = {name};\n\t\t}};\n")

    before("/* End XCBuildConfiguration section */\n", configuration("Debug") + configuration("Release"))
    before("/* End XCConfigurationList section */\n",
           f"\t\t{ids['configs']} /* Build configuration list for PBXNativeTarget \"{target}\" */ = {{\n"
           f"\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{ids['debug']} /* Debug */,\n"
           f"\t\t\t\t{ids['release']} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n"
           f"\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n")
    before("/* End XCSwiftPackageProductDependency section */\n",
           f"\t\t{ids['dependency']} /* GenevaCore */ = {{\n\t\t\tisa = XCSwiftPackageProductDependency;\n"
           f"\t\t\tproductName = GenevaCore;\n\t\t}};\n")
    return text, target


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("edition")
    ap.add_argument("--project", default=os.path.join(ROOT, "Geneva.xcodeproj"))
    ap.add_argument("--check", action="store_true", help="only say whether the target is in the project")
    args = ap.parse_args()
    try:
        cfg = load(args.edition)
        path = os.path.join(args.project, "project.pbxproj")
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        if args.check:
            name = (cfg.get("ios") or {}).get("target")
            there = f"/* {name} */ = {{\n\t\t\tisa = PBXNativeTarget;" in text
            print(f"{name}: {'in' if there else 'not in'} {path}")
            return 0 if there else 1
        text, target = add(text, args.edition, cfg)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
        lint = subprocess.run(["plutil", "-lint", path], capture_output=True, text=True)
        check(lint.returncode == 0, f"plutil -lint failed after the edit: {lint.stdout}{lint.stderr}")
        print(f"{target}: target added to {path}. Next: xcodebuild -project {os.path.basename(args.project)} -list")
        return 0
    except EditionError as err:
        print(f"edition_target: {err}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
