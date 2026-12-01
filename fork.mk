# NFB-FORK: the fork's additions to the tweak's build, included by Makefile
# right before tweak.mk, so upstream's Makefile keeps only that one line.

# When this build was made (UTC), shown under Settings > Debug with the
# commit (Fork/Settings/ForkSettingsUI.x).
NFB_BUILD_DATE := $(shell date -u +%Y-%m-%dT%H:%M:%SZ)

# Registered places (Fork/Core/BHTSensitiveZones) and Location.x.
BHTwitter_FRAMEWORKS += CoreLocation

BHTwitter_CFLAGS += -DNFB_BUILD_DATE_STRING='"$(NFB_BUILD_DATE)"'
