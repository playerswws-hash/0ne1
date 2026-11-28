export THEOS_PACKAGE_SCHEME = rootless
ARCHS = arm64 arm64e
TARGET := iphone:clang:latest:15.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AniTimeLite
AniTimeLite_FILES = Tweak.x
AniTimeLite_FRAMEWORKS = UIKit ImageIO CoreGraphics QuartzCore
AniTimeLite_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tweak.mk
