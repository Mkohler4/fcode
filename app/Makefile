APP_NAME := fcode
PRODUCT_NAME := FcodeApp
CONFIGURATION ?= debug
BUILD_DIR := build
APP_BUNDLE := $(BUILD_DIR)/$(APP_NAME).app
EXECUTABLE := .build/$(CONFIGURATION)/$(PRODUCT_NAME)
SIGN_IDENTITY ?= -
CODESIGN_FLAGS ?=

.PHONY: build run test app verify-app rebuild clean

build:
	swift build

run: build
	"$(EXECUTABLE)"

test:
	swift test

# Wraps the SwiftPM executable in a minimal .app bundle so it launches from
# Finder with a real window (entitlements/Keychain access need a bundle id).
RESOURCE_BUNDLE := .build/$(CONFIGURATION)/Highlightr_Highlightr.bundle

app: build
	rm -rf "$(APP_BUNDLE)"
	mkdir -p "$(APP_BUNDLE)/Contents/MacOS" "$(APP_BUNDLE)/Contents/Resources"
	cp "$(EXECUTABLE)" "$(APP_BUNDLE)/Contents/MacOS/$(APP_NAME)"
	cp -R "$(RESOURCE_BUNDLE)" "$(APP_BUNDLE)/Contents/Resources/"
	printf '%s\n' \
		'<?xml version="1.0" encoding="UTF-8"?>' \
		'<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
		'<plist version="1.0">' \
		'<dict>' \
		'  <key>CFBundleDevelopmentRegion</key>' \
		'  <string>en</string>' \
		'  <key>CFBundleExecutable</key>' \
		'  <string>$(APP_NAME)</string>' \
		'  <key>CFBundleIdentifier</key>' \
		'  <string>app.fcode.FcodeApp</string>' \
		'  <key>CFBundleInfoDictionaryVersion</key>' \
		'  <string>6.0</string>' \
		'  <key>CFBundleName</key>' \
		'  <string>fcode</string>' \
		'  <key>CFBundlePackageType</key>' \
		'  <string>APPL</string>' \
		'  <key>CFBundleShortVersionString</key>' \
		'  <string>0.0.1</string>' \
		'  <key>CFBundleVersion</key>' \
		'  <string>1</string>' \
		'  <key>LSMinimumSystemVersion</key>' \
		'  <string>26.0</string>' \
		'  <key>NSHighResolutionCapable</key>' \
		'  <true/>' \
		'</dict>' \
		'</plist>' > "$(APP_BUNDLE)/Contents/Info.plist"
	codesign --force --sign "$(SIGN_IDENTITY)" $(CODESIGN_FLAGS) "$(APP_BUNDLE)"
	$(MAKE) verify-app

verify-app:
	test -x "$(APP_BUNDLE)/Contents/MacOS/$(APP_NAME)"
	test -d "$(APP_BUNDLE)/Contents/Resources/Highlightr_Highlightr.bundle"
	plutil -lint "$(APP_BUNDLE)/Contents/Info.plist"
	codesign --verify --strict "$(APP_BUNDLE)"

rebuild: clean app

clean:
	rm -rf .build "$(BUILD_DIR)"
