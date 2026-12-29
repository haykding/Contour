#pragma once
namespace StudioProbe {
enum class Mode { selected, all, bypass };
enum class Ear { both, left, right };
struct Section { Filter filter; bool enabled; };
struct Paths {
    Bank selected{},all{};
    int count[2]{};
    bool build(const Section *sections,int n,int index) {
        if(!sections || n<1 || n>32 || index<0 || index>=n)return false;
        *this={};
        selected.gain=all.gain=1;
        for(int i=0;i<n;i++) {
            if(!sections[i].enabled)continue;
            auto f=sections[i].filter;
            if(f.channel<0 || f.channel>2)return false;
            if(i==index)selected.f[selected.n++]=f;
            all.f[all.n++]=f;
            if(f.channel!=2)++count[0];
            if(f.channel!=1)++count[1];
        }
        return true;
    }
    double frame(double x,int ch,const double *weights) {
        return selected.run(x,ch)*weights[0]+all.run(x,ch)*weights[1]+x*weights[2];
    }
};
struct Monitor {
    Paths paths{},pending{};
    int fade,remaining=0,editing=0;
    double current[5]={0,0,1,1,1},target[5]={0,0,1,1,1};
    explicit Monitor(double rate):fade(std::max(1,int(rate*.01))){}
    // The controller must retain the latest pending edit if a fade is in flight.
    bool edit(const Paths &p) {
        if(editing)return false;
        pending=p;editing=fade;return true;
    }
    void select(Mode mode,Ear ear) {
        for(int i=0;i<3;i++)target[i]=int(mode)==i;
        target[3]=ear!=Ear::right;
        target[4]=ear!=Ear::left;
        remaining=fade;
    }
    simd_double2 frame(double x) {
        if(!std::isfinite(x))x=0;
        if(remaining) {
            for(int i=0;i<5;i++)current[i]+=(target[i]-current[i])/remaining;
            --remaining;
        }
        simd_double2 y{};
        for(int ch=0;ch<2;ch++) {
            double wet=paths.frame(x,ch,current);
            if(editing)wet+=(pending.frame(x,ch,current)-wet)*(fade-editing+1)/fade;
            double sample=wet*current[3+ch];
            // Digital sample guard. No claim about analog SPL or true peak.
            y[ch]=std::isfinite(sample)?std::clamp(sample,-0.05,0.05):0;
        }
        if(editing && !--editing)paths=pending;
        return y;
    }
};
}
