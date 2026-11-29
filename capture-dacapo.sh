#!/usr/bin/env bash
# Builds DaCapo benchmarks of this repository from the suite's distribution, and
# records what a run of each benchmark's default workload does, on the Java build
# of the suite's Doop platform:
#
#   <bench>.jar, <bench>-deps.jar        the code the run loads (build-dacapo-jars.py):
#                                        the benchmark's own code, and the harness
#                                        and libraries
#   <bench>-tamiflex.log                 its reflection, by TamiFlex's Play-Out agent
#   <bench>-jacoco-dynamic-reachable-app-libs.txt
#                                        the methods it executes, by JaCoCo (one Doop
#                                        signature per line), in both jars
#   <bench>-jacoco-dynamic-reachable-app.txt
#                                        the same, in <bench>.jar
#   <bench>-entry-points.txt             its harness driver's entry points
#                                        (generate-dacapo-entry-points.py)
#
# in the suite's directory. Three runs per benchmark: one logging class loading,
# one with TamiFlex, one with JaCoCo; the JaCoCo data must match the built jars.
# Run one suite at a time: several benchmarks are servers on fixed ports.
# ONLY_TAMIFLEX=1 redoes only the TamiFlex log, of benchmarks already built.
#
# Usage: capture-dacapo.sh SUITE [BENCHMARK...]       (default: all of app-regexes.csv)
#
#   SUITE          distribution                          Java (its Doop platform)
#   dacapo-2006    dacapo-2006-10-MR2.jar                1.8.0_121 (java_8)
#   dacapo-bach    dacapo-9.12-MR1-bach.jar              1.8.0_121 (java_8)
#   dacapo-chopin  dacapo-23.11-MR2-chopin.jar, with     21.0.13.1 (java_21)
#                  its dacapo-23.11-MR2-chopin/ directory
#
# Needs (environment variables):
#   DIST           the suite's distribution jar, from DaCapo's SourceForge archive
#                  (sourceforge.net/projects/dacapobench/files: archive/2006-10-MR2,
#                  9.12-bach-MR1) or, for Chopin, download.dacapobench.org/chopin/
#                  dacapo-23.11-MR2-chopin.zip (unzipped: the jar and its directory)
#   JAVA_HOME      the JDK of the suite's platform, the build of JREs/jre1.N (see its
#                  release file): Azul's zulu8.20.0.5-jdk8.0.121 (2006, Bach) or
#                  zulu21.54.201-ca-jdk21.0.13.1 (Chopin). Java 8 needs fonts (batik,
#                  fop): link .ttf files into $JAVA_HOME/jre/lib/fonts if it has none.
#   ORACLE_JAVA_HOME  Oracle's JDK 1.8.0_202 (jdk-8u202-linux-i586.tar.gz, the build of
#                  JREs/jre1.8_oracle), for the benchmarks app-regexes.csv puts on
#                  java_8_oracle (Bach's batik, which needs com.sun.image.codec.jpeg)
#   POA            TamiFlex's Play-Out agent jar, built for Java 8 (github.com/
#                  plast-lab/tamiflex, branch modern-jdk: mvn package)
#   JACOCO_AGENT   JaCoCo's agent (org.jacoco.agent, classifier runtime) and
#   JACOCO_CLI     JaCoCo's command line (org.jacoco.cli, classifier nodeps), 0.8.12+
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "$0")" && pwd)"
SUITE="${1:?usage: $0 SUITE [BENCHMARK...]}"; shift
case "${SUITE}" in
    dacapo-2006)   JDK=8;  VERSION=1.8.0_121; CNF=cnf;          PRESERVE=-preserve ;;
    dacapo-bach)   JDK=8;  VERSION=1.8.0_121; CNF=cnf;          PRESERVE=--preserve ;;
    dacapo-chopin) JDK=21; VERSION=21.0.13.1; CNF=META-INF/cnf; PRESERVE=--preserve ;;
    *) echo "Unknown suite ${SUITE}" >&2; exit 1 ;;
