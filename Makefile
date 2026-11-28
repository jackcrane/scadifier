PROJECT := Scadifier.xcodeproj
SCHEME := Scadifier
DERIVED := build
XCODEBUILD := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination 'platform=macOS,arch=$(shell uname -m)' -derivedDataPath $(DERIVED)
APP := $(DERIVED)/Build/Products/Debug/Scadifier.app
SOURCES := Scadifier ScadifierTests

.PHONY: build run test release format lint clean

build:
	$(XCODEBUILD) -configuration Debug build -quiet

run: build
	open $(APP)

test:
	$(XCODEBUILD) test -quiet

release:
	$(XCODEBUILD) -configuration Release build -quiet

format:
	xcrun swift-format format --in-place --recursive $(SOURCES)

lint:
	xcrun swift-format lint --strict --recursive $(SOURCES)

clean:
	rm -rf $(DERIVED)
