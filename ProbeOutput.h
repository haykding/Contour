#pragma once
#include "StudioMonitor.h"
#include "StudioSource.h"

// Included once after Bank. One main-thread producer, one device-bound consumer.
namespace StudioProbe {
struct Plan {
    Paths paths{};
    ProbeSettings options{};
    unsigned revision=0;
};
static bool prepare(Plan &p,ProbeSettings o,const Filter *filters,int count,int selected){
    if(o.wave<0 || o.wave>2 || o.mode<0 || o.mode>2 || o.ear<0 || o.ear>2 ||
       count<0 || count>32 || (count && !filters) || selected < -1 || selected>=count)return false;
    Source check;
    if(!check.start(o.rate,Wave(o.wave),o.db,o.start,o.end,o.width,o.speed,o.loop))return false;
    p={};p.options=o;
    p.paths.all.gain=p.paths.selected.gain=1;
    for(int i=0;i<count;i++){
        auto f=filters[i];
        if(f.channel<0 || f.channel>2 || !std::isfinite(f.b0+f.b1+f.b2+f.a1+f.a2) ||
           fabs(f.a2)>=1 || fabs(f.a1)>=1+f.a2)return false;
        p.paths.all.f[p.paths.all.n++]=f;
        if(i==selected)p.paths.selected.f[p.paths.selected.n++]=f;
    }
    return true;
}
struct Output {
    Latest<Plan> changes;
    Source source{};
    Monitor monitor{44100};
    std::atomic<bool> stop{false},done{true},fault{false};
    std::atomic<float> frequency{0},peak{0};
    std::atomic<unsigned> heartbeat{0},frames{0};
    unsigned revision=0,seen=0,stale=0,age=0;
    double fixedHz=0;
    void reset(const Plan &plan) {
        auto o=plan.options;
        changes.take();
        source={};
        source.start(o.rate,Wave(o.wave),o.db,o.start,o.end,o.width,o.speed,o.loop);
        monitor=Monitor(o.rate);
        monitor.paths=plan.paths;
        monitor.select(Mode(o.mode),Ear(o.ear));
        std::copy_n(monitor.target,5,monitor.current);
        monitor.remaining=0;
        fixedHz=o.start==o.end ? o.start:0;
        revision=plan.revision;
        age=stale=seen=0;frames=0;heartbeat=0;peak=0;
        stop=false;fault=false;frequency=float(o.start);done=false;
    }
    void block(float *dst,unsigned n){
        if(done.load(std::memory_order_relaxed)){std::fill_n(dst,n*2,0.f);return;}
        if(!monitor.editing && changes.take()){
            const auto &p=changes.value();
            if(revision!=p.revision){monitor.edit(p.paths);revision=p.revision;}
            monitor.select(Mode(p.options.mode),Ear(p.options.ear));
            source.speed(p.options.speed);
            if(!source.stopping)source.loop=p.options.loop && !fixedHz;
            if(fixedHz)fixedHz=p.options.start;
        }
        unsigned tick=heartbeat.load(std::memory_order_relaxed);
        if(seen!=tick){seen=tick;stale=0;}
        stale+=n;
        if(stop.load(std::memory_order_acquire)||stale>source.rate*.45||age>=source.rate*60)source.stop();
        const double limit=std::min(.01584893192461,source.amplitude*4);
        float high=0;
        for(unsigned i=0;i<n;i++){
            if(!source.running){std::fill(dst+2*i,dst+2*n,0.f);break;}
            if(fixedHz)source.hz+=(fixedHz-source.hz)*(.002);
            // Fade after the bank as well, so resonant tails reach zero before detach.
            double envelope=source.stopping ? double(source.release-1)/source.ramp:1;
            auto y=monitor.frame(source.frame());
            for(int ch=0;ch<2;ch++){
                float sample=float(std::clamp(y[ch],-limit,limit)*envelope);
                dst[2*i+ch]=sample;
                high=std::max(high,std::abs(sample));
            }
            age++;
        }
        peak.store(std::max(peak.load(std::memory_order_relaxed),high),std::memory_order_relaxed);
        frequency.store(float(source.hz),std::memory_order_relaxed);
        frames.fetch_add(n,std::memory_order_relaxed);
        if(!source.running)done.store(true,std::memory_order_release);
    }
};
static Output engine;
[[maybe_unused]] static OSStatus callback(AudioDeviceID,const AudioTimeStamp*,const AudioBufferList*,const AudioTimeStamp*,AudioBufferList *out,const AudioTimeStamp*,void *ctx){
    auto &e=*static_cast<Output*>(ctx);
    if(!out || out->mNumberBuffers!=1 || !out->mBuffers[0].mData || out->mBuffers[0].mNumberChannels!=2 ||
        out->mBuffers[0].mDataByteSize%(2*sizeof(float))){
        if(out)for(unsigned i=0;i<out->mNumberBuffers;i++){
            auto b=out->mBuffers[i];if(b.mData)memset(b.mData,0,b.mDataByteSize);
        }
        e.fault=true;e.done=true;return noErr;
    }
    auto &b=out->mBuffers[0];
    e.block(static_cast<float*>(b.mData),b.mDataByteSize/(2*sizeof(float)));
    return noErr;
}
static AudioDeviceID routeID=0;
static AudioDeviceIOProcID io=nullptr;
static LiveOwner::Lease lease;
static Plan last{};
static unsigned lastFrames=0;
static double lastProgress=0;
static bool sameBank(const Bank &a,const Bank &b){
    if(a.n!=b.n)return false;
    for(int i=0;i<a.n;i++){
        auto x=a.f[i],y=b.f[i];
        if(x.channel!=y.channel||x.a1!=y.a1||x.a2!=y.a2||x.b0!=y.b0||x.b1!=y.b1||x.b2!=y.b2)return false;
    }
    return true;
}
[[maybe_unused]] static bool stereo(unsigned id,double sr){
    AudioObjectPropertyAddress address={kAudioDevicePropertyStreamFormat,kAudioObjectPropertyScopeOutput,0};
    AudioStreamBasicDescription fmt{};UInt32 size=sizeof(fmt);
    return !AudioObjectGetPropertyData(id,&address,0,nullptr,&size,&fmt) &&
        fmt.mFormatID==kAudioFormatLinearPCM && (fmt.mFormatFlags&kAudioFormatFlagIsFloat) &&
        !(fmt.mFormatFlags&kAudioFormatFlagIsNonInterleaved) && fmt.mBitsPerChannel==32 &&
        fmt.mChannelsPerFrame==2 && fmt.mBytesPerFrame==8 && fmt.mSampleRate==sr;
}
}
void probeStop(){
    using namespace StudioProbe;
    if(io){
        engine.stop=true;
        for(int i=0;i<40&&!engine.done.load();i++)usleep(1000);
        AudioDeviceStop(routeID,io);
        AudioDeviceDestroyIOProcID(routeID,io);
        io=nullptr;
    }
    routeID=0;lease.release();
}
int probeBegin(unsigned id,const char *uid,ProbeSettings o,const Filter *filters,int n,int selected){
    using namespace StudioProbe;
    probeStop();
    if(!id||!uid||!*uid||outputID()!=id||strcmp(uid,outputUID())||outputRate()!=o.rate)return -62001;
    if(!prepare(last,o,filters,n,selected))return -62002;
#ifdef CONTOUR_QA
    return -62003;
#else
    if(!stereo(id,o.rate))return -62004;
    if(!proc){
        int err=lease.acquire([NSTemporaryDirectory() stringByAppendingPathComponent:@"local.haykding.Contour.LiveEQ.lock"]);
        if(err)return err;
    }
    routeID=id;engine.reset(last);
    auto err=AudioDeviceCreateIOProcID(id,callback,&engine,&io);
    if(!err && (outputID()!=id || outputRate()!=o.rate))err=-62001;
    if(!err)err=AudioDeviceStart(id,io);
    lastFrames=0;
    lastProgress=NSProcessInfo.processInfo.systemUptime;
    if(err){engine.done=true;probeStop();}
    return err;
#endif
}
int probeUpdate(ProbeSettings o,const Filter *filters,int n,int selected){
    using namespace StudioProbe;
    if(!io || engine.fault || outputID()!=routeID || outputRate()!=last.options.rate)return -62001;
    unsigned frames=engine.frames.load();
    double now=NSProcessInfo.processInfo.systemUptime;
    if(frames!=lastFrames){lastFrames=frames;lastProgress=now;}
    else if(!engine.done && now-lastProgress>.65)return -62006;
    const auto &v=last.options;
    bool fixed=v.start==v.end;
    if(o.rate!=v.rate||o.wave!=v.wave||o.width!=v.width||o.db!=v.db||
        (fixed ? o.start!=o.end : (v.start!=o.start || v.end!=o.end)))return -62002;
    Plan p;
    if(!prepare(p,o,filters,n,selected))return -62002;
    bool bank=!sameBank(last.paths.all,p.paths.all)||!sameBank(last.paths.selected,p.paths.selected);
    if(bank||o.speed!=v.speed||o.loop!=v.loop||o.mode!=v.mode||o.ear!=v.ear||v.start!=o.start){
        p.revision=last.revision+unsigned(bank);
        engine.changes.publish(p);last=p;
    }
    engine.heartbeat.fetch_add(1,std::memory_order_relaxed);
    return 0;
}
double probePosition(){
    using namespace StudioProbe;
    if(!io || engine.fault)return -1;
    return engine.done ? 0:engine.frequency.load();
}
