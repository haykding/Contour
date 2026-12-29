// Build once normally for allocation checks and once with ThreadSanitizer.
#include "../Audio.mm"
#include <cassert>
#include <thread>
#include <chrono>
#if !__has_feature(thread_sanitizer)
#include "HeapProbe.h"
#endif

int main(){
#if !__has_feature(thread_sanitizer)
    if(!HeapProbe::install())return 2;
#endif
    // Test window wrap, disabled reads, zero padding and generation reset.
    SpectrumBuffer tapTest;
    float stereo[2*(SpectrumBuffer::N+1)],captured[2*SpectrumBuffer::N];
    for(int i=0;i<SpectrumBuffer::N+1;i++){
        stereo[2*i]=float(i+1);
        stereo[2*i+1]=-float(i+1);
    }
    tapTest.enable(true);
    tapTest.push(stereo,SpectrumBuffer::N+1);
    assert(tapTest.snapshot(captured));
    assert(!memcmp(stereo+2,captured,sizeof captured));
    tapTest.push(stereo,2);
    tapTest.enable(false);
    tapTest.enable(true);
    assert(!tapTest.snapshot(captured));
    tapTest.push(stereo,1);
    assert(tapTest.snapshot(captured));
    for(int i=0;i<2*SpectrumBuffer::N-2;i++)assert(!captured[i]);
    assert(captured[2*SpectrumBuffer::N-2]==1 && captured[2*SpectrumBuffer::N-1]==-1);

    match.prepare(44100);
    limiter.prepare(44100,-.5,true);
    limiting=true;
    levels.prepare(44100);enableLevels(1);
    enableSpectrum(1);
    Filter filters[filterCapacity];
    for(int i=0;i<filterCapacity;i++)filters[i]=design(0,50+i*230,1.5,2,44100,0);
    configureEQ(filters,20,-6,-6,0);
    beginBlind(filters,20,-6,{},filters,32,-6,makeCrossfeed(.3,700,.5,44100));
#ifdef CONTOUR_CALLBACK_TRACE
    callbackTrace.phase.store(2);
#endif
    std::atomic<bool> done{false};
    unsigned transitions=0;
    std::thread audio([&]{
        float src[512],dst[512];
        for(int i=0;i<512;i++)src[i]=float(.8*sin(i*.13));
        AudioBufferList input{1,{{2,sizeof src,src}}},output{1,{{2,sizeof dst,dst}}};
        using Clock=std::chrono::steady_clock;
        double total=0,worst=0;
        unsigned misses=0;
        for(int i=0;i<24000;i++){
            const unsigned size=64u<<(i%3);
            input.mBuffers[0].mDataByteSize=output.mBuffers[0].mDataByteSize=size*8;
#if !__has_feature(thread_sanitizer)
            HeapProbe::enter();
#endif
            auto start=Clock::now();
            playbackProc(0,nullptr,&input,nullptr,&output,nullptr,nullptr);
#if !__has_feature(thread_sanitizer)
            HeapProbe::leave();
#endif
            double seconds=std::chrono::duration<double>(Clock::now()-start).count();
#ifdef CONTOUR_CALLBACK_TRACE
            CallbackTrace::Row record{};
            assert(callbackTrace.pop(record) && record.frames==size && record.end>=record.start);
#endif
            total+=seconds;
            worst=std::max(worst,seconds);
            if(seconds>size/44100.)++misses;
            if(fade)transitions++;
            for(unsigned j=0;j<size*2;j++)assert(std::isfinite(dst[j]) && fabs(dst[j])<=.944062);
        }
        printf("Callback wall time mean %.2f us, max %.2f us, %u misses\n",total*1e6/24000,worst*1e6,misses);
        done=true;
    });
    unsigned edits=0,reads=0;
    float bins[320];
    while(!done){
        ++edits;
        if(edits%8==0 && settledBlind())selectBlind((edits/8)%2);
        auto mix=makeCrossfeed(edits%3 ? .3:0,300+edits%1201,.01*(edits%51),44100);
        configureStereoEQ(filters,edits%2 ? filterCapacity:20,edits%2 ? -6:5,-3,edits%4<2,mix);
        if(edits%16==0)setFrequencyInspect(edits%32 ? 4500:0,3,44100);
        setMatchedBypass(edits%16<4);
        enableSpectrum(edits%32!=0);
        if(edits%128==0)enableLevels(edits%1024!=0);
        if(edits%257==0)resetLevels();
        LevelReading sample{};
        if(readLevels(&sample))assert(sample.post.left.peak<=1 && sample.post.right.peak<=1);
        if(readSpectrum(bins,320,44100,20000)){
            for(float x:bins)assert(std::isfinite(x));
            ++reads;
        }
        assert(std::isfinite(matchReading().gainDB));
        meter();takeMinimumGain();
    }
    audio.join();
    printf("%u blocks, %u edits, %u fading blocks, %u spectra\n",renderedBlocks(),edits,transitions,reads);
    assert(transitions && edits && reads && !clippedFrames());
#if !__has_feature(thread_sanitizer)
    printf("Render heap events: %u\n",HeapProbe::events.load());
    if(HeapProbe::events.load())return 3;
#endif
}
