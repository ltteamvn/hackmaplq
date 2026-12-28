THEOS_DEVICE_IP = 127.0.0.1
ARCHS = arm64
TARGET = iphone:clang:latest:13.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AovVisionStealth

AovVisionStealth_FILES = Tweak.mm
AovVisionStealth_CFLAGS = -fobjc-arc -O2 -Wall -Wno-unused-function
AovVisionStealth_CCFLAGS = -std=c++17 -fobjc-arc -O2 -Wall -Wno-unused-function
AovVisionStealth_FRAMEWORKS = Foundation UIKit
AovVisionStealth_LIBRARIES = substrate
AovVisionStealth_EXTRA_FRAMEWORKS = 

# If using Dobby instead of MSHookFunction, link libdobby.a:
# AovVisionStealth_LDFLAGS = -L./libs -ldobby

include $(THEOS_MAKE_PATH)/tweak.mk
