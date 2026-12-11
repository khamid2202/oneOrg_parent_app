#!/bin/bash
# Gives GitHub the three secrets the Android release workflow needs.
# Usage: tool/set_release_secrets.sh path/to/service-account-key.json
# Prints no secret values. Needs `gh auth login` first.
set -euo pipefail

key="${1:?Give the path to the service account JSON key}"
cd "$(dirname "$0")/.." && root="$PWD" && cd - >/dev/null
repo=khamid2202/oneOrg_parent_app

for file in "$key" "$root/android/key.properties" "$root/android/upload-keystore.jks"; do
  [ -s "$file" ] || { echo "Missing file: $file" >&2; exit 1; }
done
grep -q '"type": *"service_account"' "$key" || { echo "$key is not a service account key" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Run gh auth login first" >&2; exit 1; }

gh secret set ANDROID_KEY_PROPERTIES --repo "$repo" < "$root/android/key.properties"
base64 -i "$root/android/upload-keystore.jks" | gh secret set ANDROID_KEYSTORE_BASE64 --repo "$repo"
gh secret set PLAY_SERVICE_ACCOUNT_JSON --repo "$repo" < "$key"
echo "Done. Now delete the key file or move it to your password manager: $key"
