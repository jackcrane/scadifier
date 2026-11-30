PROJECT := Scadifier.xcodeproj
SCHEME := Scadifier
# Outside the repository: an app built under ~/Documents makes macOS ask for
# access to that folder whenever it runs.
DERIVED := $(HOME)/Library/Developer/Xcode/DerivedData/Scadifier-cli
XCODEBUILD := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination 'platform=macOS,arch=$(shell uname -m)' -derivedDataPath $(DERIVED)
APP := $(DERIVED)/Build/Products/Debug/Scadifier.app
SOURCES := Scadifier ScadifierTests

.PHONY: build run test release format lint network-policy clean compiler git
.DEFAULT_GOAL := build

# Fetches the bundled OpenSCAD if it is missing or out of date.
compiler:
	Vendor/OpenSCAD/fetch.sh

# Fetches the bundled git if it is missing or out of date.
git:
	Vendor/Git/fetch.sh

build: compiler git
	$(XCODEBUILD) -configuration Debug build -quiet

run: build
	open $(APP)

test: compiler git
	$(XCODEBUILD) test -quiet -parallel-testing-enabled NO

release: compiler git
	$(XCODEBUILD) -configuration Release build -quiet

format:
	xcrun swift-format format --in-place --recursive $(SOURCES)

lint: network-policy
	xcrun swift-format lint --strict --recursive $(SOURCES)

# The app reaches the AI provider only through the Scadifier API, and holds no key.
network-policy:
	@if grep -rnIE 'api\.anthropic\.com|sk-ant-' Scadifier Config; then \
		echo "The app must not name the AI provider's host or hold its key."; exit 1; fi

clean:
	rm -rf $(DERIVED)
