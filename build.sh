#!/bin/zsh
# Builds BarBuddy and installs it in the main Applications folder, or at the path given.
# Build files live outside Documents, because iCloud can interfere with app signing.
set -e
cd "${0:A:h}"
work=~/Library/Caches/BarBuddy-app
app=${1:-/Applications/BarBuddy.app}
swift build -c release --product BarBuddy --scratch-path "$work"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Icon/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp Info.plist "$app/Contents/Info.plist"
cp "$(swift build -c release --product BarBuddy --scratch-path "$work" --show-bin-path)/BarBuddy" "$app/Contents/MacOS/BarBuddy.new"
# Debugging labels are over half the size, and nothing uses them. The copy in the build folder keeps its own.
strip -x "$app/Contents/MacOS/BarBuddy.new"
mv -f "$app/Contents/MacOS/BarBuddy.new" "$app/Contents/MacOS/BarBuddy"
codesign --force --sign - "$app"
echo "Installed $app"
