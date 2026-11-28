#!/usr/bin/env bash
# Doop arguments for a DaCapo Chopin benchmark: the program as DaCapo runs it,
# from its harness (Harness, in harness/dacapo-harness.jar, with the benchmark's
# driver in <bench>/harness/), with every main() of the program also an entry
# point (--discover-main-methods). The harness creates the benchmark's driver
# reflectively from its config: the TamiFlex log resolves that, and the entry
# points file keeps the driver reachable without the log.
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
usage() {
    echo "Usage: $(basename "$0") BENCHMARK [--no-tamiflex]" >&2
    echo "Prints the Doop arguments that analyze BENCHMARK of this suite, e.g." >&2
    echo "  ./doop -a context-insensitive \$($0 BENCHMARK)" >&2
    echo "Benchmarks: $(tail -n +2 "${DIR}/app-regexes.csv" | cut -d, -f1 | tr '\n' ' ')" >&2
    exit 1
}
[ $# -ge 1 ] || usage
BENCH="$1"
TAMIFLEX=1
[ "${2:-}" = "--no-tamiflex" ] && TAMIFLEX=0
REGEX="$(awk -F, -v b="${BENCH}" 'NR > 1 && $1 == b { print $2 }' "${DIR}/app-regexes.csv")"
[ -n "${REGEX}" ] || usage
# The TamiFlex log was recorded on the JDK in its name (25 for most; 11 or 17 for
# benchmarks that do not run on 25): analyze on that Java platform.
LOG="$(ls "${DIR}/${BENCH}/${BENCH}"-tamiflex-default-jdk*.log | head -1)"
JDK="$(basename "${LOG}" .log | sed 's/.*-jdk//')"
ARGS=(-i "${DIR}/${BENCH}/app" -i "${DIR}/${BENCH}/harness/${BENCH}-harness.jar" -i "${DIR}/harness/dacapo-harness.jar")
[ -d "${DIR}/${BENCH}/libs" ] && ARGS+=(-l "${DIR}/${BENCH}/libs")
ARGS+=(-l "${DIR}/harness/libs"
       --main Harness --discover-main-methods
       --entry-points "${DIR}/${BENCH}/harness/${BENCH}-entry-points.txt"
       --regex "${REGEX}" --platform "${PLATFORM:-java_${JDK}}")
[ "${TAMIFLEX}" = 1 ] && ARGS+=(--tamiflex "${LOG}")
echo "${ARGS[@]}"
