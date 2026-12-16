# ─── Config ───────────────────────────────────────────────────────────────────
# The Xcode toolchain and simulators need services an agent's sandbox blocks, and fail there
# with misleading errors. Claude Code sets SANDBOX_RUNTIME inside its sandbox.
ifdef SANDBOX_RUNTIME
$(error make runs outside the sandbox. Rerun this command with the sandbox disabled)
endif
SHELL         := /bin/bash
# When make started, so slow targets can say how long they took, dependencies included.
STARTED       := $(shell date +%s)
elapsed        = $$(( $$(date +%s) - $(STARTED) ))s
# macOS ships GNU Make 3.81, which ignores .SHELLFLAGS. Bash turns on the options SHELLOPTS
# lists, so a failing xcodebuild fails its recipe even when piped into xcbeautify.
export SHELLOPTS := pipefail
DEVELOPER_DIR ?= $(shell xcode-select -p)
export DEVELOPER_DIR
SCHEME        = open-receipt
PROJECT       = open-receipt.xcodeproj
# A linked worktree's name, empty in the main checkout.
WORKTREE      := $(shell [ "$$(git rev-parse --git-dir 2>/dev/null)" != "$$(git rev-parse --git-common-dir 2>/dev/null)" ] && basename "$$(git rev-parse --show-toplevel)")
# Fixtures and recordings are gitignored, so a linked worktree reads and records the main checkout's.
MAIN_CHECKOUT := $(if $(WORKTREE),$(patsubst %/,%,$(dir $(shell git rev-parse --path-format=absolute --git-common-dir))),$(CURDIR))
FIXTURES      = $(MAIN_CHECKOUT)/Fixtures/Receipts
RECORDINGS    = $(MAIN_CHECKOUT)/.build/receiptlab-cache
BASE_SIM_NAME = $(or $(device),iPhone 17 Pro)
# Stories erase the app's data, so make e2e runs them on a simulator of its own, which e2e=1 on
# make sim and make drive reaches too.
E2E           := $(or $(e2e),$(filter e2e,$(MAKECMDGOALS)))
# A linked worktree drives simulators of its own, so parallel agents don't take over one another's app.
SIM_TAGS      = $(strip $(WORKTREE) $(if $(E2E),e2e))
SIM_NAME      = $(BASE_SIM_NAME)$(if $(SIM_TAGS), ($(SIM_TAGS)))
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
# The photo make sim imports in place of the photo library's picker.
SIM_PHOTO            = $(ASSETS)/Receipts/example-receipt.jpg
# The read fixtures make sim e2e=1 reads, as a story's reads= names them.
comma                := ,
space                := $(subst ,, )
STORY_READS          = $(subst $(space),:,$(foreach read,$(subst $(comma), ,$(or $(reads),comedy-cellar)),$(abspath Tests/Stories/Reads/$(read).json)))
SCREENSHOT_OUTPUT    = $(ASSETS)/Previews
DEVICE_STATE         = $(BUILD_DIR)/simulator/device-state
DUO_PREVIEW_NAME     = iPhone Duo
DUO_PREVIEW_SIMULATOR = platform=iOS Simulator,name=$(DUO_PREVIEW_NAME),OS=latest
# The App Store shots iPhone Duo also gets, each captured both folded on its cover display and
# unfolded on its inner one. The header, search, and paywall art is iPhone's alone.
DUO_PREVIEW_SHOTS    = Library Reading Split Requests Share
# The scenarios make sim launches into. Breakdowns only writes slips for make previews.
SCENARIOS            = $(filter-out breakdowns,$(shell awk '/enum Kind/,/^    }/' App/ScreenshotScenario.swift | grep -oE 'case [a-zA-Z]+' | cut -d' ' -f2))
# Matches ScreenshotHighlights.readyName, which the app records once a scenario is staged.
SCENARIO_READY       = scenario-ready
SIM_HIGHLIGHTS       = $(abspath $(BUILD_DIR))/simulator/highlights.json
DRIVE_SHOTS          = $(BUILD_DIR)/screenshots
# Matches names exactly, since a worktree's simulator name starts with the main checkout's.
simulator_udid       = xcrun simctl list devices $1 --json | jq -r --arg name '$(SIM_NAME)' \
	'first(.devices[][] | select(.name == $$name and .isAvailable) | .udid) // empty'
