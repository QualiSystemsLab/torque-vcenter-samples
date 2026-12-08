#!/usr/bin/env bash
# Create the "vcenter" input source in Torque. Blueprint inputs use it to show
# live dropdowns of datacenters, clusters, datastores, networks, templates,
# folders and datastore files. The source itself stores nothing: each blueprint
# input passes the agent, the credential and the resource type as overrides.
#
# Required environment variables:
#   TORQUE_TOKEN   Torque API token
# Optional:
#   TORQUE_URL     default https://portal.qtorque.io
#   SOURCE_NAME    default vcenter (the blueprints in this repo use "vcenter")
#   SPACES         comma-separated spaces allowed to use it; empty = all spaces
set -euo pipefail

TORQUE_URL="${TORQUE_URL:-https://portal.qtorque.io}"
SOURCE_NAME="${SOURCE_NAME:-vcenter}"
: "${TORQUE_TOKEN:?set TORQUE_TOKEN}"

BODY=$(SOURCE_NAME="$SOURCE_NAME" SPACES="${SPACES:-}" python3 - <<'EOF'
import json, os
spaces = [s.strip() for s in os.environ["SPACES"].split(",") if s.strip()]
overridable = {"value": None, "overridable": True}
fields = ["resource_type", "filter_datacenter", "filter_cluster", "filter_pattern",
          "datastore_name", "datacenter_name", "browse_path", "preliminary_wildcard_filter",
          "show_full_path", "show_datastore_space", "show_default_option",
          "default_option_text", "sort_by", "sort_order"]
details = {"type": "vcenter", "credential_name": None, "agent_name": None}
details.update({f: dict(overridable) for f in fields})
print(json.dumps({
    "name": os.environ["SOURCE_NAME"],
    "description": "vCenter inventory. Blueprints pass agent_name, credential_name and resource_type as overrides.",
    "details": details,
    "allowed_spaces": {"all_spaces": not spaces, "specific_spaces": spaces},
}))
EOF
)

curl -sS --fail-with-body -X POST "$TORQUE_URL/api/input_sources" \
  -H "Authorization: Bearer $TORQUE_TOKEN" -H "Content-Type: application/json" \
  --data-binary @- <<<"$BODY"
echo "Created input source '$SOURCE_NAME'."
