#!/bin/bash
# Copies the offline CPython standard library into CheckSub.app/Contents/Resources/python.
# libpython3.13.dylib is embedded and signed by the "Embed Frameworks" phase.
set -euo pipefail
runtime="$PROJECT_DIR/Runtime/macOS"
library="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/python/lib"
mkdir -p "$library"
rsync -a --delete --exclude='.keep' "$runtime/python/lib/" "$library/"
cp "$runtime/LICENSE.txt" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/python/LICENSE.txt"

resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
mkdir -p "$resources/licenses/python"
rsync -a "$runtime/licenses/" "$resources/licenses/python/"
cp "$PROJECT_DIR/LICENSE" "$PROJECT_DIR/THIRD_PARTY_NOTICES.md" "$resources/licenses/"
cp "$PROJECT_DIR/Vendor/LunaSVG/plutovg/source/FTL.TXT" "$resources/licenses/"
