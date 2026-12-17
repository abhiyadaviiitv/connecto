#!/bin/sh
set -eu

case "$CONFIGURATION" in
    *-branda|*-brandb|*-brandc) flavor=${CONFIGURATION##*-} ;;
    *) flavor=branda ;;
esac

source_plist="$SRCROOT/Firebase/$flavor/GoogleService-Info.plist"
destination="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/GoogleService-Info.plist"

if [ ! -f "$source_plist" ]; then
    rm -f "$destination"
    exit 0
fi

bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :BUNDLE_ID' "$source_plist")
if [ "$bundle_id" != "$PRODUCT_BUNDLE_IDENTIFIER" ]; then
    echo "error: Firebase configuration for $flavor does not match $PRODUCT_BUNDLE_IDENTIFIER." >&2
    exit 1
fi

cp "$source_plist" "$destination"
