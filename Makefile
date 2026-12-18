# LegacyTune - Theos build for jailbroken iOS 7 / armv7 devices.
# Requires Theos with an iPhoneOS 7.x SDK (or a compatible patched SDK).
# Modern Xcode/Theos SDKs may refuse armv7 + iOS 7 deployment targets.
ARCHS ?= armv7
TARGET ?= iphone:clang:7.1:7.0
INSTALL_TARGET_PROCESSES = LegacyTune

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = LegacyTune
LegacyTune_FILES = $(wildcard src/*.m)
LegacyTune_FRAMEWORKS = UIKit Foundation AVFoundation Security
LegacyTune_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
LegacyTune_INSTALL_PATH = /Applications
LegacyTune_RESOURCE_DIRS = Resources
# Pseudo-sign only (ldid -S): the IPA stays unsigned for AppSync/jailbroken
# devices. No Apple signing identity, no App Store build.
LegacyTune_CODESIGN_FLAGS = -S

include $(THEOS_MAKE_PATH)/application.mk
