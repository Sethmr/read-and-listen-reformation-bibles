#!/usr/bin/env python3
"""Give an edition's app target what the Geneva target has since 1.2 (docs/SIBLINGS.md, step 8b).

    python3 -I tools/edition_extensions.py <id>                         # edits Geneva.xcodeproj/project.pbxproj
    python3 -I tools/edition_extensions.py <id> --project <dir.xcodeproj>
    python3 -I tools/edition_extensions.py <id> --check                 # says whether it has been done

Run after tools/edition_target.py. Reads Editions/<id>/edition.json ("ios": target, bundleId,
displayName; "language"). Adds to the project:

  - a widget extension target <Target>Widgets (<bundleId>.widgets): the shared code in the
    synchronized folder GenevaWidgets/ plus the edition's own folder Editions/<id>/Widgets/ (its
    string catalog and its gallery sample, written by tools/edition_strings.py), docs/WIDGETS.md;
  - a narration downloader target <Target>NarrationDownloader (<bundleId>.NarrationDownloader):
    the shared NarrationDownloader/ folder, docs/NARRATION_DOWNLOAD.md;
  - on the app target: both embedded and depended on; iOS 26.0; APP_SHORTCUTS (Siri); the
    Background Assets keys of Config/Info.plist (NARRATION_PACKS=1); Release leaves *.m4a out;
    its own entitlements file Config/<Target>.entitlements (CarPlay audio, the App Group
    group.<bundleId>, iCloud key-value storage), which this script writes with the two
    extensions' entitlement files if they are missing.

The extensions take the app's MARKETING_VERSION and CURRENT_PROJECT_VERSION as they are when the
script runs: bump all three together afterwards (the store refuses an extension whose version
differs from its app's).

It refuses to run twice for one edition, and writes nothing if any place it expects in the project
file is missing. Afterwards: plutil -lint (done here), and xcodebuild -list must show both new
targets.
"""
import argparse
import hashlib
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from edition_common import ROOT, EditionError, check, load  # noqa: E402

WIDGETS_GROUP = "B1D6E7000000000000000002"      # the synchronized folder GenevaWidgets/
DOWNLOADER_GROUP = "BA0000000000000000000003"   # the synchronized folder NarrationDownloader/
PROJECT_OBJECT = "6E0000000000000000000009"
TEAM = "S5GJX4VXB5"

ENTITLEMENTS_HEAD = ('<?xml version="1.0" encoding="UTF-8"?>\n'
                     '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
                     '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n')
ENTITLEMENTS_TAIL = "</dict>\n</plist>\n"


def oid(ident, role):
    """A stable 24-digit object id for one object this script adds for one edition."""
    return hashlib.sha1(f"edition-extensions:{ident}:{role}".encode()).hexdigest()[:24].upper()


def quoted(value):
    return value if re.fullmatch(r"[A-Za-z0-9_./]+", value) else '"' + value.replace('"', '\\"') + '"'


def entitlements(bundle, app):
    group = f"group.{bundle}"
    body = ""
    if app:
        body += "\t<key>com.apple.developer.carplay-audio</key>\n\t<true/>\n"
    body += f"\t<key>com.apple.security.application-groups</key>\n\t<array>\n\t\t<string>{group}</string>\n\t</array>\n"
    if app:
        body += ("\t<key>com.apple.developer.ubiquity-kvstore-identifier</key>\n"
                 "\t<string>$(TeamIdentifierPrefix)$(CFBundleIdentifier)</string>\n")
    return ENTITLEMENTS_HEAD + body + ENTITLEMENTS_TAIL


def target_block(text, target):
    m = re.search(r"\t\t([0-9A-F]{24}) /\* " + re.escape(target) + r" \*/ = \{\n\t\t\tisa = PBXNativeTarget;\n"
                  r"((?:\t\t\t.*\n)*?)\t\t\};\n", text)
    check(m, f"the project has no target {target}: run tools/edition_target.py first")
    return m


