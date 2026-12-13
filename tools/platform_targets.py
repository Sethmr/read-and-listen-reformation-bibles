#!/usr/bin/env python3
"""Add an edition's Apple TV / Apple Vision Pro app, or its Apple Watch app, to the Xcode project
(docs/APPLE_PLATFORMS.md).

    python3 -I tools/platform_targets.py <edition> readalong     # tvOS + visionOS app and its downloader
    python3 -I tools/platform_targets.py <edition> watch         # watchOS app and its widgets, embedded in the iOS app
    python3 -I tools/platform_targets.py <edition> watch-widgets # once: a watch app added before the widgets gets them
    python3 -I tools/platform_targets.py <edition> topshelf      # the Apple TV Top Shelf, embedded in the read-along app
    python3 -I tools/platform_targets.py <edition> mac           # Mac Catalyst for the iOS app and its extensions
    python3 -I tools/platform_targets.py <edition> <kind> --check
    python3 -I tools/platform_targets.py <edition> <kind> --project <dir.xcodeproj>

<edition> is `geneva` (the English app) or a sibling id (Editions/<id>/edition.json, "ios").

The read-along target is one multiplatform target (tvOS and visionOS), so each edition has one app
record across iPhone, iPad, Mac, Apple TV and Apple Vision Pro and the same bundle id on all of
them. Its code is the synchronized folder ReadAlong/, plus a few files of the iPhone app (the
player, the narration packs, Now Playing, iCloud, colours and fonts) taken from the synchronized
folder Geneva/ by INCLUDED_SOURCE_FILE_NAMES after EXCLUDED_SOURCE_FILE_NAMES leaves the rest of
it out. A new file in Geneva/ therefore never joins the read-along app by accident. The Bible data
comes the same way from Geneva/Resources (English) or Editions/<id>/Bundle (a sibling); the study
notes never, and the narration only in Debug, when it is on the Mac. Release gets the narration
from Apple-hosted asset packs a book at a time (NarrationOnDemand), through the downloader
extension, a second target built from NarrationDownloader/.

The watch target (watchOS) is the folder Watch/, the edition's Bible text (no notes, no
narration), strings and icon; it is embedded in the edition's iOS app as Apple asks of a companion
watch app. Its widget extension is the folder WatchWidgets/, embedded in the watch app; the two
share the iPhone app's App Group (group.<app bundle id>), where the watch app writes the widgets' feed.

Object ids are derived from the edition and the role, so running for two editions never collides.
The script refuses to run twice for one edition and kind, and writes nothing if any place it
expects in the project file is missing. Afterwards: plutil -lint, and xcodebuild -list.
"""
import argparse
import hashlib
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from edition_common import ROOT, EditionError, check, load  # noqa: E402

TEAM = "S5GJX4VXB5"

# Files of the iPhone app the read-along app compiles too (the read-along page is shared the
# other way: the iPhone shows it on a TV it mirrors to, Geneva/ReadAlong/). Each is platform-neutral UIKit,
# AVFoundation, MediaPlayer or Foundation, and builds for tvOS and visionOS as it is.
SHARED_SWIFT = [
    "Geneva/Listen/AudioOutput.swift",
    "Geneva/Listen/NarrationPacks.swift",
    "Geneva/Listen/NowPlayingController.swift",
    "Geneva/Shared/Palette+UIKit.swift",
    "Geneva/Shared/Fonts+UIKit.swift",
    "Geneva/App/ICloudLibrary.swift",
    "Geneva/ReadAlong/ReadAlongPassage.swift",
    "Geneva/PrivacyInfo.xcprivacy",
]

DATA = ["bible-*.json", "timing-*.json", "reading-plans.json", "narration-sizes.json", "ATTRIBUTION.txt",
        "NowPlayingArtwork.png"]


def oid(ident, kind, role):
    return hashlib.sha1(f"platform-target:{ident}:{kind}:{role}".encode()).hexdigest()[:24].upper()


def quoted(value):
    return value if re.fullmatch(r"[A-Za-z0-9_./]+", value) else '"' + value.replace('"', '\\"') + '"'


def edition(ident):
    """What the targets need to know about an edition."""
    if ident == "geneva":
        return {"prefix": "Geneva", "bundle": "com.manugames.geneva", "shown": "Geneva", "language": None,
                "data": "Geneva/Resources", "ios": "Geneva", "version": "1.2", "build": "6"}
    cfg = load(ident)
    ios = cfg.get("ios") or {}
    check(ios.get("target") and ios.get("bundleId") and ios.get("displayName") and cfg.get("language"),
          'edition.json needs "language" and "ios": {"target", "bundleId", "displayName"}')
    return {"prefix": ios["target"], "bundle": ios["bundleId"], "shown": ios["displayName"],
            "language": cfg["language"], "data": f"Editions/{ident}/Bundle", "ios": ios["target"],
            "version": "1.0", "build": "1"}


