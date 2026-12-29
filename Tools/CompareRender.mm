// Build twice from the same fixture. Render only to memory, then emit raw
// Float32 stereo frames so the runner can compare the two outputs exactly.
#include "Audio.mm"
#include <cassert>
int main() {
    for (int hz : {44100,48000,96000}) for (int n : {20,32}) {
        match.prepare(hz);
        limiter.prepare(hz,-1,true);
        limiting=true;
        levels.prepare(hz);
        enableLevels(1);
        Filter a[32],b[32];
        for(int i=0;i<n;i++){
            a[i]=design(i%4,55+411*i,1.5,1.4,hz,i%3);
            b[i]=design(0,85+520*i,-1.5,2,hz,0);
        }
        auto mix=makeCrossfeed(.2,700,.25,hz);
        configureStagedEQ(a,n,n-5,-4,-6,0,mix);
        float src[512],dst[512];
        AudioBufferList input{1,{{2,sizeof src,src}}},output{1,{{2,sizeof dst,dst}}};
        for(int block=0;block<480;block++){
            if(block==60) setMatchedBypass(1);
            if(block==90) setMatchedBypass(0);
            if(block==120) configureStagedEQ(b,n,n-3,-2,-4,1,{});
            if(block==150) enableLevels(0);
            if(block==175) enableLevels(1);
            if(block==200) beginBlind(a,n,-4,mix,b,n,-2,{});
            if(block>=240 && block<400 && block%20==0) selectBlind((block/20)%2);
            if(block==400) endBlind();
            unsigned frames=64u<<(block%3);
            for(unsigned i=0;i<2*frames;i++)
                src[i]=(block%17 ? 0.35:1.6)*sin((block*512+i)*.137);
            input.mBuffers[0].mDataByteSize=output.mBuffers[0].mDataByteSize=frames*8;
            assert(render(0,nullptr,&input,nullptr,&output,nullptr,nullptr)==0);
            for(unsigned i=0;i<2*frames;i++)assert(std::isfinite(dst[i]));
            if(fwrite(dst,sizeof(float)*2,frames,stdout)!=frames)return 1;
        }
        assert(!blind.active);
    }
}
