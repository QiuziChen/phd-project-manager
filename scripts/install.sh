#!/bin/bash
# Keep the original macOS install command working from any directory.
set -euo pipefail
exec "$(dirname "$0")/../macOS/scripts/install.sh" "$@"
