# The shell module's behavior battery: the strip's presence and state
# (tags, tasks, the bell's dot, the clock), the tray lifecycle against the
# bar, and the menubar/launcher. Helpers: capture_nested, vp, vk, chk, hq,
# ws, dsp from the harness; bar_bright, task_band, accent_px, dot_px,
# tag_cx, tag_span from lib.sh.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

# ---- the strip -------------------------------------------------------------
# The strip warms in over its first frames after launch (the warm/draw gate
# never paints in the frame that creates a texture); a capture that lands
# mid-warm counts the absent glyphs. Wait for the strip to actually draw —
# bounded, so a strip that never draws still fails the check below.
shot_until 5 "$STATE/strip-base.png" strip_drawn "$STATE/strip-base.png"
# one reading for the log either way: a failed canary says how much of the
# strip drew (0 = nothing; a theme or face change moves the count)
echo "shell: strip bright=$(bar_bright "$STATE/strip-base.png") bell=$(bell_x "$STATE/strip-base.png")" >&2
chk "shell: the strip is on screen (clock, bell and viewed tag draw)" strip_drawn "$STATE/strip-base.png"
chk "shell: no dot on the bell with nothing to see" test "$(dot_px "$STATE/strip-base.png")" = 0
# the ends meet the screen's edges as awesome's wibar did: tag 一's flat
# cell from x 0, the clock's ink 8 px off the right; the right slot's
# widgets 15 apart
ink_right() { # ink_right <frame> — the strip's rightmost lit column
	python3 - "$1" <<'PY'
import sys
import numpy as np
from PIL import Image
lit = np.flatnonzero((np.asarray(Image.open(sys.argv[1]).convert('RGB'))[6:23].min(axis=2) > 150).any(axis=0))
print(int(lit[-1]) if lit.size else 0)
PY
}
chk "shell: tag 一's cell starts at the screen's left edge" test "$(ground_px "$STATE/strip-base.png" 0 2 1 27 12 32)" -ge 40
EDGE_GAP=$((MON_W - 1 - $(ink_right "$STATE/strip-base.png")))
# the bell's cell ends halfway across its 15 px gap to the next widget
BELL_GAP=$(($(hq awesome cells | awk '$1 == "bell" { print $3; exit }') - $(bell_x "$STATE/strip-base.png") - 8))
chk "shell: the right slot packs 15 apart, the clock 8 off the edge" test "$EDGE_GAP" -ge 6 -a "$EDGE_GAP" -le 11 -a "$BELL_GAP" -ge 6 -a "$BELL_GAP" -le 9 ||
	echo "  diag: clock edge gap $EDGE_GAP, bell glyph to its cell's end $BELL_GAP" >&2

# ---- tags: the click switches the viewed workspace -------------------------
chk "shell: starts on workspace 1" test "$(ws)" = 1
printf 'move %s 13\nsleep 40\npress 272\nsleep 40\nrelease 272\nsleep 80\n' "$(tag_cx 3)" | vp
chk "shell: clicking tag 三 switches to workspace 3" until_is 3 3 ws
# off the strip: under the pointer the viewed tag's accent lifts toward white
printf 'move 900 500\nsleep 60\n' | vp
ws3_drawn() { (($(accent_px "$1" $(tag_span 3)) > 15 && $(accent_px "$1" $(tag_span 1)) == 0)); }
shot_until 3 "$STATE/strip-ws3.png" ws3_drawn "$STATE/strip-ws3.png"
# the viewed tag is accent text, the rest never accent
chk "shell: the viewed tag draws in the accent" test "$(accent_px "$STATE/strip-ws3.png" $(tag_span 3))" -gt 15
chk "shell: a tag not viewed draws no accent" test "$(accent_px "$STATE/strip-ws3.png" $(tag_span 1))" = 0
# ...on awesome's bg_focus: a flat cell (white 8 %, near 20 over the
# nested's black) the bar's full height; a tag not viewed stands on none
tag_ground() { ground_px "$1" $(($(tag_cx "$2") - 12)) $(($(tag_cx "$2") - 10)) 1 27 12 32; }
chk "shell: the viewed tag stands on a flat cell" test "$(tag_ground "$STATE/strip-ws3.png" 3)" -ge 40
chk "shell: a tag not viewed stands on none" test "$(tag_ground "$STATE/strip-ws3.png" 1)" = 0
# Fitts: the screen's corner is tag 一's — a click thrown into it views 1
printf 'move 0 0\nsleep 40\npress 272\nsleep 40\nrelease 272\nsleep 80\n' | vp
chk "shell: a click in the top-left corner views workspace 1" until_is 3 1 ws
# a back button on the strip is the strip's (no verb): never the window's
printf 'move %s 13\nsleep 40\npress 275\nsleep 40\nrelease 275\nsleep 80\n' "$(tag_cx 3)" | vp
strip_side() { hq awesome trace | grep ' button 275 ' | tail -n 2 | grep -c ' by shell$'; }
chk "shell: a side button on the strip is the strip's, press and release" until_is 2 2 strip_side
chk "shell: a side button on a tag does nothing" test "$(ws)" = 1

# ---- tags: hover lifts the text, never a ground ------------------------------
# an empty tag's dim kanji lights to the bar's text under the pointer, and
# the cell's corners stay the strip's own ground
tag_cell() { # tag_cell <frame> <tag> — "<lit glyph px> <corner max channel>"
	python3 - "$1" "$(tag_cx "$2")" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB'); px = im.load(); cx = int(sys.argv[2])
lit = sum(1 for y in range(3, 25) for x in range(cx - 13, cx + 13) if max(px[x, y]) > 120)
print(lit, max(max(px[cx - 12, 4]), max(px[cx + 11, 23])))
PY
}
read -r LIT0 CORNER0 <<<"$(tag_cell "$STATE/strip-base.png" 5)"
printf 'move %s 13\nsleep 60\n' "$(tag_cx 5)" | vp
tag5_lit() { local lit; read -r lit _ <<<"$(tag_cell "$1" 5)"; ((lit > LIT0 + 15)); }
shot_until 3 "$STATE/strip-hover5.png" tag5_lit "$STATE/strip-hover5.png"
read -r LIT1 CORNER1 <<<"$(tag_cell "$STATE/strip-hover5.png" 5)"
echo "shell: tag 5 lit $LIT0 -> $LIT1, corner $CORNER0 -> $CORNER1" >&2
chk "shell: hovering an empty tag lifts its text" test "$LIT1" -gt $(( LIT0 + 15 ))
chk "shell: and paints no ground" test $(( CORNER1 - CORNER0 )) -le 3 -a $(( CORNER0 - CORNER1 )) -le 3
# the viewed tag lifts as well: its accent steps toward white
printf 'move %s 13\nsleep 60\n' "$(tag_cx 1)" | vp
tag1_lifted() { (($(accent_px "$1" $(tag_span 1)) <= 2 && $(lifted_px "$1" $(tag_span 1)) > 6)); }
chk "shell: hovering the viewed tag lifts its accent" \
	shot_until 3 "$STATE/strip-hover1.png" tag1_lifted "$STATE/strip-hover1.png"
