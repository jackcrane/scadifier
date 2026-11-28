PROJECT := Scadifier.xcodeproj
SCHEME := Scadifier
# Outside the repository: an app built under ~/Documents makes macOS ask for
# access to that folder whenever it runs.
DERIVED := $(HOME)/Library/Developer/Xcode/DerivedData/Scadifier-cli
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
	$(XCODEBUILD) test -quiet -parallel-testing-enabled NO

release: compiler
	$(XCODEBUILD) -configuration Release build -quiet

format:
	xcrun swift-format format --in-place --recursive $(SOURCES)

lint:
	xcrun swift-format lint --strict --recursive $(SOURCES)

clean:
	rm -rf $(DERIVED)
