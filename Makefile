# The commands to check every part of VCDR, and to install and upload the iOS app. build-release.sh releases the Mac app.
# make help prints each line that starts with ##, here and in the included files.

BUILD := build
COMMA := ,

.DEFAULT_GOAL := help
.PHONY: help local-check full-run
.PHONY: test-ios test-mac test-server test-site test-scripts test-evals build-ios build-mac build-server

## make help             this list
help:
	@sed -n 's/^## \{0,1\}//p' $(MAKEFILE_LIST)

## make local-check      the tests that the changed files need, posted to GitHub as the status local/checks
# GitHub runs no CI. The status belongs to HEAD (scripts/local_check.py), so commit, rebase and push first.
local-check:
	python3 -I scripts/local_check.py local/checks -- python3 -I scripts/pick-checks run

## make full-run PART=<part>
##                       all checks of ios, mac, server or site, also after a failure; docs/verify.md tells about it
FULL_ios    := test-scripts test-ios build-ios
FULL_mac    := test-scripts test-mac build-mac
FULL_server := test-scripts test-server build-server
FULL_site   := test-scripts test-site
full-run:
	@[ -n "$(FULL_$(PART))" ] || { echo "full-run: say which part: PART=ios, mac, server or site" >&2; exit 2; }
	@[ -z "$$(git status --porcelain)" ] || { echo "full-run: the checkout has changes that are not committed" >&2; exit 2; }
	@sha=$$(git rev-parse HEAD); $(MAKE) --keep-going $(FULL_$(PART)); result=$$?; \
	 if [ "$$(git rev-parse HEAD)" != "$$sha" ] || [ -n "$$(git status --porcelain)" ]; then \
	   echo "full-run: the checkout changed during the run, so the result says nothing" >&2; exit 2; fi; \
	 [ $$result = 0 ] && echo "full-run: $(PART) passed on $$sha" || { echo "full-run: $(PART) FAILED on $$sha" >&2; exit 1; }

## make test-ios         the unit tests on a simulator (SIMULATOR_UDID=<id>; without it, the one named iPhone 17)
## make test-mac         the unit tests of the Mac app. They overwrite the clipboard
## make test-server      gofmt, go vet and the Go tests
## make test-site        the links of the pages, and the appcast
## make test-scripts     the tests of scripts/pick-checks
## make test-evals       the tests of the eval scripts. They ask no model
## make build-ios        the Release build of the iOS app, its keyboard and its widgets for a device, not signed
## make build-mac        the Release build of the Mac app, in build/mac. build-release.sh makes the one that users get
## make build-server     the server, in build/vcdr-server

IOS_XCODE := xcodebuild -project vcdr-ios/vcdr-ios.xcodeproj -scheme vcdr-ios -derivedDataPath $(BUILD)/ios -quiet COMPILER_INDEX_STORE_ENABLE=NO
# A signature with no team and no entitlements needs no Apple account, and it keeps a test away from iCloud and the
# keychain of the user.
MAC_XCODE := xcodebuild -project vcdr-mac.xcodeproj -scheme vcdr-mac -derivedDataPath $(BUILD)/mac -quiet COMPILER_INDEX_STORE_ENABLE=NO \
  ARCHS=arm64 CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_ENTITLEMENTS= ENABLE_HARDENED_RUNTIME=NO

# $(call xcode_test,<name>,<xcodebuild and its arguments>): the log goes to a file, and scripts/test-result says what ran.
define xcode_test
	@rm -rf $(BUILD)/$(1).xcresult; mkdir -p $(BUILD)
	@echo "$@: started, the log is $(BUILD)/$(1)-test.log"
	@$(2) -resultBundlePath $(BUILD)/$(1).xcresult > $(BUILD)/$(1)-test.log 2>&1; result=$$?; \
	 python3 -I scripts/test-result $(BUILD)/$(1).xcresult $(BUILD)/$(1)-test.log && exit $$result
endef

# $(call xcode_build,<name>,<xcodebuild and its arguments>): the same for a build, whose warnings fill thousands of lines.
define xcode_build
	@mkdir -p $(BUILD)
	@echo "$@: started, the log is $(BUILD)/$(1)-build.log"
	@$(2) > $(BUILD)/$(1)-build.log 2>&1 && echo "$@: passed" || { grep 'error:' $(BUILD)/$(1)-build.log | sort -u; echo "$@: FAILED" >&2; exit 1; }
endef

test-ios:
	@$(if $(SIMULATOR_UDID),:,echo "SIMULATOR_UDID is not set: the tests share the simulator iPhone 17 with any other run on it." >&2)
	$(call xcode_test,ios,$(IOS_XCODE) test CODE_SIGN_IDENTITY=- \
	  -destination "$(if $(SIMULATOR_UDID),id=$(SIMULATOR_UDID),platform=iOS Simulator$(COMMA)name=iPhone 17)")

test-mac:
	$(call xcode_test,mac,$(MAC_XCODE) test -destination 'platform=macOS$(COMMA)arch=arm64')

test-server:
	@cd vcdr-server && wrong=$$(gofmt -l .) && [ -z "$$wrong" ] || { echo "gofmt -w these files: $$wrong" >&2; exit 1; }
	cd vcdr-server && go vet ./... && go test ./...

test-site:
	python3 -I scripts/check-site

test-scripts:
	python3 -I scripts/pick_checks_test.py

test-evals:
	cd evals && for file in */test_*.py; do python3 -B $$file || exit 1; done

build-ios:
	$(call xcode_build,ios,$(IOS_XCODE) build -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO)

build-mac:
	$(call xcode_build,mac,$(MAC_XCODE) build -configuration Release -destination 'platform=macOS$(COMMA)arch=arm64')

build-server:
	cd vcdr-server && go build -o ../$(BUILD)/vcdr-server .

IOS_PROJECT := vcdr-ios/vcdr-ios.xcodeproj
IOS_SCHEME  := vcdr-ios
IOS_PART    := ios
include scripts/ios-install.mk
include scripts/ios-testflight.mk
