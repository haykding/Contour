#pragma once
namespace StudioProbe {
enum class Wave { sine, pink, white };
struct Source {
    Wave wave{};
    double rate=0, hz=0, from=0, to=0, velocity=0, phase=0, amplitude=0, width=0;
    double poles[2][2]{},pink[16]{},sum=0;
    unsigned seed=12345, counter=0, release=0, ramp=0, age=0, loops=0;
    bool running=false,loop=false,stopping=false;
    bool speed(double octaves) {
        if(!(octaves>=.25 && octaves<=4) || !running)return false;
        velocity=std::exp2((to>=from?1:-1)*octaves/rate);
        return true;
    }
    bool start(double sr,Wave kind,double db,double a,double b,double octaveWidth,double octaves,bool repeat) {
        if(running || !(sr>=32000 && sr<=192000 && db>=-60 && db<=-36 &&
            a>=20 && a<=20000 && a<sr*.5 && b>=20 && b<=20000 && b<sr*.5 &&
            (octaveWidth==1./6 || octaveWidth==1./3 || octaveWidth==1.) &&
            octaves>=.25 && octaves<=4))return false;
        *this={};running=true;wave=kind;rate=sr;from=hz=a;to=b;loop=repeat&&a!=b;
        ramp=unsigned(.01*rate);amplitude=pow(10.,db/20);
        width=(exp2(octaveWidth/2)-exp2(-octaveWidth/2))/.644;
        return speed(octaves);
    }
    void stop(){loop=false;if(running&&!stopping){release=ramp;stopping=true;}}
    double randomSample(){
        seed^=seed<<13;seed^=seed>>17;seed^=seed<<5;
        return double(seed)/2147483648.-1;
    }
    double noise(){
        double x=randomSample();
        if(wave==Wave::pink){
            unsigned j=__builtin_ctz(++counter|0x8000u);
            sum-=pink[j];pink[j]=randomSample();sum+=pink[j];
            x=(x+sum)/5;
        }
        double w=2*M_PI*hz/rate,alpha=sin(w)*width*.5,inv=1/(1+alpha);
        Filter bp{alpha*inv,0,-alpha*inv,-2*cos(w)*inv,(1-alpha)*inv,0};
        for(auto &state:poles)x=biquad(bp,state,x);
        return tanh(2*x);
    }
    double frame(){
        if(!running)return 0;
        double y=wave==Wave::sine?sin(phase):noise();
        phase+=2*M_PI*hz/rate;
        if(phase>=2*M_PI)phase-=2*M_PI;
        double env=double(age)/ramp;
        if(age<ramp)++age;
        if(stopping){
            env*=double(--release)/ramp;
            if(!release)running=false;
        }else if(from!=to){
            double next=hz*velocity;
            if((to>from && next>=to)||(to<from && next<=to)){
                hz=to;
                if(loop){release=ramp;stopping=true;}else stop();
            }else hz=next;
        }
        if(!running&&loop){++loops;age=0;hz=from;running=true;stopping=false;}
        return y*env*amplitude;
    }
};
}