BOOTED_UDID          = $(call simulator_udid,booted)
# Runs Tools/Simulator/drive.sh against the booted simulator, in recipes that set udid.
DRIVE                = Tools/Simulator/drive.sh "$$udid"
DRIVE_ACTS           = $(posture)$(value wait)$(value tap)$(value type)$(value do)
# Single-quotes a value for the shell, so make drive passes labels holding $ or quotes as is.
shell_quote          = '$(subst ','\'',$1)'
BASE_SPEC     = project.yml
LOCAL_SPEC    = project.local.yml
# The generated project's team, else this checkout's local spec, else the main checkout's, since
# a new linked worktree has neither of its own.
spec_team      = [ -z "$$team" ] && [ -f "$1" ] && team="$$(awk '/DEVELOPMENT_TEAM:/ {print $$2; exit}' "$1")"
CURRENT_TEAM  := $(shell team=""; \
	[ -f "$(PROJECT)/project.pbxproj" ] && team="$$(grep -oE 'DEVELOPMENT_TEAM = [A-Z0-9]+' "$(PROJECT)/project.pbxproj" | head -1 | awk '{print $$3}')"; \
	$(call spec_team,$(LOCAL_SPEC)); \
	$(call spec_team,$(MAIN_CHECKOUT)/$(LOCAL_SPEC)); \
	echo "$$team")
RESOLVED_TEAM := $(strip $(if $(TEAM_ID),$(TEAM_ID),$(CURRENT_TEAM)))
TEAM_ID       ?=
ASC_KEY_ID    ?=
ASC_ISSUER_ID ?=
ASC_KEY_PATH  ?=
ASC_AUTH_FLAGS = $(if $(strip $(ASC_KEY_PATH)),-authenticationKeyPath "$(ASC_KEY_PATH)" -authenticationKeyID "$(ASC_KEY_ID)" -authenticationKeyIssuerID "$(ASC_ISSUER_ID)",)