class Project:
    def __init__(self, text):
        self.text = text

    def before(self, marker, block, first=False):
        count = self.text.count(marker)
        check(count == 1 or (first and count > 1), f"expected one {marker!r} in the project, found {count}")
        self.text = self.text.replace(marker, block + marker, 1)

    def section(self, isa, block):
        end = f"/* End {isa} section */\n"
        if end not in self.text:
            marker = "/* Begin PBXFileReference section */\n"
            self.text = self.text.replace(marker, f"/* Begin {isa} section */\n{end}\n" + marker)
        # The project has been edited by hand and may hold a section twice: the first will do.
        self.before(end, block, first=True)

    def within(self, pattern, block, what):
        found = re.search(pattern, self.text)
        check(found, f"cannot find {what} in the project")
        at = found.start(found.lastindex)
        self.text = self.text[:at] + block + self.text[at:]

    def group_id(self, path):
        found = re.search(r"\t\t([0-9A-F]{24}) /\* [^*]* \*/ = \{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n"
                          r"(?:\t\t\t.*\n)*?\t\t\tpath = " + re.escape(quoted(path)) + r";\n", self.text)
        return found.group(1) if found else None

    def target_id(self, name):
        found = re.search(r"\t\t([0-9A-F]{24}) /\* " + re.escape(name) + r" \*/ = \{\n\t\t\tisa = PBXNativeTarget;", self.text)
        return found.group(1) if found else None

    def add_group(self, gid, path):
        self.section("PBXFileSystemSynchronizedRootGroup",
                     f"\t\t{gid} /* {path} */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n"
                     f"\t\t\tpath = {quoted(path)};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
        self.within(r"\t\t\tchildren = \(\n(?:\t\t\t\t.*\n)*?(\t\t\t\t[0-9A-F]{24} /\* Products \*/,\n)",
                    f"\t\t\t\t{gid} /* {path} */,\n", "the main group's Products entry")

    def add_product(self, fid, name, filetype):
        self.before("/* End PBXFileReference section */\n",
                    f"\t\t{fid} /* {name} */ = {{isa = PBXFileReference; explicitFileType = {quoted(filetype)}; "
                    f"includeInIndex = 0; path = {quoted(name)}; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
        self.within(r"\t\t\t\t[0-9A-F]{24} /\* Geneva\.app \*/,\n(?:\t\t\t\t.*\n)*?(\t\t\t\);\n\t\t\tname = Products;\n)",
                    f"\t\t\t\t{fid} /* {name} */,\n", "the Products group")

    def add_phases(self, ids, prefix, frameworks):
        for role, isa in (("sources", "PBXSourcesBuildPhase"), ("frameworks", "PBXFrameworksBuildPhase"),
                          ("resources", "PBXResourcesBuildPhase")):
            files = "".join(f"\t\t\t\t{f},\n" for f in frameworks) if role == "frameworks" else ""
            self.section(isa, f"\t\t{ids[prefix + role]} /* {role.capitalize()} */ = {{\n\t\t\tisa = {isa};\n"
                              f"\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n{files}\t\t\t);\n"
                              f"\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")

    def add_target(self, tid, name, configs, phases, dependencies, groups, packages, product, product_name, ptype):
        listed = lambda items: "".join(f"\t\t\t\t{i},\n" for i in items)
        self.before("/* End PBXNativeTarget section */\n",
                    f"\t\t{tid} /* {name} */ = {{\n\t\t\tisa = PBXNativeTarget;\n"
                    f"\t\t\tbuildConfigurationList = {configs} /* Build configuration list for PBXNativeTarget \"{name}\" */;\n"
                    f"\t\t\tbuildPhases = (\n{listed(phases)}\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n"
                    f"\t\t\tdependencies = (\n{listed(dependencies)}\t\t\t);\n"
                    f"\t\t\tfileSystemSynchronizedGroups = (\n{listed(groups)}\t\t\t);\n"
                    f"\t\t\tname = {name};\n\t\t\tpackageProductDependencies = (\n{listed(packages)}\t\t\t);\n"
                    f"\t\t\tproductName = {name};\n\t\t\tproductReference = {product} /* {product_name} */;\n"
                    f"\t\t\tproductType = \"{ptype}\";\n\t\t}};\n")
        self.within(r"\t\t\t\tTargetAttributes = \{\n(?:\t\t\t\t\t.*\n)*?(\t\t\t\t\};\n)",
                    f"\t\t\t\t\t{tid} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 27.2;\n\t\t\t\t\t}};\n", "TargetAttributes")
        self.within(r"\t\t\ttargets = \(\n(?:\t\t\t\t.*\n)*?(\t\t\t\);\n)", f"\t\t\t\t{tid} /* {name} */,\n", "the targets list")

    @staticmethod
    def config_block(cid, config, settings):
        lines = []
        for key in sorted(settings(config)):
            value = settings(config)[key]
            if isinstance(value, list):
                items = "".join(f"\t\t\t\t\t{quoted(v)},\n" for v in value)
                lines.append(f"\t\t\t\t{quoted(key)} = (\n{items}\t\t\t\t);\n")
            else:
                lines.append(f"\t\t\t\t{quoted(key)} = {quoted(value)};\n")
        return (f"\t\t{cid} /* {config} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n"
                + "".join(lines) + f"\t\t\t}};\n\t\t\tname = {config};\n\t\t}};\n")

    def replace_configs(self, debug, release, settings):
        """Writes a target's two configurations afresh (both made by add_configs)."""
        for cid, config in ((debug, "Debug"), (release, "Release")):
            found = re.search(r"\t\t" + cid + r" /\* " + config + r" \*/ = \{\n\t\t\tisa = XCBuildConfiguration;\n"
                              r"(?:\t\t\t.*\n|\t\t\t\t.*\n|\t\t\t\t\t.*\n)*?\t\t\};\n", self.text)
            check(found, f"cannot find the configuration {cid}")
            self.text = self.text.replace(found.group(0), self.config_block(cid, config, settings), 1)

    def add_configs(self, lid, debug, release, name, settings):
        block = lambda cid, config: self.config_block(cid, config, settings)
        self.before("/* End XCBuildConfiguration section */\n", block(debug, "Debug") + block(release, "Release"))
        self.before("/* End XCConfigurationList section */\n",
                    f"\t\t{lid} /* Build configuration list for PBXNativeTarget \"{name}\" */ = {{\n"
                    f"\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{debug} /* Debug */,\n"
                    f"\t\t\t\t{release} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n"
                    f"\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n")

    def add_package_product(self, did, bfid):
        self.before("/* End XCSwiftPackageProductDependency section */\n",
                    f"\t\t{did} /* GenevaCore */ = {{\n\t\t\tisa = XCSwiftPackageProductDependency;\n"
                    f"\t\t\tproductName = GenevaCore;\n\t\t}};\n")
        self.before("/* End PBXBuildFile section */\n",
                    f"\t\t{bfid} /* GenevaCore in Frameworks */ = {{isa = PBXBuildFile; productRef = {did} /* GenevaCore */; }};\n")

    def add_dependency(self, proxy, dep, target, name, filters=None):
        self.section("PBXContainerItemProxy",
                     f"\t\t{proxy} /* PBXContainerItemProxy */ = {{\n\t\t\tisa = PBXContainerItemProxy;\n"
                     f"\t\t\tcontainerPortal = 6E0000000000000000000009 /* Project object */;\n\t\t\tproxyType = 1;\n"
                     f"\t\t\tremoteGlobalIDString = {target};\n\t\t\tremoteInfo = {name};\n\t\t}};\n")
        self.section("PBXTargetDependency",
                     f"\t\t{dep} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n"
                     + (f"\t\t\tplatformFilters = ({', '.join(filters)}, );\n" if filters else "")
                     + f"\t\t\ttarget = {target} /* {name} */;\n\t\t\ttargetProxy = {proxy} /* PBXContainerItemProxy */;\n\t\t}};\n")

    def add_embed(self, phase, bfid, product, product_name, name, dst_path, subfolder, filters=None):
        only = f"platformFilters = ({', '.join(filters)}, ); " if filters else ""
        self.before("/* End PBXBuildFile section */\n",
                    f"\t\t{bfid} /* {product_name} in {name} */ = {{isa = PBXBuildFile; fileRef = {product} /* {product_name} */; "
                    f"{only}settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n")
        self.section("PBXCopyFilesBuildPhase",
                     f"\t\t{phase} /* {name} */ = {{\n\t\t\tisa = PBXCopyFilesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n"
                     f"\t\t\tdstPath = {quoted(dst_path)};\n\t\t\tdstSubfolderSpec = {subfolder};\n\t\t\tfiles = (\n"
                     f"\t\t\t\t{bfid} /* {product_name} in {name} */,\n\t\t\t);\n\t\t\tname = {quoted(name)};\n"
                     f"\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")


def common(e, config):
    s = {
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": e["build"],
        "DEVELOPMENT_TEAM": TEAM,
        "MARKETING_VERSION": e["version"],
        "PRODUCT_NAME": "$(TARGET_NAME)",
        "SWIFT_APPROACHABLE_CONCURRENCY": "YES",
        "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor",
        "SWIFT_EMIT_LOC_STRINGS": "YES",
        "SWIFT_VERSION": "6.0",
        # The App Group the app and its extension share (`group.<app bundle id>`), named once here
        # and read by the entitlements and the Info.plist.
        "APP_GROUP": f"group.{e['bundle']}",
    }
    if e["language"]:
        s["DEVELOPMENT_LANGUAGE"] = e["language"]
    return s


def readalong(p, ident, e):
    kind = "readalong"
    name, ext = f"{e['prefix']}ReadAlong", f"{e['prefix']}ReadAlongDownloader"
    check(p.target_id(name) is None, f"the project already has a target {name}")
    ids = {r: oid(ident, kind, r) for r in (
        "app", "ext", "group", "app.sources", "app.frameworks", "app.resources", "ext.sources", "ext.frameworks",
        "ext.resources", "target", "exttarget", "configs", "debug", "release", "extconfigs", "extdebug", "extrelease",
        "package", "packagefile", "embed", "embedfile", "proxy", "dependency")}
    for value in ids.values():
        check(value not in p.text, f"object id {value} is already in the project")
    geneva = p.group_id("Geneva")
    downloader = p.group_id("NarrationDownloader")
    check(geneva and downloader, "cannot find the synchronized folders Geneva and NarrationDownloader")
    shared = p.group_id("ReadAlong")
    if shared is None:
        shared = oid("all", kind, "group")
        p.add_group(shared, "ReadAlong")
    groups = [shared, geneva]
    data = e["data"]
    if ident != "geneva":
        bundle_group = p.group_id(data)
        check(bundle_group, f"cannot find the synchronized folder {data}: add the edition's iOS target first")
        groups.append(bundle_group)

    p.add_product(ids["app"], f"{name}.app", "wrapper.application")
    p.add_product(ids["ext"], f"{ext}.appex", "wrapper.extensionkit-extension")
    p.add_package_product(ids["package"], ids["packagefile"])
    p.add_phases(ids, "app.", [f"{ids['packagefile']} /* GenevaCore in Frameworks */"])
    p.add_phases(ids, "ext.", [])
    p.add_embed(ids["embed"], ids["embedfile"], ids["ext"], f"{ext}.appex", "Embed ExtensionKit Extensions",
                "$(EXTENSIONS_FOLDER_PATH)", 16)
    p.add_target(ids["exttarget"], ext, ids["extconfigs"],
                 [f"{ids['ext.sources']} /* Sources */", f"{ids['ext.frameworks']} /* Frameworks */",
                  f"{ids['ext.resources']} /* Resources */"], [], [f"{downloader} /* NarrationDownloader */"], [],
                 ids["ext"], f"{ext}.appex", "com.apple.product-type.extensionkit-extension")
    p.add_dependency(ids["proxy"], ids["dependency"], ids["exttarget"], ext)
    p.add_target(ids["target"], name, ids["configs"],
                 [f"{ids['app.sources']} /* Sources */", f"{ids['app.frameworks']} /* Frameworks */",
                  f"{ids['app.resources']} /* Resources */", f"{ids['embed']} /* Embed ExtensionKit Extensions */"],
                 [f"{ids['dependency']} /* PBXTargetDependency */"], [f"{g} /* folder */" for g in groups],
                 [f"{ids['package']} /* GenevaCore */"], ids["app"], f"{name}.app", "com.apple.product-type.application")

    platforms = {"SDKROOT": "auto", "SUPPORTED_PLATFORMS": "appletvos appletvsimulator xros xrsimulator",
                 "SUPPORTS_MACCATALYST": "NO", "TARGETED_DEVICE_FAMILY": "3,7", "TVOS_DEPLOYMENT_TARGET": "26.0",
                 "XROS_DEPLOYMENT_TARGET": "26.0"}

    def app_settings(config):
        s = common(e, config) | platforms
        excluded = ["$(SRCROOT)/Geneva/*", "$(SRCROOT)/Geneva/*/*", "$(SRCROOT)/Geneva/*/*/*", "$(SRCROOT)/ReadAlong/Icons/*"]
        if ident != "geneva":
            excluded += [f"$(SRCROOT)/{data}/*", f"$(SRCROOT)/{data}/*/*", f"$(SRCROOT)/{data}/*/*/*"]
        included = [f"$(SRCROOT)/{f}" for f in SHARED_SWIFT] + [f"$(SRCROOT)/{data}/{f}" for f in DATA]
        included.append(f"$(SRCROOT)/ReadAlong/Icons/{ident}.xcassets")
        if ident != "geneva":
            included.append(f"$(SRCROOT)/{data}/Localizable.xcstrings")
        if config == "Debug":
            # The narration inside a debug build when it is on the Mac (not tracked by git).
            included.append(f"$(SRCROOT)/{data}/Audio/*.m4a")
        s.update({
            "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
            "ASSETCATALOG_COMPILER_APPICON_NAME[sdk=appletvos*]": "App Icon & Top Shelf Image",
            "ASSETCATALOG_COMPILER_APPICON_NAME[sdk=appletvsimulator*]": "App Icon & Top Shelf Image",
            "CODE_SIGN_ENTITLEMENTS": "Config/ReadAlong.entitlements",
            "ENABLE_PREVIEWS": "YES",
            "EXCLUDED_SOURCE_FILE_NAMES": excluded,
            "INCLUDED_SOURCE_FILE_NAMES": included,
            "GENERATE_INFOPLIST_FILE": "YES",
            "INFOPLIST_FILE": "Config/ReadAlong-Info.plist",
            "INFOPLIST_KEY_CFBundleDisplayName": e["shown"],
            "INFOPLIST_KEY_ITSAppUsesNonExemptEncryption": "NO",
            "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.books",
            "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
            "PRODUCT_BUNDLE_IDENTIFIER": e["bundle"],
        })
        return s

    def ext_settings(config):
        s = common(e, config) | platforms
        s.update({
            "CODE_SIGN_ENTITLEMENTS": "Config/ReadAlongDownloader.entitlements",
            "GENERATE_INFOPLIST_FILE": "YES",
            "INFOPLIST_FILE": "Config/NarrationDownloader-Info.plist",
            "INFOPLIST_KEY_CFBundleDisplayName": "NarrationDownloader",
            "INFOPLIST_KEY_NSHumanReadableCopyright": "",
            # App Store Connect refuses a tvOS extension with a 64-bit slice that does not say so.
            "INFOPLIST_KEY_UIRequiredDeviceCapabilities[sdk=appletvos*]": "arm64",
            "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"],
            "PRODUCT_BUNDLE_IDENTIFIER": f"{e['bundle']}.NarrationDownloader",
            "SKIP_INSTALL": "YES",
        })
        return s

    p.add_configs(ids["configs"], ids["debug"], ids["release"], name, app_settings)
    p.add_configs(ids["extconfigs"], ids["extdebug"], ids["extrelease"], ext, ext_settings)
    return [name, ext]


def watch_settings(ident, e):
    """The watch app's build settings: its code, the edition's Bible text (for reading on the wrist;
    no notes, no narration), strings and icon, and the App Group its widgets read."""
    data = e["data"]

    def settings(config):
        s = common(e, config)
        excluded = ["$(SRCROOT)/Geneva/*", "$(SRCROOT)/Geneva/*/*", "$(SRCROOT)/Geneva/*/*/*"]
        if ident == "geneva":
            included = ["$(SRCROOT)/Geneva/AppIcon.icon", "$(SRCROOT)/Geneva/Resources/bible-*.json"]
        else:
            excluded += [f"$(SRCROOT)/{data}/*", f"$(SRCROOT)/{data}/*/*", f"$(SRCROOT)/{data}/*/*/*"]
            included = [f"$(SRCROOT)/{data}/AppIcon.icon", f"$(SRCROOT)/{data}/Localizable.xcstrings",
                        f"$(SRCROOT)/{data}/bible-*.json"]
        s.update({
            "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
            "CODE_SIGN_ENTITLEMENTS": "Config/Watch.entitlements",
            "ENABLE_PREVIEWS": "YES",
            "EXCLUDED_SOURCE_FILE_NAMES": excluded,
            "INCLUDED_SOURCE_FILE_NAMES": included,
            "GENERATE_INFOPLIST_FILE": "YES",
            "INFOPLIST_KEY_CFBundleDisplayName": e["shown"],
            "INFOPLIST_KEY_UISupportedInterfaceOrientations": "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown",
            "INFOPLIST_KEY_WKCompanionAppBundleIdentifier": e["bundle"],
            "INFOPLIST_KEY_WKRunsIndependentlyOfCompanionApp": "NO",
            "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
            "PRODUCT_BUNDLE_IDENTIFIER": f"{e['bundle']}.watchkitapp",
            "SDKROOT": "watchos",
            "SKIP_INSTALL": "YES",
            "SUPPORTED_PLATFORMS": "watchos watchsimulator",
            "TARGETED_DEVICE_FAMILY": "4",
            "WATCHOS_DEPLOYMENT_TARGET": "26.0",
        })
        return s
    return settings


def embed_in(p, host_id, host, embed, embed_name, dependency):
    """Adds a copy phase and a dependency to an existing target."""
    block = re.search(r"\t\t" + host_id + r" /\* [^*]+ \*/ = \{\n\t\t\tisa = PBXNativeTarget;\n(?:\t\t\t.*\n|\t\t\t\t.*\n)*?\t\t\};\n", p.text)
    check(block, f"cannot read the target {host}")
    target = block.group(0)
    target = target.replace("\t\t\t);\n\t\t\tbuildRules", f"\t\t\t\t{embed} /* {embed_name} */,\n\t\t\t);\n\t\t\tbuildRules", 1)
    target = target.replace("\t\t\t);\n\t\t\tfileSystemSynchronizedGroups",
                            f"\t\t\t\t{dependency} /* PBXTargetDependency */,\n\t\t\t);\n\t\t\tfileSystemSynchronizedGroups", 1)
    check(target != block.group(0), f"cannot add to {host}'s phases")
    p.text = p.text.replace(block.group(0), target)


def watch(p, ident, e):
    """The Apple Watch app (watchOS 26), embedded in the edition's iOS app, and its widgets."""
    kind = "watch"
    name, host = f"{e['prefix']}Watch", e["ios"]
    check(p.target_id(name) is None, f"the project already has a target {name}")
    host_id = p.target_id(host)
    check(host_id, f"cannot find the iOS target {host}")
    ids = {r: oid(ident, kind, r) for r in ("product", "w.sources", "w.frameworks", "w.resources", "target", "configs",
                                            "debug", "release", "package", "packagefile", "embed", "embedfile",
                                            "proxy", "dependency")}
    for value in ids.values():
        check(value not in p.text, f"object id {value} is already in the project")
    shared = p.group_id("Watch")
    if shared is None:
        shared = oid("all", kind, "group")
        p.add_group(shared, "Watch")
    data = e["data"]
    groups = [shared, p.group_id("Geneva") if ident == "geneva" else p.group_id(data)]
    check(groups[1], f"cannot find the synchronized folder for {ident}")
    p.add_product(ids["product"], f"{name}.app", "wrapper.application")
    p.add_package_product(ids["package"], ids["packagefile"])
    p.add_phases(ids, "w.", [f"{ids['packagefile']} /* GenevaCore in Frameworks */"])
    p.add_target(ids["target"], name, ids["configs"],
                 [f"{ids['w.sources']} /* Sources */", f"{ids['w.frameworks']} /* Frameworks */",
                  f"{ids['w.resources']} /* Resources */"], [], [f"{g} /* folder */" for g in groups],
                 [f"{ids['package']} /* GenevaCore */"], ids["product"], f"{name}.app", "com.apple.product-type.application")
    # Embedded in the iPhone app (not in its Mac Catalyst build: a Mac has no watch).
    p.add_embed(ids["embed"], ids["embedfile"], ids["product"], f"{name}.app", "Embed Watch Content",
                "$(CONTENTS_FOLDER_PATH)/Watch", 16, filters=["ios"])
    p.add_dependency(ids["proxy"], ids["dependency"], ids["target"], name, filters=["ios"])
    embed_in(p, host_id, host, ids["embed"], "Embed Watch Content", ids["dependency"])
    p.add_configs(ids["configs"], ids["debug"], ids["release"], name, watch_settings(ident, e))
    return [name] + watch_widgets(p, ident, e)


def watch_widgets(p, ident, e):
    """The watch-face and Smart Stack widgets (WatchWidgets/), embedded in the watch app."""
    kind = "watchwidgets"
    name, host = f"{e['prefix']}WatchWidgets", f"{e['prefix']}Watch"
    check(p.target_id(name) is None, f"the project already has a target {name}")
    host_id = p.target_id(host)
    check(host_id, f"add {host} first")
    ids = {r: oid(ident, kind, r) for r in ("product", "x.sources", "x.frameworks", "x.resources", "target", "configs",
                                            "debug", "release", "package", "packagefile", "embed", "embedfile",
                                            "proxy", "dependency")}
    for value in ids.values():
        check(value not in p.text, f"object id {value} is already in the project")
    shared = p.group_id("WatchWidgets")
    if shared is None:
        shared = oid("all", kind, "group")
        p.add_group(shared, "WatchWidgets")
    data = e["data"]
    groups = [shared] if ident == "geneva" else [shared, p.group_id(data)]
    p.add_product(ids["product"], f"{name}.appex", "wrapper.app-extension")
    p.add_package_product(ids["package"], ids["packagefile"])
    p.add_phases(ids, "x.", [f"{ids['packagefile']} /* GenevaCore in Frameworks */"])
    p.add_target(ids["target"], name, ids["configs"],
                 [f"{ids['x.sources']} /* Sources */", f"{ids['x.frameworks']} /* Frameworks */",
                  f"{ids['x.resources']} /* Resources */"], [], [f"{g} /* folder */" for g in groups],
                 [f"{ids['package']} /* GenevaCore */"], ids["product"], f"{name}.appex", "com.apple.product-type.app-extension")
    p.add_embed(ids["embed"], ids["embedfile"], ids["product"], f"{name}.appex", "Embed Foundation Extensions", "", 13)
    p.add_dependency(ids["proxy"], ids["dependency"], ids["target"], name)
    embed_in(p, host_id, host, ids["embed"], "Embed Foundation Extensions", ids["dependency"])

    def settings(config):
        s = common(e, config)
        s.update({
            "CODE_SIGN_ENTITLEMENTS": "Config/Watch.entitlements",
            "GENERATE_INFOPLIST_FILE": "YES",
            "INFOPLIST_FILE": "Config/GenevaWidgets-Info.plist",
            "INFOPLIST_KEY_CFBundleDisplayName": e["shown"],
            "INFOPLIST_KEY_NSHumanReadableCopyright": "",
            "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"],
            "PRODUCT_BUNDLE_IDENTIFIER": f"{e['bundle']}.watchkitapp.widgets",
            "SDKROOT": "watchos",
            "SKIP_INSTALL": "YES",
            "SUPPORTED_PLATFORMS": "watchos watchsimulator",
            "TARGETED_DEVICE_FAMILY": "4",
            "WATCHOS_DEPLOYMENT_TARGET": "26.0",
        })
        if ident != "geneva":
            s["EXCLUDED_SOURCE_FILE_NAMES"] = [f"$(SRCROOT)/{data}/*", f"$(SRCROOT)/{data}/*/*", f"$(SRCROOT)/{data}/*/*/*"]
            s["INCLUDED_SOURCE_FILE_NAMES"] = [f"$(SRCROOT)/{data}/Localizable.xcstrings"]
        return s

    p.add_configs(ids["configs"], ids["debug"], ids["release"], name, settings)
    return [name]


