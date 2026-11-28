#!/usr/bin/env bash
#
# Builds the DaCapo harness for this corpus from a DaCapo checkout, so that the
# benchmarks are analyzed the way DaCapo runs them (the way their TamiFlex logs and
# JaCoCo reachability lists were recorded):
#
#   harness/dacapo-harness.jar       Harness (the entry point), org.dacapo.harness.*
#                                    and the config parser
#   harness/libs/*.jar               the harness's dependencies
#   <bench>/harness/<bench>-harness.jar
#                                    the benchmark's DaCapo driver (e.g.
#                                    org.dacapo.harness.Lusearch, org.dacapo.lusearch.*)
#                                    and its META-INF/cnf/<bench>.cnf
#
# The jars are committed; rerun this only to rebuild them. Their entries are sorted
# and their timestamps fixed, so a rebuild from the same sources gives the same jars.
#
# Usage: build-harness.sh DACAPO_CHECKOUT [BENCHMARK...]   (default: all)
#   DACAPO_CHECKOUT  a clone of https://github.com/dacapobench/dacapobench at the
#                    commit the corpus was captured with (e947cbfc,
#                    dacapo-evaluation-git-e947cbfc)
# Needs a JDK 17+ (javac, jar) and curl.

set -euo pipefail

CHOPIN="$(cd "$(dirname "$0")/.." && pwd)"
DACAPO="$(cd "${1:?usage: build-harness.sh DACAPO_CHECKOUT [BENCHMARK...]}" && pwd)"
shift
B="${DACAPO}/benchmarks"
MAVEN="https://repo1.maven.org/maven2"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

# jarof DIR JAR: a jar of DIR's files, entries sorted, timestamps fixed.
jarof() {
    ( cd "$1" && find . -type f | sed 's|^\./||' | LC_ALL=C sort > "${WORK}/files.txt" \
        && jar --create --date=1980-02-01T00:00:02Z --file "$2" @"${WORK}/files.txt" )
}

# fetch GROUP_PATH ARTIFACT VERSION DIR
fetch() {
    mkdir -p "$4"
    curl -sfL "${MAVEN}/$1/$2/$3/$2-$3.jar" -o "$4/$2-$3.jar"
}

echo "== Harness (${DACAPO}, $(git -C "${DACAPO}" rev-parse --short HEAD 2>/dev/null || echo '?'))"
LIBS="${CHOPIN}/harness/libs"
rm -rf "${LIBS}"
# The harness's dependencies (benchmarks/harness/build.xml).
fetch commons-cli                                     commons-cli                  1.5.0  "${LIBS}"
fetch org/hdrhistogram                                HdrHistogram                 2.1.12 "${LIBS}"
fetch com/sun/activation                              javax.activation             1.2.0  "${LIBS}"
fetch javax/xml/bind                                  jaxb-api                     2.3.0  "${LIBS}"
fetch com/sun/xml/bind                                jaxb-core                    2.3.0  "${LIBS}"
fetch com/sun/xml/bind                                jaxb-impl                    2.3.0  "${LIBS}"
fetch com/google/code/java-allocation-instrumenter    java-allocation-instrumenter 3.3.4  "${LIBS}"
# Build-only: the config file parser is generated with JavaCC.
fetch net/java/dev/javacc                             javacc                       7.0.13 "${WORK}"

mkdir -p "${WORK}/gen/org/dacapo/parser"
java -cp "${WORK}/javacc-7.0.13.jar" javacc -OUTPUT_DIRECTORY="${WORK}/gen/org/dacapo/parser" \
    "${B}/harness/src/org/dacapo/parser/ConfigFile.jj" > "${WORK}/javacc.log"

HCP="$(ls "${LIBS}"/*.jar | tr '\n' ':')"
mkdir -p "${WORK}/harness"
javac -nowarn -g --release 11 -encoding UTF-8 -cp "${HCP}" -d "${WORK}/harness" \
    "${B}/src/Harness.java" \
    $(find "${B}/harness/src" "${WORK}/gen" -name '*.java' | LC_ALL=C sort) 2>&1 | grep -v '^Note:' || true
mkdir -p "${CHOPIN}/harness"
rm -f "${CHOPIN}/harness/dacapo-harness.jar"
jarof "${WORK}/harness" "${CHOPIN}/harness/dacapo-harness.jar"
echo "   harness/dacapo-harness.jar: $(unzip -Z1 "${CHOPIN}/harness/dacapo-harness.jar" | grep -c '\.class$') classes"

if [ "$#" -gt 0 ]; then
    BENCHMARKS=("$@")
else
    mapfile -t BENCHMARKS < <(for d in "${CHOPIN}"/*/app; do basename "$(dirname "$d")"; done)
fi

status=0
for b in "${BENCHMARKS[@]}"; do
    out="${WORK}/bm-${b}"
    mkdir -p "${out}/META-INF/cnf"
    srcs="$(find "${B}/bms/${b}/harness/src" "${B}/bms/${b}/src" -name '*.java' 2>/dev/null | LC_ALL=C sort || true)"
    cp="${CHOPIN}/harness/dacapo-harness.jar:${HCP}$(find "${CHOPIN}/${b}/app" "${CHOPIN}/${b}/libs" -name '*.jar' 2>/dev/null | LC_ALL=C sort | tr '\n' ':' || true)"
    if ! javac -nowarn -g --release 17 -encoding UTF-8 -cp "${cp}" -d "${out}" ${srcs} > "${WORK}/javac-${b}.log" 2>&1; then
        echo "   ERROR: ${b}: driver does not compile:" >&2
        grep -m5 'error:' "${WORK}/javac-${b}.log" >&2 || true
        status=1
        continue
    fi
    # Resources next to the driver sources (e.g. query files), and the config.
    for s in "${B}/bms/${b}/harness/src" "${B}/bms/${b}/src"; do
        [ -d "$s" ] && ( cd "$s" && find . -type f ! -name '*.java' -exec cp --parents {} "${out}/" \; )
    done
    cp "${B}/bms/${b}/${b}.cnf" "${out}/META-INF/cnf/${b}.cnf"
    mkdir -p "${CHOPIN}/${b}/harness"
    rm -f "${CHOPIN}/${b}/harness/${b}-harness.jar"
    jarof "${out}" "${CHOPIN}/${b}/harness/${b}-harness.jar"
    echo "   ${b}/harness/${b}-harness.jar: $(unzip -Z1 "${CHOPIN}/${b}/harness/${b}-harness.jar" | grep -c '\.class$') classes, $(grep -m1 -oE 'class [A-Za-z0-9_.$]+' "${B}/bms/${b}/${b}.cnf")"
done
exit ${status}
