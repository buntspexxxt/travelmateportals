#!/bin/sh
# SCRIPT_VERSION="1.0.0"

trap 'rm -f "$COOKIE_FILE" "$HTML_OUT"' EXIT
COOKIE_FILE=$(mktemp)
HTML_OUT=$(mktemp)
LOG_FILE="/tmp/portal_log.txt"
USER_AGENT="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

echo "Waiting for network..." | tee -a "$LOG_FILE"
i=1
while [ $i -le 20 ]; do
    if ip route | grep -q default && nslookup neverssl.com >/dev/null 2>&1; then
        echo "Network ready." | tee -a "$LOG_FILE"
        break
    fi
    sleep 2
    i=$((i + 1))
done

echo "Fetching initial login page to get cookies and tokens..." | tee -a "$LOG_FILE"
# Capture the initial redirect page to get the 'identity' and 'mac' values embedded in the page
curl -k -A "$USER_AGENT" -c "$COOKIE_FILE" -o "$HTML_OUT" "http://neverssl.com" > /dev/null 2>&1

# Extract required values from the HTML using sed (POSIX compliant)
# Looking for inputs like name="identity" or mac values in the hidden comment/tags
IDENTITY=$(sed -n 's/.*name="identity" value="\([^"]*\)".*/\1/p' "$HTML_OUT" | head -n 1)
USER_MAC=$(cat /sys/class/net/$(ip route | grep default | awk '{print $5}')/address | tr '[:lower:]' '[:upper:]')

# Fallback if identity not found
[ -z "$IDENTITY" ] && IDENTITY="$USER_MAC"

# Construct the base64 payload as per the JS in the portal
PAYLOAD="user_mac=$USER_MAC&mac=$IDENTITY"
RES_VAL=$(echo -n "$PAYLOAD" | openssl base64 | tr -d '
' | sed "s/\r//g")

echo "Submitting login form to portal..." | tee -a "$LOG_FILE"
# Submit to the form action detected (https://go.meinwlan.com)
RESPONSE_CODE=$(curl -k -A "$USER_AGENT" -b "$COOKIE_FILE" -w "%{http_code}" -o /dev/null -m 15 -G "https://go.meinwlan.com" \
  --data-urlencode "res=$RES_VAL" \
  --data-urlencode "auth=https://login.meinwlan.com/login")

echo "HTTP Response from submission: $RESPONSE_CODE" | tee -a "$LOG_FILE"

echo "Verifying real Internet connectivity..." | tee -a "$LOG_FILE"
i=1
while [ $i -le 10 ]; do
    CHECK_CODE=$(curl -k -s -o /dev/null -w "%{http_code}" -m 8 "http://connectivitycheck.gstatic.com/generate_204")
    if [ "$CHECK_CODE" = "204" ] || [ "$CHECK_CODE" = "200" ]; then
        echo "SUCCESS: Internet connection verified!" | tee -a "$LOG_FILE"
        exit 0
    fi
    echo "Attempt $i: Checking connectivity... (Code: $CHECK_CODE)" | tee -a "$LOG_FILE"
    sleep 4
    i=$((i + 1))
done

echo "ERROR: Could not verify internet connectivity." | tee -a "$LOG_FILE"
exit 1