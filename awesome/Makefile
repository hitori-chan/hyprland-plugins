# awesome — the unified shell plugin.
#
# Standalone build: an inherited PKG_CONFIG_PATH wins (hyprpm's header
# cache, the gate's scratch headers), and with no fork installed this falls
# through to the installed prefix, which must be the fork's (/usr/local).
#
# Dependencies: Hyprland itself, plus sdbus-c++ (the fd.o notification
# daemon), librsvg (icons), libudev (battery uevents), and pangocairo
# (text) which Hyprland's .pc does not carry.
NAME       := awesome
PKGS       := hyprland pixman-1 libdrm
# libeis: the input-capture protocol header includes it, Hyprland's .pc
# does not carry it
PKGS_EXTRA := librsvg-2.0 libudev pangocairo libeis-1.0
LIBS_EXTRA := sdbus-c++ librsvg-2.0 libudev pangocairo

GATE_PKG_CONFIG_PATH := $(PKG_CONFIG_PATH)
PKG_CONFIG_PATH := $(if $(PKG_CONFIG_PATH),$(PKG_CONFIG_PATH):)/usr/local/share/pkgconfig
export PKG_CONFIG_PATH

CXX       ?= g++
CXXFLAGS  ?= -O2
# A compiler launcher (ccache): the gate's entry points set it
# (gate/memcap.sh), so unchanged sources (a rebase's fresh mtimes, a
# re-staged header set, the sweep revisiting a commit) compile from the
# cache; hyprpm's build stays the plain compiler. A launcher, not the
# compiler: it stays out of the target stamp. Paths under the checkout
# hash relative, so every worktree shares the hits.
CCACHE    ?=
export CCACHE_BASEDIR := $(abspath ..)
HL_CFLAGS := $(shell pkg-config --cflags $(PKGS) $(PKGS_EXTRA))
CXXFLAGS  += -std=c++26 -Wall -fPIC -fno-gnu-unique -MMD -MP -I. $(HL_CFLAGS)
LDFLAGS   += -shared -Wl,--version-script=plugin.ver
LDLIBS    += $(shell pkg-config --libs $(LIBS_EXTRA))

# GATE=1 is the gate's variant (awesome-gate.so, loaded by the nested): its
# test seams compile in under AWESOME_GATE, from objects of its own. The
# release build — hyprpm's, and the gate's deploy rehearsal — never has
# them.
ifeq ($(GATE),1)
CXXFLAGS += -DAWESOME_GATE
OBJDIR   := .build-gate
TARGET   := $(NAME)-gate.so
PCH      := $(OBJDIR)/pch.hpp
else
OBJDIR   := .build
TARGET   := $(NAME).so
endif
# one unit per file; subdirectory units (windows/, notify/, shell/,
# system/) build to the same tree so their object names stay unique
OBJS   := $(patsubst %.cpp,$(OBJDIR)/%.o,$(shell find . -name '*.cpp' -not -path './.build*' -not -path './test/*'))

# The build's target: compiler and flags (they carry the header roots).
# Every object depends on this stamp, rewritten only when it changes, so
# another header root (the gate's staged set vs the installed one)
# rebuilds everything. Under a system include dir (/usr/local/include) a
# fork installed over the same root is invisible to -MMD — GCC never lists
# system headers in the .d files — so there the fork's version.h joins the
# stamp. A staged set is tracked header by header (cmake --install keeps
# the sources' mtimes): a fork change that touches no header rebuilds only
# what includes version.h.
HL_VERSION_H := $(firstword $(wildcard $(patsubst -I%,%/hyprland/src/version.h,$(filter -I%,$(HL_CFLAGS)))))
STAMP        := $(OBJDIR)/target.stamp
STAMP_TEXT   := $(CXX) $(CXXFLAGS) $(if $(filter /usr/%,$(HL_VERSION_H)),$(shell cksum < $(HL_VERSION_H)))
# the link's own target: the version script and the libraries relink, they
# never recompile
LINK_STAMP   := $(OBJDIR)/link.stamp
LINK_TEXT    := $(LDFLAGS) $(LDLIBS)

