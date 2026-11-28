PROJECT := Scadifier.xcodeproj
SCHEME := Scadifier
DERIVED := build
XCODEBUILD := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination 'platform=macOS,arch=$(shell uname -m)' -derivedDataPath $(DERIVED)
APP := $(DERIVED)/Build/Products/Debug/Scadifier.app
SOURCES := Scadifier ScadifierTests

.PHONY: build run test release format lint clean compiler
.DEFAULT_GOAL := build

# Fetches the bundled OpenSCAD if it is missing or out of date.
compiler:
	Vendor/OpenSCAD/fetch.sh

build: compiler
	$(XCODEBUILD) -configuration Debug build -quiet

run: build
	open $(APP)

test: compiler
	$(XCODEBUILD) test -quiet

release: compiler
	$(XCODEBUILD) -configuration Release build -quiet

format:
	xcrun swift-format format --in-place --recursive $(SOURCES)

lint:
	xcrun swift-format lint --strict --recursive $(SOURCES)

clean:
	rm -rf $(DERIVED)
