#pragma once
// Test processes only. Count libmalloc events on the thread between enter()
// and leave(), ignoring unrelated activity in the same process. Never install
// alongside another logger or ship this diagnostic hook in Contour.app.
#include <atomic>
#include <cstdlib>
#include <cstdint>
#include <pthread.h>
#include <cstdio>
using HeapLogger=void(uint32_t,uintptr_t,uintptr_t,uintptr_t,uintptr_t,uint32_t);
extern "C" HeapLogger *malloc_logger;
namespace HeapProbe {
static std::atomic<pthread_t> watched{nullptr};
static std::atomic<unsigned> events{0};
static void record(uint32_t,uintptr_t,uintptr_t,uintptr_t,uintptr_t,uint32_t){
    if(watched.load(std::memory_order_relaxed)==pthread_self())
        events.fetch_add(1,std::memory_order_relaxed);
}
static void enter(){watched.store(pthread_self());}
static void leave(){watched.store(nullptr);}
static bool install(){
    if(malloc_logger){fprintf(stderr,"Another malloc logger is active.\n");return false;}
    malloc_logger=record;
    // Prevent the optimizer from removing the positive control.
    void* (*volatile allocate)(size_t)=std::malloc;
    enter();
    void *p=allocate(317);
    unsigned allocated=events.load();
    std::free(p);
    leave();
    unsigned total=events.exchange(0);
    printf("Heap probe control: %u allocation events, %u free events\n",allocated,total-allocated);
    return p && allocated>0 && total>allocated;
}
}
