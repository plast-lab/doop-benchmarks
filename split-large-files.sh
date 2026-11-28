#!/usr/bin/env bash

# For whoever populates this repository: splits every file larger than GitHub's
# per-file limit into parts that can be committed without Git LFS.
#
#   FILE -> FILE.part-00, FILE.part-01, ...  (90 MB each)
#           FILE.sha256                      (checksum of the whole file)
#
# The whole FILE is listed in .gitignore; commit the parts and the checksum.
# Users rebuild the files with merge-split-files.sh.
#
# Usage: split-large-files.sh [FILE...]   (no arguments: every file over 95 MB)

set -euo pipefail
cd "$(dirname "$0")"

PART_SIZE=90M

if [ "$#" -gt 0 ]; then
    FILES=("$@")
else
    mapfile -t FILES < <(find . -path ./.git -prune -o -type f -size +95M ! -name '*.part-*' -print | sed 's|^\./||' | sort)
fi

for FILE in "${FILES[@]}"; do
    echo "Splitting ${FILE}"
    rm -f "${FILE}".part-*
    split -b "${PART_SIZE}" -d "${FILE}" "${FILE}.part-"
    (cd "$(dirname "${FILE}")" && sha256sum "$(basename "${FILE}")" > "$(basename "${FILE}").sha256")
    grep -qxF "/${FILE}" .gitignore 2>/dev/null || echo "/${FILE}" >> .gitignore
    ls -l "${FILE}".part-*
done
