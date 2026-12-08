# ─── Config ───────────────────────────────────────────────────────────────────
SHELL         := /bin/bash
# macOS ships GNU Make 3.81, which ignores .SHELLFLAGS. Bash turns on the options SHELLOPTS
# lists, so a failing xcodebuild fails its recipe even when piped into xcbeautify.
export SHELLOPTS := pipefail
DEVELOPER_DIR ?= $(shell xcode-select -p)
export DEVELOPER_DIR
SCHEME        = open-receipt
PROJECT       = open-receipt.xcodeproj
SIM_NAME      = $(or $(device),iPhone 17 Pro)
SIMULATOR     = platform=iOS Simulator,name=$(SIM_NAME),OS=latest
BUILD_DESTINATION = generic/platform=iOS Simulator
CONFIGURATION = $(if $(filter 1,$(release)),Release,Debug)
DEVICE_HUB     = $(DEVELOPER_DIR)/../Applications/DeviceHub.app
BUNDLE_ID     = com.collinmurch.open-receipt
BUILD_DIR     = .build
ARCHIVE_PATH  = $(BUILD_DIR)/archive/$(SCHEME).xcarchive
EXPORT_PATH   = $(BUILD_DIR)/export
EXPORT_OPTIONS = AppStoreExportOptions.plist
AUTO_EXPORT_OPTIONS = $(BUILD_DIR)/AppStoreExportOptions-auto.plist
AUTO_BUILD_NUMBER = $(filter auto,$(build_number))
RECEIPTLAB_DERIVED = $(BUILD_DIR)/derived-receiptlab
RECEIPTLAB    = $(RECEIPTLAB_DERIVED)/Build/Products/Release/ReceiptLab.app/Contents/MacOS/ReceiptLab
ASSETS        = Assets
ICON          = App/open-receipt.icon
ICTOOL        = $(DEVELOPER_DIR)/../Applications/Icon Composer.app/Contents/Executables/ictool
ICON_RENDITIONS = Default Dark ClearLight ClearDark TintedLight TintedDark
ICON_EXPORTS  = $(foreach rendition,$(ICON_RENDITIONS),$(ASSETS)/Icons/open-receipt-iOS-$(rendition)-1024@1x.png)
SCREENSHOT_SIMULATOR = platform=iOS Simulator,name=iPhone 17 Pro Max,OS=latest
SCREENSHOT_CAPTURES  = $(ASSETS)/ScreenshotData
SCREENSHOT_RECEIPT   = $(ASSETS)/Receipts/example-receipt.json
SCREENSHOT_OUTPUT    = $(ASSETS)/Previews
DEVICE_STATE         = $(BUILD_DIR)/simulator/device-state
DUO_NAME             = $(or $(device),iPhone Duo)
DUO_PREVIEW_NAME     = iPhone Duo
DUO_PREVIEW_SIMULATOR = platform=iOS Simulator,name=$(DUO_PREVIEW_NAME),OS=latest
# The App Store shots iPhone Duo also gets, each captured both folded on its cover display and
# unfolded on its inner one. The header, search, and paywall art is iPhone's alone.
DUO_PREVIEW_SHOTS    = Library Reading Split Requests Share
DEV_SCREENSHOTS      = $(BUILD_DIR)/screenshots
DEV_SCREENSHOT_KINDS = $(filter-out breakdowns,$(shell awk '/enum Kind/,/^    }/' App/ScreenshotScenario.swift | grep -oE 'case [a-zA-Z]+' | cut -d' ' -f2))
BASE_SPEC     = project.yml
LOCAL_SPEC    = project.local.yml
CURRENT_TEAM  := $(shell if [ -f "$(PROJECT)/project.pbxproj" ]; then grep -oE 'DEVELOPMENT_TEAM = [A-Z0-9]+' "$(PROJECT)/project.pbxproj" | head -1 | awk '{print $$3}'; elif [ -f "$(LOCAL_SPEC)" ]; then awk '/DEVELOPMENT_TEAM:/ {print $$2; exit}' "$(LOCAL_SPEC)"; fi)
RESOLVED_TEAM := $(strip $(if $(TEAM_ID),$(TEAM_ID),$(CURRENT_TEAM)))
TEAM_ID       ?=
ASC_KEY_ID    ?=
ASC_ISSUER_ID ?=
ASC_KEY_PATH  ?=
ASC_AUTH_FLAGS = $(if $(strip $(ASC_KEY_PATH)),-authenticationKeyPath "$(ASC_KEY_PATH)" -authenticationKeyID "$(ASC_KEY_ID)" -authenticationKeyIssuerID "$(ASC_ISSUER_ID)",)

