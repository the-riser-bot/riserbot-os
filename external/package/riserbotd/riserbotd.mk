################################################################################
#
# riserbotd
#
# Pinned to a release tag of riserbot-backend. To upgrade: push the new tag in
# riserbot-backend, then change RISERBOTD_VERSION and RISERBOTD_COMMIT together.
#
################################################################################

RISERBOTD_VERSION = v0.5.0
# First 6 characters of the commit the tag points to (shown as v0.5.0-<commit> in the About page);
# the tarball has no .git, so it must be given.
RISERBOTD_COMMIT = fd94f3
RISERBOTD_SITE = $(call github,the-riser-bot,riserbot-backend,$(RISERBOTD_VERSION))

# The project fetches mbedTLS with CMake FetchContent on the first configure, so the build needs network access.
RISERBOTD_CONF_OPTS = -DRISERBOT_COMMIT=$(RISERBOTD_COMMIT)

# The project has no install() rule
define RISERBOTD_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(RISERBOTD_BUILDDIR)/riserbotd $(TARGET_DIR)/usr/bin/riserbotd
endef

$(eval $(cmake-package))
