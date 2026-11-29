#!/usr/bin/env bash
# Doop arguments for a DaCapo 23.11-MR2 (Chopin) benchmark: the program as DaCapo runs it, from its
# harness (--main Harness), with every main() of the program also an entry point
# (--discover-main-methods). The harness creates the benchmark's driver
# reflectively from its configuration: the TamiFlex log resolves that, and the
# entry points file keeps the driver reachable without the log. The jars, log and
# entry points are built by ../capture-dacapo.sh, on the Java build of java_21.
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
# The benchmark's own platform, where app-regexes.csv gives one (batik: java_8_oracle).
BENCH_PLATFORM="$(awk -F, -v b="${BENCH}" 'NR > 1 && $1 == b { print $3 }' "${DIR}/app-regexes.csv")"
ARGS=(-i "${DIR}/${BENCH}.jar" -l "${DIR}/${BENCH}-deps.jar"
      --main Harness --discover-main-methods
      --entry-points "${DIR}/${BENCH}-entry-points.txt"
      --regex "${REGEX}" --platform "${PLATFORM:-${BENCH_PLATFORM:-java_21}}")
[ "${TAMIFLEX}" = 1 ] && ARGS+=(--tamiflex "${DIR}/${BENCH}-tamiflex.log")
echo "${ARGS[@]}"
