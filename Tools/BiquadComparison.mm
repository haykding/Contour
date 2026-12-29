// Run via python3 Tools/compare-biquads.py. Fixed stereo cascade only.
// The generated callback is never used for dynamic edits or crossfades.
#include "../Audio.mm"
#include "HeapProbe.h"
#include <cassert>
#include <ctime>
#include <random>

constexpr int sections=20, maximum=512;
struct AppleBank {
    vDSP_biquad_SetupD setup=nullptr;
    double delay[2][2*sections+2]{};
    alignas(64) double input[2][maximum],out[2][maximum];
    void prepare(const Bank &bank){
        if(setup)vDSP_biquad_DestroySetupD(setup);
        double coeff[sections][5];
        for(int i=0;i<sections;i++){
            auto f=bank.f[i];
            assert(!f.channel);
            double row[]={f.b0,f.b1,f.b2,f.a1,f.a2};
            std::copy_n(row,5,coeff[i]);
        }
        setup=vDSP_biquad_CreateSetupD(&coeff[0][0],sections);
        assert(setup);
        memset(delay,0,sizeof delay);
    }
    void process(const float *src,int frames,double gain){
        assert(frames<=maximum);
        for(int i=0;i<frames;i++){
            for(int c=0;c<2;c++){
                double x=src[2*i+c];
                input[c][i]=std::isfinite(x) ? x*gain : 0;
            }
        }
        for(int c=0;c<2;c++)
            vDSP_biquadD(setup,delay[c],input[c],1,out[c],1,frames);
    }
    ~AppleBank(){if(setup)vDSP_biquad_DestroySetupD(setup);}
};
static AppleBank apple;
#include "AppleRender.inc"

static Bank fit(int rate,bool precise=false){
    FILE *file=fopen("Assets/HD660S2.csv","r");
    assert(file);
    char header[64];
    fgets(header,sizeof header,file);
    int n=0;
    double hz[700],raw[700];
    while(n<700 && fscanf(file,"%lf,%lf",hz+n,raw+n)==2)n++;
    fclose(file);
    assert(n==695);
    if(precise)for(int i=0;i<n;i++)raw[i]=std::max(raw[i],-6.);
    EQBand bands[sections];
    int count=fitFlat(hz,raw,n,rate,bands,sections,20,20000);
    assert(count==sections);
    if(precise)limitFit(bands,count,rate,6,-1);
    Bank b{};
    b.n=count;b.gain=pow(10.,(precise ? -7. : -16.)/20);
    for(int i=0;i<count;i++){
        assert(bands[i].gain!=0);
        b.f[i]=design(bands[i].kind,bands[i].hz,bands[i].gain,bands[i].q,rate,0);
    }
    return b;
}