def add(text, ident, cfg):
    ios = cfg.get("ios") or {}
    target, bundle, shown = ios.get("target"), ios.get("bundleId"), ios.get("displayName")
    language = cfg.get("language")
    check(target and bundle and shown and language,
          'edition.json needs "language" and "ios": {"target", "bundleId", "displayName"}')
    widgets, downloader = f"{target}Widgets", f"{target}NarrationDownloader"
    check(f"/* {widgets} */ = {{\n\t\t\tisa = PBXNativeTarget;" not in text, f"the project already has a target {widgets}")
    for group, what in ((WIDGETS_GROUP, "GenevaWidgets"), (DOWNLOADER_GROUP, "NarrationDownloader")):
        check(f"\t\t{group} /* {what} */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;" in text,
              f"cannot find the synchronized folder {what} ({group})")
    folder = f"Editions/{ident}/Widgets"
    check(os.path.isdir(os.path.join(ROOT, folder)), f"{folder} is not there: run tools/edition_strings.py {ident} first")

    roles = ("wfile", "wbuild", "wcore", "wdep", "wgroup", "wsources", "wframeworks", "wresources", "wtarget",
             "wproxy", "wtargetdep", "wconfigs", "wdebug", "wrelease",
             "dfile", "dbuild", "dsources", "dframeworks", "dresources", "dtarget", "dproxy", "dtargetdep",
             "dconfigs", "ddebug", "drelease", "wembed", "dembed")
    ids = {r: oid(ident, r) for r in roles}
    for value in ids.values():
        check(value not in text, f"object id {value} is already in the project")

    app = target_block(text, target)
    app_id, app_body = app.group(1), app.group(2)
    configs = re.search(r"buildConfigurationList = ([0-9A-F]{24}) ", app_body).group(1)
    listing = re.search(r"\t\t" + configs + r" /\* [^*]* \*/ = \{\n\t\t\tisa = XCConfigurationList;\n"
                        r"\t\t\tbuildConfigurations = \(\n\t\t\t\t([0-9A-F]{24}) /\* Debug \*/,\n"
                        r"\t\t\t\t([0-9A-F]{24}) /\* Release \*/,\n", text)
    check(listing, f"cannot find the Debug and Release configurations of {target}")
    debug_id, release_id = listing.group(1), listing.group(2)

    def config_block(cid):
        m = re.search(r"\t\t" + cid + r" /\* (Debug|Release) \*/ = \{\n\t\t\tisa = XCBuildConfiguration;\n"
                      r"\t\t\tbuildSettings = \{\n((?:\t\t\t\t.*\n)*?)\t\t\t\};\n", text)
        check(m, f"cannot find configuration {cid}")
        return m

    def setting(body, key):
        m = re.search(r"\t\t\t\t" + key + r" = ([^;]+);\n", body)
        check(m, f"{target} has no {key}")
        return m.group(1)

    version = setting(config_block(release_id).group(2), "MARKETING_VERSION")
    build = setting(config_block(release_id).group(2), "CURRENT_PROJECT_VERSION")

    def after(marker, block, first=False):
        nonlocal text
        count = text.count(marker)
        check(count == 1 or (first and count >= 1), f"expected one {marker!r} in the project, found {count}")
        i = text.index(marker) + len(marker)
        text = text[:i] + block + text[i:]

    def within(pattern, block, what):
        nonlocal text
        found = re.search(pattern, text)
        check(found, f"cannot find {what} in the project")
        text = text[:found.start(found.lastindex)] + block + text[found.start(found.lastindex):]

    after("/* Begin PBXBuildFile section */\n",
          f"\t\t{ids['wbuild']} /* {widgets}.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; "
          f"fileRef = {ids['wfile']} /* {widgets}.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n"
          f"\t\t{ids['wcore']} /* GenevaCore in Frameworks */ = {{isa = PBXBuildFile; "
          f"productRef = {ids['wdep']} /* GenevaCore */; }};\n"
          f"\t\t{ids['dbuild']} /* {downloader}.appex in Embed ExtensionKit Extensions */ = {{isa = PBXBuildFile; "
          f"fileRef = {ids['dfile']} /* {downloader}.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n")

    def proxy(role, tgt, name):
        return (f"\t\t{ids[role]} /* PBXContainerItemProxy */ = {{\n\t\t\tisa = PBXContainerItemProxy;\n"
                f"\t\t\tcontainerPortal = {PROJECT_OBJECT} /* Project object */;\n\t\t\tproxyType = 1;\n"
                f"\t\t\tremoteGlobalIDString = {ids[tgt]};\n\t\t\tremoteInfo = {name};\n\t\t}};\n")
    after("/* Begin PBXContainerItemProxy section */\n",
          proxy("wproxy", "wtarget", widgets) + proxy("dproxy", "dtarget", downloader))

    after("/* Begin PBXCopyFilesBuildPhase section */\n",
          f"\t\t{ids['wembed']} /* Embed Foundation Extensions */ = {{\n\t\t\tisa = PBXCopyFilesBuildPhase;\n"
          f"\t\t\tbuildActionMask = 2147483647;\n\t\t\tdstPath = \"\";\n\t\t\tdstSubfolderSpec = 13;\n"
          f"\t\t\tfiles = (\n\t\t\t\t{ids['wbuild']} /* {widgets}.appex in Embed Foundation Extensions */,\n\t\t\t);\n"
          f"\t\t\tname = \"Embed Foundation Extensions\";\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n"
          f"\t\t{ids['dembed']} /* Embed ExtensionKit Extensions */ = {{\n\t\t\tisa = PBXCopyFilesBuildPhase;\n"
          f"\t\t\tbuildActionMask = 2147483647;\n\t\t\tdstPath = \"$(EXTENSIONS_FOLDER_PATH)\";\n\t\t\tdstSubfolderSpec = 16;\n"
          f"\t\t\tfiles = (\n\t\t\t\t{ids['dbuild']} /* {downloader}.appex in Embed ExtensionKit Extensions */,\n\t\t\t);\n"
          f"\t\t\tname = \"Embed ExtensionKit Extensions\";\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")

    after("/* Begin PBXFileReference section */\n",
          f"\t\t{ids['wfile']} /* {widgets}.appex */ = {{isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; "
          f"includeInIndex = 0; path = {widgets}.appex; sourceTree = BUILT_PRODUCTS_DIR; }};\n"
          f"\t\t{ids['dfile']} /* {downloader}.appex */ = {{isa = PBXFileReference; "
          f"explicitFileType = \"wrapper.extensionkit-extension\"; includeInIndex = 0; path = {downloader}.appex; "
          f"sourceTree = BUILT_PRODUCTS_DIR; }};\n")

    after("/* Begin PBXFileSystemSynchronizedRootGroup section */\n",
          f"\t\t{ids['wgroup']} /* {folder} */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n"
          f"\t\t\tname = \"{target} widgets\";\n\t\t\tpath = {folder};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")

    def phase(role, isa, name, files=""):
        return (f"\t\t{ids[role]} /* {name} */ = {{\n\t\t\tisa = {isa};\n\t\t\tbuildActionMask = 2147483647;\n"
                f"\t\t\tfiles = (\n{files}\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
    after("/* Begin PBXFrameworksBuildPhase section */\n",
          phase("wframeworks", "PBXFrameworksBuildPhase", "Frameworks",
                f"\t\t\t\t{ids['wcore']} /* GenevaCore in Frameworks */,\n")
          + phase("dframeworks", "PBXFrameworksBuildPhase", "Frameworks"))
    after("/* Begin PBXResourcesBuildPhase section */\n",
          phase("wresources", "PBXResourcesBuildPhase", "Resources") + phase("dresources", "PBXResourcesBuildPhase", "Resources"))
    after("/* Begin PBXSourcesBuildPhase section */\n",
          phase("wsources", "PBXSourcesBuildPhase", "Sources") + phase("dsources", "PBXSourcesBuildPhase", "Sources"))

    # The main group and the Products group.
    within(r"\t\t\t\t" + WIDGETS_GROUP + r" /\* GenevaWidgets \*/,\n(?:\t\t\t\t.*\n)*?(\t\t\t\t[0-9A-F]{24} /\* Products \*/,\n)",
           f"\t\t\t\t{ids['wgroup']} /* {folder} */,\n", "the main group's Products entry")
    within(r"\t\t\t\t[0-9A-F]{24} /\* Geneva\.app \*/,\n(?:\t\t\t\t.*\n)*?(\t\t\t\);\n\t\t\tname = Products;\n)",
           f"\t\t\t\t{ids['wfile']} /* {widgets}.appex */,\n\t\t\t\t{ids['dfile']} /* {downloader}.appex */,\n",
           "the Products group")

    def native(role, name, groups, product, kind, frameworks_dep):
        groups_text = "".join(f"\t\t\t\t{g} /* {n} */,\n" for g, n in groups)
        deps = f"\t\t\t\t{ids[frameworks_dep]} /* GenevaCore */,\n" if frameworks_dep else ""
        p = role[0]
        return (f"\t\t{ids[role]} /* {name} */ = {{\n\t\t\tisa = PBXNativeTarget;\n"
                f"\t\t\tbuildConfigurationList = {ids[p + 'configs']} /* Build configuration list for PBXNativeTarget \"{name}\" */;\n"
                f"\t\t\tbuildPhases = (\n\t\t\t\t{ids[p + 'sources']} /* Sources */,\n\t\t\t\t{ids[p + 'frameworks']} /* Frameworks */,\n"
                f"\t\t\t\t{ids[p + 'resources']} /* Resources */,\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n"
                f"\t\t\tdependencies = (\n\t\t\t);\n\t\t\tfileSystemSynchronizedGroups = (\n{groups_text}\t\t\t);\n"
                f"\t\t\tname = {name};\n\t\t\tpackageProductDependencies = (\n{deps}\t\t\t);\n"
                f"\t\t\tproductName = {name};\n\t\t\tproductReference = {ids[product]} /* {name}.appex */;\n"
                f"\t\t\tproductType = \"{kind}\";\n\t\t}};\n")
    after("/* Begin PBXNativeTarget section */\n",
          native("wtarget", widgets, [(WIDGETS_GROUP, "GenevaWidgets"), (ids["wgroup"], folder)], "wfile",
                 "com.apple.product-type.app-extension", "wdep")
          + native("dtarget", downloader, [(DOWNLOADER_GROUP, "NarrationDownloader")], "dfile",
                   "com.apple.product-type.extensionkit-extension", None))

    # The app target: embed both, depend on both.
    app = target_block(text, target)
    body = app.group(2)
    phases_end = re.search(r"\t\t\tbuildPhases = \(\n(?:\t\t\t\t.*\n)*?(\t\t\t\);\n)", body)
    deps = re.search(r"(\t\t\tdependencies = \(\n)", body)
    check(phases_end and deps, f"cannot find the build phases and dependencies of {target}")
    body = (body[:phases_end.start(1)]
            + f"\t\t\t\t{ids['wembed']} /* Embed Foundation Extensions */,\n"
            + f"\t\t\t\t{ids['dembed']} /* Embed ExtensionKit Extensions */,\n" + body[phases_end.start(1):])
    deps = re.search(r"(\t\t\tdependencies = \(\n)", body)
    body = (body[:deps.end()] + f"\t\t\t\t{ids['dtargetdep']} /* PBXTargetDependency */,\n"
            + f"\t\t\t\t{ids['wtargetdep']} /* PBXTargetDependency */,\n" + body[deps.end():])
    text = text[:app.start(2)] + body + text[app.end(2):]

    within(r"\t\t\t\tTargetAttributes = \{\n(?:\t\t\t\t\t.*\n)*?(\t\t\t\t\};\n)",
           f"\t\t\t\t\t{ids['wtarget']} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 27.2;\n\t\t\t\t\t}};\n"
           f"\t\t\t\t\t{ids['dtarget']} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 27.2;\n\t\t\t\t\t}};\n", "TargetAttributes")
    within(r"\t\t\ttargets = \(\n(?:\t\t\t\t.*\n)*?(\t\t\t\);\n)",
           f"\t\t\t\t{ids['dtarget']} /* {downloader} */,\n\t\t\t\t{ids['wtarget']} /* {widgets} */,\n", "the targets list")

    after("/* Begin PBXTargetDependency section */\n",
          f"\t\t{ids['wtargetdep']} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n"
          f"\t\t\ttarget = {ids['wtarget']} /* {widgets} */;\n\t\t\ttargetProxy = {ids['wproxy']} /* PBXContainerItemProxy */;\n\t\t}};\n"
          f"\t\t{ids['dtargetdep']} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n"
          f"\t\t\ttarget = {ids['dtarget']} /* {downloader} */;\n\t\t\ttargetProxy = {ids['dproxy']} /* PBXContainerItemProxy */;\n\t\t}};\n",
          first=True)

    def ext_config(role, name, kind):
        widget = kind == "widgets"
        lines = [
            f"CODE_SIGN_ENTITLEMENTS = Config/{target}{'Widgets' if widget else 'NarrationDownloader'}.entitlements",
            "CODE_SIGN_STYLE = Automatic",
            f"CURRENT_PROJECT_VERSION = {build}",
            f"DEVELOPMENT_LANGUAGE = {language}",
            f"DEVELOPMENT_TEAM = {TEAM}",
            "GENERATE_INFOPLIST_FILE = YES",
            f"INFOPLIST_FILE = \"Config/{'GenevaWidgets' if widget else 'NarrationDownloader'}-Info.plist\"",
            f"INFOPLIST_KEY_CFBundleDisplayName = {quoted(shown) if widget else 'NarrationDownloader'}",
        ]
        if not widget:
            lines.append('INFOPLIST_KEY_NSHumanReadableCopyright = ""')
        lines += [
            "IPHONEOS_DEPLOYMENT_TARGET = 26.0",
            "LD_RUNPATH_SEARCH_PATHS = (\n\t\t\t\t\t\"$(inherited)\",\n\t\t\t\t\t\"@executable_path/Frameworks\",\n"
            "\t\t\t\t\t\"@executable_path/../../Frameworks\",\n\t\t\t\t)",
            f"MARKETING_VERSION = {version}",
            f"PRODUCT_BUNDLE_IDENTIFIER = {bundle}.{'widgets' if widget else 'NarrationDownloader'}",
            "PRODUCT_NAME = \"$(TARGET_NAME)\"",
            "SKIP_INSTALL = YES",
            "SWIFT_APPROACHABLE_CONCURRENCY = YES",
            "SWIFT_EMIT_LOC_STRINGS = YES",
            "SWIFT_VERSION = 6.0",
            "TARGETED_DEVICE_FAMILY = \"1,2\"",
        ]
        settings = "".join(f"\t\t\t\t{line};\n" for line in lines)
        return (f"\t\t{ids[role]} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n"
                f"{settings}\t\t\t}};\n\t\t\tname = {name};\n\t\t}};\n")
    after("/* Begin XCBuildConfiguration section */\n",
          ext_config("wdebug", "Debug", "widgets") + ext_config("wrelease", "Release", "widgets")
          + ext_config("ddebug", "Debug", "downloader") + ext_config("drelease", "Release", "downloader"))

    def config_list(prefix, name):
        return (f"\t\t{ids[prefix + 'configs']} /* Build configuration list for PBXNativeTarget \"{name}\" */ = {{\n"
                f"\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{ids[prefix + 'debug']} /* Debug */,\n"
                f"\t\t\t\t{ids[prefix + 'release']} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n"
                f"\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n")
    after("/* Begin XCConfigurationList section */\n", config_list("w", widgets) + config_list("d", downloader))
    after("/* Begin XCSwiftPackageProductDependency section */\n",
          f"\t\t{ids['wdep']} /* GenevaCore */ = {{\n\t\t\tisa = XCSwiftPackageProductDependency;\n"
          f"\t\t\tproductName = GenevaCore;\n\t\t}};\n")

    # The app's own settings, in both configurations.
    for cid in (debug_id, release_id):
        block = config_block(cid)
        name, body = block.group(1), block.group(2)
        body = body.replace("\t\t\t\tCODE_SIGN_ENTITLEMENTS = Config/Geneva.entitlements;\n",
                            f"\t\t\t\tCODE_SIGN_ENTITLEMENTS = Config/{target}.entitlements;\n")
        check(f"Config/{target}.entitlements;" in body, f"{target} {name}: CODE_SIGN_ENTITLEMENTS is not Config/Geneva.entitlements")
        check("IPHONEOS_DEPLOYMENT_TARGET" not in body and "INFOPLIST_PREPROCESSOR_DEFINITIONS" not in body
              and "SWIFT_ACTIVE_COMPILATION_CONDITIONS" not in body,
              f"{target} {name} already sets the deployment target, the Info.plist definitions or the Swift conditions")
        additions = {
            "INFOPLIST_PREPROCESSOR_DEFINITIONS": '"NARRATION_PACKS=1"',
            "IPHONEOS_DEPLOYMENT_TARGET": "26.0",
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS": '"APP_SHORTCUTS $(inherited)"',
        }
        lines = body.splitlines(keepends=True)
        for key, value in additions.items():
            # In alphabetical place, as Xcode writes them.
            at = next((i for i, line in enumerate(lines)
                       if re.match(r"\t\t\t\t([A-Z_]+) = ", line) and re.match(r"\t\t\t\t([A-Z_]+) = ", line).group(1) > key),
                      len(lines))
            lines.insert(at, f"\t\t\t\t{key} = {value};\n")
        body = "".join(lines)
        if name == "Release":
            excluded = re.search(r"(\t\t\t\tEXCLUDED_SOURCE_FILE_NAMES = \(\n(?:\t\t\t\t\t.*\n)*?)(\t\t\t\t\);\n)", body)
            check(excluded, f"{target} Release has no EXCLUDED_SOURCE_FILE_NAMES list")
            body = body[:excluded.end(1)] + "\t\t\t\t\t\"*.m4a\",\n" + body[excluded.end(1):]
        text = text[:block.start(2)] + body + text[block.end(2):]
    return text, target, bundle


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("edition")
    ap.add_argument("--project", default=os.path.join(ROOT, "Geneva.xcodeproj"))
    ap.add_argument("--check", action="store_true", help="only say whether the extensions are in the project")
    args = ap.parse_args()
    try:
        cfg = load(args.edition)
        path = os.path.join(args.project, "project.pbxproj")
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        target = (cfg.get("ios") or {}).get("target")
        if args.check:
            there = f"/* {target}Widgets */ = {{\n\t\t\tisa = PBXNativeTarget;" in text
            print(f"{target}: extensions {'in' if there else 'not in'} {path}")
            return 0 if there else 1
        text, target, bundle = add(text, args.edition, cfg)
        written = []
        for name, is_app in ((target, True), (f"{target}Widgets", False), (f"{target}NarrationDownloader", False)):
            dest = os.path.join(ROOT, "Config", f"{name}.entitlements")
            if not os.path.exists(dest):
                with open(dest, "w", encoding="utf-8") as fh:
                    fh.write(entitlements(bundle, is_app))
                written.append(os.path.relpath(dest, ROOT))
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
        lint = subprocess.run(["plutil", "-lint", path], capture_output=True, text=True)
        check(lint.returncode == 0, f"plutil -lint failed after the edit: {lint.stdout}{lint.stderr}")
        print(f"{target}: widgets and narration downloader added to {path}"
              + (f"; wrote {', '.join(written)}" if written else ""))
        return 0
    except EditionError as err:
        print(f"edition_extensions: {err}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
