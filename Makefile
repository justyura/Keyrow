APP      := Keyrow
PROJECT  := $(APP).xcodeproj
BUILD    := build
PRODUCT  := $(BUILD)/Build/Products/Release/$(APP).app
INSTALL  := $(HOME)/Applications
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# Optional, untracked: `TEAM := ABCDE12345` signs with your Apple Development certificate. A stable
# signature keeps the Accessibility permission across rebuilds; ad-hoc builds need it granted again.
-include Local.mk
ifneq ($(TEAM),)
SIGN_FLAGS := DEVELOPMENT_TEAM=$(TEAM) CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development"
endif

# `make build|install|release VERSION=x.y.z` stamps that version into the app (CFBundleShortVersionString,
# shown in About); without it the build keeps project.yml's MARKETING_VERSION. Only a command-line VERSION
# counts, so a stray VERSION in the environment never changes what About shows.
ifeq ($(origin VERSION),command line)
VERSION_FLAGS := MARKETING_VERSION=$(VERSION)
endif

.PHONY: project build debug install run clean release test

project:
	xcodegen generate

build: project
	@# The shell opens build.log before xcodebuild runs, so build/ must exist (fresh clone, after make clean).
	@mkdir -p $(BUILD)
	@xcodebuild -project $(PROJECT) -scheme $(APP) -configuration Release -derivedDataPath $(BUILD) $(SIGN_FLAGS) $(VERSION_FLAGS) build > $(BUILD)/build.log 2>&1 \
		|| { grep -E "error:" $(BUILD)/build.log || tail -n 30 $(BUILD)/build.log; echo "** BUILD FAILED ** (full log: $(BUILD)/build.log)"; exit 1; }
	@echo "** BUILD SUCCEEDED **"

# Non-invasive logic checks: never starts the app, taps events, posts notifications or synthesises input.
test: build
	$(PRODUCT)/Contents/MacOS/$(APP) --selftest

debug: project
	xcodebuild -project $(PROJECT) -scheme $(APP) -configuration Debug -derivedDataPath $(BUILD) $(SIGN_FLAGS) build | grep -E "error:|BUILD" || true

install: build
	-pkill -x $(APP)
	@while pgrep -x $(APP) >/dev/null; do sleep 0.2; done
	mkdir -p $(INSTALL)
	rm -rf $(INSTALL)/$(APP).app
	cp -R $(PRODUCT) $(INSTALL)/
	@# Only the installed copy should be known to Launch Services (Spotlight, Login Items, Open With).
	@$(LSREGISTER) -u $(PRODUCT) >/dev/null 2>&1 || true
	@rm -rf $(PRODUCT) $(PRODUCT).dSYM
	@$(LSREGISTER) -f $(INSTALL)/$(APP).app >/dev/null 2>&1 || true
	@sleep 1; open $(INSTALL)/$(APP).app || (sleep 2; open $(INSTALL)/$(APP).app)

run: install

clean:
	rm -rf $(BUILD) $(PROJECT)

# Zip the Release build for a GitHub release: make release VERSION=0.2.0
# The app is built with that version, and v$(VERSION) is tagged at HEAD and pushed before publishing, so a
# re-release moves GitHub's tag too and the release's source always matches its zip.
release:
	@echo "$(VERSION)" | grep -Eq '^[0-9]+(\.[0-9]+){0,2}$$' || { echo "usage: make release VERSION=x.y.z"; exit 1; }
	@test -z "$$(git status --porcelain)" || { echo "release: commit or stash your changes first, so the tagged source matches the build"; git status --short; exit 1; }
	@# Ad-hoc, whatever Local.mk says: a certificate's name and email must not ship in public zips.
	@$(MAKE) --no-print-directory build VERSION=$(VERSION) TEAM=
	@test "$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' $(PRODUCT)/Contents/Info.plist)" = "$(VERSION)" \
		|| { echo "release: $(PRODUCT) is not stamped $(VERSION)"; exit 1; }
	@rm -f $(BUILD)/Keyrow.zip
	@ditto -c -k --keepParent $(PRODUCT) $(BUILD)/Keyrow.zip
	@# gh refuses a tag that exists only locally, and only a pushed tag moves the release's source on a re-release.
	@git tag -f v$(VERSION)
	@git push -f origin refs/tags/v$(VERSION)
	@if gh release view v$(VERSION) >/dev/null 2>&1; then \
		gh release upload v$(VERSION) $(BUILD)/Keyrow.zip --clobber; \
	else \
		gh release create v$(VERSION) $(BUILD)/Keyrow.zip --verify-tag --title "Keyrow $(VERSION)" --notes "Keyrow $(VERSION)"; \
	fi
	@echo "released v$(VERSION)"
