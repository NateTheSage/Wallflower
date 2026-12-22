#!/bin/bash
# Builds the app unsigned in Debug and keeps the full log in build.log. Prints errors and the
# result; exits non-zero unless the build succeeded.
set -o pipefail
xcodebuild build \
  -project Wallflower.xcodeproj \
  -scheme Wallflower \
  -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  > build.log 2>&1
status=$?
grep -E "error:|BUILD (SUCCEEDED|FAILED)" build.log | sort -u | head -200
if [ $status -ne 0 ] || ! grep -q "BUILD SUCCEEDED" build.log; then
  echo "The app build failed. The full log is kept with this run as an artifact."
  exit 1
fi
