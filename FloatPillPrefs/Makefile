TARGET := iphone:clang:14.5:14.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = FloatPillPrefs
FloatPillPrefs_FILES = FPRootListController.m
FloatPillPrefs_FRAMEWORKS = UIKit Foundation
FloatPillPrefs_PRIVATE_FRAMEWORKS = Preferences
FloatPillPrefs_LDFLAGS = -F$(TARGET_PRIVATE_FRAMEWORK_PATH)
FloatPillPrefs_CFLAGS = -fobjc-arc -fobjc-exceptions -w
FloatPillPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
