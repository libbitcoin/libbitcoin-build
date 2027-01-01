#!/bin/bash
set -e

if [[ -z "${1:-}" ]]; then
    echo "Usage: $0 YEAR" >&2
    exit 1
fi

YEAR="$1"

find . -path '*/.git' -prune -o -type f -print0 |
    xargs -0 sed --in-place \
        -e "s/Copyright (c) 20\([0-9][0-9]\)-20[0-9][0-9] libbitcoin/Copyright (c) 20\1-${YEAR} libbitcoin/g"
