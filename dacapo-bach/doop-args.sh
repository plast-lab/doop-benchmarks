#!/usr/bin/env bash
# Doop arguments for a DaCapo 9.12 (Bach) benchmark: the program as DaCapo runs
# it, from its harness (Harness, in the benchmark's jar), with every main() of the
# program also an entry point (--discover-main-methods). The harness creates the
# benchmark's driver reflectively from its config: the TamiFlex log resolves
# that, and the entry points file keeps the driver reachable without the log.
# TAMIFLEX_SIZE=small|large|huge|default picks another log (default: <bench>-tamiflex.log).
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
ARGS=(-i "${DIR}/${BENCH}.jar" -l "${DIR}/${BENCH}-deps.jar"
      --main Harness --discover-main-methods
      --entry-points "${DIR}/${BENCH}-entry-points.txt"
      --regex "${REGEX}" --platform "${PLATFORM:-java_8}")
if [ "${TAMIFLEX}" = 1 ]; then
    LOG="${DIR}/${BENCH}-tamiflex${TAMIFLEX_SIZE:+-${TAMIFLEX_SIZE}}.log"
    if [ ! -f "${LOG}" ]; then
        SIZES="$(cd "${DIR}" && ls "${BENCH}"-tamiflex-*.log 2>/dev/null | sed "s/^${BENCH}-tamiflex-//; s/\.log$//" | tr '\n' ' ' || true)"
        echo "No TamiFlex log ${LOG}: ${BENCH} has the default log${SIZES:+ and TAMIFLEX_SIZE=${SIZES% }}." >&2
        exit 1
    fi
    ARGS+=(--tamiflex "${LOG}")
fi
echo "${ARGS[@]}"
