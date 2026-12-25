// Offline only. Drive the real callback with in-memory stereo blocks.
#include "../Audio.mm"
#include <cassert>
#include <chrono>
#include <mach/mach.h>
using Clock=std::chrono::steady_clock;
static uint64_t resident(){
    mach_task_basic_info_data_t info{};
    mach_msg_type_number_t count=MACH_TASK_BASIC_INFO_COUNT;
    assert(task_info(mach_task_self(),MACH_TASK_BASIC_INFO,(task_info_t)&info,&count)==KERN_SUCCESS);
    return info.resident_size;
}
int main(){
    constexpr int n=8192;
    float samples[2*n],bins[320],xy[512];
    AnalyzerReading a{};
    for(double rate:{44100.,48000.}){
        enableSpectrum(1);
        std::fill_n(samples,2*n,0.f);
        spectrum.push(samples,n/2);
        assert(readSpectrumFrame(bins,320,rate,rate*.499,&a,xy,256));
        assert(isnan(a.db) && isnan(a.correlation));
        for(int k:{8,32,171,512,2048,3400}){
            for(int mode=0;mode<5;mode++){
                for(int i=0;i<n;i++){
                    double t=2*M_PI*k*i/n;
                    float l=mode==4 ? 0:.5*sin(t);
                    samples[2*i]=l;
                    samples[2*i+1]=mode==0 ? l:mode==1 ? -l:mode==2 ? .5*cos(t):0;
                }
                spectrum.push(samples,n);
                assert(readSpectrumFrame(bins,320,rate,rate*.499,&a,xy,256));
                assert(!readSpectrum(bins,320,rate,rate*.499));
                assert(!memcmp(xy,samples+2*n-512,sizeof xy));
                if(mode<3){
                    assert(fabs(a.db+6.0206)<.1 && a.hz==k*rate/n);
                    assert(fabs(a.correlation-(mode==0 ? 1:mode==1 ? -1:0))<1e-6);
                    if(k==171)printf("%.0f Hz rate, %.3f Hz peak %.4f dBFS r=%+.5f\n",rate,a.hz,a.db,a.correlation);
                }else assert(isnan(a.correlation));
                if(mode==4)assert(a.db==-100);
            }
        }
        enableSpectrum(0);
        match.prepare(rate);
        configureEQ(nullptr,0,0,0,0);
        constexpr int frames=256;
        float src[2*frames],dst[2*frames],ref[2*frames];
        for(int i=0;i<2*frames;i++)src[i]=.3*sin(i*.1);
        AudioBufferList input{1,{{2,sizeof src,src}}},output{1,{{2,sizeof dst,dst}}};
        auto run=[&]{render(0,nullptr,&input,nullptr,&output,nullptr,nullptr);};
        for(int i=0;i<20;i++)run();
        memcpy(ref,dst,sizeof dst);
        for(int mode=0;mode<3;mode++){
            enableSpectrum(mode==1);
            auto start=clock();
            double worst=0;
            int misses=0;
            uint64_t warm=0;
            for(int i=0;i<12000;i++){
                auto begin=Clock::now();
                run();
                double elapsed=std::chrono::duration<double>(Clock::now()-begin).count();
                worst=std::max(worst,elapsed);
                misses+=elapsed>frames/rate;
                assert(!memcmp(ref,dst,sizeof ref));
                if(mode==1 && i%18==0)assert(readSpectrumFrame(bins,320,rate,rate*.499,&a,xy,256));
                if(i==3000)warm=resident();
            }
            printf("%.0f %s CPU %.2f ms worst %.1f us misses %d RSS delta %lld bytes\n",rate,
                mode==0?"off":mode==1?"visible":"hidden",1000.*(clock()-start)/CLOCKS_PER_SEC,
                worst*1e6,misses,(long long)resident()-(long long)warm);
        }
    }
}
