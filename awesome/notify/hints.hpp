// Notification hints as clients actually send them (docs/notify.md,
// Protocol): the spec's types and the common idioms (`notify-send -h
// int:transient:1`, a string "true"), read without exceptions. A value's
// signature is peeked once; a type a reader does not take is absent. No
// compositor: the unit tests read it.
#pragma once

#include <sdbus-c++/Types.h>

#include <cstdint>
#include <limits>
#include <map>
#include <optional>
#include <string>

namespace Awesome::Notify::Hints {

    using Map = std::map<std::string, sdbus::Variant>;

    inline const sdbus::Variant* at(const Map& hints, const char* key) {
        const auto IT = hints.find(key);
        return IT == hints.end() ? nullptr : &IT->second;
    }

    // a basic type's one-letter signature, '\0' for anything else
    inline char sig(const sdbus::Variant& v) {
        const char* T = v.peekValueType();
        return T && T[0] && !T[1] ? T[0] : '\0';
    }

    inline std::optional<std::string> text(const Map& hints, const char* key) {
        const auto* V = at(hints, key);
        if (!V || sig(*V) != 's')
            return std::nullopt;
        return V->get<std::string>();
    }

    // any D-Bus integer
    inline std::optional<int64_t> integer(const sdbus::Variant& v) {
        switch (sig(v)) {
            case 'y': return v.get<uint8_t>();
            case 'n': return v.get<int16_t>();
            case 'q': return v.get<uint16_t>();
            case 'i': return v.get<int32_t>();
            case 'u': return v.get<uint32_t>();
            case 'x': return v.get<int64_t>();
            case 't': {
                const auto U = v.get<uint64_t>();
                if (U > (uint64_t)std::numeric_limits<int64_t>::max())
                    return std::nullopt;
                return (int64_t)U;
            }
            default: return std::nullopt;
        }
    }
    inline std::optional<int64_t> integer(const Map& hints, const char* key) {
        const auto* V = at(hints, key);
        return V ? integer(*V) : std::nullopt;
    }

    // bool, any integer (non-zero is true), or 1/true/yes and 0/false/no
    inline std::optional<bool> flag(const Map& hints, const char* key) {
        const auto* V = at(hints, key);
        if (!V)
            return std::nullopt;
        if (sig(*V) == 'b')
            return V->get<bool>();
        if (const auto I = integer(*V))
            return *I != 0;
        if (sig(*V) == 's') {
            const auto S = V->get<std::string>();
            if (S == "1" || S == "true" || S == "yes")
                return true;
            if (S == "0" || S == "false" || S == "no")
                return false;
        }
        return std::nullopt;
    }

} // namespace Awesome::Notify::Hints
