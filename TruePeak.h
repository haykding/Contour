#pragma once
#include <algorithm>
#include <cmath>
#include <simd/simd.h>

// Three cascaded 2x interpolators. The even branch is the original audio,
// the odd branch evaluates a symmetric Blackman-windowed sinc at +0.5.
// Only the detector runs at 8x. The output stays at the device sample rate.
class TruePeakDetector {
    using Pair=simd_double2;
    template<int N> struct Stage {
        static_assert((N&(N-1))==0);
        Pair ring[2*N]{};
        double weight[N/2]{};
        unsigned index=0;
        void clear(){index=0;std::fill_n(ring,2*N,Pair{0,0});}
        void prepare(){
            clear();
            double total=0;
            for(int i=0;i<N/2;i++){
                const double x=N/2-.5-i, a=2*M_PI*x/N;
                weight[i]=sin(M_PI*x)/(M_PI*x)*(.42+.5*cos(a)+.08*cos(2*a));
                total+=2*weight[i];
            }
            for(auto &w:weight)w/=total;
        }
        void push(Pair sample,Pair *out){
            ring[index]=ring[index+N]=sample;
            index=(index+1)&(N-1);
            const Pair *p=ring+index;
            Pair mid={0,0};
            for(int i=0;i<N/2;i++)mid+=(p[i]+p[N-1-i])*weight[i];
            out[0]=p[N/2-1];
            out[1]=mid;
        }
    };
    Stage<128> first;
    Stage<16> second;
    Stage<8> third;
    Pair channels{};
public:
    static constexpr int delay=128/2+16/4+8/8;
    void prepare(){first.prepare();second.prepare();third.prepare();}
    void clear(){first.clear();second.clear();third.clear();channels={};}
    Pair lastPeaks() const {return channels;}
    double push(double &left,double &right){
        Pair a[2],b[2],c[2],peak={0,0};
        first.push(Pair{left,right},a);
        for(int i=0;i<2;i++){
            second.push(a[i],b);
            for(int j=0;j<2;j++){
                third.push(b[j],c);
                if(i==0 && j==0){left=c[0].x;right=c[0].y;}
                peak=simd_max(peak,simd_max(simd_abs(c[0]),simd_abs(c[1])));
            }
        }
        channels=peak;
        return std::max(peak.x,peak.y);
    }
};
