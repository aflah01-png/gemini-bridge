#!/usr/bin/env bash

set -o pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd) || exit 1
cd "$SCRIPT_DIR" || exit 1

step() {
    printf '\n[%s/5] %s\n' "$1" "$2"
}

fail() {
    printf '\nSetup stopped: %s\n' "$1"
    exit 1
}

printf 'gemini-bridge setup\n'
printf 'This deploys the Worker to YOUR Cloudflare account and stores your Gemini key there as a secret.\n'
printf 'Note: running this again later creates a NEW access token, so you would need to update the connector URL in Claude.\n'
printf 'Continue? (y/n) '
IFS= read -r go
case "$go" in
    [yY]*) ;;
    *) exit 0 ;;
esac

step 1 "Checking Node.js"
if ! command -v npx >/dev/null 2>&1; then
    printf "Node.js is not installed. It is needed to run Cloudflare's deploy tool.\n"
    printf 'Install Node.js LTS from https://nodejs.org, then run ./setup.sh again.\n'
    exit 1
fi
printf 'Found Node.js %s\n' "$(node --version)"

step 2 "Gemini API key"
printf 'Get one at https://aistudio.google.com (click Get API key).\n'
printf 'Nothing will show on screen when you paste it. That is normal.\n'
IFS= read -r -s -p "Paste your Gemini API key and press Enter: " key
printf '\n'
if [ -z "$key" ]; then
    fail "no key was entered."
fi

step 3 "Signing in to Cloudflare (a browser window will open, approve it there)"
npx --yes wrangler login || fail "Cloudflare sign-in did not complete."

step 4 "Deploying the Worker"
printf "If Cloudflare asks you to pick a workers.dev subdomain, choose any name.\n"
npx --yes wrangler deploy || fail "deploy failed. Read the message above."

step 5 "Storing secrets and testing"
token=$(openssl rand -hex 20) || fail "could not generate an access token."
printf '%s\n' "$key" | npx --yes wrangler secret put GEMINI_API_KEY ||
    fail "could not store GEMINI_API_KEY."
unset key
printf '%s\n' "$token" | npx --yes wrangler secret put ACCESS_TOKEN ||
    fail "could not store ACCESS_TOKEN."

printf '\nScroll up to the deploy step and find your Worker address.\n'
printf 'It looks like: https://gemini-bridge.YOUR-NAME.workers.dev\n'
while :; do
    printf 'Paste that address: '
    IFS= read -r base
    while [ "${base%/}" != "$base" ]; do
        base=${base%/}
    done
    if [[ "$base" =~ ^https://[A-Za-z0-9.-]+\.workers\.dev$ ]]; then
        break
    fi
    printf "That doesn't look right. It should start with https:// and end with .workers.dev\n"
done
url="$base/mcp/$token"

printf 'Testing the connector (this can take a few seconds)...\n'
body='{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_gemini_models","arguments":{}}}'
ok=false
msg="The connector did not return a successful response."
i=0
while [ "$i" -lt 6 ] && [ "$ok" = false ]; do
    if response=$(curl --silent --show-error --max-time 30 \
        --header 'Content-Type: application/json' \
        --data "$body" "$url" 2>/dev/null); then
        if printf '%s' "$response" | grep -Eq '"result"[[:space:]]*:' &&
            ! printf '%s' "$response" | grep -Eq '"isError"[[:space:]]*:[[:space:]]*true'; then
            ok=true
        else
            msg="The connector returned an error response."
        fi
    else
        msg="Could not reach the connector."
    fi
    if [ "$ok" = false ]; then
        sleep 5
    fi
    i=$((i + 1))
done

printf '\n'
if [ "$ok" = true ]; then
    printf 'Success: the connector works and your Gemini key is valid.\n'
else
    printf 'The Worker is deployed, but the test did not pass yet.\n'
    printf 'Last message: %s\n' "$msg"
    printf 'If it says 404, check the address you pasted. Otherwise see Troubleshooting in SETUP.md.\n'
fi

printf '\nYour connector URL (treat it like a password):\n%s\n' "$url"
printf '\nLast step: in Claude, go to Settings > Connectors > Add custom connector.\n'
printf 'Name it Gemini, paste the URL, leave the OAuth fields empty and click Add.\n'
printf 'Save the URL in a password manager. This window will not show it again.\n'
printf '\nImage generation needs billing turned on in Google AI Studio. Text and YouTube work on the free tier.\n'
