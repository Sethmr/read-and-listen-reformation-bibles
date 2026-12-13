#!/bin/zsh
# Builds the signed release bundle (.aab) for Google Play, then checks it.
#
# The upload-key password is read from the macOS login Keychain for this one process only; it is
# never written to disk or echoed. keystore.properties (gitignored) names the key file, the alias
# and the Keychain service. The build runs through the shared heavy-build queue.
#
#   tools/bundle_release.sh                          the English app: package with Gradle, then sign and check
#   tools/bundle_release.sh --sign-only              sign and check the bundle Gradle already packaged
#   tools/bundle_release.sh [--sign-only] <edition>  the same for a sibling edition (its flavor name, e.g. reinavalera)
#   tools/bundle_release.sh all                      all four, one after another (the asset packs hold one edition at a time)
# Heavy builds go through the maintainer's build queue where it exists; elsewhere Gradle runs directly.
: ${HEAVY_RUN:=$([[ -x $HOME/Projects/manu/tools/heavy/heavy-run ]] && print $HOME/Projects/manu/tools/heavy/heavy-run)}
set -euo pipefail
cd "$(dirname "$0")/.."
sign_only=
if [[ ${1:-} == --sign-only ]]; then sign_only=1; shift; fi
edition=${1:-geneva}
if [[ $edition == all ]]; then
  for e in geneva reinavalera diodati martin; do "$0" ${sign_only:+--sign-only} $e || exit 1; done
  exit 0
fi
Edition=${(C)edition[1]}${edition[2,-1]}
[[ -f keystore.properties ]] || { print -u2 "No keystore.properties here. See keystore.properties.example."; exit 1; }
service=$(sed -n 's/^keychainService=//p' keystore.properties)
store=$(sed -n 's/^storeFile=//p' keystore.properties)
[[ -f $store ]] || { print -u2 "The upload key file is missing: $store"; exit 1; }
[[ -n $sign_only ]] || tools/link_audio.sh $edition
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
# Gradle only packages the bundle. Its own signing step holds the whole 1.3 GB file in memory and
# ran out of heap at 3 GB (2026-12-07), so the bundle is signed here with jarsigner, which streams.
if [[ -z $sign_only ]]; then
  ${HEAVY_RUN:-} ./gradlew --no-daemon --console=plain :app:package${Edition}ReleaseBundle
fi
packaged=app/build/intermediates/intermediary_bundle/${edition}Release/package${Edition}ReleaseBundle/intermediary-bundle.aab
[[ -f $packaged ]] || { print -u2 "No packaged bundle at $packaged"; exit 1; }
out=app/build/outputs/bundle/${edition}Release/app-${edition}-release.aab
mkdir -p ${out:h}
rm -f $out
alias_=$(sed -n 's/^keyAlias=//p' keystore.properties)
GENEVA_UPLOAD_STORE_PASSWORD="$(/usr/bin/security find-generic-password -s "$service" -w)" \
  "$JAVA_HOME/bin/jarsigner" -J-Xmx1g -keystore "$store" -storepass:env GENEVA_UPLOAD_STORE_PASSWORD \
  -keypass:env GENEVA_UPLOAD_STORE_PASSWORD -sigalg SHA256withRSA -digestalg SHA-256 \
  -signedjar $out $packaged "${alias_:-upload}" | tail -3
PATH="$JAVA_HOME/bin:$PATH" python3 tools/check_bundle.py $out --edition $edition --signed
print "$out: $(( $(stat -f %z $out) / 1000000 )) MB"
