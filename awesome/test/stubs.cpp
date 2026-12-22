// The compositor symbols the core headers reference that a headless test
// never exercises: the event-loop manager (core/hop.hpp's deferral path).
// arm() is a no-op on the null manager (hop.hpp guards it); Saver::flush()
// writes directly, so the lock is never created here.
#include <hyprland/src/eventLoop/EventLoopManager.hpp>

UP<EventLoop::SEventLoopDoLaterLock> EventLoop::CEventLoopManager::doLaterLock(const std::function<void()>&) {
    return nullptr;
}

UP<EventLoop::CEventLoopManager>& EventLoop::mgr() {
    static UP<EventLoop::CEventLoopManager> none;
    return none;
}
