#pragma once
#include <atomic>
#include <cstdint>

// One Core Audio IOProc producer and one diagnostic reader. Never block the
// producer or overwrite unread rows. Report overflow even if capture stops.
struct CallbackTrace {
    struct Row {
        uint64_t start, end, deadline;
        double sample;
        unsigned frames, phase, flags;
        float left, right;
    };
    static constexpr unsigned capacity=4096;
    static_assert(std::atomic<unsigned>::is_always_lock_free);
    Row rows[capacity]{};
    alignas(64) std::atomic<unsigned> written{0}, dropped{0};
    alignas(64) std::atomic<unsigned> consumed{0}, phase{0};

    void push(const Row &row) noexcept {
        unsigned w=written.load(std::memory_order_relaxed);
        if(w-consumed.load(std::memory_order_acquire)>=capacity){
            dropped.fetch_add(1,std::memory_order_relaxed);
            return;
        }
        rows[w%capacity]=row;
        written.store(w+1,std::memory_order_release);
    }
    bool pop(Row &row) noexcept {
        unsigned r=consumed.load(std::memory_order_relaxed);
        if(r==written.load(std::memory_order_acquire))return false;
        row=rows[r%capacity];
        consumed.store(r+1,std::memory_order_release);
        return true;
    }
};