# only= names an XCTest class, or class/test, and runs from whichever test folder holds it:
# App on the simulator, ReceiptKit and ReceiptLab through SPM.
ONLY_CLASS     = $(firstword $(subst /, ,$(only)))
ONLY_FOLDER   := $(if $(only),$(notdir $(patsubst %/,%,$(dir $(firstword $(shell grep -lE '^[[:space:]]*(final )?class $(ONLY_CLASS)[:[:space:]]' Tests/*/*.swift))))))
TEST_APP       = $(if $(only),$(filter App,$(ONLY_FOLDER)),$(if $(fast),,App))
TEST_SPM       = $(if $(only),$(filter-out App,$(ONLY_FOLDER)),all)
# Prints failures and one total. SPM runs each test bundle apart, and xcbeautify drops the lines
# that tell a bundle's total from a class's, so only bundle totals are kept before it and added up
# after. Running no tests fails, since it means only= named a test that doesn't exist.
TEST_OUTPUT    = awk ' \
	/Test Suite .(All|Selected) tests. (passed|failed)/ { top = 1 } \
	/^[[:space:]]*Executed / { if (!top) next; top = 0 } \
	{ print; fflush() }' | \
	xcbeautify --quieter --disable-logging | awk ' \
	/^Executed / { tests += $$2; failures += $$5; ran = 1; next } \
	/Test Suite .* passed|Test run started|Test run with 0 tests|Testing started|Test Succeeded/ { next } \
	{ print; shown = 1 } \
	END { if (ran) printf "Ran %d test%s, %d failed.\n", tests, (tests == 1 ? "" : "s"), failures; \
		if (tests == 0 && (ran || !shown)) { print "No tests matched." > "/dev/stderr"; exit 1 } }'

.DEFAULT_GOAL := help

ifneq ($(and $(only),$(filter test check,$(MAKECMDGOALS))),)
  ifeq ($(ONLY_FOLDER),)
    $(error No XCTest class named $(ONLY_CLASS) in Tests/)
  endif
  ifeq ($(ONLY_FOLDER),Stories)
    $(error $(ONLY_CLASS) is a story. Run it with make e2e only=$(only))
  endif
endif
ifneq ($(and $(only),$(filter e2e,$(MAKECMDGOALS))),)
  ifneq ($(ONLY_FOLDER),Stories)
    $(error No story named $(ONLY_CLASS) in Tests/Stories)
  endif
endif
ifneq ($(filter sim,$(MAKECMDGOALS)),)
  ifneq ($(of),)
    ifeq ($(filter $(of),$(SCENARIOS)),)
      $(error Unknown scenario $(of). Choose one of: $(SCENARIOS))
    endif
    ifeq ($(CONFIGURATION),Release)
      $(error Scenarios are only in Debug builds. Drop release=1 or of=)
    endif
  endif
endif
.PHONY: configuration
configuration:
	@if [ "$(CONFIGURATION)" = "Debug" ]; then \
		echo "Configuration: Debug. Unsigned; sample receipts start on (Settings > Testing)."; \
	else \
		echo "Configuration: Release. Signed with the PCC entitlement."; \
	fi

.PHONY: help
help: ## Show the commands, each with the flags in the comment above it
	@awk ' \
		/^\.PHONY/ { next } \
		/^# Flags:/ { flags = ""; collecting = 1 } \
		/^#/ { if (collecting) { line = $$0; sub(/^# (Flags: |       )?/, "", line); \
			flags = flags "\n                 " line }; next } \
		/^[a-zA-Z0-9_-]+:.*## / { name = $$0; sub(/:.*/, "", name); description = $$0; \
			sub(/^[^#]*## /, "", description); \
			printf "  \033[36m%-14s\033[0m %s%s\n", name, description, flags } \
		{ flags = ""; collecting = 0 }' $(MAKEFILE_LIST)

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
		INCLUDE_LOCAL_SPEC=1 xcodegen generate --quiet --spec "$(BASE_SPEC)"; \
	else \
		xcodegen generate --quiet --spec "$(BASE_SPEC)"; \
	fi

# ─── Receipt evaluation ───────────────────────────────────────────────────────
# Fixtures and recordings come from the main checkout, even in a linked worktree.
# Flags: of=<name|name/n|path> runs one fixture, one of its samples, or any image, PDF, or folder.
#        cached=1 replays recorded responses instead of calling PCC.
#        live=1 prints each item to stderr as the model writes it.
#        format=text|json|summary quiet=1
#        reasoning=light|moderate|deep max_pixels=<N> try settings other than the standard.
#        filter=<regex> head=<N> tail=<N> trim the output and keep its exit status.
.PHONY: receipts
receipts: receiptlab ## Evaluate receipt fixtures with Private Cloud Compute
	@"$(RECEIPTLAB)" run $(if $(of),'$(of)') \
		--root '$(FIXTURES)' \
		--cache '$(RECORDINGS)' \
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
	status=$${PIPESTATUS[0]}; \
	echo "Took $(elapsed)." >&2; \
	exit $$status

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

# Captures iPhone, then iPhone Duo twice: folded on its cover display, and unfolded flat with its
# inner display in landscape, where the app shows two panes. The Duo's captures go to
# $(SCREENSHOT_CAPTURES)/duo-folded and duo-unfolded.
# Flags: cached=1 reuses the last capture and only composes.
#        of=reading|split|requests|share|library|paywall|header|search limits both steps.
.PHONY: previews
previews: $(if $(cached),license,gen $(DEVICE_STATE)) ## Capture and compose App Store screenshots, header, and search artwork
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
		$(if $(of),--only "$(of)") && \
	echo "Took $(elapsed)." >&2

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

# Prints only failures and the final count.
# Flags: fast=1 runs only the SPM tests, which need no simulator.
#        only=<class> or only=<class>/<test> runs one XCTest class or test, wherever it lives.
.PHONY: test
test: $(if $(TEST_APP),gen simulator,license) ## Run every test
	@$(if $(TEST_SPM),swift test \
		$(if $(only),--filter '$(ONLY_FOLDER)Tests\.$(only)([^A-Za-z0-9_]|$$)') \
		2>&1 | $(TEST_OUTPUT) || exit $$?;) \
	$(if $(TEST_APP),xcodebuild test \
		-project $(PROJECT) \
		-scheme $(SCHEME) \
		-destination '$(SIMULATOR)' \
		-derivedDataPath $(BUILD_DIR)/derived \
		$(if $(only),-only-testing:'open-receiptTests/$(only)') \
		2>&1 | $(TEST_OUTPUT) || exit $$?;) \
	echo "Took $(elapsed)." >&2

# Fixtures aren't part of it: they measure the model's accuracy, which can fail without a bug.
# Nor are the stories, which take minutes: make e2e runs them.
.PHONY: check
check: lint test ## Check finished work: lint and run every test

# The tool that keeps which lines each story ran, so a run knows which stories a change reaches.
STORY_MAP_TOOL = $(BUILD_DIR)/tools/story-map
STORY_FOLDERS  = $(BUILD_DIR)/story-map $(BUILD_DIR)/e2e

# Runs the stories a change reaches, on clones of the stories' simulator, a few at once, and lists
# them as they end. A failing step names its line, what was on screen, and a screenshot in
# .build/e2e/. Each run counts the lines each story runs, so the next knows which stories a change
# reaches: those that ran a line it touches, and those that haven't passed since a change reached
# them. Without a run before, or after a change it can't place, it runs every story.
# Flags: all=1 runs every story.
#        only=<story> or only=<story>/<test> runs one story, or one of its tests.
#        workers=<N> runs that many simulators at once. The default is 2, since each one is a whole iPhone.
.PHONY: e2e
e2e: gen simulator $(STORY_MAP_TOOL) ## Run the user stories a change reaches, driving the app end to end
	@tests="$$($(STORY_MAP_TOOL) begin $(STORY_FOLDERS) $(or $(only),$(if $(all),all)))" || exit 1; \
	[ -n "$$tests" ] || exit 0; \
	xcodebuild test \
		-project $(PROJECT) \
		-scheme Stories \
		-destination '$(SIMULATOR)' \
		-derivedDataPath $(BUILD_DIR)/derived \
		-resultBundlePath $(BUILD_DIR)/e2e/results.xcresult \
		-enableCodeCoverage YES \
		-parallel-testing-enabled YES \
		-parallel-testing-worker-count $(or $(workers),2) \
		$$tests \
		2>&1 | xcbeautify --quieter --is-ci --disable-logging; \
	status=$$?; \
	$(STORY_MAP_TOOL) finish $(STORY_FOLDERS) $(BUILD_DIR)/derived || exit 1; \
	echo "Took $(elapsed)." >&2; \
	exit $$status

$(STORY_MAP_TOOL): Tools/Stories/StoryMap.swift
	@mkdir -p $(@D)
	@xcrun swiftc -O $< -o $@

# ─── Simulator ────────────────────────────────────────────────────────────────
# Flags: of=<scenario> device=<simulator name> args='<launch arguments>'
#        posture=closed|tabletop|open folds iPhone Duo before launch.
#        picker=1 shows the photo library's picker. Without it, import picks
#          Assets/Receipts/example-receipt.jpg at once.
#        appearance=light|dark text_size=<size, such as large or accessibility-large>
#        e2e=1 launches on the stories' simulator as a story starts: a new user, whose reads
#          return the fixtures reads=<name,...> names in Tests/Stories/Reads, or comedy-cellar.
# posture=, appearance= and text_size= change the simulator, so they last until changed again.
.PHONY: sim
sim: axe simulator build ## Build and launch the app on a simulator
	@udid="$$($(BOOTED_UDID))"; \
	if [ -z "$$udid" ]; then \
		udid="$$($(call simulator_udid,))"; \
		xcrun simctl boot "$$udid" || exit $$?; \
		xcrun simctl bootstatus "$$udid" -b >/dev/null || exit $$?; \
	fi; \
	open -g "$(DEVICE_HUB)" 2>/dev/null || true; \
	$(if $(posture),$(DRIVE) posture $(posture) || exit $$?;) \
	$(if $(appearance)$(text_size),axe settings set --udid "$$udid" \
		$(if $(appearance),--appearance $(appearance)) \
		$(if $(text_size),--text-size $(text_size)) >/dev/null || exit $$?;) \
	xcrun simctl install "$$udid" \
		$(BUILD_DIR)/derived/Build/Products/$(CONFIGURATION)-iphonesimulator/$(SCHEME).app || exit $$?; \
	mkdir -p "$(dir $(SIM_HIGHLIGHTS))"; \
	: > "$(SIM_HIGHLIGHTS)"; \
	launched="$$($(if $(E2E),SIMCTL_CHILD_STORY_READS='$(STORY_READS)' SIMCTL_CHILD_STORY_NEW_USER=1) \
		xcrun simctl launch --terminate-running-process "$$udid" $(BUNDLE_ID) \
		$(if $(of),-ScreenshotScenario $(of) \
			-ScreenshotReceipt "$(abspath $(SCREENSHOT_RECEIPT))" \
			-ScreenshotHighlights "$(SIM_HIGHLIGHTS)") \
		$(if $(picker),,-SimulatedPhotoImport "$(abspath $(SIM_PHOTO))") \
		$(args))" || exit $$?; \
	$(DRIVE) front "$${launched##*: }" || exit $$?; \
	$(if $(of),for _ in $$(seq 60); do \
		grep -q '"$(SCENARIO_READY)"' "$(SIM_HIGHLIGHTS)" && break; sleep 0.25; \
	done; \
	grep -q '"$(SCENARIO_READY)"' "$(SIM_HIGHLIGHTS)" \
		|| { echo "The $(of) scenario never finished staging." >&2; exit 70; };) \
	$(DRIVE) settle; \
	display="$$($(DRIVE) display)"; \
	echo "Running $(if $(of),the $(of) scenario,the app) on $(SIM_NAME)$${display:+, $$display}. Took $(elapsed)."

# Creates SIM_NAME when it's missing, as a copy of the device and runtime it's named after, so each
# linked worktree gets its own.
.PHONY: simulator
simulator:
	@if [ -z "$$($(call simulator_udid,))" ]; then \
		kind="$$(xcrun simctl list devices --json | jq -r --arg name '$(BASE_SIM_NAME)' \
			'first(.devices | to_entries[] | .key as $$runtime | .value[] \
				| select(.name == $$name and .isAvailable) \
				| "\(.deviceTypeIdentifier) \($$runtime)") // empty')"; \
		[ -n "$$kind" ] || { echo "No simulator is named $(BASE_SIM_NAME)." >&2; exit 69; }; \
		xcrun simctl create '$(SIM_NAME)' $$kind >/dev/null || exit $$?; \
		echo "Created the $(SIM_NAME) simulator for this worktree."; \
	fi

# Flags: device=<simulator name> e2e=1 drives the stories' simulator.
#        tap='<text>' taps the control whose label, value, or identifier is, starts with, or
#          contains it, waiting up to 10 seconds for it to appear. wait='<text>' only waits.
#        type='<text>' types into the focused field, after any tap=.
#        posture=closed|tabletop|open folds iPhone Duo first.
#        do='<axe command, without --udid>' runs anything else, such as do='gesture scroll-down'.
#        shot=<name> saves .build/screenshots/<name>.png once the screen settles.
#        filter=<regex> prints the screen's lines that match, after any action.
# Actions run in that order: posture, wait, tap, type, do. With none and no shot=, it prints the
# whole screen, one element per line. Text is passed as is, so a label may hold $ or quotes.
.PHONY: drive
drive: axe ## Drive the app on a booted simulator, or print its screen
	@udid="$$($(BOOTED_UDID))"; \
	if [ -z "$$udid" ]; then echo "$(SIM_NAME) isn't booted. Run make sim first." >&2; exit 69; fi; \
	$(if $(posture),$(DRIVE) posture $(posture) || exit $$?;) \
	$(if $(value wait),$(DRIVE) wait $(call shell_quote,$(value wait)) || exit $$?;) \
	$(if $(value tap),$(DRIVE) tap $(call shell_quote,$(value tap)) || exit $$?;) \
	$(if $(value type),$(DRIVE) type $(call shell_quote,$(value type)) || exit $$?;) \
	$(if $(value do),axe $(value do) --udid "$$udid" || exit $$?;) \
	$(if $(DRIVE_ACTS),$(DRIVE) settle;) \
	$(if $(shot),$(DRIVE) shot "$(DRIVE_SHOTS)/$(shot).png" || exit $$?;) \
	$(if $(value filter)$(if $(DRIVE_ACTS)$(shot),,print),$(DRIVE) tree $(call shell_quote,$(value filter)))

.PHONY: axe
axe:
	@command -v axe >/dev/null || { \
		echo "make sim and make drive need AXe. Install it with: brew install cameroncooke/axe/axe" >&2; \
		exit 69; }

$(DEVICE_STATE): Tools/Simulator/DeviceState.m
	@mkdir -p $(@D)
	@xcrun -sdk iphonesimulator clang -fobjc-arc -O2 -arch arm64 -mios-simulator-version-min=27.1 \
		-framework Foundation -framework IOKit -framework CoreMotion $< -o $@
	@codesign -f -s - $@ 2>/dev/null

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
lint: ## Lint Swift source files, failing on any finding
	swift-format lint --strict --recursive Sources/ Tools/ Tests/ App/

.PHONY: clean
clean: ## Remove build artifacts, and a linked worktree's simulators
	rm -rf $(BUILD_DIR)
ifdef WORKTREE
	@xcrun simctl list devices --json | jq -r --arg suffix ' ($(WORKTREE))' --arg e2e ' ($(WORKTREE) e2e)' \
		'.devices[][] | select((.name | endswith($$suffix)) or (.name | endswith($$e2e))) | .udid' | \
		while read -r udid; do xcrun simctl delete "$$udid" && echo "Deleted simulator $$udid"; done
endif
