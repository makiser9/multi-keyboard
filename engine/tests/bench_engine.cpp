#include "purekey_engine.h"

#include <algorithm>
#include <cassert>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>

namespace {

struct LinuxProcMem {
    size_t private_dirty_kb = 0;
    size_t shared_clean_kb = 0;
    size_t rss_kb = 0;
};

LinuxProcMem read_proc_memory() {
    LinuxProcMem m{};
    std::ifstream f("/proc/self/smaps_rollup");
    std::string line;
    while (std::getline(f, line)) {
        size_t val = 0;
        if (std::sscanf(line.c_str(), "Rss: %zu kB", &val) == 1) {
            m.rss_kb = val;
        } else if (std::sscanf(line.c_str(), "Private_Dirty: %zu kB", &val) == 1) {
            m.private_dirty_kb += val;
        } else if (std::sscanf(line.c_str(), "Private_Clean: %zu kB", &val) == 1) {
            // Note: read-only file-backed mmap pages are Clean, reclaimable by OS Jetsam (0 dirty cost)
            m.shared_clean_kb += val;
        } else if (std::sscanf(line.c_str(), "Shared_Clean: %zu kB", &val) == 1) {
            m.shared_clean_kb += val;
        }
    }
    return m;
}

} // namespace

int main(int argc, char** argv) {
    const char* dict_path = (argc > 1) ? argv[1] : "build/purekey.pkdict";

    // 1. Benchmark Cold Start (POSIX mmap mount without heap deserialization)
    std::vector<double> cold_starts;
    for (int i = 0; i < 20; ++i) {
        const auto t0 = std::chrono::steady_clock::now();
        PKEngine* tmp = pk_engine_create();
        const bool ok = pk_engine_open_mmap(tmp, dict_path, false);
        assert(ok);
        const auto t1 = std::chrono::steady_clock::now();
        cold_starts.push_back(std::chrono::duration<double, std::milli>(t1 - t0).count());
        pk_engine_destroy(tmp);
    }
    std::sort(cold_starts.begin(), cold_starts.end());
    const double cold_p50 = cold_starts[cold_starts.size() / 2];
    const double cold_p99 = cold_starts[static_cast<size_t>(cold_starts.size() * 0.95)];

    // 2. Benchmark Single-Keystroke Decoding Latency (1,500+ realistic keystrokes including 24-char sentences)
    PKEngine* eng = pk_engine_create();
    assert(pk_engine_open_mmap(eng, dict_path, false));

    const char* workloads[] = {
        "jintianwanshangchishenme",
        "sujianshurufachunlixianlinglianwang",
        "xian",
        "xi'an",
        "fangan",
        "nihso",
        "sujisn",
        "zongwen",
        "offline",
        "ios",
        "womenxihuanjijianchunjingdeshurufa"
    };

    std::vector<double> stroke_ms;
    stroke_ms.reserve(3000);

    for (int round = 0; round < 25; ++round) {
        for (const char* seq : workloads) {
            pk_engine_reset(eng);
            for (const char* p = seq; *p; ++p) {
                const auto s0 = std::chrono::steady_clock::now();
                pk_engine_push_key(eng, *p, 0.45f, 0.50f, 0.10f, 0.333f);
                [[maybe_unused]] const size_t cnt = pk_engine_candidate_count(eng);
                const auto s1 = std::chrono::steady_clock::now();
                stroke_ms.push_back(std::chrono::duration<double, std::milli>(s1 - s0).count());
            }
        }
    }

    std::sort(stroke_ms.begin(), stroke_ms.end());
    const double p50 = stroke_ms[static_cast<size_t>(stroke_ms.size() * 0.50)];
    const double p95 = stroke_ms[static_cast<size_t>(stroke_ms.size() * 0.95)];
    const double p99 = stroke_ms[static_cast<size_t>(stroke_ms.size() * 0.99)];
    const double pmax = stroke_ms.back();

    const LinuxProcMem mem = read_proc_memory();
    const double dirty_mb = static_cast<double>(mem.private_dirty_kb) / 1024.0;
    const double clean_mmap_mb = static_cast<double>(mem.shared_clean_kb) / 1024.0;
    const double rss_mb = static_cast<double>(mem.rss_kb) / 1024.0;

    std::printf("====================================================\n");
    std::printf("Phase 3 PureKey C++17 Engine Benchmark Report\n");
    std::printf("  Cold Start (mmap):     P50=%.3f ms, P99=%.3f ms  [Budget < 12.0 ms]\n", cold_p50, cold_p99);
    std::printf("  Keystroke Decode (%zu): P50=%.3f ms, P95=%.3f ms, P99=%.3f ms, Max=%.3f ms  [Budget P99 < 5.0 ms]\n",
                stroke_ms.size(), p50, p95, p99, pmax);
    std::printf("  Dirty RAM (Jetsam):    %.2f MB  [Budget < 25.0 MB / 48.0 MB iOS limit]\n", dirty_mb);
    std::printf("  Clean Reclaimable Map: %.2f MB  (Total RSS=%.2f MB)\n", clean_mmap_mb, rss_mb);
    std::printf("====================================================\n");

    assert(cold_p99 < 12.0 && "Cold start exceeded 12ms red-line!");
    assert(p99 < 5.0 && "Single-keystroke P99 exceeded 5ms red-line!");
    assert(dirty_mb < 25.0 && "Dirty RAM exceeded 25MB red-line!");

    pk_engine_destroy(eng);
    return 0;
}
