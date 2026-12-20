#pragma once
#include <Accelerate/Accelerate.h>

// A bounded tap on the final stereo output. The audio thread never waits for
// the display. FFT setup, windowing and binning happen on the reader thread.
struct SpectrumBuffer {
    static constexpr int N=8192;
    std::atomic<bool> enabled{false};
    std::mutex mutex;
    float ring[N*2]{};
    int cursor=0;
    bool fresh=false;
    void enable(bool on){
        std::lock_guard lock(mutex);
        if(enabled.exchange(on)==on)return;
        cursor=0; fresh=false;
        std::fill_n(ring,N*2,0.f);
    }
    void push(const float *src,int frames){
        if(!enabled.load(std::memory_order_relaxed) || !mutex.try_lock())return;
        if(enabled){
            if(frames>N){src+=(frames-N)*2;frames=N;}
            int first=std::min(N-cursor,frames);
            std::copy_n(src,2*first,ring+2*cursor);
            std::copy_n(src+2*first,2*(frames-first),ring);
            cursor=(cursor+frames)%N;
            fresh=true;
        }
        mutex.unlock();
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
        {
            std::lock_guard lock(spectrum.mutex);
            if(!spectrum.fresh)return false;
            spectrum.fresh=false;
            int offset=2*spectrum.cursor;
            std::copy_n(spectrum.ring+offset,2*N-offset,samples);
            std::copy_n(spectrum.ring,offset,samples+2*N-offset);
        }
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
int readSpectrum(float *out,int count,double rate,double top){
    static SpectrumFFT fft;
    return fft.read(out,count,rate,top);
}
