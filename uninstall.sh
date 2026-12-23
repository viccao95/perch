#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
exec /bin/bash Scripts/manage.sh uninstall "$@"
