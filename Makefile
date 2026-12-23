APP := .build/MarkupMatic.app
CONFIG ?= debug
ifneq ($(wildcard /Applications/Xcode.app/Contents/Developer),)
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
endif

.PHONY: app test run
app: .build/AppIcon.icns
	swift build -c $(CONFIG)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	install -m 644 .build/AppIcon.icns $(APP)/Contents/Resources/
	install -m 644 Resources/Info.plist $(APP)/Contents/
	install -m 755 .build/$(CONFIG)/MarkupMatic $(APP)/Contents/MacOS/
	test -s "$(APP)/Contents/Resources/$$(plutil -extract CFBundleIconFile raw $(APP)/Contents/Info.plist)"
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)
	touch $(APP)

.build/AppIcon.icns: Scripts/Icon.swift Sources/MarkupMatic/ApplicationIcon.swift
	mkdir -p .build
	swiftc -parse-as-library $^ -o .build/IconWriter
	.build/IconWriter .build/AppIcon.iconset
	iconutil -c icns .build/AppIcon.iconset -o $@

.PHONY: format
format:
	xcrun swift-format format --in-place --recursive Sources Tests Scripts

test:
	swift test

run: app
	open $(APP)
