# make install          a Release build of the iOS app on your iPhone or iPad: it lists the paired devices and asks
#                       (DEVICE=<id, name or all>, CONFIG=Debug, LAUNCH=0, TEAM=<team id>; scripts/ios-install)
#
# make testflight       the iOS app to App Store Connect and TestFlight: VERSION=<x.y.z> (UPLOAD=0 builds only;
#                       scripts/ios-testflight)
#
# The Mac app keeps build-release.sh.

IOS_PROJECT := vcdr-ios/vcdr-ios.xcodeproj
IOS_SCHEME  := vcdr-ios
include scripts/ios-install.mk
include scripts/ios-testflight.mk