.DEFAULT_GOAL := help
.PHONY: configuration
configuration:
	@if [ "$(CONFIGURATION)" = "Debug" ]; then \
		echo "Configuration: Debug. Unsigned; sample receipts start on (Settings > Testing)."; \
	else \
		echo "Configuration: Release. Signed with the PCC entitlement."; \
	fi

.PHONY: help
help: ## Show available commands
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2}'

# ─── Project ──────────────────────────────────────────────────────────────────
.PHONY: license
license:
	@xcodebuild -license check >/dev/null 2>&1 || { \
		echo "Xcode's license needs accepting. Run: sudo xcodebuild -license accept" >&2; exit 69; }

.PHONY: gen
gen: license ## Generate the Xcode project
	@team='$(RESOLVED_TEAM)'; \
	if [ -n "$$team" ] && { [ ! -f "$(LOCAL_SPEC)" ] || [ -n "$(TEAM_ID)" ]; }; then \
		printf "targets:\n  open-receipt:\n    settings:\n      base:\n        DEVELOPMENT_TEAM: %s\n" "$$team" > "$(LOCAL_SPEC)"; \
	fi; \
	if [ -f "$(LOCAL_SPEC)" ]; then \
		INCLUDE_LOCAL_SPEC=1 xcodegen generate --spec "$(BASE_SPEC)"; \
	else \
		xcodegen generate --spec "$(BASE_SPEC)"; \
	fi

# ─── Receipt evaluation ───────────────────────────────────────────────────────
# Flags: of=<name|name/n|path> format=text|json|summary quiet=1 cached=1
#        live=1 prints each item to stderr as the model writes it
#        reasoning=light|moderate|deep max_pixels=<N>
#        filter=<regex> head=<N> tail=<N>
.PHONY: receipts
receipts: receiptlab ## Evaluate receipt fixtures with Private Cloud Compute
	@"$(RECEIPTLAB)" run $(if $(of),'$(of)') \
		$(if $(format),--format $(format)) \
		$(if $(quiet),--quiet) \
		$(if $(cached),--cached) \
		$(if $(live),--live) \
		$(if $(reasoning),--reasoning $(reasoning)) \
		$(if $(max_pixels),--max-pixels $(max_pixels)) \
		2>&1 \
		$(if $(filter),| grep --line-buffered -E '$(filter)') \
		$(if $(head),| head -n $(head)) \
		$(if $(tail),| tail -n $(tail)); \
	exit $${PIPESTATUS[0]}

.PHONY: receiptlab
receiptlab: gen
	@xcodebuild build \
		-project $(PROJECT) \
		-scheme ReceiptLab \
		-destination 'platform=macOS' \
		-configuration Release \
		-derivedDataPath $(RECEIPTLAB_DERIVED) \
		-allowProvisioningUpdates \
		-allowProvisioningDeviceRegistration \
		CODE_SIGN_STYLE=Automatic \
		$(if $(RESOLVED_TEAM),DEVELOPMENT_TEAM=$(RESOLVED_TEAM),) \
		-quiet

# ─── App Store assets ────────────────────────────────────────────────────
.PHONY: icons
icons: $(ICON_EXPORTS) ## Export the app icon renditions to Assets/Icons

