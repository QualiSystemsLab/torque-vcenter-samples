#!/usr/bin/env bash
# Wait until the nested ESXi host answers on HTTPS and accepts the root login.
# Inputs: ESXI_IP, ESXI_ROOT_PASSWORD, TIMEOUT_MINUTES (default 20).
# Output: writes "export esxi_version=... esxi_url=..." to $OUTPUTS_FILE.
set -uo pipefail

[ -n "${ESXI_IP:-}" ] || { echo "ESXI_IP is empty - the VM never reported an IP"; exit 1; }
DEADLINE=$(( $(date +%s) + ${TIMEOUT_MINUTES:-20} * 60 ))

# 1. The web UI answers.
until curl -sk -o /dev/null -m 10 -w '%{http_code}' "https://$ESXI_IP/ui/" | grep -qE '^(200|30[0-9])$'; do
  [ "$(date +%s)" -lt "$DEADLINE" ] || { echo "ESXi at $ESXI_IP did not answer on https within ${TIMEOUT_MINUTES:-20} minutes"; exit 1; }
  echo "waiting for https://$ESXI_IP/ui/ ..."; sleep 20
done
echo "https://$ESXI_IP/ui/ answers"

# 2. The root password works (vSphere API login) and report the version.
BODY=$(cat <<EOF
<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:urn="urn:vim25"><soapenv:Body>
<urn:RetrieveServiceContent><urn:_this type="ServiceInstance">ServiceInstance</urn:_this></urn:RetrieveServiceContent>
</soapenv:Body></soapenv:Envelope>
EOF
)
ABOUT=$(curl -sk -m 20 -H 'Content-Type: text/xml' -H 'SOAPAction: urn:vim25/7.0' -d "$BODY" "https://$ESXI_IP/sdk")
VERSION=$(echo "$ABOUT" | grep -oE '<fullName>[^<]+' | head -1 | sed 's/<fullName>//')

LOGIN=$(cat <<EOF
<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:urn="urn:vim25"><soapenv:Body>
<urn:Login><urn:_this type="SessionManager">ha-sessionmgr</urn:_this><urn:userName>root</urn:userName><urn:password>$(printf '%s' "$ESXI_ROOT_PASSWORD" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')</urn:password></urn:Login>
</soapenv:Body></soapenv:Envelope>
EOF
)
if curl -sk -m 20 -H 'Content-Type: text/xml' -H 'SOAPAction: urn:vim25/7.0' -d "$LOGIN" "https://$ESXI_IP/sdk" | grep -q '<returnval>'; then
  echo "root login OK - $VERSION"
else
  echo "ESXi answers, but the root login failed"; exit 1
fi

{ echo "export esxi_version='${VERSION:-unknown}'"; echo "export esxi_url='https://$ESXI_IP/ui/'"; } >> "${OUTPUTS_FILE:-/dev/null}"
