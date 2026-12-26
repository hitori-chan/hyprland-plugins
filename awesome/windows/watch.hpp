// One record per window for the backend requests the module answers out
// of their emissions: a client's own minimize and unmaximize (one
// stateRequest, the backend's on both xdg and X11) and its titlebar drag.
// Attached at window.open (and to the windows a load finds), dropped at
// window.destroy before the pointer can be reused, reset at teardown
// before the hops.
#pragma once

#include "max.hpp"
#include "state.hpp"

#include <unordered_map>

namespace Awesome::Windows::Watch {

    struct SWatch {
        Hyprutils::Signal::CHyprSignalListener state, move;
    };

    inline std::unordered_map<const void*, SWatch>& watches() {
        static std::unordered_map<const void*, SWatch> M;
        return M;
    }

    inline void attach(const PHLWINDOW& w) {
        if (!w)
            return;
        auto& R = watches()[w.get()];
        // the request's flags are volatile (the backend resets them right
        // after the emit): read here, the change itself is a hop's
        R.state = w->backend().m_events.stateRequest.listen([wr = PHLWINDOWREF{w}](const Desktop::View::SBackendStateRequest& req) {
            const auto W = wr.lock();
            if (!W || compositorShuttingDown()) // invariant 8
                return;
            if (req.minimized.has_value())
                Tasklist::minReqs().push({wr, *req.minimized});
            if (req.maximized.has_value() && !*req.maximized && pluginMaximized(W))
                clientUnmaxes().push(wr);
        });
        R.move = w->backend().m_events.moveRequest.listen([wr = PHLWINDOWREF{w}]() {
            if (const auto W = wr.lock(); W && !compositorShuttingDown() && pluginMaximized(W))
                refusedDrags().push(wr);
        });
    }

    inline void forget(const void* w) {
        watches().erase(w);
    }

    inline void teardown() {
        for (auto& [K, R] : watches()) {
            R.state.reset();
            R.move.reset();
        }
        watches().clear();
    }

} // namespace Awesome::Windows::Watch
