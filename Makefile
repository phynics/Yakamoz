.PHONY: generate build test test-network check e2e snapshots run verify

SHELL := /bin/bash
.DEFAULT_GOAL := generate
# Xcode needs an explicit package trait. The Node in the live tests also
# needs zenohc.pc for SwiftPM. Axoloty qualifies only Apple Silicon.
export TRANSPORT ?= mqtt
ifeq ($(shell uname -m),arm64)
GNOSTIC_TRAITS := Zenoh
export PKG_CONFIG_PATH := $(CURDIR)/.build/zenoh/zenoh-c/lib/pkgconfig
export ZENOHD := $(CURDIR)/.build/zenoh/zenoh/zenohd
build test verify e2e: .build/zenoh/zenoh-c/lib/pkgconfig/zenohc.pc
.build/zenoh/zenoh-c/lib/pkgconfig/zenohc.pc: Scripts/prepare-zenoh.sh
	@$< zenoh-c
ifeq ($(TRANSPORT),zenoh)
e2e: .build/zenoh/zenoh/zenohd
.build/zenoh/zenoh/zenohd: Scripts/prepare-zenoh.sh
	@$< zenoh
endif
else ifeq ($(TRANSPORT),zenoh)
$(error Zenoh needs an Apple Silicon Mac)
endif
# Disable SwiftPM macro prebuilts to avoid incompatible SwiftSyntax prebuilt modules
# on Xcode 27 / Swift 6.4 toolchains.
export SWIFTPM_ENABLE_MACROS_PREBUILTS := NO
# xcodebuild passes TEST_RUNNER_<name> to the tests as <name>. Tests that write into the home
# folder then use .build/test-home. Preferences ignore this variable, so a test must name its
# UserDefaults suite with temporarySuiteName().
export TEST_RUNNER_CFFIXED_USER_HOME := $(CURDIR)/.build/test-home
# Invoke xcodegen by its resolved real path: it locates its SettingPresets relative to
# the invoked path, so a symlinked install (e.g. a Nix profile) otherwise loads no presets
# (issue #35). project.yml pins the Debug-critical settings regardless.
XCODEGEN ?= $(or $(realpath $(shell command -v xcodegen 2>/dev/null)),xcodegen)
PBXPROJ = Yakamoz.xcodeproj/project.pbxproj
TEST_DESTINATION = platform=macOS
TEST_SCHEME ?= Yakamoz
TEST_BUNDLE = YakamozNetworkTests
TEST_FILTER_ARG = $(if $(TEST_FILTER),-only-testing:$(TEST_BUNDLE)/$(TEST_FILTER),)
DERIVED_DATA_PATH = $(CURDIR)/DerivedData
SOURCE_PACKAGES_PATH = $(CURDIR)/.build/SourcePackages
TEST_LOG = $(CURDIR)/.build/test-xcodebuild.log
VERIFY_LOG = $(CURDIR)/.build/verify-xcodebuild.log
XCODEBUILD_FLAGS = -derivedDataPath '$(DERIVED_DATA_PATH)' -clonedSourcePackagesDirPath '$(SOURCE_PACKAGES_PATH)' -skipMacroValidation -skipPackagePluginValidation
# Highest per-bundle test count reported in a log (0 when nothing ran). Both
# XCTest ("Executed N tests") and Swift Testing ("Test run with N tests") lines
# are considered; max keeps the two report styles from double-counting. Swift Testing
# also counts the tests that it skipped, so they are subtracted.
COUNT_TESTS = awk '\
	/Executed [0-9]+ tests?/ { for (i = 1; i <= NF; i++) if ($$i == "Executed" && $$(i + 1) > max) max = $$(i + 1) } \
	/Test run with [0-9]+ tests?/ { for (i = 1; i <= NF; i++) if ($$i == "with" && $$(i + 1) > max) max = $$(i + 1) } \
	/Test .* skipped\.$$/ { skipped++ } \
	END { print (max > skipped ? max - skipped : 0) }'

