#!/usr/bin/env bash
# Runs NextDNS sync, AllDebrid 2-way sync, and AllDebrid magnet export in sequence.
set -euo pipefail
sync-nextdns
sync-alldebrid
upload-magnet
