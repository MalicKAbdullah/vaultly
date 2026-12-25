#!/usr/bin/env bash
# Fails if an APK asks for a permission that is not on the list below. A
# plugin's manifest merges its permissions in unless the app's removes them.
#
# Usage: verify-apk-permissions.sh <apk>...
# Needs ANDROID_HOME, for aapt2.
set -euo pipefail

[ $# -ge 1 ] || { echo "usage: $0 <apk>..." >&2; exit 2; }
aapt2=$(ls "$ANDROID_HOME"/build-tools/*/aapt2 | sort -V | tail -1)

# Declared by Vaultly, each with its reason in AndroidManifest.xml.
# USE_FINGERPRINT (androidx.biometric) and VIBRATE (notifications) serve
# unlock and reminders on old Android versions. The last is androidx.core's
# private permission, which guards the app's own receivers.
allowed='android.permission.CAMERA
android.permission.CHANGE_WIFI_MULTICAST_STATE
android.permission.INTERNET
android.permission.POST_NOTIFICATIONS
android.permission.REQUEST_INSTALL_PACKAGES
android.permission.USE_BIOMETRIC
android.permission.USE_FINGERPRINT
android.permission.VIBRATE
dev.abdullah.vaultkey.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'
failed=0

for apk in "$@"; do
  permissions=$("$aapt2" dump permissions "$apk")
  requested=$(sed -n "s/^uses-permission[^:]*: name='\([^']*\)'.*/\1/p" <<<"$permissions" | sort -u)
  echo "== $apk"
  echo "$requested"
  while read -r permission; do
    if [ -n "$permission" ] && ! grep -qxF "$permission" <<<"$allowed"; then
      echo "::error::$apk asks for $permission, which is not on the list"
      failed=1
    fi
  done <<<"$requested"
done
exit "$failed"