$(ASSETS)/Icons/open-receipt-iOS-%-1024@1x.png: $(ICON)/icon.json $(wildcard $(ICON)/Assets/*)
	@mkdir -p "$(@D)"
	@"$(ICTOOL)" "$(ICON)" --export-image --output-file "$@" \
		--platform iOS --rendition $* --width 1024 --height 1024 --scale 1 >/dev/null
	@echo "Wrote $@"

# Flags: cached=1 reuses the last capture and only composes. of=reading|split|requests|share|library|paywall|header|search limits both steps.
# Captures iPhone, then iPhone Duo twice: folded on its cover display, and unfolded flat with its
# inner display in landscape, where the app shows two panes. The Duo's captures go to
# $(SCREENSHOT_CAPTURES)/duo-folded and duo-unfolded.
.PHONY: previews
previews: $(if $(cached),license,gen $(DEVICE_STATE)) ## Capture and compose App Store screenshots, header, and search artwork. cached=1 only composes.
	@test_name="$$(echo "$(of)" | awk '{print toupper(substr($$0,1,1)) substr($$0,2)}')"; \
	if [ -z "$(cached)" ]; then \
		$(if $(of),,rm -rf "$(SCREENSHOT_CAPTURES)";) \
		mkdir -p "$(SCREENSHOT_CAPTURES)"; \
		TEST_RUNNER_SCREENSHOTS_OUTPUT="$(abspath $(SCREENSHOT_CAPTURES))" \
		TEST_RUNNER_SCREENSHOTS_RECEIPT="$(abspath $(SCREENSHOT_RECEIPT))" \
		xcodebuild test \
			-project $(PROJECT) \
			-scheme Screenshots \
			-destination '$(SCREENSHOT_SIMULATOR)' \
			-derivedDataPath $(BUILD_DIR)/derived \
			-only-testing:ScreenshotCapture/StoreScreenshots$(if $(of),/test$$test_name) \
			2>&1 | xcbeautify || exit $$?; \
		shots="$(DUO_PREVIEW_SHOTS)"; \
		if [ -n "$(of)" ]; then \
			echo " $$shots " | grep -q " $$test_name " && shots="$$test_name" || shots=""; \
		fi; \
		tests=""; \
		for shot in $$shots; do tests="$$tests -only-testing:ScreenshotCapture/StoreScreenshots/test$$shot"; done; \
		for pass in "0:duo-folded" "180:duo-unfolded"; do \
			[ -n "$$tests" ] || break; \
			hinge="$${pass%%:*}"; directory="$${pass#*:}"; \
			mkdir -p "$(SCREENSHOT_CAPTURES)/$$directory"; \
			xcrun simctl boot "$(DUO_PREVIEW_NAME)" 2>/dev/null || true; \
			xcrun simctl bootstatus "$(DUO_PREVIEW_NAME)" -b >/dev/null || exit $$?; \
			xcrun simctl spawn "$(DUO_PREVIEW_NAME)" "$(abspath $(DEVICE_STATE))" hinge "$$hinge" || exit $$?; \
			xcrun simctl spawn "$(DUO_PREVIEW_NAME)" "$(abspath $(DEVICE_STATE))" orientation portrait || exit $$?; \
			sleep 2; \
			TEST_RUNNER_SCREENSHOTS_OUTPUT="$(abspath $(SCREENSHOT_CAPTURES))/$$directory" \
			TEST_RUNNER_SCREENSHOTS_RECEIPT="$(abspath $(SCREENSHOT_RECEIPT))" \
			xcodebuild test \
				-project $(PROJECT) \
				-scheme Screenshots \
				-destination '$(DUO_PREVIEW_SIMULATOR)' \
				-derivedDataPath $(BUILD_DIR)/derived \
				$$tests \
				2>&1 | xcbeautify || exit $$?; \
		done; \
	elif [ ! -d "$(SCREENSHOT_CAPTURES)/light" ]; then \
		echo "No capture in $(SCREENSHOT_CAPTURES). Run make previews first." >&2; exit 66; \
	fi; \
	swift build -c release --product ScreenshotComposer && \
	$(BUILD_DIR)/release/ScreenshotComposer \
		--captures "$(SCREENSHOT_CAPTURES)" \
		--assets "$(ASSETS)" \
		--output "$(SCREENSHOT_OUTPUT)" \
		$(if $(of),--only "$(of)")

# Flags: of=<scenario> name=<file name> appearance=light|dark|both device=<simulator name>
#        text_size=<DynamicTypeSize case, such as large or accessibility3>
#        clean=1 deletes every capture, or only the one named by name= or of=.
# Writes <name>-<appearance>.png and <name>.txt (the accessibility tree) to .build/screenshots.
.PHONY: screenshot
screenshot: $(if $(clean),,gen) ## Capture one app screen to .build/screenshots for checking UI work. clean=1 deletes captures.
	@dir="$(abspath $(DEV_SCREENSHOTS))"; \
	file='$(or $(name),$(of))'; \
	captures() { for suffix in -light.png -dark.png .txt -failure.png -failure.txt; do \
		echo "$$dir/$$file$$suffix"; done; }; \
	if [ -n "$(clean)" ]; then \
		if [ -n "$$file" ]; then \
			captures | while read -r path; do rm -f "$$path"; done; \
			echo "Removed $$file captures from $$dir"; \
		else \
			rm -rf "$$dir"; echo "Removed $$dir"; \
		fi; \
		exit 0; \
	fi; \
	if [ -z "$(of)" ] || ! echo " $(DEV_SCREENSHOT_KINDS) " | grep -q " $(of) "; then \
		echo "Choose a screen with of=<scenario>: $(DEV_SCREENSHOT_KINDS)" >&2; exit 64; \
	fi; \
	case '$(appearance)' in ''|light|dark|both) ;; \
		*) echo "Use appearance=light, dark, or both." >&2; exit 64;; \
	esac; \
	case '$(text_size)' in ''|xSmall|small|medium|large|xLarge|xxLarge|xxxLarge|accessibility[1-5]) ;; \
		*) echo "Use text_size=xSmall through xxxLarge, or accessibility1 through accessibility5." >&2; exit 64;; \
	esac; \
	mkdir -p "$$dir"; \
	TEST_RUNNER_SCREENSHOTS_SCENARIO='$(of)' \
	TEST_RUNNER_SCREENSHOTS_NAME='$(name)' \
	TEST_RUNNER_SCREENSHOTS_APPEARANCE='$(appearance)' \
	TEST_RUNNER_SCREENSHOTS_TEXT_SIZE='$(text_size)' \
	TEST_RUNNER_SCREENSHOTS_OUTPUT="$$dir" \
	TEST_RUNNER_SCREENSHOTS_RECEIPT="$(abspath $(SCREENSHOT_RECEIPT))" \
	xcodebuild test \
		-project $(PROJECT) \
		-scheme Screenshots \
		-destination '$(SIMULATOR)' \
		-derivedDataPath $(BUILD_DIR)/derived \
		-only-testing:ScreenshotCapture/DevScreenshot/testScreen \
		2>&1 | tee "$$dir/.xcodebuild.log" | xcbeautify --quieter --is-ci --disable-logging; \
	status=$${PIPESTATUS[0]}; \
	if [ $$status -ne 0 ]; then \
		echo "xcodebuild exited $$status. End of $$dir/.xcodebuild.log:" >&2; \
		grep -v '^[[:space:]]*{ platform:' "$$dir/.xcodebuild.log" | tail -n 25 >&2; \
	fi; \
	captures | while read -r path; do [ ! -f "$$path" ] || echo "$$path"; done; \
	exit $$status

# ─── Build / Test ─────────────────────────────────────────────────────────────
.PHONY: build
build: configuration gen ## Build the app. Set release=1 for a signed Release build.
	xcodebuild build \
		-project $(PROJECT) \
		-scheme $(SCHEME) \
		-destination '$(BUILD_DESTINATION)' \
		-configuration $(CONFIGURATION) \
		-derivedDataPath $(BUILD_DIR)/derived \
		ARCHS=arm64 \
		ONLY_ACTIVE_ARCH=YES \
		2>&1 | xcbeautify

.PHONY: test
test: $(if $(fast),license,gen) ## Run every test. fast=1 runs only the SPM tests.
	swift test
ifndef fast
	xcodebuild test \
		-project $(PROJECT) \
		-scheme $(SCHEME) \
		-destination '$(SIMULATOR)' \
		-derivedDataPath $(BUILD_DIR)/derived \
		2>&1 | xcbeautify
endif

# ─── Simulator ────────────────────────────────────────────────────────────────
# Flags: device=<simulator name>
.PHONY: screens
screens: license ## List a booted simulator's screens, with each one's size and UI orientation.
	@xcrun simctl io "$(SIM_NAME)" enumerate \
		| awk '/Connected Screens:/ { shown = 1; next } /^Port:/ { shown = 0 } shown'

$(DEVICE_STATE): Tools/Simulator/DeviceState.m
	@mkdir -p $(@D)
	@xcrun -sdk iphonesimulator clang -fobjc-arc -O2 -arch arm64 -mios-simulator-version-min=27.1 \
		-framework Foundation -framework IOKit -framework CoreMotion $< -o $@
	@codesign -f -s - $@ 2>/dev/null

# Flags: pose=closed|half|open|<hinge degrees> orientation=portrait|pud|landscape-left|landscape-right
#        device=<simulator name> (default: iPhone Duo)
.PHONY: posture
posture: license $(DEVICE_STATE) ## Fold, unfold, or rotate a booted iPhone Duo, then list its screens.
	@case '$(pose)' in \
		'') ;; closed) degrees=0;; half) degrees=90;; open) degrees=180;; \
		*[!0-9.]*) echo "Use pose=closed, half, open, or a hinge angle from 0 to 180." >&2; exit 64;; \
		*) degrees='$(pose)';; \
	esac; \
	case '$(orientation)' in ''|portrait|pud|landscape-left|landscape-right) ;; \
		*) echo "Use orientation=portrait, pud, landscape-left, or landscape-right." >&2; exit 64;; \
	esac; \
	if [ -z "$(pose)$(orientation)" ]; then echo "Pass pose=, orientation=, or both." >&2; exit 64; fi; \
	if [ -n "$(pose)" ]; then xcrun simctl spawn "$(DUO_NAME)" "$(abspath $(DEVICE_STATE))" hinge "$$degrees" || exit $$?; fi; \
	if [ -n "$(orientation)" ]; then xcrun simctl spawn "$(DUO_NAME)" "$(abspath $(DEVICE_STATE))" orientation '$(orientation)' || exit $$?; fi; \
	sleep 2; \
	echo "Hinge: $$(xcrun simctl spawn "$(DUO_NAME)" "$(abspath $(DEVICE_STATE))" angle) degrees"; \
	xcrun simctl io "$(DUO_NAME)" enumerate \
		| awk '/^ +Name: LCD/ { name = $$2 } /UI Orientation:/ && name { sub(/^ +/, ""); print name ": " $$0; name = "" }'

.PHONY: run
run: build ## Build and run on simulator
	@open "$(DEVICE_HUB)"
	@xcrun simctl boot "$(SIM_NAME)" 2>/dev/null || true
	@xcrun simctl bootstatus "$(SIM_NAME)" -b
	xcrun simctl install "$(SIM_NAME)" \
		$(BUILD_DIR)/derived/Build/Products/$(CONFIGURATION)-iphonesimulator/$(SCHEME).app
	xcrun simctl launch --console "$(SIM_NAME)" $(BUNDLE_ID)

# ─── Device ───────────────────────────────────────────────────────────────────
.PHONY: build-device
build-device: configuration gen ## Build for iOS hardware. Set release=1 for a signed Release build.
	xcodebuild build \
		-project $(PROJECT) \
		-scheme $(SCHEME) \
		-destination 'generic/platform=iOS' \
		-configuration $(CONFIGURATION) \
		-derivedDataPath $(BUILD_DIR)/derived \
		-allowProvisioningUpdates \
		-allowProvisioningDeviceRegistration \
		CODE_SIGN_STYLE=Automatic \
		$(if $(RESOLVED_TEAM),DEVELOPMENT_TEAM=$(RESOLVED_TEAM),) \
		2>&1 | xcbeautify

.PHONY: check-device
check-device: gen ## Compile for iOS hardware without signing or installing
	xcodebuild build \
		-project $(PROJECT) \
		-scheme $(SCHEME) \
		-destination 'generic/platform=iOS' \
		-configuration Debug \
		-derivedDataPath $(BUILD_DIR)/derived-device-check \
		ARCHS=arm64 \
		CODE_SIGNING_ALLOWED=NO \
		2>&1 | xcbeautify

.PHONY: archive
archive: release = 1
archive: configuration gen ## Create a signed Release archive. Set build_number=N, or build_number=auto on upload.
	@if [ ! -x "$(DEVELOPER_DIR)/usr/bin/xcodebuild" ]; then \
		echo "No Xcode toolchain was found at $(DEVELOPER_DIR)." >&2; \
		echo "Install the current Xcode release and select it with xcode-select." >&2; \
		exit 69; \
	fi
	@if [ -z "$(RESOLVED_TEAM)" ]; then \
		echo "No Apple Developer team is configured. Use TEAM_ID=YOUR_TEAM_ID." >&2; \
		exit 64; \
	fi
	@if [ -n "$(ASC_KEY_ID)$(ASC_ISSUER_ID)$(ASC_KEY_PATH)" ] \
		&& { [ -z "$(ASC_KEY_ID)" ] || [ -z "$(ASC_ISSUER_ID)" ] || [ -z "$(ASC_KEY_PATH)" ]; }; then \
		echo "ASC_KEY_ID, ASC_ISSUER_ID, and ASC_KEY_PATH must be set together." >&2; \
		exit 64; \
	fi
	xcodebuild archive \
		-project $(PROJECT) \
		-scheme $(SCHEME) \
		-configuration Release \
		-destination 'generic/platform=iOS' \
		-archivePath $(ARCHIVE_PATH) \
		-derivedDataPath $(BUILD_DIR)/derived \
		-allowProvisioningUpdates \
		CODE_SIGN_STYLE=Automatic \
		DEVELOPMENT_TEAM=$(RESOLVED_TEAM) \
		$(if $(AUTO_BUILD_NUMBER),,$(if $(build_number),CURRENT_PROJECT_VERSION=$(build_number),)) \
		$(ASC_AUTH_FLAGS) \
		2>&1 | xcbeautify

.PHONY: upload
upload: archive ## Archive and upload to App Store Connect. build_number=auto picks the next number.
	$(if $(AUTO_BUILD_NUMBER),@cp $(EXPORT_OPTIONS) $(AUTO_EXPORT_OPTIONS) && plutil -replace manageAppVersionAndBuildNumber -bool YES $(AUTO_EXPORT_OPTIONS),)
	xcodebuild -exportArchive \
		-archivePath $(ARCHIVE_PATH) \
		-exportPath $(EXPORT_PATH) \
		-exportOptionsPlist $(if $(AUTO_BUILD_NUMBER),$(AUTO_EXPORT_OPTIONS),$(EXPORT_OPTIONS)) \
		-allowProvisioningUpdates \
		$(ASC_AUTH_FLAGS) \
		2>&1 | xcbeautify

.PHONY: run-device
run-device: build-device ## Build and run on iOS hardware. Set release=1 for a signed Release build.
	@UDID=$$(xcrun devicectl list devices 2>/dev/null \
		| grep -oEi '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|[0-9a-f]{8}-[0-9a-f]{16}' \
		| head -1); \
	xcrun devicectl device install app --device $$UDID \
		$(BUILD_DIR)/derived/Build/Products/$(CONFIGURATION)-iphoneos/$(SCHEME).app && \
	xcrun devicectl device process launch --device $$UDID $(BUNDLE_ID)

# ─── Format / Lint / Clean ────────────────────────────────────────────────────
.PHONY: format
format: ## Format Swift source files
	swift-format format --recursive --in-place Sources/ Tools/ Tests/ App/

.PHONY: lint
lint: ## Lint Swift source files
	swift-format lint --recursive Sources/ Tools/ Tests/ App/

.PHONY: clean
clean: ## Remove build artifacts
	rm -rf $(BUILD_DIR)
