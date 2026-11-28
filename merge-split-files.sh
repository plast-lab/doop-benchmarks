#!/usr/bin/env bash

# Rebuilds the files that are stored in this repository in parts (files larger
# than GitHub allows, see split-large-files.sh): for every FILE.part-00, joins
# FILE.part-* into FILE and checks it against FILE.sha256.
#
# Run it once after cloning (and after pulling new parts). Files that are
# already complete are left alone.
#
# Usage: merge-split-files.sh

set -euo pipefail
cd "$(dirname "$0")"

status=0
while IFS= read -r FIRST; do
    FILE="${FIRST%.part-00}"
    DIR="$(dirname "${FILE}")"
    NAME="$(basename "${FILE}")"
    if [ -f "${FILE}" ] && (cd "${DIR}" && sha256sum --quiet -c "${NAME}.sha256" > /dev/null 2>&1); then
        echo "Up to date: ${FILE}"
        continue
    fi
    echo "Merging: ${FILE}"
    cat "${FILE}".part-* > "${FILE}.tmp"
    mv "${FILE}.tmp" "${FILE}"
    if (cd "${DIR}" && sha256sum --quiet -c "${NAME}.sha256"); then
        echo "  OK"
    else
        echo "  ERROR: checksum mismatch for ${FILE}" >&2
        status=1
    fi
done < <(find . -path ./.git -prune -o -type f -name '*.part-00' -print | sort)

exit ${status}
