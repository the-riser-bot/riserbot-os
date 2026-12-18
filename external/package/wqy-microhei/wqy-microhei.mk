################################################################################
#
# wqy-microhei
#
################################################################################

WQY_MICROHEI_VERSION = 0.2.0-beta
WQY_MICROHEI_SOURCE = wqy-microhei-$(WQY_MICROHEI_VERSION).tar.gz
WQY_MICROHEI_SITE = https://downloads.sourceforge.net/project/wqy/wqy-microhei/$(WQY_MICROHEI_VERSION)
WQY_MICROHEI_LICENSE = Apache-2.0 or GPL-3.0-with-font-exception
WQY_MICROHEI_LICENSE_FILES = LICENSE_Apache2.txt LICENSE_GPLv3.txt

define WQY_MICROHEI_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/wqy-microhei.ttc \
		$(TARGET_DIR)/usr/share/fonts/wqy-microhei/wqy-microhei.ttc
endef

$(eval $(generic-package))
