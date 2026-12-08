#!/usr/bin/env bash
# Create a vSphere credential in Torque (same as Credentials > Add > vSphere in the UI).
#
# Required environment variables:
#   TORQUE_TOKEN       Torque API token (Settings > Integrations > API tokens, or your user's token)
#   VCENTER_URL        https://vcenter.example.com   (keep the https:// prefix)
#   VCENTER_USER       e.g. svc-torque@vsphere.local
#   VCENTER_PASSWORD   prompted for when not set
# Optional:
#   TORQUE_URL         default https://portal.qtorque.io
#   CREDENTIAL_NAME    default vcenter
#   SPACES             comma-separated spaces allowed to use it; empty = all spaces
#   VALIDATE_CERT      true|false (default false - accept a self-signed vCenter certificate)
set -euo pipefail

TORQUE_URL="${TORQUE_URL:-https://portal.qtorque.io}"
CREDENTIAL_NAME="${CREDENTIAL_NAME:-vcenter}"
: "${TORQUE_TOKEN:?set TORQUE_TOKEN}" "${VCENTER_URL:?set VCENTER_URL}" "${VCENTER_USER:?set VCENTER_USER}"
if [ -z "${VCENTER_PASSWORD:-}" ]; then read -rsp "vCenter password for $VCENTER_USER: " VCENTER_PASSWORD; echo; fi
case "$VCENTER_URL" in https://*|http://*) ;; *) VCENTER_URL="https://$VCENTER_URL" ;; esac

BODY=$(CREDENTIAL_NAME="$CREDENTIAL_NAME" VCENTER_URL="$VCENTER_URL" VCENTER_USER="$VCENTER_USER" \
       VCENTER_PASSWORD="$VCENTER_PASSWORD" SPACES="${SPACES:-}" VALIDATE_CERT="${VALIDATE_CERT:-false}" python3 - <<'EOF'
import json, os
spaces = [s.strip() for s in os.environ["SPACES"].split(",") if s.strip()]
print(json.dumps({
    "name": os.environ["CREDENTIAL_NAME"],
    "description": "vCenter " + os.environ["VCENTER_URL"],
    "cloud_type": "vsphere",
    "cloud_identifier": os.environ["VCENTER_URL"],
    "credential_data": {
        "type": "vsphere__basic",
        "server": os.environ["VCENTER_URL"],
        "user": os.environ["VCENTER_USER"],
        "password": os.environ["VCENTER_PASSWORD"],
        "validate_certificate": os.environ["VALIDATE_CERT"].lower() == "true",
    },
    "allowed_space_names": spaces,
    "all_spaces_allowed": not spaces,
}))
EOF
)

curl -sS --fail-with-body -X POST "$TORQUE_URL/api/settings/credentialstore" \
  -H "Authorization: Bearer $TORQUE_TOKEN" -H "Content-Type: application/json" \
  --data-binary @- <<<"$BODY"
echo "Created vSphere credential '$CREDENTIAL_NAME'."
