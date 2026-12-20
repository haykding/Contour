#pragma once
#include "Audio.h"
#include <algorithm>
#include <cmath>

// BS.1770 stereo K weighting. Reconstruct the two 48 kHz sections at the
// device rate by prewarping their break frequencies.
struct LoudnessMatch {
    struct Section {
        double b0,b1,b2,a1,a2;
        double state[4][2]{};
        double run(double x,int lane){
            auto z=state[lane];
            double y=b0*x+z[0];
            z[0]=b1*x-a1*y+z[1];
            z[1]=b2*x-a2*y;
            return y;
        }
    };
    Section shelf{},highpass{};
    struct Power { double dry=0,wet=0; };
    Power history[30]{},partial{};
    int index=0,count=0,frames=0,hop=4800;
    double gain=1,target=1,step=0;
    MatchReading reading{};
    bool fixedIEC=false;
    int remaining=0;
    void rampFixed(){
        if(!remaining)return;
        gain+=step;
        if(!--remaining)gain=target;
    }

    void prepare(double rate){
        hop=std::max(1,int(std::round(rate/10)));
        double k=std::tan(M_PI*1681.974450955533/rate),u=k/0.7071752369554196;
        double d=1+u+k*k, v=std::pow(10.,3.999843853973347/20);
        double mid=std::pow(v,0.4996667741545416);
        shelf={(v+mid*u+k*k)/d,2*(k*k-v)/d,(v-mid*u+k*k)/d,
               2*(k*k-1)/d,(1-u+k*k)/d};
        k=std::tan(M_PI*38.13547087602444/rate);
        u=k/0.5003270373238773;
        d=1+u+k*k;
        highpass={1,-2,1,2*(k*k-1)/d,(1-u+k*k)/d};
        reset(1,true);
    }
    void reset(double seed,bool immediate,bool fixed=false){
        fixedIEC=fixed;
        index=count=frames=0;
        partial={};
        for(auto section:{&shelf,&highpass})
            for(auto &z:section->state) z[0]=z[1]=0;
        target=std::clamp(seed,1e-15,1.);
        if(immediate)gain=target;
        step=(target-gain)/hop;
        remaining=fixed && gain!=target ? hop:0;
        reading={0,0,20*std::log10(gain),fixed ? 4:0};
    }
    double energy(double x,int lane){
        double y=highpass.run(shelf.run(x,lane),lane);
        return y*y;
    }
    // Both paths run even during bypass. Only accumulate power, never PCM.
    void sample(double dry,double wet,int channel){
        partial.dry+=energy(dry,channel);
        partial.wet+=energy(wet,channel+2);
    }
    void finishFrame(){
        gain+=step;
        if(++frames!=hop)return;
        gain=target;
        frames=0;
        history[index]=partial;
        index=(index+1)%30;
        count=std::min(30,count+1);
        Power total{};
        for(int i=0;i<count;i++){
            total.dry+=history[i].dry;
            total.wet+=history[i].wet;
        }
        auto lufs=[](double power){return -0.691+10*std::log10(std::max(power,1e-30));};
        reading.dryLUFS=lufs(total.dry/(count*hop));
        reading.wetLUFS=lufs(total.wet/(count*hop));
        reading.gainDB=20*std::log10(gain);
        // Freeze the control during quiet passages. The measurement itself
        // remains ungated. Start with partial windows after 400 ms.
        if(count>=4 && lufs(partial.dry/hop)>-70 && reading.dryLUFS>-70){
            double delta=std::clamp(reading.wetLUFS-reading.dryLUFS,-300.,0.);
            target=std::pow(10.,delta/20);
            reading.mode=count==30 ? 2:1;
        } else if(count>=4) reading.mode=3;
        partial={};
        step=(target-gain)/hop;
    }
};
