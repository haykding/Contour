// Offline, deterministic callback test. No device or engine start.
#include "../../Audio.mm"
#include <cassert>
#include <cstdio>

int main() {
    constexpr int n=1024;
    float x[2*n]{},y[2*n]{};
    AudioBufferList in{1,{{2,sizeof x,x}}},out{1,{{2,sizeof y,y}}};
    auto block=[&] {render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);};
    for (int rate:{44100,48000}) {
        limiting=true;
        limiter.prepare(rate,-1);
        match.prepare(rate);
        const int delay=int(std::lround(.002*rate));
        std::fill_n(x,2*n,0);
        configureStereoEQ(nullptr,0,-6,-6,1,{});
        for (bool original:{false,true}) {
            setMatchedBypass(original);
            for(int j=0;j<20;j++) block();
            x[0]=.25;block();x[0]=0;
            for(int i=0;i<n;i++) {
                assert(std::abs(y[2*i]-(i==delay ? .25*pow(10.,-.3):0))<1e-6);
                assert(y[2*i+1]==0);
            }
        }
        // Deliberate 6 dB mismatch exposes every sample of both ramps.
        configureStereoEQ(nullptr,0,0,-6,1,{});
        std::fill_n(x,2*n,.25f);
        for(int j=0;j<20;j++) block();
        takeMinimumGain();
        double error=0;
        for(bool original:{false,true,false}) {
            setMatchedBypass(original);block();
            for(int i=0;i<n;i++) {
                double t=std::clamp((i-delay+1)/512.,0.,1.);
                double expected=.25*(1+(pow(10.,-.3)-1)*(original?t:1-t));
                error=std::max(error,fabs(y[2*i]-expected));
                assert(y[2*i]==y[2*i+1]);
            }
        }
        assert(error<1e-6 && takeMinimumGain()==1);
        std::fill_n(x,2*n,4.f);
        for(bool original:{true,false}) {
            setMatchedBypass(original);block();
            assert(takeMinimumGain()<.5);
            for(auto value:y) assert(std::abs(value)<=pow(10.,-.05)+1e-6);
        }
        printf("PASS %d Hz wet/dry impulse %d frames, ramp error %.3g, limiter both ways\n",rate,delay,error);
    }
}
