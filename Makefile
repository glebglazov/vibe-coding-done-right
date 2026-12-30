# The commands of the iOS app. The Mac app keeps build-release.sh.
# make help prints each line that starts with ##, here and in the included files.

.DEFAULT_GOAL := help
.PHONY: help

## make help             this list
help:
	@sed -n 's/^## \{0,1\}//p' $(MAKEFILE_LIST)

IOS_PROJECT := vcdr-ios/vcdr-ios.xcodeproj
IOS_SCHEME  := vcdr-ios
include scripts/ios-install.mk
include scripts/ios-testflight.mk