printf 'move 900 500\nsleep 60\n' | vp; settle

# ---- tasks: the title appears with the window, dims with minimize ----------
# focused accent, minimized DIM: task_band counts lit titles (max channel)
TASKBAND0="$(task_band "$STATE/strip-base.png")"
dsp "hl.dsp.exec_cmd('foot --window-size-pixels=500x300')"; settled foot
band_over() { (($(task_band "$1") > $2)); }
band_under() { (($(task_band "$1") < $2)); }
shot_until 3 "$STATE/strip-task.png" band_over "$STATE/strip-task.png" $((TASKBAND0 + 100))
TASKBAND1="$(task_band "$STATE/strip-task.png")"
chk "shell: the task chip draws with the window" test "$TASKBAND1" -gt $(( TASKBAND0 + 100 ))
dsp "hl.plugin.awesome.minimize()"
shot_until 3 "$STATE/strip-task-min.png" band_under "$STATE/strip-task-min.png" "$TASKBAND1"
TASKBAND2="$(task_band "$STATE/strip-task-min.png")"
chk "shell: minimizing dims the chip" test "$TASKBAND2" -lt "$TASKBAND1"
dsp "hl.plugin.awesome.restore()"
task_back() { band_over "$1" "$TASKBAND2" && (($(accent_px "$1" 280 900) > 20)); }
shot_until 3 "$STATE/strip-task-restore.png" task_back "$STATE/strip-task-restore.png"
TASKBAND3="$(task_band "$STATE/strip-task-restore.png")"
chk "shell: restoring re-brightens the chip" test "$TASKBAND3" -gt "$TASKBAND2"
# the focused task is accent text, and lifts under the pointer as the rest do
ACC0="$(accent_px "$STATE/strip-task-restore.png" 280 900)"
chk "shell: the focused task draws in the accent" test "$ACC0" -gt 20
printf 'move 400 13\nsleep 60\n' | vp
task_lifted() { (($(accent_px "$1" 280 900) <= 2 && $(lifted_px "$1" 280 900) > 20)); }
chk "shell: hovering the focused task lifts its accent" \
	shot_until 3 "$STATE/strip-task-hover.png" task_lifted "$STATE/strip-task-hover.png"
printf 'move 900 500\nsleep 60\n' | vp; settle
FT="$(class_addr foot)"
close_wait "$FT"
chk "shell: the chip leaves with the window" \
	shot_until 3 "$STATE/strip-task-gone.png" band_under "$STATE/strip-task-gone.png" $((TASKBAND0 + 101))
# a hovered task that reflows under a still pointer (the task before it
# closes) is undone where it is drawn now once the pointer leaves
dsp "hl.dsp.exec_cmd('foot -a hova --window-size-pixels=400x200')"; settled hova
dsp "hl.dsp.exec_cmd('foot -a hovb --window-size-pixels=400x200')"; settled hovb
read -r HB0 HB1 <<<"$(hq awesome cells | awk '$1 == "task" { x0 = $2; x1 = $3 } END { print x0, x1 }')"
printf 'move %d 13\nsleep 60\n' $(((HB0 + HB1) / 2)) | vp
hovb_lifted() { (($(accent_px "$1" "$HB0" "$HB1") <= 2 && $(lifted_px "$1" "$HB0" "$HB1") > 20)); }
shot_until 3 "$STATE/strip-reflow-hover.png" hovb_lifted "$STATE/strip-reflow-hover.png"
close_wait "$(class_addr hova)"
printf 'move 900 500\nsleep 60\n' | vp
read -r HA0 _ <<<"$(hq awesome cells | awk '$1 == "task" { print $2, $3; exit }')"
reflowed_back() { (($(accent_px "$1" "$HA0" "$HB0") > 20 && $(lifted_px "$1" "$HA0" "$HB0") <= 2)); }
chk "shell: a hover that reflowed is undone where the task went" \
	shot_until 3 "$STATE/strip-reflow-left.png" reflowed_back "$STATE/strip-reflow-left.png"
# an app with no icon (hovb) wears the cards' generic mark in its slot
# ([10][icon 16]), never an empty one
chk "shell: an iconless task wears the generic mark" \
	test "$(lit_px "$STATE/strip-reflow-left.png" $((HA0 + 10)) $((HA0 + 26)) 6 22)" -gt 12
close_wait "$(class_addr hovb)"

# ---- the window list: right-click a task -----------------------------------
# every window, any tag (shell/menu.cpp): a row reads as its task does
# (focused accent), and a right-hand column names its workspace's tag. The
# panel is 250 wide, centered on the click, its rows 28 from y 37.
dsp "hl.dsp.focus({workspace=\"2\"})"
dsp "hl.dsp.exec_cmd('foot -a wlother --window-size-pixels=400x200')"; wait_class wlother
dsp "hl.dsp.focus({workspace=\"1\"})"
dsp "hl.dsp.exec_cmd('foot -a wlhere --window-size-pixels=400x200')"; settled wlhere
click 400 13 273
WLX=$((400 - 125))
winlist_drawn() { (($(lit_px "$1" $((WLX + 250 - 30)) $((WLX + 250 - 12)) 37 65) > 10 && $(accent_px "$1" "$WLX" $((WLX + 250)) 65 93) > 20)); }
shot_until 3 "$STATE/winlist.png" winlist_drawn "$STATE/winlist.png"
chk "winlist: the other workspace's window wears its tag" test "$(lit_px "$STATE/winlist.png" $((WLX + 250 - 30)) $((WLX + 250 - 12)) 37 65)" -gt 10
chk "winlist: the focused window's row is accent" test "$(accent_px "$STATE/winlist.png" "$WLX" $((WLX + 250)) 65 93)" -gt 20
chk "winlist: the other window's row is not" test "$(accent_px "$STATE/winlist.png" "$WLX" $((WLX + 250)) 37 65)" = 0
# the row under the pointer sits on the pill (4 px off the panel's sides,
# its icon 10 in), in its own ink: its margin lifted over the glass at the
# panel's edge, clear of the pill's rounded corners
printf 'move %s 51\nsleep 60\n' $((WLX + 125)) | vp
winlist_pill() { (($(pill_px "$1" $((WLX + 1)) $((WLX + 6)) $((WLX + 10)) 44 58) > 40 && $(accent_px "$1" "$WLX" $((WLX + 250)) 37 65) == 0)); }
chk "winlist: the row under the pointer sits on a pill" shot_until 3 "$STATE/winlist-hover.png" winlist_pill "$STATE/winlist-hover.png"
tap esc
for a in $(clients | python3 -c "import json,sys
print(' '.join(c['address'] for c in json.load(sys.stdin) if c['class'] in ('wlother','wlhere')))"); do
	dsp "hl.dsp.window.close({window=\"address:$a\"})"
done
chk "winlist: its windows are closed" until_is 5 0 pyc "sum(1 for c in cs if c['class'] in ('wlother','wlhere'))"

# ---- the bell's dot: a card the center has not shown -----------------------
dotted() { (($(dot_px "$1") > 8)); }
undotted() { (($(dot_px "$1") == 0)); }
nsend -a bellp -t 30000 "badge probe" body
chk "shell: an unseen card dots the bell" shot_until 3 "$STATE/bell-badge.png" dotted "$STATE/bell-badge.png"
# the center shows it: open, close (the banner re-pops), and the dot is out
hq awesome center >/dev/null
hq awesome center >/dev/null
seen_out() { [[ "$(st)" == "center:0 live:1 dnd:0" ]] && undotted "$STATE/bell-seen.png"; }
chk "shell: the center showed it: the dot is out, the card stays" shot_until 3 "$STATE/bell-seen.png" seen_out
nsend -a bellp -u critical -t 30000 "badge probe 2" body
chk "shell: a new card lights it again" shot_until 3 "$STATE/bell-badge2.png" dotted "$STATE/bell-badge2.png"
hq awesome clear >/dev/null
chk "shell: the dot leaves with the last card" shot_until 3 "$STATE/bell-badge0.png" undotted "$STATE/bell-badge0.png"

# ---- the tray: the StatusNotifierItem lifecycle -----------------------------
SNIBIN="$REPO/devtools/fake-sni"
sni_items() {
	DBUS_SESSION_BUS_ADDRESS="$NBUS" busctl --user get-property org.kde.StatusNotifierWatcher \
		/StatusNotifierWatcher org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>/dev/null
}
icon_box() {
	python3 - "$1" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB'); px = im.load()
w = im.size[0]
pts = [(x, y) for x in range(w // 2, w) for y in range(28)
       if px[x, y][0] > 150 and px[x, y][1] < 90 and px[x, y][2] > 150]
if len(pts) < 50:
    print("0 0"); sys.exit()
xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
print((min(xs) + max(xs)) // 2, (min(ys) + max(ys)) // 2)
PY
}
# col_h <frame> <x>: a panel's height down one column, rim to rim (the
# glass has no tint: over the nested's black only its rim and its words
# are lit)
col_h() {
	python3 - "$1" "$2" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB'); px = im.load()
x = min(int(sys.argv[2]), im.size[0] - 1)
run = [y for y in range(29, im.size[1]) if min(px[x, y][:3]) > 5]
print(max(run) - min(run) + 1 if len(run) >= 2 and max(run) - min(run) > 40 else 0)
PY
}

setsid env DBUS_SESSION_BUS_ADDRESS="$NBUS" "$SNIBIN" >"$STATE/fake-sni.log" 2>&1 </dev/null &
FAKE_PID=$!
for _ in $(seq 1 50); do
	sni_items | grep -q "org.freedesktop.HyprFakeSNI/StatusNotifierItem" && break
	sleep 0.2
done
chk "tray: watcher accepted the fake item" test "$(sni_items | grep -c HyprFakeSNI)" = 1
icon_in() { [[ "$(icon_box "$1")" != "0 0" ]]; }
icon_out() { [[ "$(icon_box "$1")" == "0 0" ]]; }
shot_until 4 "$STATE/tray-icon.png" icon_in "$STATE/tray-icon.png"
ICON="$(icon_box "$STATE/tray-icon.png")"
# an empty answer (a failed capture) is no icon either
chk "tray: magenta icon sits in the bar band" bash -c "[[ -n '$ICON' && '${ICON:0:1}' != '0' ]]"
read -r IX IY <<<"$ICON"

# the root menu: doubled + trailing separators collapse to one (parse trim)
printf 'move %s %s\nsleep 40\npress 272\nsleep 40\nrelease 272\nsleep 80\n' "$IX" "$IY" | vp
root_drawn() {
	local w x0 x1 h
	read -r w x0 x1 _ <<<"$(panel_extent "$1")"
	((w >= 120 && w <= 260)) || return 1
	h="$(col_h "$1" "$(((x0 + x1) / 2))")"
	((h >= 129 && h <= 137))
}
shot_until 4 "$STATE/tray-root.png" root_drawn "$STATE/tray-root.png"
read -r RW RX0 RX1 RYT RYB <<<"$(panel_extent "$STATE/tray-root.png")"
chk "tray: one panel span open (root only)" test "$RW" -ge 120
chk "tray: one panel span open (root only, no cascade)" test "$RW" -le 260
ROOT_H="$(col_h "$STATE/tray-root.png" "$(( (RX0 + RX1) / 2 ))")"
# shell.hpp's menu: 2 x PAD 5 + 4 rows x 28 + 1 separator 9 = 131, + the rim;
# a kept doubled or trailing separator is another 9
chk "tray: root panel height 133 (4 rows + 1 collapsed separator)" test "$ROOT_H" -ge 129
chk "tray: root panel height 133 (upper bound)" test "$ROOT_H" -le 137
# the glass's rim is one row all round: no second line inside its top
chk "frost: the panel's top edge is as thin as its bottom" \
	test "$(edge_rows "$STATE/tray-root.png" "$(((RX0 + RX1) / 2))")" = "1 1" ||
	echo "  diag: edge rows '$(edge_rows "$STATE/tray-root.png" "$(((RX0 + RX1) / 2))")'" >&2

# the submenu cascade
printf 'move %s %s\nsleep 40\npress 272\nsleep 40\nrelease 272\nsleep 80\n' \
	"$((RX0 + 20))" "$((RYT + 112))" | vp
sub_x() { # the sub panel's sample column, beside the root on either side
	local w x0
	read -r w x0 _ <<<"$(panel_extent "$1")"
	((x0 < RX0)) && echo $((x0 + 40)) || echo $((RX1 + 40))
}
sub_drawn() {
	local w h
	read -r w _ <<<"$(panel_extent "$1")"
	((w >= 290)) || return 1
	h="$(col_h "$1" "$(sub_x "$1")")"
	((h >= 64 && h <= 71))
}
shot_until 4 "$STATE/tray-sub.png" sub_drawn "$STATE/tray-sub.png"
read -r SW SX0 SX1 SYT SYB <<<"$(panel_extent "$STATE/tray-sub.png")"
chk "tray: cascade widened the span (sub panel opened)" test "$SW" -ge 290
if [[ "$SX0" -lt "$RX0" ]]; then
	SUBX=$((SX0 + 40))
else
	SUBX=$((RX1 + 40))
fi
SUB_H="$(col_h "$STATE/tray-sub.png" "$SUBX")"
chk "tray: sub panel height 68 (trailing separator trimmed)" test "$SUB_H" -ge 64
chk "tray: sub panel height 68 (upper bound)" test "$SUB_H" -le 71

# outside click closes both
printf 'move 300 400\nsleep 40\npress 272\nsleep 40\nrelease 272\nsleep 80\n' | vp
panels_shut() { (($(panel_extent "$1" | awk '{print $1}') <= 10)); }
panel_open() { (($(panel_extent "$1" | awk '{print $1}') >= 120)); }
chk "tray: outside click closed every panel" \
	shot_until 3 "$STATE/tray-closed.png" panels_shut "$STATE/tray-closed.png"

# Esc closes an open menu
printf 'move %s %s\nsleep 40\npress 272\nsleep 40\nrelease 272\nsleep 80\n' "$IX" "$IY" | vp
chk "tray: the menu reopened for esc" shot_until 4 "$STATE/tray-reopen.png" panel_open "$STATE/tray-reopen.png"
tap esc
chk "tray: esc closed the menu" shot_until 3 "$STATE/tray-esc.png" panels_shut "$STATE/tray-esc.png"

# a click activates the row the screen shows: a layout that landed since the
# last draw (an applet's list reshuffling mid-scan) resolves it by id. The
# private host stopped, the nested draws one more frame (a capture takes it;
# one that times out found none) and then nothing: the new root (a "zero"
# on top) lands unseen and the press falls where "one" was drawn.
tray_menu() { hq awesome tray-menu | xargs; }
printf 'move %s %s\nsleep 40\npress 272\nsleep 40\nrelease 272\nsleep 80\n' "$IX" "$IY" | vp
shot_until 4 "$STATE/tray-shown.png" root_drawn "$STATE/tray-shown.png"
read -r _ RX0 RX1 RYT _ <<<"$(panel_extent "$STATE/tray-shown.png")"
until_is 3 "1 2 0 5 6" tray_menu
HOSTPID="$(host_pid)"
if [[ -n "$HOSTPID" ]]; then
	kill -STOP "$HOSTPID"
	WAYLAND_DISPLAY="$WL" timeout 3 grim "$STATE/tray-frozen.png" 2>/dev/null
	kill -USR2 "$FAKE_PID" 2>/dev/null
	until_is 3 "11 1 2 0 5 6" tray_menu
	printf 'move %s %s\nsleep 40\npress 272\nsleep 40\nrelease 272\nsleep 80\n' "$(((RX0 + RX1) / 2))" "$((RYT + 19))" | vp
	kill -CONT "$HOSTPID"
fi
chk "tray: a click activates the row drawn, not one that moved in since" until_ok 3 grep -qx "event 1" "$STATE/fake-sni.log"

# attention with no attention icon of its own (most apps): the plain one
# stays, not a blank cell
kill -USR1 "$FAKE_PID" 2>/dev/null
sleep 1.2
capture_nested "$STATE/tray-attn.png"
ICON="$(icon_box "$STATE/tray-attn.png")"
chk "tray: an attention item without an attention icon keeps its own" bash -c "[[ -n '$ICON' && '${ICON:0:1}' != '0' ]]"

# short of room the tray squeezes, never drops an item (shell/tray.cpp):
# three items at a spacing the strip cannot hold keep three cells, each
# icon drawn
setsid env DBUS_SESSION_BUS_ADDRESS="$NBUS" "$SNIBIN" org.freedesktop.HyprFakeSNI2 >/dev/null 2>&1 </dev/null &
FAKE2=$!
setsid env DBUS_SESSION_BUS_ADDRESS="$NBUS" "$SNIBIN" org.freedesktop.HyprFakeSNI3 >/dev/null 2>&1 </dev/null &
FAKE3=$!
sni_count() { sni_items | grep -o HyprFakeSNI | wc -l; }
until_is 10 3 sni_count
hq eval 'hl.config({ plugin = { awesome = { shell = { tray_spacing = 600 } } } })' >/dev/null
tray_cells() { hq awesome cells | grep -c '^tray '; }
# magenta runs across the band: one per drawn icon
icon_runs() {
	python3 - "$1" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB'); px = im.load()
cols = [sum(1 for y in range(28) if px[x, y][0] > 150 and px[x, y][1] < 90 and px[x, y][2] > 150) >= 3 for x in range(im.size[0])]
print(sum(1 for x in range(len(cols)) if cols[x] and (x == 0 or not cols[x - 1])))
PY
}
three_icons() { (($(icon_runs "$1") == 3)); }
chk "tray: three items past the room keep three cells" until_is 3 3 tray_cells
chk "tray: ...each icon drawn" shot_until 3 "$STATE/tray-squeezed.png" three_icons "$STATE/tray-squeezed.png"
hq eval 'hl.config({ plugin = { awesome = { shell = { tray_spacing = 15 } } } })' >/dev/null
kill "$FAKE2" "$FAKE3" 2>/dev/null
until_is 5 1 tray_cells

# ---- the strip's cells: every widget owns its own ---------------------------
# A widget with nothing to click still owns its cell (shell/strip.cpp).
# With a task on the strip, the cells tile it from edge to edge: none
# overlapping, no dead pixel between them. `cells` is the gate build's map.
dsp "hl.dsp.exec_cmd('foot -a cellsprobe --window-size-pixels=400x200')"; settled cellsprobe
CELLS="$(hq awesome cells)"
echo "cells: $(tr '\n' ';' <<<"$CELLS")" >&2
cells_tile() {
	python3 -c '
import sys
w = int(sys.argv[1])
cells = [l.split() for l in sys.stdin.read().splitlines()]
cells = [(c[0], int(c[1]), int(c[2])) for c in cells if len(c) == 3]
names = [n for n, _, _ in cells]
ok = cells and cells[0][1] == 0 and cells[-1][2] == w and "task" in names and names[-1] == "clock"
ok = ok and all(a < b for _, a, b in cells) and all(cells[i][1] == cells[i - 1][2] for i in range(1, len(cells)))
print(1 if ok else 0)
' "$MON_W" <<<"$CELLS"
}
cell_mid() { awk -v w="$1" '$1 == w { print int(($2 + $3) / 2); exit }' <<<"$CELLS"; }
chk "cells: they tile the strip edge to edge, none overlapping" test "$(cells_tile)" = 1
# the right slot's order: the bell, the battery (where the host has one),
# the clock at the edge
right_order() { awk '$1 ~ /^(bell|battery|clock)$/ { printf "%s ", $1 }' <<<"$CELLS"; }
# a pack as the plugin finds it (shell/battery.cpp), by type and not by name
# (BAT0, an Apple machine's macsmc-battery); a mouse's has the scope Device
system_battery() {
	local d t s
	for d in /sys/class/power_supply/*/; do
		t='' s=''
		{ read -r t <"$d/type"; read -r s <"$d/scope"; } 2>/dev/null
		[[ "$t" == Battery && "$s" != Device ]] && return 0
	done
	return 1
}
RIGHT_WANT="bell clock "
system_battery && RIGHT_WANT="bell battery clock "
chk "cells: the right slot runs bell, battery, clock" test "$(right_order)" = "$RIGHT_WANT"
# shell:clock_format applies at once (config.props_refreshed), not at the
# next minute; an empty format shows the default
clock_w() { hq awesome cells | awk '$1 == "clock" { print $3 - $2; exit }'; }
CLOCK_W="$(clock_w)"
clock_narrow() { local w; w="$(clock_w)"; [[ -n "$w" && "$w" -lt $((CLOCK_W / 2)) ]]; }
clock_wide() { local w; w="$(clock_w)"; [[ -n "$w" && "$w" -ge $((CLOCK_W * 3 / 4)) ]]; }
clock_wide_big() { local w; w="$(clock_w)"; [[ -n "$w" && "$w" -gt $((CLOCK_W * 3 / 2)) ]]; }
clock_back() { clock_wide && ! clock_wide_big; }
hq eval 'hl.config({ plugin = { awesome = { shell = { clock_format = "%Y" } } } })' >/dev/null
chk "cells: clock_format redraws the clock at once" until_ok 3 clock_narrow
hq eval 'hl.config({ plugin = { awesome = { shell = { clock_format = "" } } } })' >/dev/null
chk "cells: an empty clock_format shows the default" until_ok 3 clock_wide
# a widget wider than the room left (a clock past the strip's width, as any
# widget on a narrow output) shows whole or not at all: it never paints over
# the tags. At the default size even a full clock_format fits the 1280 px
# strip: a bigger font makes it overflow.
TAGS_END="$(awk '$1 == "tag" { e = $3 } END { print e }' <<<"$CELLS")"
hq eval 'hl.config({ plugin = { awesome = { shell = { font_size = 24 } } } })' >/dev/null
until_ok 3 clock_wide_big
capture_nested "$STATE/cells-tags.png"
TAGINK0="$(lit_px "$STATE/cells-tags.png" 0 "$TAGS_END" 0 24)"
no_clock() { [[ -z "$(clock_w)" ]]; }
tags_clean() { (($(lit_px "$1" 0 "$TAGS_END" 0 24) <= TAGINK0 + 4)); }
hq eval "hl.config({ plugin = { awesome = { shell = { clock_format = \"$(printf 'W%.0s' {1..120})\" } } } })" >/dev/null
chk "cells: a clock wider than the room left yields its cell" until_ok 3 no_clock
chk "cells: ...and paints nothing over the tags" shot_until 3 "$STATE/cells-wide.png" tags_clean "$STATE/cells-wide.png"
hq eval 'hl.config({ plugin = { awesome = { shell = { clock_format = "%a %b %-d %H:%M", font_size = 12 } } } })' >/dev/null
until_ok 3 clock_back
# the clicks over the bare desktop: a tray menu is measured below the strip,
# where the probe's window would read as one (the right slot's cells stay)
CP="$(class_addr cellsprobe)"
close_wait "$CP"
# a crowded strip (shell/tasklist.cpp): a wide clock leaves the tasks about
# 120 px and six share it. A cell under 26 px is its icon alone, inside the
# cell, and a click on a task's icon acts on that task. foot's icon comes
# through footclient.desktop; the icons are what changed against the empty
# strip.
set_clock() { hq eval "hl.config({ plugin = { awesome = { shell = { clock_format = \"$1\" } } } })" >/dev/null; }
clock_moved() { local a; a="$(clock_w)"; sleep 0.2; [[ -n "$a" && "$a" == "$(clock_w)" && "$a" != "$1" ]]; }
set_clock "$(printf 'W%.0s' {1..30})"; until_ok 3 clock_moved "$CLOCK_W"; CW30="$(clock_w)"
set_clock "$(printf 'W%.0s' {1..40})"; until_ok 3 clock_moved "$CW30"; CW40="$(clock_w)"
# the tasks' strip: from the tags' cell to the right slot's, less its gaps
read -r TL TR <<<"$(hq awesome cells | awk '$1 == "tag" { l = $3 } ($1 == "tray" || $1 == "bell") && !r { r = $2 } END { print l, r }')"
NW=$((40 + (TR - TL - 14 - 120) * 10 / (CW40 - CW30 > 0 ? CW40 - CW30 : 10)))
set_clock "$(printf 'W%.0s' $(seq 1 "$NW"))"; until_ok 3 clock_moved "$CW40"
printf 'move %s %s\n' $((MON_W / 2)) $((MON_H / 2)) | vp
capture_nested "$STATE/tasks-empty.png"
FC=()
for i in 1 2 3 4 5 6; do
	dsp "hl.dsp.exec_cmd('foot -a footclient --window-size-pixels=300x150')"; settled footclient "$i"
	FC+=("$(clients | python3 -c "
import json,sys
seen=set(sys.argv[1:])
print(next((c['address'] for c in json.load(sys.stdin) if c['class']=='footclient' and c['address'] not in seen), ''))" "${FC[@]}")")
done
TCELLS="$(hq awesome cells | awk '$1 == "task" { print $2, $3 }')"
# "<cells> <widest inner cell> <cell>:<icon middle>...": the columns that
# changed in the band, as runs, each named by the one cell holding it whole
# (-1: none); the outer cells reach across the slot gaps
icon_cells() {
	python3 - "$STATE/tasks-empty.png" "$1" "$TCELLS" <<'PY'
import sys
from PIL import Image
ref = Image.open(sys.argv[1]).convert('RGB').load()
px = Image.open(sys.argv[2]).convert('RGB').load()
cells = [tuple(map(int, l.split())) for l in sys.argv[3].splitlines() if l.strip()]
lo, hi = cells[0][0], cells[-1][1]
ink = [sum(1 for y in range(4, 24) if max(abs(a - b) for a, b in zip(px[x, y], ref[x, y])) > 12) >= 2 for x in range(lo, hi)]
runs, x = [], 0
while x < len(ink):
    if ink[x]:
        s = x
        while x < len(ink) and ink[x]:
            x += 1
        runs.append((lo + s, lo + x))
    x += 1
owner = [next((i for i, (a, b) in enumerate(cells) if a <= r0 and r1 <= b), -1) for r0, r1 in runs]
print(len(cells), max(b - a for a, b in cells[1:-1]), ' '.join(f'{i}:{(r0 + r1) // 2}' for i, (r0, r1) in zip(owner, runs)))
PY
}
crowded_ok() {
	local n w runs
	read -r n w runs <<<"$(icon_cells "$1")"
	[[ "$n" == 6 ]] && ((w < 26)) && [[ "$runs" =~ ^0:[0-9]+\ 1:[0-9]+\ 2:[0-9]+\ 3:[0-9]+\ 4:[0-9]+\ 5:[0-9]+$ ]]
}
chk "tasks: six in a crowded strip, each icon inside its cell under 26 px" \
	shot_until 3 "$STATE/tasks-crowded.png" crowded_ok "$STATE/tasks-crowded.png"
echo "tasks: crowded '$(icon_cells "$STATE/tasks-crowded.png")'" >&2
ICON2="$(icon_cells "$STATE/tasks-crowded.png" | grep -oE ' 2:[0-9]+' | cut -d: -f2)"
click "${ICON2:-0}" 13 272
active_addr() { hq activewindow -j | python3 -c 'import json,sys; print(json.load(sys.stdin).get("address", ""))'; }
chk "tasks: a click on the third task's icon focuses that window" until_is 3 "${FC[2]}" active_addr
# an icon alone carries focus and urgency on a ground (shell/tasklist.cpp):
# the focused cell on the flat white cell, an urgent one on faint red, the
# rest bare. Read above and below the icon at each cell's middle, against
# the empty strip: per cell w (white), r (red) or - (bare).
grounds() {
	python3 - "$STATE/tasks-empty.png" "$1" "$(hq awesome cells | awk '$1 == "task" { print $2, $3 }')" <<'PY'
import sys
from PIL import Image
ref = Image.open(sys.argv[1]).convert('RGB').load()
px = Image.open(sys.argv[2]).convert('RGB').load()
out = ''
for l in sys.argv[3].splitlines():
    a, b = map(int, l.split())
    lit = [px[x, y] for x in range((a + b) // 2 - 2, (a + b) // 2 + 3) for y in (1, 2, 3, 24, 25, 26)
           if max(abs(p - q) for p, q in zip(px[x, y], ref[x, y])) > 12]
    out += '-' if len(lit) < 20 else 'r' if sum(p[0] - max(p[1], p[2]) > 12 for p in lit) >= 20 else 'w'
print(out)
PY
}
grounds_are() { [[ "$(grounds "$STATE/tasks-grounds.png")" == "$1" ]]; }
chk "tasks: the focused icon alone stands on the flat cell, the rest bare" \
	shot_until 3 "$STATE/tasks-grounds.png" grounds_are --w---
exec {ASKFD}> >(WAYLAND_DISPLAY="$WL" "$REPO/devtools/askwin" askground >"$STATE/askground.log" 2>&1)
wait_class askground
dsp "hl.dsp.focus({window=\"address:${FC[2]}\"})"
until_is 3 "${FC[2]}" active_addr
echo ask >&"$ASKFD"
chk "tasks: an urgent icon alone stands on faint red" \
	shot_until 3 "$STATE/tasks-grounds.png" grounds_are --w---r
echo "tasks: grounds '$(grounds "$STATE/tasks-grounds.png")'" >&2
exec {ASKFD}>&-
for a in "${FC[@]}"; do close_wait "$a"; done
askground_gone() { ! clients | grep -q '"askground"'; }
until_ok 5 askground_gone
set_clock ""
until_ok 3 clock_back
if system_battery; then
	BATX="$(cell_mid battery)"
	chk "cells: the battery owns a cell" test -n "$BATX"
	click "${BATX:-0}" 13 272
	sleep 1
	capture_nested "$STATE/cells-battery.png"
	chk "cells: a click on the battery opens no tray menu" test "$(panel_extent "$STATE/cells-battery.png" | awk '{print $1}')" -le 10
	tap esc
	# the pointer resting on it names its state in a note under the bar
	# (shell/battery.cpp: after 500 ms, its right edge 8 px past the pill's);
	# leaving takes it away
	printf 'move %s %s\nsleep 40\n' "$((BATX + 1))" 13 | vp
	note_said() { [[ "$(hq awesome battery-note)" =~ ^([0-9]+%( · .+)?|Held\ at\ [0-9]+%\ to\ spare\ the\ battery|Battery\ status\ unknown)$ ]]; }
	chk "battery: resting on it names its state" until_ok 3 note_said
	echo "battery: the note says '$(hq awesome battery-note)'" >&2
	note_drawn() { (($(lit_px "$1" $((BATX - 240)) $((BATX + 40)) $((BAR_H + 6)) $((BAR_H + 30))) > 60)); }
	chk "battery: ...in a note under the bar" shot_until 3 "$STATE/battery-note.png" note_drawn "$STATE/battery-note.png"
	printf 'move %s %s\nsleep 40\n' "$((MON_W / 2))" "$((MON_H / 2))" | vp
	chk "battery: leaving takes the note away" until_is 3 "" hq awesome battery-note
else
	echo "cells: this host has no system battery (its click is not checked)" >&2
fi
click "$(cell_mid clock)" 13 272
center_shut() { [[ "$(st)" == "center:0 "* ]]; }
chk "cells: a click on the clock leaves the center shut" center_shut
center_shut || hq awesome center >/dev/null

# ---- the bar's band ----------------------------------------------------------
# The bar reserves its height (the plugin's reserved type) on top of what the
# monitor rule reserves (30): a taller bar adds the difference at once.
hq eval "hl.config({ plugin = { awesome = { shell = { height = 40 } } } })" >/dev/null
chk "band: a taller bar reserves its height" until_is 3 "0,40,0,0" reserved
hq eval "hl.config({ plugin = { awesome = { shell = { height = 28 } } } })" >/dev/null
chk "band: the rule's 30 covers the default" until_is 3 "0,30,0,0" reserved

# ---- the bell's door ----------------------------------------------------------
# A click opens the center on its bar's monitor and sets the bell on a white
# pill (24 x 22, the glyph white: no accent); a click off every surface
# closes it. Its options menu is its door too.
# the pill's sides past the glyph (x 9..11 off its center), clear of the
# rounded corners
door_on() { # door_on <frame> <glyph center x>
	(($(ground_px "$1" $(($2 - 11)) $(($2 - 9)) 10 18 28 64) >= 12 && $(ground_px "$1" $(($2 + 9)) $(($2 + 11)) 10 18 28 64) >= 12 &&
		$(accent_px "$1" $(($2 - 12)) $(($2 + 12))) == 0))
}
door_off() { (($(ground_px "$1" $(($2 - 11)) $(($2 - 9)) 10 18 28 64) == 0)); }
shade() { st | cut -d' ' -f1; } # "center:<0|1>"
BELLX="$(cell_mid bell)"
click "$BELLX" 13 272
chk "bell: a click opens the center" until_is 3 center:1 shade
chk "bell: ...and sets it on a pill" shot_until 3 "$STATE/bell-lit.png" door_on "$STATE/bell-lit.png" "$BELLX"
outside_click
chk "bell: a click off every surface closes it" until_is 3 center:0 shade
chk "bell: ...and lets go of the pill" shot_until 3 "$STATE/bell-off.png" door_off "$STATE/bell-off.png" "$BELLX"
click "$BELLX" 13 273
chk "bell: its options menu sets it on a pill" shot_until 3 "$STATE/bell-door.png" door_on "$STATE/bell-door.png" "$BELLX"
tap esc
chk "bell: ...let go once the menu shuts" shot_until 3 "$STATE/bell-door-off.png" door_off "$STATE/bell-door-off.png" "$BELLX"

# ---- the strip's glass: live over a terminal taking typing -----------------
# The glass live-blurs what lies under it: the terminal's first row right
# below reaches its blur, and each keystroke moves the strip on (cat: the
# tty echoes on that row; a shell's prompt can put the input past the
# reach). A partial repaint would shimmer (core/canvas.hpp, wholeGlass):
# the presented frames would alternate between two strips. Only the
# private host's output shows the presented buffers; at rest it must show
# the same strip as the nested's own capture (else the host's view moved
# and the check would measure nothing).
dsp "hl.dsp.exec_cmd('foot -a glassprobe --window-size-pixels=400x200 cat')"; settled glassprobe
dsp "hl.plugin.awesome.maximize()"; settled glassprobe
printf 'move %d %d\nsleep 60\n' $((MON_W / 2)) $((MON_H / 2)) | vp
glass_rest() {
	capture_nested "$STATE/glass-nested.png" && capture_host "$STATE/glass-rest.png" &&
		(($(strip_diff "$STATE/glass-nested.png" "$STATE/glass-rest.png") <= 3))
}
chk "glass: the host shows the nested's strip" until_ok 3 glass_rest
# the typing outlasts the captures (24 at ~70 ms)
printf 'tap a\nsleep 45\n%.0s' $(seq 1 40) | vk &
TYPER=$!
sleep 0.3
for i in $(seq -w 1 24); do capture_host "$STATE/glass-$i.png"; done
wait "$TYPER" 2>/dev/null
read -r GS GF GR <<<"$(strip_states "$STATE"/glass-[0-9]*.png)"
echo "glass: $GS strip states over $GF distinct frames, $GR returns" >&2
chk "glass: the typing presented frames" test "${GF:-0}" -ge 8
chk "glass: the strip frosts the terminal under it (it follows the typing)" test "${GS:-0}" -ge 2
chk "glass: the strip never shimmers back to a state it left" test "${GR:-1}" = 0
close_wait "$(class_addr glassprobe)"

# teardown: the item leaves the strip
kill "$FAKE_PID" 2>/dev/null
for _ in $(seq 1 30); do
	kill -0 "$FAKE_PID" 2>/dev/null || break
	sleep 0.2
done
chk "tray: watcher dropped the item" test "$(sni_items | grep -c HyprFakeSNI)" = 0
chk "tray: icon left the strip" shot_until 3 "$STATE/tray-gone.png" icon_out "$STATE/tray-gone.png"

# ---- the menubar: the launcher ---------------------------------------------
# The prompt is a single bar-high strip directly under the bar (awesome's
# menubar wibox), so it is measured as a band, not a column span.
open_menubar() { dsp "hl.plugin.awesome.menubar()"; settle; } # it opens through a hop
close_menubar() { tap esc; }
# menubar_band <frame> — the ink in the prompt band (y 29..56): every channel
# past 150, as the bell's (the glass under the labels stays far below)
menubar_band() {
	python3 - "$1" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB'); px = im.load()
n = 0
for y in range(29, 56):
    for x in range(0, im.size[0], 2):
        if min(px[x, y][:3]) > 150:
            n += 1
print(n)
PY
}
open_menubar
band_above() { (($(menubar_band "$1") > $2)); }
band_below() { (($(menubar_band "$1") < $2)); }
# the band holds the completions once the desktop index's scan landed: let
# two captures agree on it, or a list still filling reads as narrowed
mb_full() { band_above "$1" 200 && [[ "$(menubar_band "$1")" == "${MB_LAST:-}" ]] || { MB_LAST="$(menubar_band "$1")"; false; }; }
shot_until 4 "$STATE/menubar-open.png" mb_full "$STATE/menubar-open.png"
MB_OPEN="$(menubar_band "$STATE/menubar-open.png")"
chk "menubar: the prompt opens below the strip" test "$MB_OPEN" -gt 200
# the pick is awesome's: the bar's flat cell (white 8 %) the strip's height
# (rows 29..30 lie above the icons and the text, and above where a 22 px
# pill would start), its name in accent (the caret alone is ~15 px)
mb_pick() { (($(lift_px "$1" 0 "$MON_W" 29 31) > 60 && $(accent_px "$1" 0 "$MON_W" 29 56) > 40)); }
chk "menubar: the pick is the accent on a flat cell" mb_pick "$STATE/menubar-open.png" ||
	echo "menubar: the pick's cell $(lift_px "$STATE/menubar-open.png" 0 "$MON_W" 29 31) px, accent $(accent_px "$STATE/menubar-open.png" 0 "$MON_W" 29 56) px" >&2
# no seam where it meets the bar: its top row lifts over the bar's last only
# under the pick's cell (a hairline lifts the whole width)
seam_px() {
	python3 - "$1" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('L'); px = im.load()
print(sum(1 for x in range(im.size[0]) if px[x, 28] > px[x, 27] + 12))
PY
}
chk "menubar: the strip meets the bar with no hairline" test "$(seam_px "$STATE/menubar-open.png")" -lt $((MON_W / 2)) ||
	echo "menubar: the seam row lifted over $(seam_px "$STATE/menubar-open.png") px" >&2
# type a filter: the completion list narrows (fewer labels in the band)
printf 'tap c\ntap a\ntap l\ntap c\n' | vk
chk "menubar: typing filters the completion list (the band narrows)" \
	shot_until 3 "$STATE/menubar-filter.png" band_below "$STATE/menubar-filter.png" "$MB_OPEN" ||
	echo "menubar: the band's bright pixels $MB_OPEN, then $(menubar_band "$STATE/menubar-filter.png")" >&2
close_menubar
chk "menubar: esc closes the prompt" shot_until 3 "$STATE/menubar-closed.png" band_below "$STATE/menubar-closed.png" 51

# The cards stack under the open strip (core/bands.hpp): a banner's first
# ink row drops by the strip's height, and rises back once it shuts. Two
# captures agree on a row before it counts (a card may still be sliding).
ink_top() { # ink_top <frame> <y0> — the column's first row from y0 with ink past 150
	python3 - "$1" "$PANEL_X" $((PANEL_X + N_W)) "$2" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB'); px = im.load()
x0, x1, y0 = (int(v) for v in sys.argv[2:5])
print(next((y for y in range(y0, min(im.height, 320)) if any(min(px[x, y]) > 150 for x in range(x0 + 8, x1 - 8))), 0))
PY
}
ink_agrees() { # ink_agrees <frame> <y0> <want|-> — the row settled (and is want)
	local t
	t="$(ink_top "$1" "$2")"
	[[ "$t" != 0 && "$t" == "${INK_LAST:-}" && ("$3" == - || "$t" == "$3") ]] || { INK_LAST=$t; false; }
}
nsend -a bandp -t 30000 "band probe" body
INK_LAST=
shot_until 4 "$STATE/band-shut.png" ink_agrees "$STATE/band-shut.png" "$N_TOP" -
BANNER_T0="$(ink_top "$STATE/band-shut.png" "$N_TOP")"
open_menubar
INK_LAST=
chk "band: the open launcher drops the banner under its strip" \
	shot_until 4 "$STATE/band-open.png" ink_agrees "$STATE/band-open.png" $((2 * BAR_H + 1)) $((BANNER_T0 + BAR_H)) ||
	echo "band: the banner's ink at $BANNER_T0, then $(ink_top "$STATE/band-open.png" $((2 * BAR_H + 1)))" >&2
close_menubar
INK_LAST=
chk "band: ...and it rises back once the strip shuts" shot_until 4 "$STATE/band-back.png" ink_agrees "$STATE/band-back.png" "$N_TOP" "$BANNER_T0"
nclear

# Tab on a command word typed as a path completes from its own directory,
# executables only ($PATH holds no slashed names): the run marker proves
# the completed line ran, and the plain file sorting first was skipped
vtype() { # lowercase letters, digits, '/', '-' and '.' as vkbd taps
	local s=$1 i c
	for ((i = 0; i < ${#s}; i++)); do
		c=${s:i:1}
		case $c in
		/) echo "tap 53" ;;
		-) echo "tap 12" ;;
		.) echo "tap 52" ;;
		0) echo "tap 11" ;;
		[1-9]) echo "tap $((c + 1))" ;;
		[a-z]) echo "tap $c" ;;
		*) return 1 ;;
		esac
	done
}
mkdir -p "$STATE/tabrun"
printf '#!/bin/sh\n: > "%s/tabrun/ran"\n' "$STATE" >"$STATE/tabrun/gatetabrun"
chmod +x "$STATE/tabrun/gatetabrun"
: >"$STATE/tabrun/gatetabdoc"
rm -f "$STATE/tabrun/ran"
open_menubar
{ vtype "$STATE/tabrun/gatetab"; printf 'sleep 100\ntap tab\nsleep 500\ntap enter\n'; } | vk
chk "menubar: tab completes a command typed as a path" until_ok 3 test -e "$STATE/tabrun/ran"

# the launcher's shared clipboard: the 4 KiB UTF-8 query budget, on the
# monolith's history store. Execute a comment-only tail so the paste is
# side-effect free.
clipboard_now() {
	clipboard_stop
	local log="$STATE/clip-now.log"
	WAYLAND_DISPLAY="$WL" "$REPO/devtools/cliphold" 0 "$1" >"$log" 2>&1 & CLIP_PID=$!
	for _ in $(seq 1 30); do grep -qx READY "$log" 2>/dev/null && return; sleep 0.1; done
	echo "instant clipboard source did not reach READY" >&2
	clipboard_stop
	exit 1
}
clipboard_stop() {
	if [[ -n "$CLIP_PID" ]]; then
		kill "$CLIP_PID" 2>/dev/null || true
		wait "$CLIP_PID" 2>/dev/null || true
		CLIP_PID=""
	fi
}
QUERY_PAYLOAD="$(python3 -c 'import sys; sys.stdout.write("true # " + "a" * 4085 + "🙂" + "ignored")')"
clipboard_now "$QUERY_PAYLOAD"
open_menubar
printf 'mods ctrl\ntap v\nmods none\nmods ctrl\ntap enter\nmods none\n' | vk
hist_4k() {
	python3 - "$AW_STATE" <<'PY'
import sys
lines = open(sys.argv[1], "rb").read().splitlines()
ok = False
if lines and lines[-1].startswith(b"history\t"):
    payload = lines[-1][len(b"history\t"):]
    ok = len(payload) == 4096 and payload.decode().startswith("true # ") and payload.endswith("🙂".encode())
raise SystemExit(0 if ok else 1)
PY
}
chk "launcher: Ctrl+V admits one valid UTF-8 query up to 4 KiB" until_ok 3 hist_4k
clipboard_stop
CLIP_LAUNCH_LOG="$STATE/clip-launch-cancel.log"
WAYLAND_DISPLAY="$WL" "$REPO/devtools/cliphold" 700 stale >"$CLIP_LAUNCH_LOG" 2>&1 & CLIP_PID=$!
for _ in $(seq 1 30); do grep -qx READY "$CLIP_LAUNCH_LOG" 2>/dev/null && break; sleep 0.1; done
open_menubar
printf 'mods ctrl\ntap v\nmods none\ntap esc\nsleep 400\n' | vk
wait "$CLIP_PID" 2>/dev/null || true; CLIP_PID=""; sleep 0.2
clipboard_now true
open_menubar
printf 'mods ctrl\ntap v\nmods none\nmods ctrl\ntap enter\nmods none\n' | vk
chk "launcher: closing the prompt invalidates a late paste" \
	until_is 3 true bash -c "tail -n 1 '$AW_STATE' | cut -f2-"
clipboard_stop

chk "shell: final clean state" test "$(st)" = "center:0 live:0 dnd:0"