all: $(TARGET)

$(STAMP): FORCE | $(OBJDIR)
	@echo '$(STAMP_TEXT)' | cmp -s - $@ || echo '$(STAMP_TEXT)' > $@
$(LINK_STAMP): FORCE | $(OBJDIR)
	@echo '$(LINK_TEXT)' | cmp -s - $@ || echo '$(LINK_TEXT)' > $@

$(TARGET): $(OBJS) plugin.ver $(LINK_STAMP)
	$(CXX) $(LDFLAGS) $(OBJS) -o $@ $(LDLIBS)

# The gate variant's precompiled header (core/pch.hpp; the release build
# stays plain): GCC takes $(PCH).gch for the -include'd copy beside it,
# built with the units' own flags. ccache caches units through it only
# with these sloppiness bits, and hashes the .gch, which GCC never builds
# the same twice: it comes from the cache too
ifdef PCH
PCH_FLAGS := -include $(PCH) -Winvalid-pch
export CCACHE_SLOPPINESS := pch_defines,time_macros
$(PCH): core/pch.hpp | $(OBJDIR)
	cp $< $@
$(PCH).gch: $(PCH) Makefile $(STAMP)
	$(CCACHE) $(CXX) $(CXXFLAGS) -x c++-header $< -o $@
endif

# one object per unit; -MMD tracks the plugin's own headers, the stamp
# the target's
$(OBJDIR)/%.o: %.cpp Makefile $(STAMP) $(if $(PCH),$(PCH).gch) | $(OBJDIR)
	@mkdir -p $(dir $@)
	$(CCACHE) $(CXX) $(CXXFLAGS) $(PCH_FLAGS) -c $< -o $@

$(OBJDIR):
	@mkdir -p $@

-include $(shell find $(OBJDIR) -name '*.d' 2>/dev/null)

# the headless unit harness (pure core; no compositor), incremental: its
# own objects, its own dir. The core headers it includes reach a few fork
# headers (the hop's event-loop types; test/stubs.cpp supplies the
# symbols): resolved from the SAME header set as the plugin's, and
# rebuilt with it (the stamp)
TEST_SRCS     := $(wildcard test/*.cpp) core/store.cpp core/state.cpp
TEST_OBJS     := $(patsubst %.cpp,.build-test/%.o,$(TEST_SRCS))
TEST_INCLUDES := $(filter -I%,$(HL_CFLAGS))

.build-test/%.o: %.cpp Makefile $(STAMP)
	@mkdir -p $(dir $@)
	$(CCACHE) $(CXX) -std=c++26 -Wall -MMD -MP -I.. -I. $(TEST_INCLUDES) -c $< -o $@

.build-test/awesome-test: $(TEST_OBJS)
	$(CXX) $(TEST_OBJS) -o $@ $(shell pkg-config --libs librsvg-2.0 sdbus-c++)

test: .build-test/awesome-test
	.build-test/awesome-test

-include $(shell find .build-test -name '*.d' 2>/dev/null)

# the gate's preflight resolves the header root through this
print-hl-cflags:
	@echo $(HL_CFLAGS)

# the integration gate (nested compositor; see gate/gate.sh): the plugin's
# behavioral contract. Unit tests are `make test`; the gate is the rest.
# ARGS passes through to gate.sh (-s fork dir, bin, -b/-k selection). The
# gate builds the plugin itself, against the caller's exact header set:
# hand it the caller's PKG_CONFIG_PATH, not this file's installed-prefix
# fallback (the preflight refuses a mixed path).
gate:
	env PKG_CONFIG_PATH="$(GATE_PKG_CONFIG_PATH)" bash gate/gate.sh $(ARGS)

clean:
	rm -rf .build .build-gate .build-test $(NAME).so $(NAME)-gate.so

.PHONY: all test gate clean print-hl-cflags FORCE
