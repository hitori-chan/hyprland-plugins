// Volume and the mic, and the module's action queue (the brightness steps
// go on to light.cpp).
//
// The cards post straight into the notify model — ids 9993/9995, value
// hints and replace-in-place semantics are the contract; the OSD band
// lives in the model, so no OSD hint is needed.
//
// Each audio device runs one wpctl set at a time, then a readback (set ->
// get -> parse -> card), on the core's Jobs (pidfd-watched, bounded,
// generation-checked); presses meanwhile accumulate into the next set. A
// Bluetooth headset's own volume change (BlueZ, the system bus) reads the
// sink back too, and shows only what moved.

#include "system.hpp"

#include "notify/model.hpp" // Notify::Model::postCard (the in-process seam)

#include "core/busclient.hpp"
#include "core/config.hpp"
#include "core/hop.hpp"
#include "core/jobs.hpp"
#include "system/wpctl.hpp"

#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/helpers/time/Time.hpp>

#include <sdbus-c++/sdbus-c++.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <format>
#include <map>
#include <optional>
#include <string>

namespace Awesome::System {

    // The OSD pin ids (the model's OSD band 9990-9999 gives them
    // replace-in-place, no history, no grouping).
    inline constexpr uint32_t ID_VOLUME = 9993;
    inline constexpr uint32_t ID_MIC    = 9995;

    constexpr size_t MAX_ACTION_QUEUE = 128; // a key-repeat storm must back off, not fork

    static sdbus::Slot transportMatch; // the headset volume watch (below)

    static const char* volumeIcon(int pct) {
        if (pct <= 33)
            return "audio-volume-low";
        if (pct <= 66)
            return "audio-volume-medium";
        return "audio-volume-high";
    }

    // ---- volume / mic (wpctl, one set in flight per device) ----
    // wpctl reads the current value and writes the new one inside its own
    // process: two sets at once read the same value and write the same
    // result (a held key would lose steps, two mute toggles collapse into
    // one). So each device runs ONE set at a time; presses while it runs
    // ACCUMULATE — volume steps sum into the next set ("15%+"), toggles fold
    // to their parity — and every finished set is read back, the readback
    // being the card's authoritative state.
    struct SDevice {
        const char* node;
        bool        mic;
        bool        busy    = false;
        int         steps   = 0; // ±1 per press, applied as ±volume_step % each
        int         toggles = 0;
        double      level   = -1; // the last readback's volume (1.0 = 100%); < 0: never read
        bool        muted   = false; // the last readback's mute
        Time::steady_tp levelAt; // when it was read: the default device or another mixer may have moved it since
        uint64_t    generation = 0; // a teardown or a newer readback outdates replies
    };
    // what a readback's card does: follow a set, stay quiet (the level a
    // raise needs), or show only a change (a headset moved it, or our own
    // set's echo, which then shows nothing)
    enum class eShow : uint8_t {
        ALWAYS,
        NEVER,
        CHANGED,
    };
    // A raise caps at 100% unless the device is already past it, so it needs
    // the level as it is now: a readback older than this is re-read first. A
    // held key's sets read back one after another and stay within it.
    static constexpr auto LEVEL_TRUST = std::chrono::seconds(1);
    static SDevice sink{.node = "@DEFAULT_AUDIO_SINK@", .mic = false}, source{.node = "@DEFAULT_AUDIO_SOURCE@", .mic = true};

    static void showReadback(const SDevice& d, const Wpctl::SReadback* rb) {
        if (!rb)
            return; // no parseable readback: no card beats a wrong one
        if (d.mic) {
            if (rb->muted || rb->value >= 0)
                Notify::Model::postCard({.id = ID_MIC, .icon = rb->muted ? "microphone-sensitivity-muted" : "microphone-sensitivity-high", .summary = "Microphone", .body = rb->muted ? "Off" : "On",
                                         .expireTimeout = OSD_TIMEOUT, .glyph = rb->muted ? Glyph::eGlyph::MIC_OFF : Glyph::eGlyph::MIC, .alarm = rb->muted});
            return;
        }
        if (rb->muted) {
            // the level stays on the dimmed track: unmuting returns to it
            const int LEVEL = rb->value >= 0 ? std::min((int)std::lround(rb->value * 100.0), 100) : -1;
            Notify::Model::postCard({.id = ID_VOLUME, .icon = "audio-volume-muted", .summary = "Volume", .body = "Muted", .expireTimeout = OSD_TIMEOUT, .value = LEVEL,
                                     .glyph = Glyph::eGlyph::SPEAKER_MUTED, .alarm = true});
            return;
        }
        const int PCT = (int)std::lround(rb->value * 100.0); // past 100% says so; the bar stops full
        if (PCT >= 0)
            Notify::Model::postCard({.id = ID_VOLUME, .icon = volumeIcon(PCT), .summary = "Volume", .body = (std::to_string(PCT) + "%").c_str(), .expireTimeout = OSD_TIMEOUT,
                                     .value = std::min(PCT, 100), .glyph = Glyph::eGlyph::SPEAKER});
    }