generate:
	'$(XCODEGEN)' generate
	@# XcodeGen < 2.46 ignores traits. Also force an empty set on Intel, even
	@# when a global zenohc.pc would enable Gnostic's default trait.
	@perl -0777 -pi -e 's!(repositoryURL = "[^"]*/Gnostic\.git";\s*requirement = \{[^}]*\};)(?:\s*traits = \([^)]*\);)?!$$1\n\t\t\ttraits = ($(GNOSTIC_TRAITS));! or die "Missing Gnostic reference\n"' '$(PBXPROJ)'
	@# Fail fast if the Debug pins are missing: xcodebuild would silently build "Debug"
	@# with -O and no DEBUG, stripping assert/assertionFailure (issue #35).
	@grep -q 'SWIFT_OPTIMIZATION_LEVEL = "-Onone";' '$(PBXPROJ)' \
		&& grep -Eq 'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "?([^;]* )?DEBUG( [^;]*)?"?;' '$(PBXPROJ)' \
		|| { echo "error: $(PBXPROJ) lacks SWIFT_OPTIMIZATION_LEVEL=-Onone / SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG; keep the settings.configs.debug pins in project.yml (see AGENTS.md Gotchas)"; exit 1; }

build: generate
	xcodebuild -project Yakamoz.xcodeproj -scheme Yakamoz -destination '$(TEST_DESTINATION)' $(XCODEBUILD_FLAGS) build

test: generate
	@mkdir -p '$(dir $(TEST_LOG))' '$(TEST_RUNNER_CFFIXED_USER_HOME)'
	@set -o pipefail; xcodebuild -project Yakamoz.xcodeproj -scheme '$(TEST_SCHEME)' -destination '$(TEST_DESTINATION)' $(XCODEBUILD_FLAGS) test $(TEST_FILTER_ARG) 2>&1 | tee '$(TEST_LOG)'
	@executed=$$($(COUNT_TESTS) '$(TEST_LOG)'); \
	echo "make test: executed $$executed tests"; \
	if [ "$$executed" -eq 0 ]; then \
		echo "error: zero tests executed; does TEST_FILTER='$(TEST_FILTER)' name a real suite in $(TEST_BUNDLE)? The live suites need 'make e2e'."; \
		exit 1; \
	fi

verify: generate
	@mkdir -p '$(dir $(VERIFY_LOG))' '$(TEST_RUNNER_CFFIXED_USER_HOME)'
	@set -o pipefail; xcodebuild -project Yakamoz.xcodeproj -scheme Yakamoz -destination '$(TEST_DESTINATION)' $(XCODEBUILD_FLAGS) test 2>&1 | tee '$(VERIFY_LOG)'
	@executed=$$($(COUNT_TESTS) '$(VERIFY_LOG)'); \
	echo "make verify: executed $$executed tests"; \
	if [ "$$executed" -eq 0 ]; then \
		echo "error: xcodebuild reported zero executed tests"; \
		exit 1; \
	fi

# The same tests without a build of the app: the loop to use while you change YakamozNetwork.
test-network:
	@$(MAKE) test TEST_SCHEME=YakamozNetwork

# Rules that the compiler cannot check. Needs no build.
check:
	@./Scripts/check-boundaries.sh

# Live suites against a private broker and a Gnostic Node. Needs node, npm and mosquitto.
e2e: generate
	@# The harness builds the Node from this checkout, so move it to the pinned revision first.
	xcodebuild -project Yakamoz.xcodeproj -scheme YakamozNetwork $(XCODEBUILD_FLAGS) -resolvePackageDependencies
	@./Scripts/node-harness.sh $(MAKE) test-network
	@! grep -aE '(Suite|Test) .* skipped\.$$' '$(TEST_LOG)' || { echo "error: make e2e skipped live tests"; exit 1; }

# The app never sees the user's own store and settings when it runs from these targets.
APP = '$(DERIVED_DATA_PATH)/Build/Products/Debug/Yakamoz.app/Contents/MacOS/Yakamoz'
APP_HOME = $(CURDIR)/.build/app-home

# PNG files and accessibility text of the scenes in Sources/Yakamoz/Debug/SnapshotScenes.swift.
snapshots: build
	@rm -rf .build/snapshots && mkdir -p .build/snapshots '$(APP_HOME)'
	@CFFIXED_USER_HOME='$(APP_HOME)' $(APP) --snapshots '$(CURDIR)/.build/snapshots'

# The app with a private home folder and private settings. To start fresh, delete
# .build/app-home and run `defaults delete me.atkn.Yakamoz.dev` and, for the broker password,
# `defaults delete me.atkn.Yakamoz.dev.secrets`.
# macOS keeps the open windows for each bundle identifier, so the app would restore those of the
# user's own app, and open no window when that one had none.
run: build
	@mkdir -p '$(APP_HOME)'
	@YAKAMOZ_PROFILE=dev CFFIXED_USER_HOME='$(APP_HOME)' $(APP) -ApplePersistenceIgnoreState YES
