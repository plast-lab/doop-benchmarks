#!/usr/bin/env bash

# This helper script generates the platform JAR file for Java 9+.
#
# It uses the 'jmod' and 'jar' tools found in PATH. Use the jmod of the JDK
# whose modules are extracted; any recent 'jar' can package them (JDK 10's own
# 'jar' fails on the merged module-info data, so package Java 10 with a newer one).

set -euo pipefail

if [ "${1:-}" == "" ] || [ "${2:-}" == "" ]; then
    echo "Usage: generate-platform-jar.sh JAVA_MODS_DIRECTORY OUTPUT_JAR [SOURCE]"
    echo ""
    echo "  JAVA_MODS_DIRECTORY  The directory of the Java modules (e.g., /usr/lib/jvm/java-11-openjdk-amd64/jmods)"
    echo "  OUTPUT_JAR           The name of the output platform JAR file (e.g., jre1.25/lib/rt.jar)."
    echo "  SOURCE               Where the JDK came from (e.g., its download URL), recorded in the release file."
    echo ""
    echo "Also writes a 'release' file next to the JAR's lib/ directory (e.g., jre1.25/release),"
    echo "copied from the JDK's own, so the exact Java version of the platform is recorded."
    exit 1
fi
SOURCE="${3:-}"

JAVA_MODS_DIRECTORY="$(realpath "$1")"
# Resolve the output path before changing directory.
OUTPUT_JAR="$(realpath -m "$2")"
PLATFORM_DIR='platform-classes'

if [ -d "${PLATFORM_DIR}" ]; then
    echo "Work directory exists, remove and run again script: ${PLATFORM_DIR}"
    exit 1
fi
mkdir "${PLATFORM_DIR}"

# Extract modules using 'jmod'.
pushd "${PLATFORM_DIR}" &> /dev/null
for JMOD in "${JAVA_MODS_DIRECTORY}"/*.jmod; do
    echo "Processing module: ${JMOD}"
    jmod extract --dir . "${JMOD}"
done

# Show additional .jar files (that will not be included in the platform archive).
echo "Extracted .jar files (will not be included): "
find . -name "*.jar"

echo "Extracted .class files: "$(find . -name "*.class" | wc -l)
CLASSES_DIR='classes'
echo "Extracted .class files that will be included (under /${CLASSES_DIR}): "$(find "${CLASSES_DIR}" -name "*.class" | wc -l)

mkdir -p "$(dirname "${OUTPUT_JAR}")"
rm -f "${OUTPUT_JAR}"
jar -cf "${OUTPUT_JAR}" -C "${CLASSES_DIR}" .
echo "Output: ${OUTPUT_JAR}"

# Record the exact version: the JDK's release file, next to lib/.
JDK_RELEASE="$(dirname "${JAVA_MODS_DIRECTORY}")/release"
PLATFORM_RELEASE="$(dirname "$(dirname "${OUTPUT_JAR}")")/release"
if [ -f "${JDK_RELEASE}" ]; then
    grep -E '^(IMPLEMENTOR|IMPLEMENTOR_VERSION|JAVA_VERSION|JAVA_RUNTIME_VERSION|JAVA_VERSION_DATE)=' "${JDK_RELEASE}" > "${PLATFORM_RELEASE}"
    [ -n "${SOURCE}" ] && echo "SOURCE=\"${SOURCE}\"" >> "${PLATFORM_RELEASE}"
    echo "Release: ${PLATFORM_RELEASE} ($(grep '^JAVA_VERSION=' "${PLATFORM_RELEASE}"))"
else
    echo "WARNING: no release file in the JDK (${JDK_RELEASE}): write ${PLATFORM_RELEASE} by hand" >&2
fi

popd &> /dev/null
# The extracted modules are only needed to build the JAR.
rm -rf "${PLATFORM_DIR}"
