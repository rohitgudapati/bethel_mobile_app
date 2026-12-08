#!/bin/bash
# Builds Bethel Admin (the web admin, live data) and puts it online:
#   https://bethel-prayer-house-admin.web.app   (later: admin.bethelprayerhouse.org)
# Run from anywhere in the project:  bash tools/update-admin.sh
set -e
cd "$(dirname "$0")/.."
# Stops if this computer doesn't have the newest code from GitHub (it would upload an old admin).
git fetch -q origin main
if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
  echo "This folder isn't on the newest main. Run:  git checkout main && git pull   then try again."
  exit 1
fi
STAMP="$(date '+%b %e, %l:%M %p' | tr -s ' ') · $(git rev-parse --short HEAD)"
echo "1/2 Building Bethel Admin ($STAMP)…"
flutter build web --release -t lib/main_admin.dart --no-tree-shake-icons \
  --dart-define=BACKEND=firebase --dart-define=BUILD_STAMP="$STAMP" -o build/admin_web
echo "2/2 Uploading…"
# Firebase only uploads folders inside backend/, so copy the build there first.
rm -rf backend/admin-public
cp -R build/admin_web backend/admin-public
cd backend
firebase deploy --only hosting:admin --project bethel-prayer-house-eb47e
echo "Done ($STAMP): https://bethel-prayer-house-admin.web.app"
