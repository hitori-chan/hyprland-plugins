# Sourced by every entry point that launches or stops a nested (gate, probe,
# dev, launch, stop, click's check): one run at a time. A run sets up a
# private host and buses and kills every nested it finds, so a second one
# would tear the first one's down mid-battery. The lock is fd 9, closed for
# the long-lived children (the nested, the host); an entry point a locked
# run starts inherits it (HYPR_HARNESS_LOCKED).
harness_lock() { # harness_lock <harness dir>
	[[ -n "${HYPR_HARNESS_LOCKED:-}" ]] && return 0
	mkdir -p "$1"
	exec 9>"$1/.lock"
	flock -n 9 || { echo "$(basename "$0"): another gate/probe/dev/check run holds $1/.lock" >&2; exit 2; }
	export HYPR_HARNESS_LOCKED=1
}
