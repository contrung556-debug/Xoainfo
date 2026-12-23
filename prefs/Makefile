export ARCHS = arm64 arm64e
TARGET := iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = Preferences

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = XAIDeepPrefs

XAIDeepPrefs_FILES = XAIDeepPrefs.m
XAIDeepPrefs_INSTALL_PATH = /Library/PreferenceBundles
XAIDeepPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
XAIDeepPrefs_PRIVATE_FRAMEWORKS = Preferences
XAIDeepPrefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk
