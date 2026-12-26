# The nested's private host compositor and the pinned Aquamarine. Sourced
# by harness.sh, launch.sh, stop.sh and fork.sh.
#
# The nested Hyprland runs aquamarine's WAYLAND backend (its headless
# backend cannot allocate buffers on its own), so it needs a parent
# compositor: a private headless labwc, never the user's live session (an
# output, a workspace and a window there would catch the user's binds and
# cursor). Its own socket, no input devices, never connected to the live
# display, rendering through the GPU render node. The live session is not
# a party to any run.
#
# The nested also loads aquamarine at the fork's flake.lock pin, built
# once into $HYPR_GATE_TMP/deps with the aquamarine package's patches (the
# plane API the fork compiles against). Only the nested loads this build.

HYPR_GATE_TMP="${HYPR_GATE_TMP:-/tmp/hypr-gate}"
HOST_DIR="$HARNESS_DIR/host"
HOST_BIN="${HYPR_HOST_BIN:-$(command -v labwc 2>/dev/null)}"
HOST_LIBS="${HYPR_HOST_LIBS:-}" # LD_LIBRARY_PATH for an unpacked labwc (HYPR_HOST_BIN)
AQ_URL="${HYPR_AQ_URL:-https://github.com/hyprwm/aquamarine}"
AQ_PKG="${HYPR_AQ_PKG:-$HOME/repo/PKGBUILDs/aquamarine}"

# A recorded pid is ours only while it still runs what WE started: the
# process's environment or command line carries our private path (a pid
# file outlives a crash and a reboot; the pid is then someone else's).
_owns_pid() { # _owns_pid <pidfile> <environ|cmdline> <needle>: prints the pid
	local p
	p="$(cat "$1" 2>/dev/null)"
	[[ "$p" =~ ^[0-9]+$ ]] && grep -Fzq -- "$3" "/proc/$p/$2" 2>/dev/null && printf '%s\n' "$p"
}

# labwc carries a file capability (cap_sys_nice), which closes its /proc
# environ to us: the host is known by its pid and start time.
_start_time() { # _start_time <pid>: field 22 of its stat
	local s
	s="$(cat "/proc/$1/stat" 2>/dev/null)" || return 1
	set -- ${s##*) }
	printf '%s\n' "${20:-}"
}

host_pid() {
	local p='' t=''
	read -r p t 2>/dev/null <"$HOST_DIR/pid"
	[[ "$p" =~ ^[0-9]+$ && -n "$t" && "$(_start_time "$p")" == "$t" ]] && printf '%s\n' "$p"
}

host_alive() {
	host_pid >/dev/null &&
		[[ -S "$XDG_RUNTIME_DIR/$(cat "$HOST_DIR/wl" 2>/dev/null)" ]]
}

# host_start <WxH>: start (or keep) the host; the nested window is placed
# at 0,0 and sized WxH by a window rule (the headless output's own size
# does not matter — frame callbacks follow the surface, not its extent)
host_start() {
	local size=$1 before wl pid
	host_alive && return 0
	host_stop
	[[ -x "$HOST_BIN" ]] || { echo "host: no labwc (install labwc, or set HYPR_HOST_BIN)" >&2; return 1; }
	mkdir -p "$HOST_DIR/xdg/labwc"
	cat >"$HOST_DIR/xdg/labwc/rc.xml" <<-EOF
		<?xml version="1.0"?>
		<labwc_config>
		  <core><gap>0</gap></core>
		  <windowRules>
		    <windowRule identifier="aquamarine" serverDecoration="no">
		      <action name="MoveTo" x="0" y="0" />
		      <action name="ResizeTo" width="${size%x*}" height="${size#*x}" />
		    </windowRule>
		  </windowRules>
		</labwc_config>
	EOF
	before="$(ls "$XDG_RUNTIME_DIR" | grep -E '^wayland-[0-9]+$' | sort)"
	# nothing of the user's session: no display to connect to, no session
	# bus to activate on, no activation-environment update, no seat
	# (labwc updates the systemd/D-Bus activation environment only on DRM,
	# but never leave the live user manager's environment to a default)
	env -u WAYLAND_DISPLAY -u WAYLAND_SOCKET -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u XDG_SESSION_ID \
		LABWC_UPDATE_ACTIVATION_ENV=false DBUS_SESSION_BUS_ADDRESS=disabled: \
		XDG_CONFIG_HOME="$HOST_DIR/xdg" XDG_CONFIG_DIRS="$HOST_DIR/xdg" LD_LIBRARY_PATH="$HOST_LIBS" \
		WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=gles2 LIBSEAT_BACKEND=seatd SEATD_SOCK="$HOST_DIR/no-seat" \
		setsid "$HOST_BIN" >"$HOST_DIR/log" 2>&1 9>&- &
	pid=$!
	for _ in $(seq 1 50); do
		sleep 0.1
		wl="$(comm -13 <(printf '%s\n' "$before") <(ls "$XDG_RUNTIME_DIR" | grep -E '^wayland-[0-9]+$' | sort) | head -1)"
		[[ -n "$wl" ]] && break
	done
	if [[ -z "$wl" ]] || ! kill -0 "$pid" 2>/dev/null; then
		echo "host: labwc did not come up — $HOST_DIR/log" >&2
		kill "$pid" 2>/dev/null
		return 1
	fi
	printf '%s %s\n' "$pid" "$(_start_time "$pid")" >"$HOST_DIR/pid"
	printf '%s\n' "$wl" >"$HOST_DIR/wl"
}

host_stop() {
	local pid
	if pid="$(host_pid)"; then
		kill "$pid" 2>/dev/null
		for _ in $(seq 1 30); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
		kill -9 "$pid" 2>/dev/null
	fi
	rm -f "$HOST_DIR/pid" "$HOST_DIR/wl"
}

# a cached build no longer loads once an upgrade took a library it links
# (libdisplay-info .so.3 -> .so.4): build it again
_loads() { [[ -e "$1" ]] && ! ldd "$1" 2>/dev/null | grep -q 'not found'; }

# The pinned aquamarine's lib dir (built on first use, cached by rev and
# patch): the package's commit, what the Mac runs, else the fork's flake.lock
# pin.
aq_pinned_libdir() {
	local rev key prefix src p patches=("$AQ_PKG"/*.patch)
	rev="$(sed -n 's/^_commit=\([0-9a-f]\{40\}\)$/\1/p' "$AQ_PKG/PKGBUILD" 2>/dev/null)"
	[[ "$rev" =~ ^[0-9a-f]{40}$ ]] ||
		rev="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['nodes']['aquamarine']['locked']['rev'])" "${FORK_SRC:-$HOME/repo/Hyprland}/flake.lock" 2>/dev/null)"
	[[ "$rev" =~ ^[0-9a-f]{40}$ ]] || { echo "host: no aquamarine pin in the package or the fork's flake.lock" >&2; return 1; }
	[[ -f "${patches[0]}" ]] || { echo "host: no aquamarine package patches in $AQ_PKG" >&2; return 1; }
	key="$(cat "${patches[@]}" | sha256sum | cut -c1-8)" || return 1
	prefix="$HYPR_GATE_TMP/deps/aquamarine-${rev:0:12}-$key"
	if ! _loads "$prefix/lib/libaquamarine.so"; then
		# the package's source: the pin's archive
		src="$HYPR_GATE_TMP/deps/aq-src-${rev:0:12}"
		rm -rf "$src" "$src.build" && mkdir -p "$src" &&
			curl -fsSL "$AQ_URL/archive/$rev.tar.gz" | tar -xz -C "$src" --strip-components=1 || {
			echo "host: cannot fetch aquamarine $rev from $AQ_URL" >&2
			rm -rf "$src"
			return 1
		}
		for p in "${patches[@]}"; do
			patch -d "$src" -p1 --forward --silent <"$p" >/dev/null || {
				echo "host: $(basename "$p") does not apply to aquamarine $rev: drop it if the pin carries it" >&2
				rm -rf "$src"
				return 1
			}
		done
		cmake -S "$src" -B "$src.build" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" \
			-DCMAKE_CXX_COMPILER_LAUNCHER="${CCACHE:-}" >/dev/null &&
			cmake --build "$src.build" -j"${HYPR_HARNESS_JOBS:-1}" >/dev/null && cmake --install "$src.build" >/dev/null || {
			echo "host: building aquamarine $rev failed" >&2
			return 1
		}
		rm -rf "$src" "$src.build"
	fi
	printf '%s\n' "$prefix/lib"
}

# The fork's hyprtoolkit-lua when the system has none it takes (Arch packages
# none): its pkg-config dir, built on first use at the fork's flake.lock pin;
# nothing when the system's will do.
htk_lua_pcdir() {
	local rev min prefix src
	min="$(sed -n 's/^set(HYPRTOOLKIT_LUA_MINIMUM_VERSION \([0-9.]*\))$/\1/p' "${FORK_SRC:-$HOME/repo/Hyprland}/CMakeLists.txt")"
	[[ -n "$min" ]] || return 0 # a fork that does not take it
	pkg-config --exists "hyprtoolkit-lua >= $min" && return 0
	rev="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['nodes']['hyprtoolkit-lua']['locked']['rev'])" "${FORK_SRC:-$HOME/repo/Hyprland}/flake.lock" 2>/dev/null)"
	[[ "$rev" =~ ^[0-9a-f]{40}$ ]] || { echo "host: no hyprtoolkit-lua pin in the fork's flake.lock" >&2; return 1; }
	prefix="$HYPR_GATE_TMP/deps/hyprtoolkit-lua-${rev:0:12}"
	if [[ ! -e "$prefix/lib/pkgconfig/hyprtoolkit-lua.pc" ]] || ! _loads "$prefix/lib/libhyprtoolkit-lua.so"; then
		src="$HYPR_GATE_TMP/deps/htkl-src-${rev:0:12}"
		rm -rf "$src" "$src.build" && mkdir -p "$src" &&
			curl -fsSL "${HYPR_HTKL_URL:-https://github.com/hyprwm/hyprtoolkit-lua}/archive/$rev.tar.gz" | tar -xz -C "$src" --strip-components=1 || {
			echo "host: cannot fetch hyprtoolkit-lua $rev" >&2
			rm -rf "$src"
			return 1
		}
		cmake -S "$src" -B "$src.build" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" -DBUILD_TESTING=OFF \
			-DCMAKE_CXX_COMPILER_LAUNCHER="${CCACHE:-}" >/dev/null &&
			cmake --build "$src.build" -j"${HYPR_HARNESS_JOBS:-1}" >/dev/null && cmake --install "$src.build" >/dev/null || {
			echo "host: building hyprtoolkit-lua $rev failed" >&2
			return 1
		}
		rm -rf "$src" "$src.build"
	fi
	printf '%s\n' "$prefix/lib/pkgconfig"
}

# --- the private system bus -------------------------------------------------
# A dbus-daemon of the nested's own with its fake services
# (devtools/fakes/fake-sysbus): the plugin's backlight path sends its real
# SetBrightness calls, the fake writes a fake backlight class dir
# ($AW_BACKLIGHT_DIR, read by the plugin), and the host's panel never
# moves. Nothing else is on it: the nested's other system-bus clients
# (power-profiles, apps) find no service and degrade.
SYSBUS_DIR="$HARNESS_DIR/sysbus"
SYSBUS_ADDR="unix:path=$SYSBUS_DIR/bus"
SYSBUS_BACKLIGHT="${AW_BACKLIGHT_DIR:-$SYSBUS_DIR/backlight}"
SYSBUS_FAKE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/devtools/fakes/fake-sysbus"

sysbus_start() {
	# the fake device is (re)seeded every launch: the battery steps from 500
	if [[ ! -e "$SYSBUS_BACKLIGHT/gate0/max_brightness" ]]; then
		mkdir -p "$SYSBUS_BACKLIGHT/gate0" && printf '1000\n' >"$SYSBUS_BACKLIGHT/gate0/max_brightness"
	fi
	printf '500\n' >"$SYSBUS_BACKLIGHT/gate0/brightness"
	# never a running bus: its fakes keep the backlight dir, the log and the
	# code of the launch that started them
	sysbus_stop
	mkdir -p "$SYSBUS_DIR"
	cat >"$SYSBUS_DIR/bus.conf" <<-EOF
		<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
		 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
		<busconfig>
		  <type>system</type>
		  <listen>$SYSBUS_ADDR</listen>
		  <auth>EXTERNAL</auth>
		  <policy context="default">
		    <allow user="*"/>
		    <allow own="*"/>
		    <allow send_destination="*" eavesdrop="true"/>
		    <allow receive_sender="*"/>
		    <allow eavesdrop="true"/>
		  </policy>
		</busconfig>
	EOF
	setsid dbus-daemon --config-file="$SYSBUS_DIR/bus.conf" --nofork --nopidfile >"$SYSBUS_DIR/daemon.log" 2>&1 9>&- &
	printf '%s\n' "$!" >"$SYSBUS_DIR/daemon.pid"
	for _ in $(seq 1 30); do [[ -S "$SYSBUS_DIR/bus" ]] && break; sleep 0.1; done
	DBUS_SYSTEM_BUS_ADDRESS="$SYSBUS_ADDR" AW_BACKLIGHT_DIR="$SYSBUS_BACKLIGHT" AW_LOGIND_LOG="${AW_LOGIND_LOG:-$SYSBUS_DIR/logind.log}" \
		setsid python3 "$SYSBUS_FAKE" >"$SYSBUS_DIR/logind.stderr" 2>&1 9>&- &
	printf '%s\n' "$!" >"$SYSBUS_DIR/logind.pid"
	for _ in $(seq 1 30); do
		DBUS_SYSTEM_BUS_ADDRESS="$SYSBUS_ADDR" timeout 1 busctl --system status org.freedesktop.login1 >/dev/null 2>&1 && return 0
		sleep 0.1
	done
	echo "host: the private system bus / its fakes did not come up — $SYSBUS_DIR" >&2
	return 1
}

sysbus_stop() {
	local p
	p="$(_owns_pid "$SYSBUS_DIR/logind.pid" cmdline "$SYSBUS_FAKE")" && kill "$p" 2>/dev/null
	p="$(_owns_pid "$SYSBUS_DIR/daemon.pid" cmdline "--config-file=$SYSBUS_DIR/bus.conf")" && kill "$p" 2>/dev/null
	rm -f "$SYSBUS_DIR/logind.pid" "$SYSBUS_DIR/daemon.pid" "$SYSBUS_DIR/bus"
}
