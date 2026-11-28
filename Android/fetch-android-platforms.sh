#!/usr/bin/env bash

# Fetches the full Android framework of API levels 23-37, Android 6.0-17 (Doop
# platforms android_23_fulljars ... android_37_fulljars) from Maven Central.
#
# Each is Robolectric's android-all: the Android framework built from AOSP
# sources for the JVM (real method bodies, internals such as ContextImpl), not the
# SDK's stubs. It has at most part of java.*: the rest comes from the Java platform
# the release was built against (JREs/jre1.N, listed below). Next to android.jar,
# the script writes jdk-classes-not-in-android.jar: that platform's classes that android.jar does not
# have. Where both have a class, Android's own is the one a device runs, so the
# platform (android.jar + jdk-classes-not-in-android.jar) has each class once.
#
# The jars are too large for the repository, so they are not committed: this
# script downloads them once, checks each against the SHA-1 pinned below, and
# writes a 'release' file next to each recording its exact origin. Run it after
# cloning (merge-split-files.sh does the same for the files stored in parts).
#
# Usage: fetch-android-platforms.sh [API_LEVEL...]   (default: all)

set -euo pipefail
cd "$(dirname "$0")"

MAVEN="https://repo1.maven.org/maven2/org/robolectric/android-all"
PLATFORMS="fulljars/Android/Sdk/platforms"

# API level | Android version | android-all version | SHA-1 | Java platform
TABLE="
23 6.0  6.0.1_r3-robolectric-r1    48e8d22b6e8cf6ad6c5531f9b1bb4eb47d900151 java_7
24 7.0  7.0.0_r1-robolectric-r1    3aa946712a7f6db7569b8a65f09b49f176ab1a72 java_8
25 7.1  7.1.0_r7-robolectric-r1    770120fe70fe7a0a805c36f2436100d5b82eeafa java_8
26 8.0  8.0.0_r4-robolectric-r1    30f97bebb50be3a1af9e12cb999360e1cdd2aaa5 java_8
27 8.1  8.1.0-robolectric-4611349  1a038b42c2732793afaf56e91f5d103d131378a8 java_8
28 9    9-robolectric-4913185-2    92c6ca3712d7a06f76f70655ec81162ff372fb19 java_8
29 10   10-robolectric-5803371     873cbe64a7ac6fc2f9f5e2f6a24967fcc7a28ff8 java_8
30 11   11-robolectric-6757853     9d3507a146aa6b0a0ff191ddfbd1f52e6cfc233c java_11
31 12   12-robolectric-7732740     d2e8ce02cc8ccca70da057f63def414ea3110f27 java_11
32 12L  12.1-robolectric-8229987   073c5768dac41aac60ac58a8747fce57e3599fb6 java_11
33 13   13-robolectric-9030017     6f1de3639fb19379abaa68b9f29d10cd6653047f java_11
34 14   14-robolectric-10818077    94b1490a891e9be559aa35c87cd8a0c163f32d83 java_17
35 15   15-robolectric-14663667-2  e4b76351ee233c6c41b00fa3bc86d78bb3b9c0ed java_17
36 16   16-robolectric-13921718-2  3dfbe85d3b4f62d5304efb59dfb740efc8bb07f9 java_21
37 17   17-robolectric-16653203    c365808bd605a5c7f9929054e199ca6d32f1eb88 java_21
"

status=0
while read -r API ANDROID VERSION SHA1 JAVA; do
    [ -z "${API}" ] && continue
    if [ "$#" -gt 0 ] && ! printf '%s\n' "$@" | grep -qx "${API}"; then
        continue
    fi
    DIR="${PLATFORMS}/android-${API}"
    JAR="${DIR}/android.jar"
    mkdir -p "${DIR}"
    if [ -f "${JAR}" ] && [ "$(sha1sum "${JAR}" | cut -d' ' -f1)" = "${SHA1}" ]; then
        echo "Up to date: android_${API}_fulljars (Android ${ANDROID})"
    else
        URL="${MAVEN}/${VERSION}/android-all-${VERSION}.jar"
        echo "Fetching: android_${API}_fulljars (Android ${ANDROID}) from ${URL}"
        curl -sfL "${URL}" -o "${JAR}.tmp"
        if [ "$(sha1sum "${JAR}.tmp" | cut -d' ' -f1)" != "${SHA1}" ]; then
            echo "  ERROR: SHA-1 mismatch for ${URL}" >&2
            rm -f "${JAR}.tmp"
            status=1
            continue
        fi
        mv "${JAR}.tmp" "${JAR}"
    fi
    # jdk-classes-not-in-android.jar: the Java platform's classes that android.jar does not define.
    JAVA_LIB="../JREs/jre1.${JAVA#java_}/lib"
    python3 - "${JAR}" "${DIR}/jdk-classes-not-in-android.jar" "${JAVA_LIB}"/*.jar <<'PY'
import sys, zipfile
android, out, javas = sys.argv[1], sys.argv[2], sys.argv[3:]
with zipfile.ZipFile(android) as a:
    have = {n for n in a.namelist() if n.endswith(".class")}
seen = set()
with zipfile.ZipFile(out + ".tmp", "w", zipfile.ZIP_DEFLATED) as o:
    for j in javas:
        with zipfile.ZipFile(j) as z:
            for i in sorted(z.infolist(), key=lambda i: i.filename):
                n = i.filename
                if not n.endswith(".class") or n in have or n in seen:
                    continue
                seen.add(n)
                zi = zipfile.ZipInfo(n, date_time=(1980, 2, 1, 0, 0, 2))
                zi.compress_type = zipfile.ZIP_DEFLATED
                o.writestr(zi, z.read(n))
import os; os.replace(out + ".tmp", out)
print("  jdk-classes-not-in-android.jar: %d classes from %s (%d already in android.jar)" % (len(seen), " ".join(os.path.basename(j) for j in javas), len(have & {n for j in javas for n in zipfile.ZipFile(j).namelist()})))
PY
    cat > "${DIR}/release" <<EOF
IMPLEMENTOR="The Android Open Source Project (built by Robolectric)"
ANDROID_VERSION="${ANDROID}"
ANDROID_API_LEVEL="${API}"
ANDROID_ALL_VERSION="${VERSION}"
JAVA_PLATFORM="${JAVA} (jdk-classes-not-in-android.jar: its classes that android.jar does not define)"
SOURCE="${MAVEN}/${VERSION}/android-all-${VERSION}.jar"
SHA1="${SHA1}"
EOF
done <<< "${TABLE}"

exit ${status}
