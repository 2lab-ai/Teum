# Teum Project Makefile
 # Usage: make [command]

# Configuration
PROJECT_NAME = Teum
SCHEME = Teum
SIMULATOR = iPhone 17 Pro
BUNDLE_ID = study.labforadvanced.Mono
CONFIGURATION_DEBUG = Debug
CONFIGURATION_RELEASE = Release
DERIVED_DATA = ./build
# Simplified env: dev (simulator), stage (device), prod (archive)
ENV ?= dev

# Derived paths
APP_SIM_PATH = $(DERIVED_DATA)/Build/Products/$(CONFIGURATION_DEBUG)-iphonesimulator/$(PROJECT_NAME).app
APP_DEVICE_PATH = $(DERIVED_DATA)/Build/Products/$(CONFIGURATION_DEBUG)-iphoneos/$(PROJECT_NAME).app

# Colors
RED = \033[0;31m
GREEN = \033[0;32m
YELLOW = \033[1;33m
BLUE = \033[0;34m
NC = \033[0m # No Color

# Check if xcbeautify is installed
XCBEAUTIFY := $(shell command -v xcbeautify 2> /dev/null)
ifdef XCBEAUTIFY
    BEAUTIFY = | xcbeautify
else
    BEAUTIFY =
endif

.PHONY: help \
			# simple interface
			build deploy run \
		# simulator internals
		sim-build sim-deploy sim-launch sim-clean-run \
		# device internals
		device-build device-deploy device-launch \
		# testing/quality
		test test-app test-packages test-core check-core test-core-linux \
		# archive/export
		archive export-ipa build-archive build-simple \
		# misc
			clean install watch lint format

# Ensure common targets are phony even if 'build/' dir exists
.PHONY: build deploy run

# Default target
help:
	@echo "$(BLUE)Teum Project: simple commands$(NC)"
	@echo "  $(GREEN)make build$(NC)   Build for ENV=dev|stage|prod (default dev)"
	@echo "  $(GREEN)make deploy$(NC)  Deploy for ENV=dev|stage|prod"
	@echo "  $(GREEN)make run$(NC)     Launch app (ENV=dev|stage)"
	@echo ""
	@echo "Examples:"
	@echo "  make build ENV=dev     # Simulator build"
	@echo "  make deploy ENV=stage  # Install to connected iPhone"
	@echo "  make build ENV=prod    # Create Release archive"
	@echo "  make run               # Launch on simulator by default"
	@echo ""
	@echo "Other: test | lint | format | clean | archive | export-ipa"

# Rebuild the shared library before any entry point that compiles the app or its packages.
.PHONY: apple-core
apple-core:
	@bash ../tools/apple-core.sh

sim-build device-build archive build-simple test test-packages test-app test-core: apple-core

# Simple interface (ENV-driven)
build:
	@if [ "$(ENV)" = "dev" ]; then \
		$(MAKE) sim-build; \
	elif [ "$(ENV)" = "stage" ]; then \
		$(MAKE) device-build; \
	elif [ "$(ENV)" = "prod" ]; then \
		$(MAKE) archive; \
	else \
		echo "$(RED)Unknown ENV=$(ENV). Use dev|stage|prod.$(NC)"; exit 1; \
	fi

deploy:
	@if [ "$(ENV)" = "dev" ]; then \
		$(MAKE) sim-deploy; \
	elif [ "$(ENV)" = "stage" ]; then \
		$(MAKE) device-deploy; \
	elif [ "$(ENV)" = "prod" ]; then \
		$(MAKE) export-ipa; \
	else \
		echo "$(RED)Unknown ENV=$(ENV). Use dev|stage|prod.$(NC)"; exit 1; \
	fi

run:
	@if [ "$(ENV)" = "dev" ]; then \
		$(MAKE) sim-launch; \
	elif [ "$(ENV)" = "stage" ]; then \
		$(MAKE) device-launch; \
	else \
		echo "$(YELLOW)Run not applicable for ENV=$(ENV).$(NC)"; \
	fi

# Simulator: build only
sim-build:
	@bash Scripts/run-build-spinner.sh --mode sim \
	  --project "$(PROJECT_NAME).xcodeproj" \
	  --scheme "$(SCHEME)" \
	  --simulator "$(SIMULATOR)" \
	  --derived-data "$(DERIVED_DATA)"

# Simulator: build + install + launch
sim-deploy: sim-build
	@echo "$(BLUE)Booting simulator...$(NC)"
	@xcrun simctl boot "$(SIMULATOR)" 2>/dev/null || true
	@open -a Simulator
	@echo "$(YELLOW)Removing old app (if exists)...$(NC)"
	@xcrun simctl uninstall booted $(BUNDLE_ID) 2>/dev/null || true
	@echo "$(BLUE)Installing fresh build...$(NC)"
	@xcrun simctl install booted $(APP_SIM_PATH) \
	  && echo "$(GREEN)✅ App installed on simulator!$(NC)" \
	  || (echo "$(RED)❌ Simulator install failed.$(NC)" && exit 1)

sim-launch:
	@echo "$(BLUE)Launching app on simulator...$(NC)"
	@if xcrun simctl launch booted $(BUNDLE_ID); then \
		echo "$(GREEN)✅ Launch requested!$(NC)"; \
      else \
        echo "$(YELLOW)⚠️  Launch may have failed; open the app manually in Simulator.$(NC)"; \
      fi

# Simulator: clean build then run
sim-clean-run:
	@echo "$(BLUE)Clean building and deploying on $(SIMULATOR)...$(NC)"
	@rm -rf $(DERIVED_DATA)
	@$(MAKE) sim-deploy && $(MAKE) sim-launch

# Run tests
test:
	@echo "$(BLUE)Running all tests (packages + app) with spinner...$(NC)"
	@bash Scripts/run-tests-spinner.sh --include-app-tests

# Package tests only (no simulator)
test-packages:
	@bash Scripts/run-tests-spinner.sh

# Run main app tests only
test-app:
	@echo "$(BLUE)Running main app tests...$(NC)"
	@bash -o pipefail -c 'xcodebuild test \
		-project $(PROJECT_NAME).xcodeproj \
		-scheme $(SCHEME) \
		-configuration $(CONFIGURATION_DEBUG) \
		-destination "platform=iOS Simulator,name=$(SIMULATOR)" \
		-parallel-testing-enabled NO \
		-enableCodeCoverage YES \
		$(BEAUTIFY)' \
	  && echo "$(GREEN)✅ App tests completed!$(NC)"

# Backup contract: TeumCore tests + reference implementation vs golden vectors
test-core:
	@echo "$(BLUE)Running TeumCore + contract checks...$(NC)"
	@node contract/reference/teum.mjs vectors --check
	@cd Packages/TeumCore && bash -o pipefail -c 'swift test $(BEAUTIFY)' \
	  && echo "$(GREEN)✅ TeumCore tests completed!$(NC)"

# TeumCore rules (.prd/02-architecture.md §2): lists every violation, exits 1 if any
check-core:
	@bash Scripts/check-core-rules.sh

# TeumCore on Linux (Docker): the core must build and test off Apple platforms.
# Swift Testing only: on Linux (swift 6.1) the XCTest runner hangs intermittently.
test-core-linux:
	@mkdir -p ../build/linux
	@docker run --rm -v "$(abspath ..)":/repo:ro -v "$(abspath ../build/linux)":/native \
	  -w /repo rust:1-bookworm cargo build --locked --release --lib -p teum --target-dir /native
	@docker run --rm -v "$(abspath ..)":/repo:ro -w /repo/ios/Packages/TeumCore \
	  -e TEUM_STORAGE_ROOT=/tmp/teum swift:6.1 swift test --scratch-path /tmp/build \
	  -Xlinker -L/repo/build/linux/release --disable-xctest

# Archive (Release) for App Store/TestFlight
archive:
	@bash Scripts/run-build-spinner.sh --mode archive \
	  --project "$(PROJECT_NAME).xcodeproj" \
	  --scheme "$(SCHEME)" \
	  --derived-data "$(DERIVED_DATA)"

# Export IPA from archive
export-ipa:
	@echo "$(BLUE)Exporting .ipa from archive...$(NC)"
	@test -d "$(DERIVED_DATA)/$(PROJECT_NAME).xcarchive" || (echo "$(RED)❌ Archive not found. Run 'make build ENV=prod' first.$(NC)" && exit 1)
	@bash -o pipefail -c 'xcodebuild -exportArchive \
		-archivePath $(DERIVED_DATA)/$(PROJECT_NAME).xcarchive \
		-exportOptionsPlist exportOptions.plist \
		-exportPath $(DERIVED_DATA)/Export $(BEAUTIFY)' \
	  && echo "$(GREEN)✅ IPA exported to $(DERIVED_DATA)/Export$(NC)"

# Build for connected device (Debug)
device-build:
	@bash Scripts/run-build-spinner.sh --mode device \
	  --project "$(PROJECT_NAME).xcodeproj" \
	  --scheme "$(SCHEME)" \
	  --derived-data "$(DERIVED_DATA)"

# Deploy to connected device
device-deploy:
	@echo "$(BLUE)Deploying to connected device...$(NC)"
	@if ! xcrun devicectl list devices | grep -q "iPhone\|iPad"; then \
		echo "$(RED)❌ No iOS device connected!$(NC)"; \
		echo "$(YELLOW)Please connect your iPhone and trust this computer.$(NC)"; \
		exit 1; \
	fi
	@DEVICE_UUID=$$(xcrun devicectl list devices | grep -E "iPhone|iPad" | grep -Eo "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}" | head -1); \
	APP_PATH="$(APP_DEVICE_PATH)"; \
	if [ ! -d "$$APP_PATH" ]; then \
		echo "$(YELLOW)Device build not found at $(APP_DEVICE_PATH). Building now...$(NC)"; \
		$(MAKE) device-build || exit 1; \
	fi; \
	if [ ! -d "$$APP_PATH" ]; then \
		echo "$(RED)❌ Expected device app at $(APP_DEVICE_PATH) not found.$(NC)"; \
		exit 1; \
	fi; \
	echo "$(BLUE)Installing to device $$DEVICE_UUID: $$APP_PATH$(NC)"; \
	xcrun devicectl device install app --device "$$DEVICE_UUID" "$$APP_PATH" || \
		(echo "$(YELLOW)If deployment failed, try:$(NC)" && \
		 echo "  1. Open Xcode and build/run once manually" && \
		 echo "  2. Check your device is unlocked" && \
		 echo "  3. Trust this computer on your device" && \
		 echo "  4. Enable Developer Mode (Settings > Privacy & Security)" && \
		 exit 1)
	@echo "$(GREEN)✅ App deployed successfully!$(NC)"

device-launch:
	@echo "$(BLUE)Launching app on device...$(NC)"
	@DEVICE_UUID=$$(xcrun devicectl list devices | grep -E "iPhone|iPad" | grep -Eo "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}" | head -1); \
	 xcrun devicectl device process launch --device $$DEVICE_UUID $(BUNDLE_ID) || echo "$(YELLOW)Note: App may need to be launched manually$(NC)"

# Simple build without destination (for deployment fallback)
build-simple:
	@echo "$(BLUE)Building for deployment...$(NC)"
	@bash -o pipefail -c 'xcodebuild -project $(PROJECT_NAME).xcodeproj \
		-scheme $(SCHEME) \
		-configuration $(CONFIGURATION_DEBUG) \
		-sdk iphoneos \
		-derivedDataPath $(DERIVED_DATA) \
		build $(BEAUTIFY)'

# Clean build artifacts
clean:
	@echo "$(BLUE)Cleaning build artifacts...$(NC)"
	@xcodebuild -project $(PROJECT_NAME).xcodeproj -scheme $(SCHEME) clean $(BEAUTIFY)
	@rm -rf $(DERIVED_DATA)
	@rm -rf ~/Library/Developer/Xcode/DerivedData/$(PROJECT_NAME)-*
	@echo "$(GREEN)✅ Clean completed!$(NC)"

# Install dependencies
install:
	@echo "$(BLUE)Installing dependencies...$(NC)"
	@# Install xcbeautify if not present
	@if ! command -v xcbeautify &> /dev/null; then \
		echo "$(YELLOW)Installing xcbeautify...$(NC)"; \
		brew install xcbeautify; \
	fi
	@# Install SwiftLint if not present
	@if ! command -v swiftlint &> /dev/null; then \
		echo "$(YELLOW)Installing SwiftLint...$(NC)"; \
		brew install swiftlint; \
	fi
	@# Install SwiftFormat if not present
	@if ! command -v swiftformat &> /dev/null; then \
		echo "$(YELLOW)Installing SwiftFormat...$(NC)"; \
		brew install swiftformat; \
	fi
	@# Resolve Swift packages
	@echo "$(BLUE)Resolving Swift packages...$(NC)"
	@xcodebuild -resolvePackageDependencies
	@echo "$(GREEN)✅ Dependencies installed!$(NC)"

# Watch for changes (requires fswatch)
watch:
	@echo "$(BLUE)Watching for changes...$(NC)"
	@if ! command -v fswatch &> /dev/null; then \
		echo "$(YELLOW)Installing fswatch...$(NC)"; \
		brew install fswatch; \
	fi
	@fswatch -o App Widget Packages | while read; do \
		echo "$(YELLOW)Changes detected, rebuilding...$(NC)"; \
		$(MAKE) sim-clean-run; \
	done

# Lint code
lint:
	@Scripts/run-lint-spinner.sh

# Format code
format:
	@echo "$(BLUE)Formatting code...$(NC)"
	@if command -v swiftformat &> /dev/null; then \
		swiftformat . --swiftversion 5.10; \
		echo "$(GREEN)✅ Code formatted!$(NC)"; \
	else \
		echo "$(YELLOW)SwiftFormat not installed. Run 'make install' first.$(NC)"; \
		exit 1; \
	fi

# Health check targets
.PHONY: meta-test clean-debt-smell health-report all

# Meta health check - HAF structure, documentation, project structure

meta-test:
	@echo "$(BLUE)Running meta health check...$(NC)"
	@echo "$(YELLOW)Checking HAF structure...$(NC)"
	@find Packages/TeumCore Packages/TeumApple -name "*.swift" | wc -l | xargs -I {} echo "  TeumCore + TeumApple files: {}"
	@echo "$(YELLOW)Checking documentation...$(NC)"
	@test -f ../README.md && echo "  ✅ README.md exists" || echo "  ❌ README.md missing"

	@test -d ../.prd && echo "  ✅ .prd/ directory exists" || echo "  ❌ .prd/ directory missing"
	@echo "$(GREEN)✅ Meta health check completed!$(NC)"

# Technical debt and code smell check
clean-debt-smell:
	@echo "$(BLUE)Checking for technical debt and code smells...$(NC)"
	@echo "$(YELLOW)Searching for Enhanced/V2/V3 files...$(NC)"
	@find . -name "*Enhanced*" -o -name "*V2*" -o -name "*V3*" -o -name "*_v2*" -o -name "*_v3*" | grep -E "\.(swift|md)$$" | head -10 || echo "  ✅ No versioned files found"
	@echo "$(YELLOW)Checking for TODOs and FIXMEs...$(NC)"
	@grep -r "TODO\|FIXME" --include="*.swift" . | wc -l | xargs -I {} echo "  Found {} TODO/FIXME comments"
	@echo "$(YELLOW)Checking for duplicate files...$(NC)"
	@find . -name "*.swift" -exec basename {} \; | sort | uniq -d | head -5 || echo "  ✅ No obvious duplicates"
	@echo "$(GREEN)✅ Technical debt check completed!$(NC)"

# Generate health report
health-report:
	@echo "$(BLUE)Generating health report...$(NC)"
	@echo "# Teum Project Health Report" > health_report.md
	@echo "Generated: $$(date)" >> health_report.md
	@echo "" >> health_report.md
	@echo "## Build Status" >> health_report.md
	@$(MAKE) sim-build > /dev/null 2>&1 && echo "✅ Build: Success" >> health_report.md || echo "❌ Build: Failed" >> health_report.md
	@echo "" >> health_report.md
	@echo "## Test Status" >> health_report.md
	@$(MAKE) test > /dev/null 2>&1 && echo "✅ Tests: Passing" >> health_report.md || echo "❌ Tests: Failed" >> health_report.md
	@echo "" >> health_report.md
	@echo "## Code Quality" >> health_report.md
	@$(MAKE) lint > /dev/null 2>&1 && echo "✅ Lint: Clean" >> health_report.md || echo "⚠️  Lint: Issues found" >> health_report.md
	@echo "" >> health_report.md
	@cat health_report.md
	@echo "$(GREEN)✅ Health report saved to health_report.md$(NC)"

# Run all health checks
all: clean sim-build test lint meta-test clean-debt-smell health-report
	@echo "$(GREEN)✅ All health checks completed!$(NC)"

# Quick commands
.PHONY: d t ta td b c i r p a e

d: build
t: test
ta: test-app
b: build
c: clean
i: install
r: run
p: deploy
a: archive
e: export-ipa

# Back-compat: keep old target name for archive
# Deprecated alias removed per zero-compat policy
