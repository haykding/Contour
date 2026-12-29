#include "../CallbackTrace.h"
#include <cassert>
#include <thread>
#include <climits>

int main(){
    CallbackTrace q;
    CallbackTrace::Row r{};
    assert(!q.pop(r));
    q.written=UINT_MAX-17;
    q.consumed=q.written.load();
    for(unsigned i=0;i<=q.capacity;++i)q.push({i,i+1,0,0,64,1,0,0,0});
    assert(q.dropped==1);
    for(unsigned i=0;i<q.capacity;++i)assert(q.pop(r) && r.start==i && r.end==i+1);
    assert(!q.pop(r));
    constexpr unsigned count=500000;
    std::thread producer([&]{
        for(unsigned i=1;i<=count;++i)q.push({i,i+1,i+2,double(i),512,2,3,.1f,.2f});
    });
    unsigned seen=0,last=0;
    while(seen+q.dropped.load()-1<count){
        if(!q.pop(r)){std::this_thread::yield();continue;}
        assert(r.start>last && r.end==r.start+1 && r.deadline==r.start+2);
        assert(r.sample==r.start && r.frames==512 && r.phase==2 && r.flags==3 && r.right==.2f);
        last=r.start;
        ++seen;
    }
    producer.join();
    assert(!q.pop(r) && seen+q.dropped.load()-1==count);
}