def watch_upgrade(p, ident, e):
    """Once, for a watch app added before it carried the Bible and had widgets: its settings
    written afresh, and the widgets added."""
    name = f"{e['prefix']}Watch"
    check(p.target_id(name), f"cannot find the target {name}: use the kind watch")
    p.replace_configs(oid(ident, "watch", "debug"), oid(ident, "watch", "release"), watch_settings(ident, e))
    return [f"{name} (settings)"] + watch_widgets(p, ident, e)


def topshelf(p, ident, e):
    """The Apple TV Top Shelf (TopShelf/), embedded in the read-along app on tvOS only: the place
    and today's plan reading, read from the App Group the app writes them to."""
    kind = "topshelf"
    name, host = f"{e['prefix']}TopShelf", f"{e['prefix']}ReadAlong"
    check(p.target_id(name) is None, f"the project already has a target {name}")
    host_id = p.target_id(host)
    check(host_id, f"add {host} first")
    ids = {r: oid(ident, kind, r) for r in ("product", "x.sources", "x.frameworks", "x.resources", "target", "configs",
                                            "debug", "release", "package", "packagefile", "embed", "embedfile",
                                            "proxy", "dependency")}
    for value in ids.values():
        check(value not in p.text, f"object id {value} is already in the project")
    shared = p.group_id("TopShelf")
    if shared is None:
        shared = oid("all", kind, "group")
        p.add_group(shared, "TopShelf")
    data = e["data"]
    groups = [shared] if ident == "geneva" else [shared, p.group_id(data)]
    p.add_product(ids["product"], f"{name}.appex", "wrapper.app-extension")
    p.add_package_product(ids["package"], ids["packagefile"])
    p.add_phases(ids, "x.", [f"{ids['packagefile']} /* GenevaCore in Frameworks */"])
    p.add_target(ids["target"], name, ids["configs"],
                 [f"{ids['x.sources']} /* Sources */", f"{ids['x.frameworks']} /* Frameworks */",
                  f"{ids['x.resources']} /* Resources */"], [], [f"{g} /* folder */" for g in groups],
                 [f"{ids['package']} /* GenevaCore */"], ids["product"], f"{name}.appex", "com.apple.product-type.app-extension")
    p.add_embed(ids["embed"], ids["embedfile"], ids["product"], f"{name}.appex", "Embed Top Shelf", "", 13, filters=["tvos"])
    p.add_dependency(ids["proxy"], ids["dependency"], ids["target"], name, filters=["tvos"])
    embed_in(p, host_id, host, ids["embed"], "Embed Top Shelf", ids["dependency"])

    def settings(config):
        s = common(e, config)
        s.update({
            "CODE_SIGN_ENTITLEMENTS": "Config/TopShelf.entitlements",
            "GENERATE_INFOPLIST_FILE": "YES",
            "INFOPLIST_FILE": "Config/TopShelf-Info.plist",
            "INFOPLIST_KEY_CFBundleDisplayName": e["shown"],
            "INFOPLIST_KEY_NSHumanReadableCopyright": "",
            "INFOPLIST_KEY_UIRequiredDeviceCapabilities": "arm64",
            "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"],
            "PRODUCT_BUNDLE_IDENTIFIER": f"{e['bundle']}.TopShelf",
            "SDKROOT": "appletvos",
            "SKIP_INSTALL": "YES",
            "SUPPORTED_PLATFORMS": "appletvos appletvsimulator",
            "TARGETED_DEVICE_FAMILY": "3",
            "TVOS_DEPLOYMENT_TARGET": "26.0",
        })
        if ident != "geneva":
            s["EXCLUDED_SOURCE_FILE_NAMES"] = [f"$(SRCROOT)/{data}/*", f"$(SRCROOT)/{data}/*/*", f"$(SRCROOT)/{data}/*/*/*"]
            s["INCLUDED_SOURCE_FILE_NAMES"] = [f"$(SRCROOT)/{data}/Localizable.xcstrings"]
        return s

    p.add_configs(ids["configs"], ids["debug"], ids["release"], name, settings)
    return [name]


