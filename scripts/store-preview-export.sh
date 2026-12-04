#!/bin/bash
# Export every localized store preview. / Експортувати всі мовні версії для магазину.
set -euo pipefail
exec python3 "$(dirname "$0")/store-preview-encode.py" "$@"
