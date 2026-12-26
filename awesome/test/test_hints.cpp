// Notification hints as clients send them: every integer type, the words a
// boolean may come as, and an unknown type absent rather than guessed.
#include "../notify/hints.hpp"

#include "harness.hpp"

#include <string>

namespace {
    using namespace Awesome::Notify;

    Hints::Map one(const char* key, sdbus::Variant v) {
        Hints::Map m;
        m.emplace(key, std::move(v));
        return m;
    }
}

bool test_hints() {
    const auto F = [](sdbus::Variant v) { return Hints::flag(one("k", std::move(v)), "k"); };
    AW_CHECK(F(sdbus::Variant{true}) == true);
    AW_CHECK(F(sdbus::Variant{false}) == false);
    AW_CHECK(F(sdbus::Variant{(int32_t)1}) == true); // notify-send -h int:transient:1
    AW_CHECK(F(sdbus::Variant{(uint8_t)0}) == false);
    AW_CHECK(F(sdbus::Variant{(int64_t)-1}) == true);
    AW_CHECK(F(sdbus::Variant{std::string{"yes"}}) == true);
    AW_CHECK(F(sdbus::Variant{std::string{"no"}}) == false); // not "non-empty, so true"
    AW_CHECK(F(sdbus::Variant{std::string{"0"}}) == false);
    AW_CHECK(!F(sdbus::Variant{std::string{"maybe"}}).has_value());
    AW_CHECK(!F(sdbus::Variant{2.0}).has_value());
    AW_CHECK(!Hints::flag(one("k", sdbus::Variant{true}), "other").has_value());

    const auto I = [](sdbus::Variant v) { return Hints::integer(one("k", std::move(v)), "k"); };
    AW_CHECK(I(sdbus::Variant{(uint8_t)2}) == 2); // the spec's byte urgency
    AW_CHECK(I(sdbus::Variant{(int16_t)-3}) == -3);
    AW_CHECK(I(sdbus::Variant{(uint16_t)7}) == 7);
    AW_CHECK(I(sdbus::Variant{(int32_t)-5}) == -5);
    AW_CHECK(I(sdbus::Variant{(uint32_t)4000000000u}) == 4000000000LL);
    AW_CHECK(I(sdbus::Variant{(int64_t)1735200000000LL}) == 1735200000000LL); // message-time, ms
    AW_CHECK(I(sdbus::Variant{(uint64_t)42}) == 42);
    AW_CHECK(!I(sdbus::Variant{(uint64_t)UINT64_MAX}).has_value());
    AW_CHECK(!I(sdbus::Variant{true}).has_value());
    AW_CHECK(!I(sdbus::Variant{std::string{"3"}}).has_value());

    AW_CHECK(Hints::text(one("k", sdbus::Variant{std::string{"im.received"}}), "k") == std::string{"im.received"});
    AW_CHECK(!Hints::text(one("k", sdbus::Variant{(int32_t)1}), "k").has_value());
    return Test::fails() == 0;
}
