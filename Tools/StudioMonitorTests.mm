#ifndef CONTOUR_QA
#error Compile only for offline QA
#endif
#include "../Audio.mm"

#include <cassert>
using namespace StudioProbe;
static void checkDeviceCallback(int rate){
    Output e;
    Plan p;
    ProbeSettings o{double(rate),-54,1000,1000,1./3,1,0,2,0,0};
    Filter f[]{ {2,0,0,0,0,0},{.25,0,0,0,0,0} };
    assert(prepare(p,o,f,2,0));
    e.reset(p);
    float samples[256]{};
    AudioBufferList list{1,{{2,sizeof(samples),samples}}};
    auto render=[&](bool beat=true){
        if(beat)++e.heartbeat;
        callback(1,nullptr,nullptr,nullptr,&list,nullptr,&e);
        for(float x:samples)assert(std::isfinite(x)&&fabs(x)<=.007982);
    };
    for(int mode:{2,0,1})for(int ear:{0,1,2}){
        p.options.mode=mode;p.options.ear=ear;e.changes.publish(p);
        for(int i=0;i<20;i++)render();
        double amplitude=pow(10.,-54./20)*(mode==2?1:mode==0?2:.5);
        for(int ch=0;ch<2;ch++){
            double high=0;
            for(int i=ch;i<256;i+=2)high=std::max(high,fabs(double(samples[i])));
            if(ear==2-ch)assert(high==0);
            else assert(fabs(high/amplitude-1)<.005);
        }
    }
    for(double target:{200.,10000.,440.}){
        p.options.start=p.options.end=target;
        e.changes.publish(p);
        auto phase=e.source.phase;
        render();
        assert(e.source.phase!=phase && e.source.running);
        for(int i=0;i<50;i++)render();
        assert(fabs(e.frequency.load()-target)<.1 && !e.done);
    }
    o.mode=0;
    f[0].b0=100;
    assert(prepare(p,o,f,2,0));p.revision=1;e.changes.publish(p);
    for(int i=0;i<20;i++)render();
    assert(e.peak>.0079);
    for(int i=0;i<400;i++)render(false);
    assert(e.done && !e.fault);
    for(auto x:samples)assert(x==0);
    for(int wave:{0,1,2}){
        o.wave=wave;o.end=1100;o.loop=1;
        assert(prepare(p,o,nullptr,0,-1));e.reset(p);
        for(int i=0;i<200;i++)render();
        assert(e.peak>0 && !e.done && e.source.loops);
        e.stop=true;
        for(int i=0;i<20;i++)render();
        assert(e.done);
    }
    e.reset(p);list.mBuffers[0].mNumberChannels=1;samples[0]=1;
    render();assert(e.done && e.fault && samples[0]==0);
    o.db=0;assert(!prepare(p,o,nullptr,0,-1));
    printf("Output callback PASS %d Hz\n",rate);
}
int main(){
    for(int rate:{44100,48000,96000}){
        checkDeviceCallback(rate);
        Source silent{};
        assert(!silent.start(rate,Wave::sine,0,100,200,1,1,false)&&silent.frame()==0);
        for(auto wave:{Wave::sine,Wave::pink,Wave::white})for(double w:{1./6,1./3,1.}){
            Source src{};
            assert(src.start(rate,wave,-54,2000,1000,w,1,true));
            double energy=0;
            for(int i=0;i<rate/2;i++){
                auto x=src.frame();energy+=x*x;
                assert(fabs(x)<=src.amplitude);
            }
            assert(energy>0&&fabs(src.hz-2000/sqrt(2.))<1e-5);
            double here=src.hz;
            assert(src.speed(4)&&here==src.hz&&!src.speed(0));
            for(int i=0;i<rate/4;i++)src.frame();
            assert(src.loops==1&&src.hz>1000&&src.hz<2000);
            src.stop();double frozen=src.hz;
            for(int i=0;i<rate/10;i++)src.frame();
            assert(!src.running&&src.hz==frozen&&src.frame()==0);
            assert(src.start(rate,wave,-60,1000,2000,w,4,false));
            for(int i=0;i<rate/2;i++)src.frame();
            assert(!src.running&&src.hz==2000);
            assert(src.start(rate,wave,-36,1000,1000,w,.25,false));
            for(int i=0;i<rate/10;i++)src.frame();
            assert(src.running&&src.hz==1000);
        }
        printf("PASS offline %d Hz, gated tone, pink, white, widths, speed, reverse loop, stop and fixed bursts\n",rate);
        Section s[]={{design(0,1000,-2,1,rate,0),true},{design(0,1000,3.5,1,rate,1),true},
                     {design(0,1000,1,1,rate,2),true},{design(0,1000,10,1,rate,0),false}};
        Paths paths{};
        assert(paths.build(s,4,0) && paths.count[0]==2 && paths.count[1]==2);
        Monitor monitor(rate);assert(monitor.edit(paths));
        double phase=0;
        auto tick=[&]{
            double sample=.001*sin(phase);phase+=2*M_PI*1000/rate;
            auto out=monitor.frame(sample);
            assert(std::isfinite(out.x)&&std::isfinite(out.y));
            return out;
        };
        auto check=[&](Mode mode,Ear ear,double left,double right){
            monitor.select(mode,ear);
            for(int j=0;j<rate/10;j++)tick();
            simd_double2 power{};
            for(int j=0;j<rate/10;j++){
                auto out=tick();power+=out*out;
                if(ear==Ear::right)assert(out.x==0);
                if(ear==Ear::left)assert(out.y==0);
            }
            if(ear!=Ear::right)assert(fabs(10*log10(power.x/(rate*5e-8))-left)<1e-6);
            if(ear!=Ear::left)assert(fabs(10*log10(power.y/(rate*5e-8))-right)<1e-6);
        };
        for(auto ear:{Ear::both,Ear::left,Ear::right}){
            check(Mode::selected,ear,-2,-2);check(Mode::all,ear,1.5,-1);check(Mode::bypass,ear,0,0);
        }
        assert(paths.build(s,4,3)&&monitor.edit(paths));check(Mode::selected,Ear::both,0,0);
        assert(paths.build(s,4,1)&&monitor.edit(paths));check(Mode::selected,Ear::both,3.5,0);
        s[1].filter=design(0,2000,-3,2,rate,1);
        assert(paths.build(s,4,1)&&monitor.edit(paths)&&!monitor.edit(paths));
        check(Mode::selected,Ear::both,response(s[1].filter,1000,rate),0);
        Section full[32];
        for(auto &v:full)v={design(0,1000,-0.25,2,rate,0),true};
        assert(paths.build(full,32,0)&&monitor.edit(paths));
        check(Mode::all,Ear::both,-8,-8);
        for(int i=0;i<rate;i++){
            if(i%121==0)monitor.select(Mode((i/121)%3),Ear((i/121)%3));
            auto out=monitor.frame(i%9 ? 1:NAN);
            assert(fabs(out.x)<=0.05&&fabs(out.y)<=0.05);
        }
        printf("PASS offline %d Hz, modes, ears, disabled, edits, 32 sections, rapid changes and finite bound\n",rate);
    }
}