struct Error {
    double peak=0,squares=0,power=0;
    int different=0,count=0;
    void add(double a,double b){
        assert(std::isfinite(a) && std::isfinite(b));
        const double delta=std::abs(a-b);
        peak=std::max(peak,delta);
        squares+=delta*delta;power+=a*a;
        different+=a!=b;count++;
    }
    void report(int rate,const char* name){
        printf("%d %s N=%d different=%d max=%.5g rms=%.5g relative=%.2f dB\n",
               rate,name,count,different,peak,sqrt(squares/count),10*log10(squares/power));
    }
};
static void reset(const Bank& bank,int rate,bool vdsp){
    assert(!fade && !tunings.ready());
    current={};
    current.n=current.split=bank.n;
    current.gain=bank.gain;
    std::copy_n(bank.f,bank.n,current.f);
    if(vdsp)apple.prepare(bank);
    match.prepare(rate);match.reset(pow(10.,-.6),true);
    limiter.prepare(rate,-.5);clips=0;minimumGain=1;
}
static void accuracy(int rate,const Bank& bank){
    // Stereo impulse, log sweeps, independent noise, overload and silence.
    int length=rate*6;
    std::vector<float> src(length*2),reference(length*2),candidate(length*2);
    std::mt19937 rng(929);
    double phase=0;
    for(int i=0;i<length;i++){
        const double t=i/double(rate);
        if(i==0)src[0]=1;
        if(i==137)src[2*i+1]=-.8;
        if(t>=1 && t<3){
            phase+=2*M_PI*20*pow(1000.,(t-1)/2)/rate;
            src[2*i]=.7*sin(phase);src[2*i+1]=.6*cos(phase);
        }else if(t>=3 && t<4){
            for(int c=0;c<2;c++)src[2*i+c]=rng()/2147483648.-1;
        }else if(t>=4 && t<5){
            src[i*2]=i%256<128 ? .99f:-.99f;
            src[i*2+1]=.6*sin(2*M_PI*i*970/rate);
        }
    }
    Bank original=bank;
    apple.prepare(bank);
    // Preserve exact binary64 values for an independent decimal reference.
    char path[128];
    snprintf(path,sizeof path,".build/biquads/%d.hex",rate);
    FILE *trace=fopen(path,"w");
    assert(trace);
    for(int i=0;i<bank.n;i++){
        const auto &f=bank.f[i];
        fprintf(trace,"%a %a %a %a %a\n",f.b0,f.b1,f.b2,f.a1,f.a2);
    }
    Error internal,output;
    const int sizes[]={64,127,256,511,512};
    for(int offset=0,k=0;offset<length;k++){
        int frames=std::min(length-offset,sizes[k%5]);
        const float *x=src.data()+offset*2;
        apple.process(x,frames,bank.gain);
        for(int i=0;i<frames*2;i++){
            const double a=original.run(x[i],i%2),b=apple.out[i%2][i/2];
            internal.add(a,b);
            if(i%2==0 && offset+i/2<8192)fprintf(trace,"%a %a %a\n",x[i]*bank.gain,a,b);
        }
        offset+=frames;
    }
    fclose(trace);
    for(bool vdsp:{false,true}){
        limiting=true;
        reset(bank,rate,vdsp);
        auto &buffer=vdsp?candidate:reference;
        for(int offset=0,k=0;offset<length;k++){
            unsigned frames=std::min(length-offset,sizes[k%5]);
            AudioBufferList in{1,{{2,frames*8,src.data()+offset*2}}},out{1,{{2,frames*8,buffer.data()+offset*2}}};
            (vdsp?appleRender:render)(0,nullptr,&in,nullptr,&out,nullptr,nullptr);
            offset+=frames;
        }
        assert(clippedFrames()==0);
    }
    for(int i=0;i<length*2;i++)output.add(reference[i],candidate[i]);
    internal.report(rate,"double");output.report(rate,"float");
    assert(internal.peak<1e-7 && output.peak<2e-7);
}
static void bench(int rate,int frames,const Bank &bank,bool limit,bool fft,bool stress){
    float src[maximum*2],dst[maximum*2],bins[320];
    for(int i=0;i<frames;i++){
        src[2*i]=stress ? (i%256<128?.99f:-.99f) : .3*sin(2*M_PI*i/64);
        src[2*i+1]=.25*cos(2*M_PI*i/32);
    }
    AudioBufferList in{1,{{2,unsigned(frames*8),src}}},out{1,{{2,unsigned(frames*8),dst}}};
    const int stride=std::max(1,int(std::lround(rate/(24.*frames))));
    const int loops=1024000/frames;
    double times[2][7];
    limiting=limit;
    for(int trial=0;trial<7;trial++)for(int order=0;order<2;order++){
        int v=order^(trial&1);
        enableSpectrum(0);enableSpectrum(fft);
        reset(bank,rate,v);
        if(stress)current.gain=pow(10.,12./20);
        auto callback=v?appleRender:render;
        auto run=[&](int j){
            callback(0,nullptr,&in,nullptr,&out,nullptr,nullptr);
            if(fft && j%stride==0)readSpectrum(bins,320,rate,20000);
        };
        for(int j=0;j<100;j++)run(j);
        auto start=clock();
        for(int j=0;j<loops;j++)run(j);
        times[v][trial]=(clock()-start)*1e6/CLOCKS_PER_SEC/loops;
        assert(std::isfinite(dst[0]) && !clippedFrames());
        if(stress)assert(takeMinimumGain()<.99);
    }
    for(auto &row:times)std::sort(row,row+7);
    double a=times[0][3],b=times[1][3],scale=rate/(frames*10000.);
    printf("%d %d %d %d %d %.3f %.3f %.4f %.4f %+.1f%%\n",rate,frames,limit,fft,stress,a,b,a*scale,b*scale,100*(b/a-1));
    enableSpectrum(0);
}
int main(int argc,char **argv){
    setbuf(stdout,nullptr);
    if(!HeapProbe::install())return 1;
    printf("Hz frames limiter FFT overload us-Contour us-Apple core-Contour core-Apple change\n");
    if(argc==2 && !strcmp(argv[1],"--precise")){
        auto bank=fit(44100,true);
        accuracy(44100,bank);
        bench(44100,512,bank,true,true,false);
        return 0;
    }
    for(int rate:{44100,48000,96000,192000}){
        auto bank=fit(rate);
        reset(bank,rate,true);
        float src[1024]{},dst[1024]{};
        AudioBufferList in{1,{{2,sizeof src,src}}},out{1,{{2,sizeof dst,dst}}};
        limiting=true;
        for(int i=0;i<1024;i++)src[i]=.4*sin(.03*i);
        HeapProbe::enter();
        for(int i=0;i<1000;i++)appleRender(0,nullptr,&in,nullptr,&out,nullptr,nullptr);
        HeapProbe::leave();
        printf("%d vDSP heap events %u\n",rate,HeapProbe::events.exchange(0));
        accuracy(rate,bank);
        bench(rate,256,bank,false,false,false);
        bench(rate,256,bank,true,false,false);
        bench(rate,256,bank,true,true,false);
        bench(rate,256,bank,true,true,true);
        if(rate==44100){
            for(int n:{64,128,512})bench(rate,n,bank,true,true,false);
            auto precise=fit(rate,true);
            printf("HD660S2 Precise 6 dB limit, -7 dB trim, DX3 buffer size\n");
            bench(rate,512,precise,true,true,false);
        }
    }
}
