// The plugin's deferral path (crash class 6).
//
// Workspace and focus changes never run inside an input emission: they arm
// a hop, which runs on the next event-loop turn. One mechanism, a registry,
// and a single teardown: every Hop instance self-registers, PLUGIN_EXIT
// resets them all AFTER the listeners are gone (a listener firing
// mid-teardown could otherwise re-queue a hop that outlives the .so), and
// once teardown began, arm() is a no-op everywhere — even a per-object
// listener a module clears later cannot re-arm one.
//
// Multiple hops coexist (the warm, a focus toggle, a store flush): each
// owns its doLater lock, and re-arming ONE cancels only that one — the
// press accumulators in the modules rely on exactly that.
//
// The plugin's event-loop timers (CLoopTimer) ride the same registry and
// teardown: none outlives PLUGIN_EXIT, whatever a module forgot.
#pragma once

#include <hyprland/src/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/eventLoop/EventLoopTimer.hpp>
#include <hyprland/src/helpers/memory/Memory.hpp>

#include <cstddef>
#include <functional>
#include <optional>
#include <vector>

namespace Awesome {

    inline std::vector<class CHop*>& hopRegistry() {
        static std::vector<CHop*> R;
        return R;
    }
    inline std::vector<class CLoopTimer*>& loopTimerRegistry() {
        static std::vector<CLoopTimer*> R;
        return R;
    }
    inline bool& tearingDown() {
        static bool B = false;
        return B;
    }

    // one deferred event-loop hop; re-arming cancels the pending callback
    class CHop {
      public:
        CHop() {
            hopRegistry().push_back(this);
        }
        ~CHop() {
            std::erase(hopRegistry(), this);
        }
        CHop(const CHop&)            = delete;
        CHop& operator=(const CHop&) = delete;

        void  arm(std::function<void()> fn) {
            if (tearingDown() || !EventLoop::mgr())
                return;
            // the idle dispatch is libwayland's C: nothing may unwind into it
            m_lock = EventLoop::mgr()->doLaterLock([fn = std::move(fn)]() {
                try {
                    fn();
                } catch (...) {}
            });
        }
        void reset() {
            m_lock.reset();
        }
        // still true after the callback ran: "was ever armed"
        bool armed() const {
            return !!m_lock;
        }

      private:
        UP<EventLoop::SEventLoopDoLaterLock> m_lock;
    };

    // One event-loop timer: start() puts it on the loop, arm(delay)
    // (re)schedules its callback (nullopt cancels, as disarm() does), both
    // no-ops until started, and stop() takes it off. Once the teardown
    // began, start() is a no-op.
    class CLoopTimer {
      public:
        explicit CLoopTimer(std::function<void()> fn) : m_fn(std::move(fn)) {
            loopTimerRegistry().push_back(this);
        }
        ~CLoopTimer() {
            stop();
            std::erase(loopTimerRegistry(), this);
        }
        CLoopTimer(const CLoopTimer&)            = delete;
        CLoopTimer& operator=(const CLoopTimer&) = delete;

        void        start() {
            if (m_timer || tearingDown() || !EventLoop::mgr())
                return;
            // the timer's dispatch is libwayland's C: nothing may unwind into it
            m_timer = makeShared<EventLoop::CEventLoopTimer>(
                std::nullopt,
                [this](SP<EventLoop::CEventLoopTimer>, void*) {
                    try {
                        m_fn();
                    } catch (...) {}
                },
                nullptr);
            EventLoop::mgr()->addTimer(m_timer);
        }
        void stop() {
            if (m_timer && EventLoop::mgr())
                EventLoop::mgr()->removeTimer(m_timer);
            m_timer.reset();
        }
        bool live() const {
            return !!m_timer;
        }
        void arm(std::optional<Time::steady_dur> in) {
            if (m_timer)
                m_timer->updateTimeout(in);
        }
        void disarm() {
            arm(std::nullopt);
        }
        bool armed() const {
            return m_timer && m_timer->armed();
        }

      private:
        std::function<void()>          m_fn;
        SP<EventLoop::CEventLoopTimer> m_timer;
    };

    // A bounded queue drained once per event-loop turn: producers push from
    // emissions (input, client requests), one hop drains the batch
    // (invariant 6). The batch moves out before the drain runs, so a drain
    // that pushes again lands in the next batch instead of the one being
    // walked. At the bound a push is DROPPED and reported — the defined
    // backpressure for client-fed input; the entries already queued win.
    // reset() is the teardown and the session-lock purge.
    template <typename T, size_t N>
    class CHopQueue {
      public:
        using Drain = std::function<void(std::vector<T>&)>;
        explicit CHopQueue(Drain drain) : m_drain(std::move(drain)) {}

        bool push(T item) {
            if (m_items.size() >= N)
                return false;
            m_items.push_back(std::move(item));
            if (!m_pending) { // one hop per batch: re-arming would cancel it
                m_pending = true;
                m_hop.arm([this]() {
                    m_pending   = false;
                    auto BATCH  = std::move(m_items);
                    m_items.clear();
                    m_drain(BATCH);
                });
            }
            return true;
        }
        void reset() {
            m_hop.reset();
            m_items.clear();
            m_pending = false;
        }
        bool empty() const {
            return m_items.empty();
        }

      private:
        std::vector<T> m_items;
        CHop           m_hop;
        bool           m_pending = false;
        Drain          m_drain;
    };

    // the .so-wide teardown, in the only safe order: hops and timers after
    // the listeners that armed them. Called once from PLUGIN_EXIT.
    inline void resetHops() {
        tearingDown() = true;
        for (auto* H : hopRegistry())
            H->reset();
        for (auto* T : loopTimerRegistry())
            T->stop();
    }
    inline void beginSession() {
        tearingDown() = false;
    }

} // namespace Awesome
