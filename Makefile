#import <UIKit/UIKit.h>

// FloatPill —— 悬浮消息胶囊
TARGET := iphone:clang:14.5:14.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = FloatPill
FloatPill_FILES = Tweak.xm FPCore.m FPPillUI.m
FloatPill_CFLAGS = -fobjc-arc -fobjc-exceptions -w
FloatPill_FRAMEWORKS = UIKit Foundation QuartzCore
FloatPill_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += FloatPillPrefs
include $(THEOS_MAKE_PATH)/aggregate.mk

after-install::
	install.exec "killall -9 SpringBoard"
