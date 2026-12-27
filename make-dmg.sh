#!/bin/zsh
# Builds BarBuddy and packs it in a disk image people can download: ./make-dmg.sh  (writes ~/Library/Caches/BarBuddy-dmg/BarBuddy.dmg)
set -e
cd "${0:A:h}"
work=~/Library/Caches/BarBuddy-dmg
rm -rf "$work"; mkdir -p "$work/disk/.background"
zsh build.sh "$work/disk/BarBuddy.app"
ln -s /Applications "$work/disk/Applications"
swift Installer/Background.swift "$work/disk/.background/background.tiff"
hdiutil create -quiet -volname BarBuddy -srcfolder "$work/disk" -fs HFS+ -format UDRW -size 40m "$work/draft.dmg"
mount=$(hdiutil attach -nobrowse -noautoopen "$work/draft.dmg" | sed -n 's|.*\(/Volumes/.*\)|\1|p')
swift Installer/Layout.swift "$mount"
rm -rf "$mount/.fseventsd"
sync; hdiutil detach -quiet "$mount"
hdiutil convert -quiet "$work/draft.dmg" -format ULFO -o "$work/BarBuddy.dmg"
rm -rf "$work/draft.dmg" "$work/disk"
hdiutil verify -quiet "$work/BarBuddy.dmg"
echo "Made $work/BarBuddy.dmg"