MAC_SETTINGS = ["DERIVE_MACCATALYST_PRODUCT_BUNDLE_IDENTIFIER = NO", "MACOSX_DEPLOYMENT_TARGET = 26.0",
                "SUPPORTS_MACCATALYST = YES"]


def mac_entitlements(ios_path, mac_path):
    """The Mac's entitlements from the iOS ones: the App Sandbox added (the Mac App Store asks for
    it), CarPlay left out (a Mac has none), everything else (App Group, iCloud store) as it is."""
    import plistlib
    with open(os.path.join(ROOT, ios_path), "rb") as fh:
        ents = plistlib.load(fh)
    ents.pop("com.apple.developer.carplay-audio", None)
    ents["com.apple.security.app-sandbox"] = True
    with open(os.path.join(ROOT, mac_path), "wb") as fh:
        plistlib.dump(ents, fh, sort_keys=True)


def mac(p, ident, e):
    """Mac Catalyst for the edition's iOS app, its widgets and its narration downloader: the same
    bundle ids (one app record), macOS 26, interface scaled to match iPad."""
    names = ([e["ios"], "GenevaWidgets", "NarrationDownloader"] if ident == "geneva"
             else [e["ios"], f"{e['ios']}Widgets", f"{e['ios']}NarrationDownloader"])
    done = []
    for name in names:
        tid = p.target_id(name)
        check(tid, f"cannot find the target {name}")
        lid = re.search(r"\t\t" + tid + r" /\* [^*]+ \*/ = \{\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = ([0-9A-F]{24})", p.text).group(1)
        configs = re.search(lid + r" /\* Build configuration list[^\n]*\n\t\t\tisa = XCConfigurationList;\n"
                            r"\t\t\tbuildConfigurations = \(\n\t\t\t\t([0-9A-F]{24}) /\* Debug \*/,\n\t\t\t\t([0-9A-F]{24})", p.text)
        for cid in configs.groups():
            found = re.search(r"\t\t" + cid + r" /\* (?:Debug|Release) \*/ = \{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = \{\n((?:\t\t\t\t.*\n)*?)\t\t\t\};", p.text)
            body = found.group(1)
            check("SUPPORTS_MACCATALYST" not in body, f"{name} already builds for Mac Catalyst")
            ios_ents = re.search(r"\t\t\t\tCODE_SIGN_ENTITLEMENTS = (\S+);", body).group(1)
            mac_ents = ios_ents.replace(".entitlements", "Mac.entitlements")
            if not os.path.exists(os.path.join(ROOT, mac_ents)):
                mac_entitlements(ios_ents, mac_ents)
            lines = [f'"CODE_SIGN_ENTITLEMENTS[sdk=macosx*]" = {mac_ents}'] + MAC_SETTINGS
            at = found.start(1)
            p.text = p.text[:at] + "".join(f"\t\t\t\t{l};\n" for l in lines) + p.text[at:]
        done.append(name)
    return [f"{n} (Mac Catalyst)" for n in done]


