// Built by check-listening.sh with the same flags against each checkout.
// Trace and matrix modes query scheduler counters. No I/O in measured loops.
#include "Audio.mm"
#include <chrono>
#include <cassert>
#include <vector>
#include <thread>
#include "ListeningTrace.h"
int main(int argc,char **argv){
    const bool original=argc==2 && !strcmp(argv[1],"--matrix-original");
    const bool continuous=argc==2 && !strcmp(argv[1],"--continuous64");
    const bool matrix=continuous || original || (argc==2 && !strcmp(argv[1],"--matrix"));
    const bool paced=(matrix && !continuous) || (argc==2 && !strcmp(argv[1],"--paced"));
    const bool trace=continuous || paced || (argc==2 && !strcmp(argv[1],"--trace"));
    if(argc!=1 && !trace)return 2;
    using Clock=std::chrono::steady_clock;
    for(int rate:{44100,48000,96000})for(int n:{20,32}){
        if(matrix)printf("case %d %d\n",rate,n);
        if(!matrix && trace && (rate!=96000 || n!=32))continue;
        const int count=continuous ? 10000:matrix ? 1200:paced ? 6000:trace ? 36000:12000;
        std::vector<Trace> rows(trace ? count:0);
        match.prepare(rate);
        limiter.prepare(rate,-.5,true); limiting=true;
        levels.prepare(rate);enableLevels(1);
        Filter f[32];
        for(int i=0;i<n;i++)f[i]=design(0,50+230*i,1.5,2,rate,0);
        float src[512],dst[512];
        for(int i=0;i<512;i++)src[i]=.4*sin(.13*i);
        AudioBufferList in{1,{{2,sizeof src,src}}},out{1,{{2,sizeof dst,dst}}};
        auto mix=makeCrossfeed(.3,700,.4,rate);
        configureStereoEQ(f,n,-6,-3,0,mix);
#ifdef BLIND
        unsigned token=beginBlind(f,n,-6,mix,f,n,-7,mix);
#endif
        std::vector<double> times(count),cpu(count);
        int missed=0;
        // The paced control models a 64-frame timer on a normal thread.
        // Skip expired periods rather than compressing a backlog into a burst.
        const auto period=std::chrono::nanoseconds(llround(64e9/rate));
        auto target=Clock::now();
        int skipped=0;
        for(int i=-120;i<count;i++){
#ifdef BLIND
            const int interval=(paced || continuous) ? 16:8;
            if(i>=-120+interval && i%interval==0){
                assert(settledBlind()==token);
                token=selectBlind((i/interval)%2);
            }
#endif
            unsigned frames=(paced || continuous) ? 64u:64u<<((i+120)%3);
            in.mBuffers[0].mDataByteSize=out.mBuffers[0].mDataByteSize=frames*8;
            Clock::time_point woke;
            if(paced){
                target+=period;
                auto now=Clock::now();
                if(now>=target+period){
                    auto lost=(now-target)/period;
                    target+=period*lost;
                    if(i>=0)skipped+=lost;
                }
                // Long sleeps can be coalesced. Progressively shorten the
                // interval without spinning or moving the render target.
                std::this_thread::sleep_until(target-period/(original ? 4:3));
                if(!original)std::this_thread::sleep_until(target-period/10);
                std::this_thread::sleep_until(target);
                woke=Clock::now();
            }
            bool fading=false;
#ifdef BLIND
            fading=trace && (blind.remaining>0 || blindCommands.ready());
#endif
            auto before=trace ? events():task_events_info_data_t{};
            auto t=clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
            auto start=Clock::now();
#ifdef CONTOUR_EMPTY_CONTROL
            // Same sleep and measurement calls, no filter processing.
            dst[0]=src[0];
#else
            render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);
#endif
            auto end=Clock::now();
            auto spent=clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)-t;
            if(i<0)continue;
            double elapsed=std::chrono::duration<double>(end-start).count();
            if(trace){
                auto after=events();
                const double startLag=paced ? std::chrono::duration<double,std::micro>(start-target).count():0;
                rows[i]={elapsed*1e6,spent*.001,after.csw-before.csw,after.faults-before.faults,
                         after.pageins-before.pageins,frames,fading,startLag,
                         paced ? std::chrono::duration<double,std::micro>(woke-target).count():0};
            }
            times[i]=elapsed*rate/frames;
            cpu[i]=spent*1e-9*rate/frames;
            missed+=times[i]>=1;
            assert(std::isfinite(dst[0]));
        }
#ifdef BLIND
        assert(blind.active && settledBlind()==token);
        endBlind();
        for(unsigned frames=0;frames<512;frames+=in.mBuffers[0].mDataByteSize/8)
            render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);
        assert(!blind.active);
#endif
        if(trace)report(rows,rate);
        if(paced)reportPacing(rows,rate,skipped);
        std::sort(times.begin(),times.end());
        std::sort(cpu.begin(),cpu.end());
        printf("%d %d CPU median %.3f%% p99 %.3f%% wall p99 %.3f%% max %.3f%% misses %d\n",
               rate,n,cpu[count/2]*100,cpu[count*99/100]*100,times[count*99/100]*100,times[count-1]*100,missed);
    }
}
