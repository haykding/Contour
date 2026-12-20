#pragma once
#include <atomic>
#include <cstdint>
#include <type_traits>

// One producer, one consumer. Each owns one slot. The spare slot and
// "unread" bit move together, so slow consumers skip obsolete updates.
// Exchanging ownership in both directions prevents writes to a slot still
// being read. Only the consumer may retain a reference until its next take.
template<class T> class Latest {
    static_assert(std::is_trivially_copyable_v<T>);
    static constexpr unsigned unread=4;
    T slots[3]{};
    unsigned writer=0;
    std::atomic<unsigned> spare{1};
    unsigned reader=2;
public:
    void publish(const T &value) noexcept {
        slots[writer]=value;
        writer=spare.exchange(writer|unread,std::memory_order_acq_rel)&3;
    }
    bool ready() const noexcept {
        return spare.load(std::memory_order_acquire)&unread;
    }
    bool take() noexcept {
        if(!ready())return false;
        reader=spare.exchange(reader,std::memory_order_acq_rel)&3;
        return true;
    }
    const T& value() const noexcept {return slots[reader];}
};

// Reject platforms where any render-path atomic could use a library lock.
static_assert(std::atomic<unsigned>::is_always_lock_free);
static_assert(std::atomic<int>::is_always_lock_free);
static_assert(std::atomic<bool>::is_always_lock_free);
static_assert(std::atomic<float>::is_always_lock_free);
static_assert(std::atomic<uint64_t>::is_always_lock_free);
