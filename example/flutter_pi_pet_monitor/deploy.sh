#!/bin/sh
# Builds the app for flutter-pi and copies it to the Raspberry Pi:
#
#   ./deploy.sh [user@host] [remote directory]
#
# PICAM_CPU=pi3 for a Raspberry Pi 3, the default is pi4. See
# ../picam_demo_kit/tool/deploy_app.sh for what it needs and does.
set -e
cd "$(dirname "$0")"
../picam_demo_kit/tool/fetch_vision.sh objects
exec ../picam_demo_kit/tool/deploy_app.sh no "$@"