esac
for v in DIST JAVA_HOME POA JACOCO_AGENT JACOCO_CLI; do
    [ -e "${!v:-}" ] || { echo "Set ${v} (see the header of $0)." >&2; exit 1; }
done
SUITE_JAVA="${JAVA_HOME}/bin/java"
JAVA="${SUITE_JAVA}"
"${JAVA}" -version 2>&1 | head -1 | grep -q "\"${VERSION}\"" || { echo "JAVA_HOME is not Java ${VERSION}." >&2; exit 1; }
DIST="$(cd "$(dirname "${DIST}")" && pwd)/$(basename "${DIST}")"
WORK="${WORK:-$(mktemp -d)}"
mkdir -p "${WORK}"
echo "Work directory (run logs): ${WORK}"

# DaCapo 2006's eclipse points java.home at a placeholder JRE of its own while
# Eclipse runs (dummyjre/ in data/eclipse.zip). The JVM reads its time-zone data
# from java.home: the placeholder has it in the format of the JVMs of 2006
# (lib/zi/), and Java 8's (lib/tzdb.dat) is added here, from the JDK that runs it,
# to a copy of the distribution. Nothing else changes.
if [ "${SUITE}" = dacapo-2006 ] && ! unzip -p "${DIST}" data/eclipse.zip | python3 -c '
import io, sys, zipfile
sys.exit("dummyjre/lib/tzdb.dat" not in zipfile.ZipFile(io.BytesIO(sys.stdin.buffer.read())).namelist())'; then
    PATCHED="${WORK}/$(basename "${DIST}" .jar)-tzdb.jar"
    rm -rf "${WORK}/dist-patch"; mkdir -p "${WORK}/dist-patch"
    (cd "${WORK}/dist-patch" && unzip -q "${DIST}" data/eclipse.zip && python3 - "${JAVA_HOME}/jre/lib/tzdb.dat" <<'PYEOF'
import sys, zipfile
info = zipfile.ZipInfo('dummyjre/lib/tzdb.dat', (2006, 10, 14, 18, 12, 0))
info.compress_type = zipfile.ZIP_DEFLATED
with zipfile.ZipFile('data/eclipse.zip', 'a') as z:
    z.writestr(info, open(sys.argv[1], 'rb').read())
PYEOF
    cp "${DIST}" "${PATCHED}" && zip -q "${PATCHED}" data/eclipse.zip)
    DIST="${PATCHED}"
fi
export PATH="${JAVA_HOME}/bin:${PATH}"        # javap for the entry points

DIR="${ROOT}/${SUITE}"
BENCHES=("$@")
[ ${#BENCHES[@]} -gt 0 ] || mapfile -t BENCHES < <(tail -n +2 "${DIR}/app-regexes.csv" | cut -d, -f1)
# A TamiFlex configuration in the run's directory (the agent reads ./poa.properties
# before ~/.tamiflex): record only, without dumping or renaming classes.
poa_properties() {
    {
        printf 'dontDumpClasses = true\ndontNormalize = true\ncount = false\n'
        printf 'useDeclaredTypes = false\nverbose = false\nquiet = true\ntransformations ='
        for t in clazz.ClassForName clazz.ClassNewInstance constructor.ConstructorNewInstance \
                 method.MethodInvoke array.ArrayNewInstance array.ArrayMultiNewInstance \
                 clazz.ClassGetDeclaredFields clazz.ClassGetDeclaredField \
                 clazz.ClassGetDeclaredMethods clazz.ClassGetDeclaredMethod clazz.ClassGetField \
                 clazz.ClassGetFields clazz.ClassGetMethods clazz.ClassGetMethod \
                 constructor.ConstructorGetModifiers constructor.ConstructorToGenericString \
                 constructor.ConstructorToString field.FieldGetDeclaringClass field.FieldGetModifiers \
                 field.FieldGetName field.FieldGet field.FieldSet field.FieldToGenericString \
                 field.FieldToString method.MethodGetDeclaringClass method.MethodGetModifiers \
                 method.MethodGetName method.MethodToGenericString method.MethodToString; do
            printf ' \\\n\tde.bodden.tamiflex.playout.transformation.%sTransformation' "${t}"
        done
        printf '\n'
    } > "$1/poa.properties"
}

# JVM options a benchmark needs on the suite's Java (DaCapo's own advice).
bench_jvm_options() {
    case "${SUITE}:$1" in
        dacapo-chopin:cassandra) echo "-Djava.security.manager=allow" ;;
        dacapo-chopin:h2o)       echo "-Dsys.ai.h2o.debug.allowJavaVersions=${JDK}" ;;
    esac
}

