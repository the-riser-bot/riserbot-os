################################################################################
#
# riserbot-frontend
#
# Pinned to a release tag of riserbot-frontend. To upgrade: push the new tag in
# riserbot-frontend, then change RISERBOT_FRONTEND_VERSION and RISERBOT_FRONTEND_COMMIT together.
#
# NOT BUILT YET: written from the project's CMakeLists.txt and scripts/deploy.sh, never run through Buildroot.
# The project builds Slint with FetchContent + cargo when no Slint SDK is found (network + Rust at build time).
#
################################################################################

RISERBOT_FRONTEND_VERSION = v0.6.0
# First 6 characters of the commit the tag points to (shown as v0.6.0-<commit> in the About page)
RISERBOT_FRONTEND_COMMIT = 0db104
RISERBOT_FRONTEND_SITE = $(call github,the-riser-bot,riserbot-frontend,$(RISERBOT_FRONTEND_VERSION))
RISERBOT_FRONTEND_DEPENDENCIES = host-rustc mesa3d libinput libxkbcommon fontconfig

RISERBOT_FRONTEND_CONF_OPTS = \
	-DRB_COMMIT=$(RISERBOT_FRONTEND_COMMIT) \
	-DSLINT_FEATURE_BACKEND_LINUXKMS=ON \
	-DSLINT_FEATURE_RENDERER_SOFTWARE=ON

# The project has no install() rule; the binary links libslint_cpp.so (scripts/deploy.sh copies it next to the binary)
define RISERBOT_FRONTEND_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(RISERBOT_FRONTEND_BUILDDIR)/riserbot-frontend $(TARGET_DIR)/usr/bin/riserbot-frontend
	for f in $$(find $(RISERBOT_FRONTEND_BUILDDIR) -name 'libslint_cpp.so*' -type f); do \
		$(INSTALL) -D -m 0755 $$f $(TARGET_DIR)/usr/lib/$$(basename $$f); \
	done
endef

$(eval $(cmake-package))
