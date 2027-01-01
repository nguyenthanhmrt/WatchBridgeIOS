TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = WatchBridgeBulletin
WatchBridgeBulletin_FILES = Tweak.xm
WatchBridgeBulletin_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
WatchBridgeBulletin_FRAMEWORKS = Foundation UIKit CoreFoundation
WatchBridgeBulletin_EXTRA_FRAMEWORKS =

include $(THEOS_MAKE_PATH)/tweak.mk
