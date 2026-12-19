# LegacyTune - Theos build for jailbroken iOS devices.
# Two supported slices, built separately (see build-ipa.yml matrix):
#   armv7: iOS 7.0 deployment, iPhoneOS 9.3 SDK (theos/sdks has no 7.x
#          SDK; 9.3 is its oldest device SDK and still has armv7 stubs)
#   arm64: iOS 11.0 deployment, iPhoneOS 11.4 SDK from theos/sdks
# Modern Xcode SDKs dropped armv7 and will not build the armv7 slice.
ARCHS ?= armv7
LT_ARCH := $(firstword $(ARCHS))
ifeq ($(LT_ARCH),arm64)
LT_SDK ?= 11.4
LT_DEPLOYMENT ?= 11.0
else
LT_SDK ?= 9.3
LT_DEPLOYMENT ?= 7.0
endif
TARGET ?= iphone:clang:$(LT_SDK):$(LT_DEPLOYMENT)
INSTALL_TARGET_PROCESSES = LegacyTune

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = LegacyTune
LegacyTune_FILES = $(wildcard src/*.m)
# Foundation first, and deliberately NO CFNetwork here: with the 9.3
# SDK stubs, direct NSMutableURLRequest/NSURLSession class references
# bind to CFNetwork ("Expected in: CFNetwork"), but on iOS 7 those
# classes live in Foundation, so dyld killed the app at launch
# (iPhone 4, iOS 7). The code therefore looks both classes up via
# NSClassFromString (src/LTURLLoadingCompat.h) and emits no
# _OBJC_CLASS_$_ symbols for them; linking CFNetwork explicitly or
# reordering frameworks would not change the stub attribution.
LegacyTune_FRAMEWORKS = Foundation UIKit AVFoundation Security
# GCD, blocks runtime, CommonCrypto and the stack protector all live in
# libSystem (via its re-exported sub-libraries); link it explicitly so
# the arm64 slice does not rely on transitive framework linkage alone.
# scripts/patch-sdk-stubs.py supplies the missing sub-library stubs in
# the CI SDK copy (11.4 SDK: libdispatch/libclosure/libcommonCrypto/...).
# arm64 additionally links -lclosure and -ldyld explicitly: in the
# 11.4 copy the block symbols (__Block_object_assign,
# __NSConcreteGlobalBlock, __NSConcreteStackBlock) and
# dyld_stub_binder (lazy binding, run 50335493752) did not resolve
# through libSystem's re-exports alone. The patch script creates
# usr/lib/libclosure.tbd / usr/lib/libdyld.tbd (install-names under
# /usr/lib/system/) in the CI SDK copy so -lclosure/-ldyld find
# them. -lc++abi likewise: @try/@catch in LTAppDelegate emits
# __Unwind_Resume, unresolved on arm64/11.4 (run 50342816121);
# stub exports it, crash-log @try stays. Staying on the 11.4 SDK (deployment iOS 11.0) instead of
# jumping to theos/sdks 14.5/16.5: those exist, but newer .tbd
# format/headers risk breaking the clang-11 Linux toolchain for
# one missing symbol. armv7 is unchanged and links neither.
ifeq ($(LT_ARCH),arm64)
LegacyTune_LIBRARIES = System closure dyld c++abi
else
LegacyTune_LIBRARIES = System
endif
# Explicit device target: without it the Linux toolchain clang defaults
# can make ld64 treat the output as iOS Simulator ("building for iOS
# Simulator, but linking in .tbd built for iOS"). The triple is derived
# from ARCHS so armv7 stays armv7-apple-ios7.0 and arm64 becomes
# arm64-apple-ios11.0; -miphoneos-version-min pins the deployment target
# even though the SDK is newer.
LegacyTune_CFLAGS = -fobjc-arc -Wno-deprecated-declarations \
	-target $(LT_ARCH)-apple-ios$(LT_DEPLOYMENT) \
	-miphoneos-version-min=$(LT_DEPLOYMENT)
LegacyTune_LDFLAGS = -target $(LT_ARCH)-apple-ios$(LT_DEPLOYMENT) \
	-miphoneos-version-min=$(LT_DEPLOYMENT)
LegacyTune_INSTALL_PATH = /Applications
LegacyTune_RESOURCE_DIRS = Resources
# Pseudo-sign with entitlements (ldid -S<file> -I<bundle-id>): the IPA
# stays unsigned for AppSync/jailbroken devices, but the signature must
# carry application-identifier/get-task-allow/keychain-access-groups
# matching the bundle id. Bare "ldid -S" produced identifier
# "LegacyTune.<hash>.unsigned" with no entitlements blob; on iOS 7 the
# app installed via AppSync but was killed instantly on launch
# (sandbox/amfid), with no icon shown. No Apple identity, no App Store.
LegacyTune_CODESIGN_FLAGS = -S$(THEOS_PROJECT_DIR)/entitlements.plist -Icom.ben-bit-code208.legacytune

include $(THEOS_MAKE_PATH)/application.mk
