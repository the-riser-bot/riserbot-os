################################################################################
#
# riserbot-frontend
#
# Pinned to a release tag of riserbot-frontend. To upgrade: push the new tag in
# riserbot-frontend, then change RISERBOT_FRONTEND_VERSION and RISERBOT_FRONTEND_COMMIT together.
#
# Slint is NOT built here: the project's CMakeLists.txt falls back to FetchContent + cargo (very slow, needs Rust)
# only when find_package(Slint) fails, so we hand it the prebuilt arm64 SDK instead.
#
################################################################################

RISERBOT_FRONTEND_VERSION = v0.8.0
# First 7 characters of the commit the tag points to (shown as v0.8.0-<commit> in the About page)
RISERBOT_FRONTEND_COMMIT = 44955c8
# The GitHub tarball leaves the submodules (external/contracts, external/ui-common: fonts etc.) empty, so clone with git
RISERBOT_FRONTEND_SITE = https://github.com/the-riser-bot/riserbot-frontend.git
RISERBOT_FRONTEND_SITE_METHOD = git
RISERBOT_FRONTEND_GIT_SUBMODULES = YES
RISERBOT_FRONTEND_DEPENDENCIES = mesa3d libinput seatd libxkbcommon fontconfig

# Slint comes from the prebuilt arm64 SDK (build.sh exports RISERBOT_SLINT_SDK); building Slint from source takes very long.
# Buildroot's toolchain file limits find_package to the sysroot, so the SDK is added to CMAKE_FIND_ROOT_PATH too
# (setting it replaces the default, hence STAGING_DIR is listed again).
# SlintConfig.cmake downloads the host slint-compiler by itself (needs network at configure time).
ifeq ($(RISERBOT_SLINT_SDK),)
$(error riserbot-frontend: RISERBOT_SLINT_SDK is not set; it must point to the unpacked arm64 Slint SDK (build.sh sets it))
endif

RISERBOT_FRONTEND_CONF_OPTS = \
	-DRB_COMMIT=$(RISERBOT_FRONTEND_COMMIT) \
	-DCMAKE_PREFIX_PATH=$(RISERBOT_SLINT_SDK) \
	-DCMAKE_FIND_ROOT_PATH="$(STAGING_DIR);$(RISERBOT_SLINT_SDK)"

# The project has no install() rule; the binary links libslint_cpp.so (scripts/deploy.sh copies it next to the binary)
define RISERBOT_FRONTEND_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(RISERBOT_FRONTEND_BUILDDIR)/riserbot-frontend $(TARGET_DIR)/usr/bin/riserbot-frontend
	for f in $(RISERBOT_SLINT_SDK)/lib/libslint_cpp.so*; do \
		$(INSTALL) -D -m 0755 $$f $(TARGET_DIR)/usr/lib/$$(basename $$f); \
	done
endef

$(eval $(cmake-package))
