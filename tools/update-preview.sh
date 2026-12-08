#!/bin/bash
# Updates the shareable preview link (demo data) with the app as it is on this computer:
#   https://bethel-prayer-house-eb47e--demo-c0zq1n7m.web.app/?start=home&member=1
# Run from anywhere in the project:  bash tools/update-preview.sh
# Each run also renews the link for another 30 days.
set -e
cd "$(dirname "$0")/.."
# Stops if this computer doesn't have the newest code from GitHub (the preview would be old).
git fetch -q origin main
if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
  echo "This folder isn't on the newest main. Run:  git checkout main && git pull   then try again."
  exit 1
fi
STAMP="$(date '+%b %e, %l:%M %p' | tr -s ' ') · $(git rev-parse --short HEAD)"
echo "1/2 Building the web version ($STAMP)…"
flutter build web --release --no-tree-shake-icons --dart-define=BUILD_STAMP="$STAMP"
echo "2/2 Uploading to the preview link…"
# Firebase only uploads folders inside backend/, so copy the build there first.
rm -rf backend/hosting-public
cp -R build/web backend/hosting-public
cd backend
firebase hosting:channel:deploy demo --only app --expires 30d --project bethel-prayer-house-eb47e
echo "Done ($STAMP). Open it in a private window (or refresh twice) so the browser doesn't show its old copy:"
echo "  https://bethel-prayer-house-eb47e--demo-c0zq1n7m.web.app/?start=home&member=1"