    static void pump(SDevice& d);
    static void headsetReadDone();

    // the card follows a set; a raise's read of the level ahead of its set
    // shows nothing (the set's own readback is the card). wpctl runs in the
    // C locale: it prints its numbers in the session's decimal separator.
    static void readBack(SDevice& d, eShow show = eShow::ALWAYS) {
        const uint64_t GEN = ++d.generation;
        const bool     OK  = Jobs::inst().spawnPiped(Jobs::CONTROL, {"env", "LC_ALL=C", "wpctl", "get-volume", d.node, nullptr}, [&d, GEN, show](Jobs::SPipedResult R) {
            if (GEN != d.generation)
                return; // a teardown, or a newer set already reads back
            d.busy        = false;
            const auto RB = Wpctl::parseReadback(R.out);
            // a change is 0.005 or more: the readback prints two decimals
            const bool MOVED = RB && (d.level < 0 || std::abs(RB->value - d.level) >= 0.005 || RB->muted != d.muted);
            d.level          = RB ? RB->value : std::max(d.level, 0.0);
            d.muted          = RB ? RB->muted : d.muted;
            d.levelAt        = Time::steadyNow();
            if (show == eShow::ALWAYS || (show == eShow::CHANGED && MOVED))
                showReadback(d, RB.has_value() ? &*RB : nullptr);
            pump(d);
            if (&d == &sink)
                headsetReadDone();
        });
        if (!OK) {
            d.busy    = false;
            d.level   = std::max(d.level, 0.0); // unreadable: the plain limit
            d.levelAt = Time::steadyNow();
            pump(d);
            if (&d == &sink)
                headsetReadDone();
        }
    }

    static void pump(SDevice& d) {
        if (d.busy)
            return;
        if (d.toggles % 2 == 0)
            d.toggles = 0; // an even count is no change
        // a mute toggle and the key steps are sets of their own, in that
        // order; the steps wait for the next pump
        const bool TOGGLE = d.toggles != 0;
        if (!TOGGLE && d.steps > 0 && (d.level < 0 || Time::steadyNow() - d.levelAt > LEVEL_TRUST)) {
            d.busy = true; // the limit below needs the level as it is now: read it first
            return readBack(d, eShow::NEVER);
        }
        std::string amount, limit; // outlive the spawn: the argv is copied there
        std::vector<const char*> argv;
        if (TOGGLE)
            argv = {"env", "LC_ALL=C", "wpctl", "set-mute", d.node, "toggle", nullptr};
        else if (d.steps != 0) {
            amount = std::to_string(std::min(std::abs(d.steps) * cfg().getI("plugin:awesome:system:volume_step"), 100)) + (d.steps > 0 ? "%+" : "%-");
            if (d.steps > 0) {
                // the keys stop at volume_max, but a volume already past it
                // (set elsewhere) is never pulled down to it: the limit is
                // then the current level (+0.005: the readback rounds to 0.01)
                const double CAP = cfg().getI("plugin:awesome:system:volume_max") / 100.0;
                limit            = std::format("{:.3f}", d.level > CAP ? d.level + 0.005 : CAP);
                argv  = {"env", "LC_ALL=C", "wpctl", "set-volume", "-l", limit.c_str(), d.node, amount.c_str(), nullptr};
            } else
                argv = {"env", "LC_ALL=C", "wpctl", "set-volume", d.node, amount.c_str(), nullptr};
        }
        if (argv.empty())
            return;
        d.busy         = true;
        const uint64_t GEN = d.generation;
        if (!Jobs::inst().spawnChecked(Jobs::CONTROL, argv, [&d, GEN](int) {
                if (GEN == d.generation)
                    readBack(d);
            })) {
            d.busy = false; // the class budget is full: the presses stay pending for the next one
            return;
        }
        // in flight now; a refused spawn kept them
        (TOGGLE ? d.toggles : d.steps) = 0;
    }

    static void wpctlAction(eAction a) {
        SDevice& d = a == MIC_MUTE ? source : sink;
        switch (a) {
            case VOL_UP: d.steps = std::min(d.steps + 1, 20); break;
            case VOL_DOWN: d.steps = std::max(d.steps - 1, -20); break;
            default: d.toggles++; break;
        }
        pump(d);
    }