def uitests(p, ident, e):
    """A UI test bundle for the read-along app: drives the Siri Remote (XCUIRemote) on the tvOS
    simulator and saves screenshots. English only; the screens are the same for every edition."""
    kind = "uitests"
    name, host = f"{e['prefix']}ReadAlongUITests", f"{e['prefix']}ReadAlong"
    check(p.target_id(name) is None, f"the project already has a target {name}")
    host_id = p.target_id(host)
    check(host_id, f"add {host} first")
    ids = {r: oid(ident, kind, r) for r in ("product", "group", "t.sources", "t.frameworks", "t.resources", "target",
                                            "configs", "debug", "release", "proxy", "dependency")}
    group = p.group_id("ReadAlongUITests")
    if group is None:
        group = ids["group"]
        p.add_group(group, "ReadAlongUITests")
    p.add_product(ids["product"], f"{name}.xctest", "wrapper.cfbundle")
    p.add_phases(ids, "t.", [])
    p.add_dependency(ids["proxy"], ids["dependency"], host_id, host)
    p.add_target(ids["target"], name, ids["configs"],
                 [f"{ids['t.sources']} /* Sources */", f"{ids['t.frameworks']} /* Frameworks */",
                  f"{ids['t.resources']} /* Resources */"], [f"{ids['dependency']} /* PBXTargetDependency */"],
                 [f"{group} /* ReadAlongUITests */"], [], ids["product"], f"{name}.xctest",
                 "com.apple.product-type.bundle.ui-testing")

    def settings(config):
        s = common(e, config)
        del s["APP_GROUP"]
        s.update({"GENERATE_INFOPLIST_FILE": "YES", "PRODUCT_BUNDLE_IDENTIFIER": f"{e['bundle']}.readalong-uitests",
                  "SDKROOT": "appletvos", "SUPPORTED_PLATFORMS": "appletvos appletvsimulator",
                  "TARGETED_DEVICE_FAMILY": "3", "TEST_TARGET_NAME": host, "TVOS_DEPLOYMENT_TARGET": "26.0",
                  "SWIFT_DEFAULT_ACTOR_ISOLATION": "nonisolated"})
        return s

    p.add_configs(ids["configs"], ids["debug"], ids["release"], name, settings)
    return [name]


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("edition")
    ap.add_argument("kind", choices=["readalong", "uitests", "watch", "watch-widgets", "topshelf", "mac"])
    ap.add_argument("--project", default=os.path.join(ROOT, "Geneva.xcodeproj"))
    ap.add_argument("--check", action="store_true", help="only say whether the targets are in the project")
    args = ap.parse_args()
    try:
        e = edition(args.edition)
        path = os.path.join(args.project, "project.pbxproj")
        with open(path, encoding="utf-8") as fh:
            p = Project(fh.read())
        name = e["prefix"] + {"readalong": "ReadAlong", "uitests": "ReadAlongUITests", "watch": "Watch",
                              "watch-widgets": "WatchWidgets", "topshelf": "TopShelf", "mac": ""}[args.kind]
        if args.check:
            there = (p.target_id(name) is not None) if args.kind != "mac" else ("SUPPORTS_MACCATALYST" in p.text and name in p.text)
            print(f"{name}: {'in' if there else 'not in'} {path}")
            return 0 if there else 1
        if args.kind == "readalong":
            added = readalong(p, args.edition, e)
        elif args.kind == "uitests":
            added = uitests(p, args.edition, e)
        elif args.kind == "mac":
            added = mac(p, args.edition, e)
        elif args.kind == "watch-widgets":
            added = watch_upgrade(p, args.edition, e)
        elif args.kind == "topshelf":
            added = topshelf(p, args.edition, e)
        else:
            added = watch(p, args.edition, e)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(p.text)
        lint = subprocess.run(["plutil", "-lint", path], capture_output=True, text=True)
        check(lint.returncode == 0, f"plutil -lint failed after the edit: {lint.stdout}{lint.stderr}")
        print(f"{', '.join(added)}: added to {path}. Next: xcodebuild -project {os.path.basename(args.project)} -list")
        return 0
    except EditionError as err:
        print(f"platform_targets: {err}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
