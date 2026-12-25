APP := .build/MarkupMatic.app
CONFIG ?= debug
ICON := .build/AppIcon.icns
EXECUTABLE := .build/$(CONFIG)/MarkupMatic
ifneq ($(wildcard /Applications/Xcode.app/Contents/Developer),)
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
endif

.PHONY: app bundle package notarize appstore test run
app: .build/AppIcon.icns
	swift build -c $(CONFIG)
	$(MAKE) bundle
	codesign --force --sign - "$(APP)"
	codesign --verify --strict "$(APP)"
	touch "$(APP)"

# Shared by the local app and the isolated distribution build, before signing.
bundle: $(ICON)
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	install -m 644 "$(ICON)" LICENSE Resources/PrivacyInfo.xcprivacy "$(APP)/Contents/Resources/"
	install -m 644 Resources/Info.plist "$(APP)/Contents/"
	install -m 755 "$(EXECUTABLE)" "$(APP)/Contents/MacOS/MarkupMatic"
	test -s "$(APP)/Contents/Resources/$$(plutil -extract CFBundleIconFile raw "$(APP)/Contents/Info.plist")"

appstore: .build/AppIcon.icns
	bash Scripts/AppStore.sh

package notarize: .build/AppIcon.icns
	bash Scripts/Sparkle.sh
	bash Scripts/Package.sh $@

.build/AppIcon.iconset/icon_512x512@2x.png: Scripts/Icon.swift Sources/MarkupMatic/ApplicationIcon.swift
	mkdir -p .build
	swiftc -parse-as-library $^ -o .build/IconWriter
	.build/IconWriter .build/AppIcon.iconset

.build/AppIcon.icns: .build/AppIcon.iconset/icon_512x512@2x.png
	iconutil -c icns .build/AppIcon.iconset -o $@

.PHONY: format
format:
	xcrun swift-format format --in-place --recursive Sources Tests Scripts

test:
	swift test

run: app
	open $(APP)