# DaCapo options a benchmark needs: cassandra's output (its progress lines) depends
# on timing with very many threads, and fails validation; DaCapo's own measurements
# of the release use 32 threads.
# Chopin's watchdog (DaCapo's -f, a factor of each benchmark's timeout) is lengthened:
# the agents slow the run (tradesoap overran it under TamiFlex).
bench_harness_options() {
    case "${SUITE}:$1" in
        dacapo-chopin:cassandra) echo "-f 10 -t 32" ;;
        dacapo-chopin:*)         echo "-f 10" ;;
    esac
}

# Runs the benchmark's default workload in a fresh directory with the given JVM
# options (and "tamiflex": its configuration, "preserve": keep DaCapo's scratch
# directory, whose jars some benchmarks load); fails unless DaCapo reports that it
# passed.
run_bench() {
    local b="$1" dir="$2" harness=(); shift 2
    rm -rf "${dir}"; mkdir -p "${dir}"
    [ "${1:-}" = tamiflex ] && { shift; poa_properties "${dir}"; }
    [ "${1:-}" = preserve ] && { shift; harness=("${PRESERVE}"); }
    # shellcheck disable=SC2046
    (cd "${dir}" && timeout 3600 "${JAVA}" $(bench_jvm_options "${b}") "$@" -jar "${DIST}" "${harness[@]}" $(bench_harness_options "${b}") "${b}") > "${dir}/run.log" 2>&1 || true
    grep -q "PASSED" "${dir}/run.log" || { echo "${b}: the run in ${dir} did not pass:" >&2; grep -v '^\s*at \|^\[' "${dir}/run.log" | tail -4 >&2; return 1; }
}

