################################################################################
#
# riserbotd
#
# Pinned to a release tag of riserbot-backend. To upgrade: push the new tag in
# riserbot-backend, then change RISERBOTD_VERSION and RISERBOTD_COMMIT together.
#
################################################################################

RISERBOTD_VERSION = v0.7.0
# First 7 characters of the commit the tag points to (shown as v0.7.0-<commit> in the About page);
# the tarball has no .git, so it must be given.
RISERBOTD_COMMIT = 4da5d61
RISERBOTD_SITE = $(call github,the-riser-bot,riserbot-backend,$(RISERBOTD_VERSION))

# The project fetches mbedTLS with CMake FetchContent on the first configure, so the build needs network access.
RISERBOTD_CONF_OPTS = -DRISERBOT_COMMIT=$(RISERBOTD_COMMIT)

# The project has no install() rule.
# Buildroot builds with BUILD_SHARED_LIBS=ON, which also reaches the FetchContent mbedTLS, so riserbotd links its
# 3rdparty libraries (libeverest.so, libp256m.so) dynamically; without them in the rootfs it fails to start
# ("error while loading shared libraries").
define RISERBOTD_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(RISERBOTD_BUILDDIR)/riserbotd $(TARGET_DIR)/usr/bin/riserbotd
	for f in $$(find $(RISERBOTD_BUILDDIR)/_deps/mbedtls-build -name 'libeverest.so*' -o -name 'libp256m.so*'); do \
		$(INSTALL) -D -m 0755 $$f $(TARGET_DIR)/usr/lib/$$(basename $$f); \
	done
endef

$(eval $(cmake-package))
