# make install          a Release build of the iOS app on your iPhone or iPad: it lists the paired devices and asks
#                       (DEVICE=<id, name or all>, CONFIG=Debug, LAUNCH=0, TEAM=<team id>; scripts/ios-install)
#
# The Mac app and the TestFlight build keep build-release.sh and build-release-ios.sh.

IOS_PROJECT := vcdr-ios/vcdr-ios.xcodeproj
IOS_SCHEME  := vcdr-ios
include scripts/ios-install.mk
