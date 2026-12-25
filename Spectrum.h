#pragma once
#include <Accelerate/Accelerate.h>
#include "AudioExchange.h"
#include <cstring>

// A bounded tap on the final stereo output. The audio thread never waits for
// the display. FFT setup, windowing and binning happen on the reader thread.
struct SpectrumBuffer {
    static constexpr int N=8192;
    // The second half gives the reader one full window of slack. Each
    // stereo pair is atomic even if the reader is suspended for longer.
    static constexpr unsigned mask=2*N-1;
    struct Window { unsigned generation,end,count; };
    std::atomic<uint64_t> ring[2*N]{};
    std::atomic<unsigned> generation{0}; // odd while enabled
    Latest<Window> windows;
    Window writing{}; // audio thread only
    void enable(bool on){
        const unsigned g=generation.load();
        if(bool(g&1)!=on)generation.store(g+1);
    }
    void push(const float *src,int frames){
        const unsigned g=generation.load(std::memory_order_acquire);
        if(!(g&1) || frames<=0)return;
        if(frames>N){src+=(frames-N)*2;frames=N;}
        if(g!=writing.generation)writing={g,writing.end,0};
        for(int i=0;i<frames;i++){
            uint64_t pair;
            std::memcpy(&pair,src+2*i,sizeof pair);
            ring[writing.end++ & mask].store(pair,std::memory_order_release);
        }
        writing.count=std::min(unsigned(N),writing.count+unsigned(frames));
        windows.publish(writing);
    }
    bool snapshot(float *samples){
        const unsigned g=generation.load();
        if(!(g&1) || !windows.take())return false;
        const auto w=windows.value();
        if(w.generation!=g)return false;
        std::fill_n(samples,2*(N-w.count),0.f);
        for(unsigned i=0;i<w.count;i++){
            uint64_t pair=ring[(w.end-w.count+i)&mask].load(std::memory_order_acquire);
            std::memcpy(samples+2*(N-w.count+i),&pair,sizeof pair);
        }
        // Overwriting an old window requires at least one intervening
        // publication (a push is capped at N). Drop contested snapshots.
        return !windows.ready() && generation.load()==g;
    }
};
static SpectrumBuffer spectrum;
void enableSpectrum(int on){spectrum.enable(on!=0);}
struct SpectrumFFT {
    static constexpr int N=SpectrumBuffer::N;
    FFTSetup plan=vDSP_create_fftsetup(13,kFFTRadix2);
    float samples[2*N],window[N],re[N],im[N],power[N];
    SpectrumFFT(){vDSP_hann_window(window,N,vDSP_HANN_DENORM);}
    ~SpectrumFFT(){if(plan)vDSP_destroy_fftsetup(plan);}
    bool read(float *out,int count,double rate,double top){
        if(!plan || count<2 || rate<=0 || top<=10)return false;
        if(!spectrum.snapshot(samples))return false;
        // Pack left and right as the real and imaginary inputs. Summing
        // mirrored bin powers preserves stereo energy even in anti-phase.
        vDSP_vmul(samples,2,window,1,re,1,N);
        vDSP_vmul(samples+1,2,window,1,im,1,N);
        DSPSplitComplex z{re,im};
        vDSP_fft_zip(plan,&z,1,13,FFT_FORWARD);
        vDSP_zvmags(&z,1,power,1,N);
        const double step=log(top/10)/(count-1);
        for(int j=0;j<count;j++){
            double bin=10*exp(j*step)*N/rate;
            int first=std::max(1,int(std::round(bin*exp(-step*.5))));
            int last=std::min(N/2-1,int(std::round(bin*exp(step*.5))));
            double peak=0;
            for(int k=first;k<=last;k++)peak=std::max(peak,double(power[k]+power[N-k]));
            out[j]=float(10*log10(std::max(1e-10,peak*4/(N*N))));
        }
        return true;
    }
};
// Only the display reader touches fft. Never consume the ring again for phase.
int readSpectrumFrame(float *out,int count,double rate,double top,
                      AnalyzerReading *reading,float *xy,int points){
    static SpectrumFFT fft;
    if(!fft.read(out,count,rate,top))return 0;
    if(!reading)return 1;
    constexpr int n=SpectrumFFT::N;
    // The editor can draw its padded startup trace. Wait for a complete
    // window before displaying a calibrated amplitude or phase reading.
    if(spectrum.windows.value().count<n){
        *reading={0,NAN,NAN};
        return 1;
    }
    double ll=0,rr=0,lr=0,peak=0;
    int bin=0;
    for(int i=0;i<n;i++){
        double l=fft.samples[2*i],r=fft.samples[2*i+1];
        ll+=l*l;rr+=r*r;lr+=l*r;
    }
    // Normalized zero-lag correlation. Below -90 dBFS RMS on either
    // channel, a phase indication would give noise undue significance.
    reading->correlation=std::min(ll,rr)>n*1e-9 ?
        std::clamp(lr/std::sqrt(ll*rr),-1.,1.) : NAN;
    for(int k=1;k<n/2;k++){
        double power=fft.power[k]+fft.power[n-k];
        if(power>peak){peak=power;bin=k;}
    }
    reading->hz=bin*rate/n;
    reading->db=10*log10(std::max(1e-10,peak*4/(n*n)));
    if(xy && points>0 && points<=n)
        std::copy_n(fft.samples+2*(n-points),2*points,xy);
    return 1;
}
int readSpectrum(float *out,int count,double rate,double top){
    return readSpectrumFrame(out,count,rate,top,nullptr,nullptr,0);
}
