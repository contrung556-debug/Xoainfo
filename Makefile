TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e

# rootless (Dopamine / palera1n rootless): giữ nguyên dòng dưới
THEOS_PACKAGE_SCHEME := rootless
# Nếu dùng roothide thì đổi thành:
# THEOS_PACKAGE_SCHEME := roothide

TWEAK_NAME := XAI

XAI_FILES := Tweak.xm
XAI_CFLAGS := -fobjc-arc -O2 \
	-Wno-deprecated-declarations \
	-Wno-unused-function \
	-Wno-unused-variable \
	-Wno-unused-parameter \
	-Wno-unused-but-set-variable
XAI_FRAMEWORKS := UIKit Foundation
# Link substrate (bat buoc cho %hook khi build bang theos tren CI)
XAI_LIBRARIES := substrate

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "launchctl kickstart -k system/com.apple.SpringBoard"
