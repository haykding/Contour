// Offline. Exercise the actual instrumented IOProc with in-memory stereo buffers.
#define CONTOUR_CALLBACK_TRACE
#include "../Audio.mm"
#include <cassert>
int main(int argc,char **argv){
    assert(argc==2);
    constexpr unsigned count=64;
    float input[count*2], output[count*2]{};
    for(unsigned i=0;i<count;++i){
        input[2*i]=.125f;
        input[2*i+1]=-.25f;
    }
    AudioBufferList in{1,{{2,sizeof input,input}}},out{1,{{2,sizeof output,output}}};
    AudioTimeStamp time{};
    time.mFlags=kAudioTimeStampHostTimeValid|kAudioTimeStampSampleTimeValid;
    match.prepare(44100);
    levels.prepare(44100);
    configureStereoEQ(nullptr,0,0,0,0,{});
    traceWriter.open(argv[1],44100);
    assert(callbackTrace.phase.load()==2);
    for(int i=0;i<5000;++i){
        time.mSampleTime=i*count;
        time.mHostTime=mach_absolute_time()+100000000;
        assert(tracedRender(0,nullptr,&in,nullptr,&out,&time,nullptr)==0);
        if(i%512==0)drainCallbackTrace();
        if(i>100)assert(output[0]==input[0] && output[1]==input[1]);
    }
    traceWriter.finish(clippedFrames(),renderedBlocks());
    assert(!callbackTrace.phase.load() && !callbackTrace.dropped.load());
    assert(renderedBlocks()==5000);
}