status=0
for b in "${BENCHES[@]}"; do
    regex="$(awk -F, -v b="${b}" 'NR > 1 && $1 == b { print $2 }' "${DIR}/app-regexes.csv")"
    [ -n "${regex}" ] || { echo "${b}: not a benchmark of ${SUITE}" >&2; status=1; continue; }
    # The benchmark's platform, where app-regexes.csv gives one, and its JDK.
    platform="$(awk -F, -v b="${b}" 'NR > 1 && $1 == b { print $3 }' "${DIR}/app-regexes.csv")"
    case "${platform}" in
        "") JAVA="${SUITE_JAVA}" ;;
        java_8_oracle)
            JAVA="${ORACLE_JAVA_HOME:-}/bin/java"
            "${JAVA}" -version 2>&1 | head -1 | grep -q '"1.8.0_202"' \
                || { echo "${b}: set ORACLE_JAVA_HOME to Oracle's JDK 1.8.0_202" >&2; status=1; continue; } ;;
        *) echo "${b}: unknown platform ${platform}" >&2; status=1; continue ;;
    esac
    driver="$(unzip -p "${DIST}" "${CNF}/${b}.cnf" | grep -o '\bclass[[:space:]]\+[A-Za-z0-9_$]*\.[A-Za-z0-9_.$]*' | head -1 | awk '{print $2}')"
    [ -n "${driver}" ] || { echo "${b}: no driver class in ${CNF}/${b}.cnf" >&2; status=1; continue; }

    # 1. The jars: the code the run loads.
    if [ -n "${ONLY_TAMIFLEX:-}" ]; then
        :
    elif [ "${JDK}" = 8 ]; then
        run_bench "${b}" "${WORK}/${b}-classes" preserve -verbose:class || { status=1; continue; }
        log="${WORK}/${b}-classes/run.log"
    else
        run_bench "${b}" "${WORK}/${b}-classes" preserve -Xshare:off -Xlog:class+load=info:file=classes.log || { status=1; continue; }
        log="${WORK}/${b}-classes/classes.log"
    fi
    [ -n "${ONLY_TAMIFLEX:-}" ] || python3 "${ROOT}/build-dacapo-jars.py" "${log}" "${DIST}" "${JDK}" \
        "${regex}" "${DIR}" "${b}" "${WORK}/${b}-variable.txt" || { status=1; continue; }

    # 2. TamiFlex.
    if run_bench "${b}" "${WORK}/${b}-tamiflex" tamiflex -javaagent:"${POA}" && [ -s "${WORK}/${b}-tamiflex/out/refl.log" ]; then
        cp "${WORK}/${b}-tamiflex/out/refl.log" "${DIR}/${b}-tamiflex.log"
    else
        echo "${b}: no TamiFlex log" >&2; status=1; continue
    fi

    if [ -n "${ONLY_TAMIFLEX:-}" ]; then
        printf '%-10s tamiflex %6d lines\n' "${b}" "$(wc -l < "${DIR}/${b}-tamiflex.log")"
        continue
    fi

    # 3. JaCoCo, against the built jars.
    j="${WORK}/${b}-jacoco"
    run_bench "${b}" "${j}" -javaagent:"${JACOCO_AGENT}=destfile=${j}/jacoco.exec" || { status=1; continue; }
    "${JAVA}" -jar "${JACOCO_CLI}" report "${j}/jacoco.exec" --classfiles "${DIR}/${b}.jar" \
        --classfiles "${DIR}/${b}-deps.jar" --xml "${j}/report.xml" > "${j}/report.log" 2>&1
    # Only classes the run compiles or loads in several versions may differ.
    sed -n 's/.*Execution data for class \(.*\) does not match.*/\1/p' "${j}/report.log" | sort -u > "${j}/differ.txt"
    if [ -n "$(comm -23 "${j}/differ.txt" <(sort -u "${WORK}/${b}-variable.txt"))" ]; then
        echo "${b}: classes ran that differ from the built jars, e.g." >&2
        comm -23 "${j}/differ.txt" <(sort -u "${WORK}/${b}-variable.txt") | head -3 >&2; status=1; continue
    fi
    python3 "${ROOT}/jacoco_to_soot.py" "${j}/report.xml" > "${DIR}/${b}-jacoco-dynamic-reachable-app-libs.txt"
    unzip -Z1 "${DIR}/${b}.jar" | sed -n 's/\.class$//p' | tr / . | sort -u > "${j}/app-classes.txt"
    awk -F'[<:]' 'NR == FNR { app[$0] = 1; next } ($2 in app)' "${j}/app-classes.txt" \
        "${DIR}/${b}-jacoco-dynamic-reachable-app-libs.txt" > "${DIR}/${b}-jacoco-dynamic-reachable-app.txt"

    # 4. The driver's entry points.
    python3 "${ROOT}/generate-dacapo-entry-points.py" "${DIR}/${b}-deps.jar" "${driver}" \
        "${DIR}/${b}-entry-points.txt" "${b}" || { status=1; continue; }

    printf '%-10s tamiflex %6d lines; jacoco %6d methods, %6d in the app; %d entry points\n' "${b}" \
        "$(wc -l < "${DIR}/${b}-tamiflex.log")" \
        "$(wc -l < "${DIR}/${b}-jacoco-dynamic-reachable-app-libs.txt")" \
        "$(wc -l < "${DIR}/${b}-jacoco-dynamic-reachable-app.txt")" \
        "$(grep -vc '^#' "${DIR}/${b}-entry-points.txt")"
done
exit ${status}
