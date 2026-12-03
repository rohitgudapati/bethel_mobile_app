#!/bin/bash
# Updates the LIVE test link: the web app with the REAL Firebase data and real accounts.
# Admins see Church admin there, exactly like the phone app. Share it only with trusted testers.
# Everything done there is real (prayer requests, admin changes). The security rules protect it
# the same way as the phone app.
#
# Run from anywhere in the project:  bash tools/update-live-link.sh
# Each run renews the link for another 30 days.
#
# One time, after the first run: add the link's address (without https://) in
#   Firebase console › Authentication › Settings › Authorized domains
# so Google, email and phone sign-in work there.
set -e
cd "$(dirname "$0")/.."
git fetch -q origin main
if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
  echo "This folder isn't on the newest main. Run:  git checkout main && git pull   then try again."
  exit 1
fi
STAMP="$(date '+%b %e, %l:%M %p' | tr -s ' ') · $(git rev-parse --short HEAD) · live"
echo "1/2 Building the live web app ($STAMP)…"
flutter build web --release --no-tree-shake-icons --dart-define=BACKEND=firebase --dart-define=BUILD_STAMP="$STAMP"
echo "2/2 Uploading to the live test link…"
rm -rf backend/hosting-public
cp -R build/web backend/hosting-public
cd backend
firebase hosting:channel:deploy live-test --expires 30d --project bethel-prayer-house-eb47e
echo "Done ($STAMP). Open the link above in a private window (or refresh twice)."
echo "First time only: add that address in Firebase › Authentication › Settings › Authorized domains."
