# LegacyTune - Theos build for jailbroken iOS 7 / armv7 devices.
# theos/sdks has no iPhoneOS 7.x SDK; its oldest device SDK is 9.3, so we
# compile against the 9.3 SDK headers/stubs with an iOS 7.0 deployment
# target. Modern Xcode SDKs dropped armv7 and will not build this.
ARCHS ?= armv7
TARGET ?= iphone:clang:9.3:7.0
INSTALL_TARGET_PROCESSES = LegacyTune

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = LegacyTune
LegacyTune_FILES = $(wildcard src/*.m)
LegacyTune_FRAMEWORKS = UIKit Foundation AVFoundation Security
# Explicit device target: without it the Linux toolchain clang defaults
# can make ld64 treat the output as iOS Simulator ("building for iOS
# Simulator, but linking in .tbd built for iOS"). armv7-apple-ios7.0 is a
# physical-device triple; -miphoneos-version-min pins the deployment
# target to iOS 7.0 even though the SDK is 9.3.
LegacyTune_CFLAGS = -fobjc-arc -Wno-deprecated-declarations \
	-target armv7-apple-ios7.0 -miphoneos-version-min=7.0
LegacyTune_LDFLAGS = -target armv7-apple-ios7.0 -miphoneos-version-min=7.0
LegacyTune_INSTALL_PATH = /Applications
LegacyTune_RESOURCE_DIRS = Resources
# Pseudo-sign only (ldid -S): the IPA stays unsigned for AppSync/jailbroken
# devices. No Apple signing identity, no App Store build.
LegacyTune_CODESIGN_FLAGS = -S

include $(THEOS_MAKE_PATH)/application.mk
