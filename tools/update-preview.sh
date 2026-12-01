#!/bin/bash
# Updates the shareable preview link (demo data) with the app as it is on this computer:
#   https://bethel-prayer-house-eb47e--demo-c0zq1n7m.web.app/?start=home&member=1
# Run from anywhere in the project:  bash tools/update-preview.sh
# Each run also renews the link for another 30 days.
set -e
cd "$(dirname "$0")/.."
echo "1/2 Building the web version…"
flutter build web --release --no-tree-shake-icons
echo "2/2 Uploading to the preview link…"
# Firebase only uploads folders inside backend/, so copy the build there first.
rm -rf backend/hosting-public
cp -R build/web backend/hosting-public
cd backend
firebase hosting:channel:deploy demo --expires 30d --project bethel-prayer-house-eb47e
echo "Done. Open: https://bethel-prayer-house-eb47e--demo-c0zq1n7m.web.app/?start=home&member=1"
