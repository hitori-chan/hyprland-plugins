#include "harness.hpp"
#include "tests.hpp"

int main() {
    const Test::Case CASES[] = {
        {"bounded", test_bounded},
        {"box", test_box},
        {"store", test_store},
        {"schema", test_schema},
        {"wpctl", test_wpctl},
        {"desktop-exec", test_desktop_exec},
        {"proc", test_proc},
        {"textcut", test_textcut},
        {"iconcache", test_iconcache},
        {"glyph", test_glyph},
        {"battery", test_battery},
        {"transcript", test_transcript},
        {"hints", test_hints},
    };
    for (const auto& C : CASES)
        std::printf("[case] %s\n", C.name), C.fn();
    if (Test::fails()) {
        std::printf("== awesome-test: %d FAILURES ==\n", Test::fails());
        return 1;
    }
    std::printf("== awesome-test: ALL %zu CASES PASSED ==\n", sizeof(CASES) / sizeof(CASES[0]));
    return 0;
}