    // ---- a headset's own volume (Bluetooth absolute volume) ----

    // A headset that sets its own volume (its buttons, a touch strip) does
    // it over AVRCP: no key reaches the binds, so no action runs. BlueZ
    // announces the transport's new Volume, which schedules a readback of
    // the default sink. The readback stays the truth — the transport may
    // feed another sink, and PipeWire applies the change only after BlueZ
    // announces it — and the capsule shows only a level or a mute that
    // moved: our own sets echo here and show nothing twice, and a headset
    // that keeps a coarser scale than ours (one that answers a 5 % set
    // with its own nearest step) shows the level it took. A headset
    // without absolute volume sends volume keys instead (BlueZ's AVRCP
    // input device), and those reach the binds.
    static SP<EventLoop::CEventLoopTimer> headsetSettle;
    static bool                headsetAgain = false;
    // PipeWire applies an A2DP headset's announced volume 200 ms after the
    // last announcement (TRANSPORT_VOLUME_TIMEOUT_MSEC, spa/plugins/bluez5,
    // restarted by each one); a read inside it gets the level before. So
    // the read waits as PipeWire does, past its wait, from the last
    // announcement
    static constexpr auto HEADSET_SETTLE = std::chrono::milliseconds(250);

    static void headsetMoved() {
        if (compositorShuttingDown() || !headsetSettle)
            return;
        headsetSettle->updateTimeout(HEADSET_SETTLE);
    }

    static void headsetRead() {
        if (sink.busy) { // one wpctl at a time: the change reads back after it
            headsetAgain = true;
            return;
        }
        sink.busy = true;
        readBack(sink, eShow::CHANGED);
    }

    // after every sink readback: a change announced while it ran may be
    // newer than what it read
    static void headsetReadDone() {
        if (std::exchange(headsetAgain, false))
            headsetMoved();
    }

    static void headsetInit() {
        headsetSettle = makeShared<EventLoop::CEventLoopTimer>(std::nullopt, [](SP<EventLoop::CEventLoopTimer>, void*) { headsetRead(); }, nullptr);
        EventLoop::mgr()->addTimer(headsetSettle);
        auto& L = systemBus();
        if (!L.conn())
            return;
        try {
            // sender: only bluetoothd may own org.bluez on the system bus
            transportMatch = L.conn()->addMatchAsync(
                "type='signal',sender='org.bluez',path_namespace='/org/bluez',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',"
                "arg0='org.bluez.MediaTransport1'",
                [](sdbus::Message m) {
                    std::string                           iface;
                    std::map<std::string, sdbus::Variant> changed;
                    try {
                        m >> iface >> changed;
                    } catch (...) { return; }
                    if (iface == "org.bluez.MediaTransport1" && changed.contains("Volume"))
                        headsetMoved();
                },
                [](sdbus::Message) {}, sdbus::return_slot);
            L.pollSoon();
        } catch (...) {}
    }

    // ---- the action queue (the Lua face's door) ----

    // Actions queue and drain from the event loop, never inside the bind's
    // input emission; a queue rather than one deferred slot so a key-repeat
    // burst never coalesces two steps into one.
    // bounded backpressure under a key-repeat storm (a full queue drops the
    // step: a storm must back off, not fork)
    static CHopQueue<uint8_t, MAX_ACTION_QUEUE> queued([](std::vector<uint8_t>& batch) {
        for (const auto A : batch)
            if (A == BRI_UP || A == BRI_DOWN)
                lightKey(A == BRI_UP ? 1 : -1);
            else
                wpctlAction((eAction)A);
    });

    void enqueueAction(eAction a) {
        queued.push(a);
    }

    void audioInit() {
        headsetInit();
    }

    void audioBusDropped() {
        transportMatch = {};
    }

    void audioExit() {
        // the queue is the module's own; Jobs' children are the core's and
        // go with the loop — in-flight callbacks are generation-checked by
        // the teardown bump below.
        queued.reset();
        if (headsetSettle && EventLoop::mgr())
            EventLoop::mgr()->removeTimer(headsetSettle);
        headsetSettle.reset();
        headsetAgain = false;
        for (auto* D : {&sink, &source}) {
            ++D->generation; // a late wpctl callback finds itself outdated
            D->busy    = false;
            D->steps   = 0;
            D->toggles = 0;
            D->level   = -1;
            D->muted   = false;
        }
    }

} // namespace Awesome::System
