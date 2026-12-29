#import <CoreAudio/CATapDescription.h>
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#include "Audio.h"
#include "Loudness.h"
#include <cmath>
#include <algorithm>
#include <atomic>
#include "AudioExchange.h"
#include <unistd.h>
#include "Spectrum.h"
#include "Limiter.h"
#include "StereoLevels.h"

Filter design(int type,double hz,double gain,double q,double rate,int channel){
    double w=2*M_PI*std::min(hz,rate*.499)/rate,c=cos(w),a=sin(w)/(2*q),A=pow(10.,gain/40);
    double p=A+1,m=A-1,t=2*sqrt(A)*a;
    auto norm=[&](double b,double d,double e,double f,double g,double h){
        return Filter{b/f,d/f,e/f,g/f,h/f,channel};
    };
    switch(type){
    case 1:return norm(1,-2*c,1,1+a,-2*c,1-a);
    case 2:return norm(A*(p-m*c+t),2*A*(m-p*c),A*(p-m*c-t),p+m*c+t,-2*(m+p*c),p+m*c-t);
    case 3:return norm(A*(p+m*c+t),-2*A*(m+p*c),A*(p+m*c-t),p-m*c+t,2*(m-p*c),p-m*c-t);
    default:return norm(1+a*A,-2*c,1-a*A,1+a/A,-2*c,1-a/A);
    }
}
double response(Filter f,double hz,double rate){
    double w=2*M_PI*hz/rate,c=cos(w),s=sin(w);
    auto power=[&](double x,double y,double z){
        double r=(x+z)*c+y,i=(x-z)*s;
        return r*r+i*i;
    };
    return 10*log10(std::max(1e-14,power(f.b0,f.b1,f.b2)/power(1,f.a1,f.a2)));
}
// IEC 60268-1, Table 2. Relative third-octave programme powers in dB,
// centered at 1000 * 10^(n/10) Hz, n = -17 ... 13. Interpolate dB on
// Contour's log-spaced grid. No 1/f factor is needed per log interval.
static double programmeDB(double hz){
    static constexpr double levels[]={
        -13.4,-10.2,-7.4,-5.2,-3.5,-2.3,-1.4,-.9,-.5,-.2,-.1,
        0,0,0,0,0,0,-.1,-.3,-.6,-1,-1.6,-2.5,-3.7,-5.1,-7,
        -9.4,-11.9,-14.8,-18.2,-21.6
    };
    double pos=std::clamp(17+10*std::log10(hz/1000),0.,30.);
    int i=std::min(int(pos),29);
    return levels[i]+(levels[i+1]-levels[i])*(pos-i);
}
// Control thread only. Reuse the same sample-rate-specific K filters as
// adaptive mode. Compute relative power, so absolute calibration cancels.
void iecReferenceWeights(const double *frequencies,int count,double rate,double *weights){
    LoudnessMatch k;
    k.prepare(rate);
    auto filter=[](const LoudnessMatch::Section &s){
        return Filter{s.b0,s.b1,s.b2,s.a1,s.a2,0};
    };
    for(int i=0;i<count;i++){
        double hz=frequencies[i];
        double db=programmeDB(hz)+response(filter(k.shelf),hz,rate)+response(filter(k.highpass),hz,rate);
        weights[i]=pow(10.,db/10.);
    }
}

// 32 parametric, five personal, ten octave shelves, pivot pair and two contrast shelves.
constexpr int filterCapacity=51;
constexpr int maxDelay=384; // 0.5 ms at 768 kHz
CrossfeedDSP makeCrossfeed(double feed,double cutoff,double milliseconds,double rate){
    if(!(feed>0 && feed<=.3 && cutoff>=300 && cutoff<=1500 &&
         milliseconds>=0 && milliseconds<=.5 && rate>=32000 && rate<=768000))return {};
    return {feed,exp(-2*M_PI*cutoff/rate),int(lround(milliseconds*.001*rate))};
}
// With H = feed * delayed one-pole, each output has transfers (1-H, H).
MixResponse mixResponse(CrossfeedDSP mix,double hz,double rate){
    if(!mix.feed)return {};
    double w=2*M_PI*hz/rate;
    double a=1-mix.pole*cos(w),b=mix.pole*sin(w);
    double magnitude=mix.feed*(1-mix.pole)/hypot(a,b);
    double real=magnitude*cos(w*mix.delay+atan2(b,a));
    double direct2=1-2*real+magnitude*magnitude;
    return {20*log10(sqrt(direct2)+magnitude),10*log10(direct2+magnitude*magnitude)};
}
struct CrossfeedState {
    CrossfeedDSP mix;
    double history[maxDelay+1],low;
    int cursor;
    void process(double &left,double &right){
        if(!mix.feed)return;
        low+=(1-mix.pole)*((right-left)-low);
        history[cursor]=low;
        if(++cursor>mix.delay)cursor=0;
        double delta=mix.feed*history[cursor];
        left+=delta;
        right-=delta;
    }
};
template<class Sample>
static inline Sample biquad(const Filter &b,Sample *z,Sample x){
    Sample y=b.b0*x+z[0];
    z[0]=b.b1*x-b.a1*y+z[1];
    z[1]=b.b2*x-b.a2*y;
    return y;
}
struct Bank{
    CrossfeedState crossfeed;
    Filter f[filterCapacity]; int n; double gain; int split;
    double state[2][filterCapacity][2];
    double run(double x,int ch,double *postEQ=nullptr){
        // Never allow one bad input sample to poison the recursive state.
        if(!std::isfinite(x))x=0;
        x*=gain;
        auto apply=[&](int start,int end){
            for(int i=start;i<end;i++){
                auto &b=f[i];
                if(b.channel && b.channel!=ch+1) continue;
                x=biquad(b,state[ch][i],x);
            }
        };
        if(postEQ){
            apply(0,split);
            *postEQ=x;
            apply(split,n);
        }else apply(0,n);
        return x;
    }
};
// One double per ear. Inputs are already sanitized by render(). The two
// lanes have independent histories even for a channel-specific section.
struct StereoBank {
    CrossfeedState crossfeed;
    Filter f[filterCapacity]; int n; double gain;
    int split;
    simd_double2 state[filterCapacity][2];
    simd_double2 apply(simd_double2 x,int start,int end){
        for(int i=start;i<end;i++){
            auto &b=f[i];
            auto y=biquad(b,state[i],x);
            if(!b.channel)x=y;
            else if(b.channel==1)x.x=y.x;
            else if(b.channel==2)x.y=y.y;
        }
        return x;
    }
    simd_double2 run(double l,double r,simd_double2 *postEQ=nullptr){
        auto x=simd_double2{l,r}*gain;
        if(!postEQ)return apply(x,0,n);
        *postEQ=apply(x,0,split);
        return apply(*postEQ,split,n);
    }
};
// The main thread publishes whole tunings. The render thread owns the
// running filter states and publishes complete loudness snapshots back.
struct Tuning { StereoBank bank; double seed; bool fixedIEC; };
static Latest<Tuning> tunings;
static Latest<MatchReading> readings;
static StereoBank current{},nextBank{};
static int fade=0;
static LoudnessMatch match;
static LookaheadLimiter limiter;
static bool limiting=false;
// One producer (editor), one consumer (IOProc). Keep the ordinary tuning
// and its dry matcher running underneath the temporary comparison.
struct BlindCommand {
    enum Kind { start, select, finish } kind;
    unsigned serial;
    bool b;
    StereoBank banks[2];
};
static Latest<BlindCommand> blindCommands;
static std::atomic<unsigned> blindDone{0};
static std::atomic<bool> blindLimited{false};
static unsigned blindSerial=0; // producer only
unsigned beginBlind(const Filter *a,int na,double ga,CrossfeedDSP ma,
                    const Filter *b,int nb,double gb,CrossfeedDSP mb){
    BlindCommand cmd{};
    auto setup=[](StereoBank &bank,const Filter *f,int n,double db,CrossfeedDSP mix){
        bank.n=std::clamp(n,0,filterCapacity);
        if(bank.n)std::copy_n(f,bank.n,bank.f);
        bank.gain=pow(10.,db/20);
        bank.crossfeed.mix=mix;
    };
    setup(cmd.banks[0],a,na,ga,ma);
    setup(cmd.banks[1],b,nb,gb,mb);
    cmd.serial=++blindSerial;
    blindCommands.publish(cmd);
    return cmd.serial;
}
unsigned selectBlind(int b){
    BlindCommand cmd{};
    cmd.kind=BlindCommand::select;
    cmd.serial=++blindSerial;
    cmd.b=b;
    blindCommands.publish(cmd);
    return cmd.serial;
}
void endBlind(){
    BlindCommand cmd{};
    cmd.kind=BlindCommand::finish;
    blindCommands.publish(cmd);
}
unsigned settledBlind(){return blindDone.load();}
int blindProtection(){return blindLimited.load();}
struct BlindRender {
    StereoBank banks[2];
    bool active;
    int remaining,settle;
    unsigned serial;
    double wet,side,fromWet,fromSide,toWet,toSide;
    void beginBlock(){
        if(!blindCommands.take())return;
        const auto &cmd=blindCommands.value();
        if(cmd.kind==BlindCommand::start){
            banks[0]=cmd.banks[0]; banks[1]=cmd.banks[1];
            active=true;
            wet=side=0;
            blindLimited=false;
        }
        if(!active)return;
        serial=cmd.serial;
        fromWet=wet; fromSide=side;
        toWet=cmd.kind==BlindCommand::finish ? 0:1;
        toSide=toWet ? double(cmd.b):side;
        remaining=512;
        settle=remaining+(limiting ? limiter.latency():0);
    }
    void frame(double l,double r,double &left,double &right){
        // Both histories advance even for X==current. Never restart a filter
        // or vary the fade/acknowledgement length based on the hidden bit.
        auto first=banks[0].run(l,r),second=banks[1].run(l,r);
        double a=first.x,b=first.y,c=second.x,d=second.y;
        banks[0].crossfeed.process(a,b);
        banks[1].crossfeed.process(c,d);
        if(remaining){
            const double t=(513-remaining--)/512.;
            wet=fromWet+(toWet-fromWet)*t;
            side=fromSide+(toSide-fromSide)*t;
            if(!remaining && !toWet)active=false;
        }
        left+=wet*((a+side*(c-a))-left);
        right+=wet*((b+side*(d-b))-right);
        if(settle && !--settle && serial)blindDone.store(serial);
    }
};
static BlindRender blind{};
static StereoLevels levels;
static PathLevels pathLevels;
int readPathLevels(PathReading *result){return pathLevels.read(*result,levels.generation());}
void enableLevels(int enabled){levels.enable(enabled!=0);}
void resetLevels(){levels.reset();}
int readLevels(LevelReading *result){return levels.read(*result);}
static std::atomic<float> minimumGain{1};
static std::atomic<unsigned> clips{0};
static std::atomic<float> maximumTP{0};
double truePeakMaximum(){return maximumTP.load(std::memory_order_relaxed);}
double truePeakGuardDB(){return LookaheadLimiter::guardDB;}
int protectionFrames(double rate,int enabled,int tp){
    return enabled ? LookaheadLimiter::lookahead(rate)+(tp ? TruePeakDetector::delay:0):0;
}
int truePeakDelayFrames(){return TruePeakDetector::delay;}
double takeMinimumGain(){return minimumGain.exchange(1);}
unsigned clippedFrames(){return clips.load();}
// Independent of tuning swaps and loudness estimation. Only the render
// thread owns the filter history. A new selection waits for the old fade.
struct InspectRequest {Filter filter; int frames;};
static Latest<InspectRequest> requests;
void setFrequencyInspect(double hz,double q,double rate){
    InspectRequest request{};
    if(rate>=32000 && rate<=768000 && hz>=10 && hz<=rate*.499 && q>=.1 && q<=100){
        const double w=2*M_PI*hz/rate,alpha=sin(w)/(2*q);
        // Constant peak band-pass with 3 dB of extra attenuation.
        const double b=alpha/(1+alpha)*.7079457843841379;
        request={{b,0,-b,-2*cos(w)/(1+alpha),(1-alpha)/(1+alpha),0},int(lround(.012*rate))};
    }
    requests.publish(request);
}
struct Inspection {
    InspectRequest active{},pending{};
    double state[2][2]{};
    int mix=0;
    bool releasing=false;
    void beginBlock(){
        if(requests.take()){
            pending=requests.value();
            releasing=true;
        }
    }
    void frame(double &left,double &right){
        if(!mix){
            if(!pending.frames)return;
            active=pending;
            pending={};
            releasing=false;
            memset(state,0,sizeof state);
        }
        if(releasing)--mix;
        else if(mix<active.frames)++mix;
        if(!mix)return;
        const auto &f=active.filter;
        const double weight=double(mix)/active.frames;
        auto blend=[&](double &x,double *z){
            const double y=f.b0*x+z[0];
            z[0]=z[1]-f.a1*y;
            z[1]=f.b2*x-f.a2*y;
            x+=weight*(y-x);
        };
        blend(left,state[0]);
        blend(right,state[1]);
    }
};
static Inspection inspection;
static int dryMix=0;
static std::atomic<bool> bypass{false};
void setMatchedBypass(int enabled){bypass.store(enabled!=0);}
MatchReading matchReading(){
    readings.take();
    return readings.value();
}
static std::atomic<int> status{0};
static std::atomic<float> peak{0};
static std::atomic<unsigned> blocks{0};
unsigned renderedBlocks(){return blocks.load();}
void configureEQ(const Filter *filters,int count,double db,double initialDryDB,int fixedIEC){
    configureStereoEQ(filters,count,db,initialDryDB,fixedIEC,{});
}
void configureStereoEQ(const Filter *filters,int count,double db,double initialDryDB,int fixedIEC,CrossfeedDSP mix){
    configureStagedEQ(filters,count,count,db,initialDryDB,fixedIEC,mix);
}
void configureStagedEQ(const Filter *filters,int count,int parametricCount,double db,double initialDryDB,int fixedIEC,CrossfeedDSP mix){
    Tuning update{};
    if(mix.feed>0 && mix.feed<=.3 && mix.pole>=0 && mix.pole<1 && mix.delay>=0 && mix.delay<=maxDelay)
        update.bank.crossfeed.mix=mix;
    update.fixedIEC=fixedIEC!=0;
    update.seed=pow(10.,std::min(initialDryDB,0.)/20);
    auto &pending=update.bank;
    pending.n=std::clamp(count,0,filterCapacity);
    pending.split=std::clamp(parametricCount,0,pending.n);
    if(pending.n) std::copy_n(filters,pending.n,pending.f);
    pending.gain=pow(10.,db/20);
    tunings.publish(update);
}
double meter(){return peak.exchange(0);}
int health(){return status.load();}
static OSStatus render(AudioObjectID,const AudioTimeStamp*,const AudioBufferList *in,const AudioTimeStamp*,AudioBufferList *out,const AudioTimeStamp*,void*){
    for(unsigned i=0;i<out->mNumberBuffers;i++){
        auto &b=out->mBuffers[i];
        if(b.mData) memset(b.mData,0,b.mDataByteSize);
    }
    if(!in->mNumberBuffers || !out->mNumberBuffers){status=-1;return 0;}
    // The tap is appended after any hardware input streams.
    auto &src=in->mBuffers[in->mNumberBuffers-1];
    auto &dst=out->mBuffers[0];
    if(!src.mData || !dst.mData || src.mNumberChannels!=2 || dst.mNumberChannels!=2 || !src.mDataByteSize || src.mDataByteSize%(2*sizeof(float)) || src.mDataByteSize!=dst.mDataByteSize){status=-1;return 0;}
    blind.beginBlock();
    inspection.beginBlock();
    const bool metering=levels.begin();
    const bool dry=bypass.load();
    if(!fade && tunings.take()){
        nextBank=tunings.value().bank;
        fade=512;
        match.reset(tunings.value().seed,dryMix==0,tunings.value().fixedIEC);
    }
    // Do not attribute a bank crossfade to one tuning or publish blind audio.
    const bool track=metering && !blind.active && !fade && dryMix==(dry ? 512:0);
    pathLevels.begin(track ? levels.activeGeneration():0,dry);
    auto &path=pathLevels.peaks;
    const bool wet=track && !dry;
    const bool ramping=match.fixedIEC && match.remaining;
    float high=0;
    double left=0,lowest=1;
    unsigned clipped=0;
    auto *samples=static_cast<float*>(dst.mData);
    auto *input=static_cast<const float*>(src.mData);
    for(unsigned i=1;i<src.mDataByteSize/sizeof(float);i+=2){
        double l=input[i-1],r=input[i];
        if(!std::isfinite(l))l=0;
        if(!std::isfinite(r))r=0;
        simd_double2 eq;
        const auto filtered=current.run(l,r,wet ? &eq:nullptr);
        left=filtered.x;
        double y=filtered.y;
        if(track)PathLevels::add(path.input,l,r);
        if(wet){
            PathLevels::add(path.trim,l*current.gain,r*current.gain);
            PathLevels::add(path.parametric,eq.x,eq.y);
            PathLevels::add(path.personal,left,y);
        }
        current.crossfeed.process(left,y);
        if(wet)PathLevels::add(path.crossfeed,left,y);
        const bool transitioning=fade!=0;
        if(fade){
            const auto next=nextBank.run(l,r);
            double nl=next.x,nr=next.y;
            nextBank.crossfeed.process(nl,nr);
            left+=(nl-left)*(513-fade)/512.;
            y+=(nr-y)*(513-fade)/512.;
            if(!--fade)current=nextBank;
        }
        if(!match.fixedIEC && !transitioning){
            match.sample(l,std::clamp(left,-1.,1.),0);
            match.sample(r,std::clamp(y,-1.,1.),1);
        }
        dryMix=std::clamp(dryMix+(dry ? 1:-1),0,512);
        if(dryMix){
            left+=(l*match.gain-left)*(dryMix/512.);
            y+=(r*match.gain-y)*(dryMix/512.);
        }
        if(match.fixedIEC)match.rampFixed();
        else if(!transitioning)match.finishFrame();
        if(track)PathLevels::add(path.beforeInspect,left,y);
        if(inspection.mix || inspection.pending.frames)inspection.frame(left,y);
        if(blind.active)blind.frame(l,r,left,y);
        const double preL=left,preR=y;
        const double gain=limiting ? limiter.process(left,y):1;
        lowest=std::min(lowest,gain);
        const double framePeak=std::max(std::abs(left),std::abs(y));
        high=std::max(high,float(framePeak));
        if(framePeak>1)++clipped;
        samples[i-1]=std::clamp(left,-1.,1.);
        samples[i]=std::clamp(y,-1.,1.);
        if(track){
            PathLevels::add(path.pre,preL,preR);
            PathLevels::add(path.post,samples[i-1],samples[i]);
            path.gain=std::min(path.gain,gain);
        }
        if(metering)levels.add(preL,preR,samples[i-1],samples[i],left,y,gain,limiting ? &limiter:nullptr);
    }
    if(blind.active && (lowest<.999999 || clipped))blindLimited=true;
    if(metering){levels.publish();pathLevels.publish();}
    if(ramping)match.reading.gainDB=20*std::log10(match.gain);
    readings.publish(match.reading);
    spectrum.push((float*)dst.mData,int(dst.mDataByteSize/(2*sizeof(float))));
    peak=std::max(peak.load(),high);
    if(status>=0)status=1;
    if(limiting)maximumTP.store(float(limiter.outputPeak()),std::memory_order_relaxed);
    if(clipped)clips.fetch_add(clipped,std::memory_order_relaxed);
    if(lowest<1)minimumGain=std::min(float(lowest),minimumGain.load());
    ++blocks;
    return 0;
}
#ifdef CONTOUR_QA
// Replay one identical 100 ms block through the selected tuning and limiter.
void deviceTestRender(float *out,int protect,double ceiling){
    limiting=false;
    comparisonTestGain();
    memset(current.state,0,sizeof current.state);
    meter();
    clips=0;
    minimumGain=1;
    limiting=protect;
    limiter.prepare(44100,ceiling);
    float src[8820];
    for(int i=0;i<4410;i++){
        src[2*i]=float(8*sin(2*M_PI*1000*i/44100));
        src[2*i+1]=-src[2*i];
    }
    AudioBufferList input{1,{{2,sizeof src,src}}},output{1,{{2,sizeof src,out}}};
    render(0,nullptr,&input,nullptr,&output,nullptr,nullptr);
    limiting=false;
}
// Transform two seconds of the playback bank's impulse, before gain protection.
double impulseMagnitude(const Filter *filters,int count,double hz,double rate){
    if(count<0 || count>filterCapacity)return NAN;
    Bank bank{};
    bank.gain=1;
    bank.n=count;
    std::copy_n(filters,count,bank.f);
    double re=0,im=0,w=2*M_PI*hz/rate;
    for(int i=0;i<2*rate;i++){
        double y=bank.run(i==0 ? 1:0,0);
        re+=y*cos(w*i);
        im-=y*sin(w*i);
    }
    return 20*log10(hypot(re,im));
}

#include <vector>
// Measure the configured cascade with an isolated mono impulse after the fade.
void measureEQ(double rate,const double *hz,int count,double *db){
    match.prepare(rate);
    float src[512]{},dst[512];
    AudioBufferList in{1,{{2,sizeof src,src}}},out{1,{{2,sizeof dst,dst}}};
    auto block=[&]{render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);};
    for(int i=0;i<4;i++)block();
    for(int i=0;i<rate/256;i++)block();
    std::vector<double> real(count),imag(count);
    src[0]=src[1]=.1f;
    for(int start=0;start<rate/2;start+=256){
        block();
        src[0]=src[1]=0;
        for(int j=0;j<count;j++){
            double w=2*M_PI*hz[j]/rate;
            for(int i=0;i<256;i++){
                real[j]+=dst[2*i]*cos(w*(start+i));
                imag[j]+=dst[2*i]*sin(w*(start+i));
            }
        }
    }
    for(int j=0;j<count;j++)db[j]=20*log10(hypot(real[j],imag[j])/.1);
}
// Offline QA only. Consume the request through the real render callback.
Filter inspectTestFilter(){
    comparisonTestGain();
    return inspection.mix ? inspection.active.filter : Filter{};
}
// Read the actual Swift-configured stereo path offline after transitions settle.
double comparisonTestGain(){
    static bool prepared=false;
    if(!prepared){match.prepare(44100);prepared=true;}
    float src[8820],dst[8820];
    for(int i=0;i<4410;i++){
        src[2*i]=float(.1*sin(2*M_PI*1000*i/44100));
        src[2*i+1]=-src[2*i];
    }
    AudioBufferList in{1,{{2,sizeof src,src}}},out{1,{{2,sizeof dst,dst}}};
    for(int block=0;block<3;block++)render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);
    double dry=0,wet=0;
    for(int i=0;i<8820;i++){dry+=src[i]*src[i];wet+=dst[i]*dst[i];}
    return 10*log10(wet/dry);
}
#endif
static AudioObjectID tap,device;
static AudioDeviceIOProcID proc;
template<class T> T get(AudioObjectID id,AudioObjectPropertySelector sel){
    AudioObjectPropertyAddress addr={sel,kAudioObjectPropertyScopeGlobal,0};
    T value{}; UInt32 size=sizeof(value);
    AudioObjectGetPropertyData(id,&addr,0,nullptr,&size,&value);
    return value;
}
#include "RoutingBridge.h"
void enumerateOutputs(void (^visit)(const char *,const char *)){
#ifndef CONTOUR_QA
    AudioObjectPropertyAddress list={kAudioHardwarePropertyDevices,kAudioObjectPropertyScopeGlobal,0};
    UInt32 size=0;
    if(AudioObjectGetPropertyDataSize(kAudioObjectSystemObject,&list,0,nullptr,&size) || !size)return;
    NSMutableData *storage=[NSMutableData dataWithLength:size];
    auto ids=static_cast<AudioDeviceID *>(storage.mutableBytes);
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&list,0,nullptr,&size,ids))return;
    AudioObjectPropertyAddress streams={kAudioDevicePropertyStreams,kAudioDevicePropertyScopeOutput,0};
    for(UInt32 i=0;i<size/sizeof(AudioDeviceID);++i){
        auto id=ids[i];
        UInt32 bytes=0;
        if(id==device || !get<UInt32>(id,kAudioDevicePropertyDeviceIsAlive) ||
           get<UInt32>(id,kAudioDevicePropertyIsHidden) ||
           AudioObjectGetPropertyDataSize(id,&streams,0,nullptr,&bytes) || !bytes)continue;
        NSString *uid=CFBridgingRelease(get<CFStringRef>(id,kAudioDevicePropertyDeviceUID));
        NSString *name=CFBridgingRelease(get<CFStringRef>(id,kAudioObjectPropertyName));
        if(uid.length && name.length)visit(uid.UTF8String,name.UTF8String);
    }
#else
    visit("qa-main","QA Output");
    visit("qa-other","QA Output");
#endif
}
#ifdef CONTOUR_QA
unsigned outputID(){return 1;}
double outputRate(){return 44100;}
const char *outputUID(){return "qa-main";}
const char *outputName(){return "QA Output";}
#else
unsigned outputID(){return get<UInt32>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice);}
double outputRate(){return get<double>(outputID(),kAudioDevicePropertyNominalSampleRate);}
const char *outputUID(){
    static char buf[2048];
    NSString *uid=CFBridgingRelease(get<CFStringRef>(outputID(),kAudioDevicePropertyDeviceUID));
    snprintf(buf,sizeof buf,"%s",uid.UTF8String?:"");
    return buf;
}
const char *outputName(){
    static char buf[512];
    NSString *name=CFBridgingRelease(get<CFStringRef>(outputID(),kAudioObjectPropertyName));
    snprintf(buf,sizeof buf,"%s",name.UTF8String?:"No output");
    return buf;
}
#endif
#include "LiveOwner.h"
static LiveOwner::Lease liveOwner;
#include "ProbeOutput.h"
#ifdef CONTOUR_CALLBACK_TRACE
#include "CallbackTraceWriter.h"
static CallbackTrace callbackTrace;
static CallbackTraceWriter traceWriter(callbackTrace);
void drainCallbackTrace(){traceWriter.drain();}
#endif
void stopEQ(){
    probeStop();
    enableSpectrum(0);
    if(proc){AudioDeviceStop(device,proc);AudioDeviceDestroyIOProcID(device,proc);proc=nullptr;}
#ifdef CONTOUR_CALLBACK_TRACE
    traceWriter.finish(clippedFrames(),renderedBlocks());
#endif
    if(device){AudioHardwareDestroyAggregateDevice(device);device=0;}
    if(tap){AudioHardwareDestroyProcessTap(tap);tap=0;}
    requests.take();
    inspection={};
    blindCommands.take(); blind={};
    status=0;peak=0;blocks=0;
    liveOwner.release();
}
static NSDictionary *monitorConfig(NSString *uid,NSString *tapUID){
    // The watchdog expects render callbacks even if every player is paused.
    // TapAutoStart would defer the first callback until a player produces audio.
    return @{@"name":@"Contour Monitor",@"uid":NSUUID.UUID.UUIDString,
             @"private":@YES,@"stacked":@NO,@"master":uid,
             @"subdevices":@[@{@"uid":uid}],
             @"taps":@[@{@"uid":tapUID,@"drift":@YES}],
             @kAudioAggregateDeviceTapAutoStartKey:@NO};
}
#ifdef CONTOUR_CALLBACK_TRACE

static OSStatus tracedRender(AudioObjectID deviceID,const AudioTimeStamp *now,
        const AudioBufferList *in,const AudioTimeStamp *inputTime,
        AudioBufferList *out,const AudioTimeStamp *outputTime,void *context){
    const unsigned phase=callbackTrace.phase.load(std::memory_order_relaxed);
    const auto start=mach_absolute_time();
    const auto result=render(deviceID,now,in,inputTime,out,outputTime,context);
    if(phase){
        unsigned frames=0;
        float left=0,right=0;
        if(out->mNumberBuffers && out->mBuffers[0].mNumberChannels==2){
            const auto &buffer=out->mBuffers[0];
            const auto *samples=static_cast<const float *>(buffer.mData);
            if(samples)frames=buffer.mDataByteSize/(2*sizeof(float));
            for(unsigned i=0;i<frames;++i){
                left=std::max(left,std::abs(samples[i*2]));
                right=std::max(right,std::abs(samples[i*2+1]));
            }
        }
        const AudioTimeStamp timestamp=outputTime ? *outputTime:AudioTimeStamp{};
        callbackTrace.push({start,mach_absolute_time(),timestamp.mHostTime,timestamp.mSampleTime,
                            frames,phase,timestamp.mFlags,left,right});
    }
    return result;
}
static constexpr auto playbackProc=tracedRender;
#else
static constexpr auto playbackProc=render;
#endif
static int startOwnedEQ(int enableLimiter,double ceilingDB,int truePeak,unsigned expectedID,const char *expectedUID,double expectedRate,const RouteProcess *excluded,int count){
    // The IOProc has stopped, so we temporarily own its consumer slot.
    // Retain the last tuning on restart even with no new publication.
    tunings.take();
    current=tunings.value().bank;
    fade=0;
    NSString *uid=CFBridgingRelease(get<CFStringRef>(outputID(),kAudioDevicePropertyDeviceUID));
    auto sameOutput=[&]{
        return uid && expectedUID && [uid isEqualToString:@(expectedUID)] &&
            outputID()==expectedID && outputRate()==expectedRate && strcmp(outputUID(),expectedUID)==0;
    };
    if(!sameOutput())return -2;
    pid_t pid=getpid();
    AudioObjectPropertyAddress addr={kAudioHardwarePropertyTranslatePIDToProcessObject,kAudioObjectPropertyScopeGlobal,0};
    UInt32 me=0,size=sizeof(me);
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&addr,sizeof(pid),&pid,&size,&me)||!me)return -3;
    NSMutableArray<NSNumber *> *omit=[NSMutableArray arrayWithObject:@(me)];
    for(int i=0;i<count;i++){
        const auto &item=excluded[i];
        RouteProcess now{};
        if(!routeIdentity(item.object,now) || now.pid!=item.pid || now.launch!=item.launch ||
           now.owner!=item.owner || now.ownerLaunch!=item.ownerLaunch || [omit containsObject:@(item.object)])return -61003;
        [omit addObject:@(item.object)];
    }
    CATapDescription *desc=[[CATapDescription alloc] initExcludingProcesses:omit andDeviceUID:uid withStream:0];
    desc.name=@"Contour EQ";desc.privateTap=YES;desc.muteBehavior=CATapMutedWhenTapped;
    OSStatus err=AudioHardwareCreateProcessTap(desc,&tap);
    if(err)return err;
    auto format=get<AudioStreamBasicDescription>(tap,kAudioTapPropertyFormat);
    if(format.mFormatID!=kAudioFormatLinearPCM || format.mSampleRate!=outputRate() || format.mChannelsPerFrame!=2 || format.mBytesPerFrame!=8 || !(format.mFormatFlags&kAudioFormatFlagIsFloat)){stopEQ();return -4;}
    NSDictionary *config=monitorConfig(uid,desc.UUID.UUIDString);
    clips=0;
    minimumGain=1;
    limiting=enableLimiter!=0;
    maximumTP=0;
    levels.prepare(format.mSampleRate);
    limiter.prepare(format.mSampleRate,ceilingDB,limiting && truePeak);
    match.prepare(format.mSampleRate);
    match.reset(tunings.value().seed,true,tunings.value().fixedIEC);
    readings.publish(match.reading);
    dryMix=bypass.load() ? 512:0;
    err=AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)config,&device);
    if(!err && get<double>(device,kAudioDevicePropertyNominalSampleRate)!=format.mSampleRate)err=-5;
    if(!err)err=AudioDeviceCreateIOProcID(device,playbackProc,nullptr,&proc);
    if(!err && !sameOutput())err=-2;
#ifdef CONTOUR_CALLBACK_TRACE
    if(!err)traceWriter.open(std::getenv("CONTOUR_TRACE_DIR"),format.mSampleRate);
#endif
    if(!err)err=AudioDeviceStart(device,proc);
    if(err)stopEQ();
    return err;
}
int startEQ(int enableLimiter,double ceilingDB,int truePeak,unsigned expectedID,const char *expectedUID,double expectedRate,const RouteProcess *excluded,int count){
    stopEQ();
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:@"local.haykding.Contour.LiveEQ.lock"];
    int err=liveOwner.acquire(path);
    if(err)return err;
    err=startOwnedEQ(enableLimiter,ceilingDB,truePeak,expectedID,expectedUID,expectedRate,excluded,count);
    if(err)liveOwner.release();
    return err;
}
int testEQ(){
    for(double sr:{44100.,48000.,96000.}){
        for(int kind=0;kind<4;kind++){
            auto f=design(kind,1000,6,1,sr,1);
            Bank b{};b.n=1;b.f[0]=f;b.gain=1;
            double sum=0;
            for(int i=0;i<int(sr);i++){
                double x=.1*sin(2*M_PI*i*1000/sr),y=b.run(x,0);
                if(b.run(x,1)!=x || !isfinite(y))return 1;
                if(i>=sr/2)sum+=y*y;
            }
            double rms=sqrt(sum*4/sr)*10;
            if(fabs(rms-pow(10.,response(f,1000,sr)/20))>.0001)return 2;
            if(fabs(rms-(kind==0?pow(10.,.3):kind==1?0:pow(10.,.15)))>.0001)return 3;
        }
    }
    return 0;
}
#include "Fit.inc"

// Main thread only. The device stream can differ from the tap format.
const char *physicalFormat(unsigned id){
#ifdef CONTOUR_QA
    (void)id;
    return "Unknown (offline)";
#else
    static char label[128];
    AudioObjectPropertyAddress streams={kAudioDevicePropertyStreams,kAudioDevicePropertyScopeOutput,0};
    UInt32 bytes=0;
    if(!id || AudioObjectGetPropertyDataSize(id,&streams,0,nullptr,&bytes) || bytes!=sizeof(AudioStreamID))return "Unknown";
    AudioStreamID stream=0;
    if(AudioObjectGetPropertyData(id,&streams,0,nullptr,&bytes,&stream))return "Unknown";
    auto f=get<AudioStreamBasicDescription>(stream,kAudioStreamPropertyPhysicalFormat);
    if(f.mFormatID!=kAudioFormatLinearPCM || !f.mBitsPerChannel || !f.mChannelsPerFrame || !(f.mSampleRate>0))return "Unknown";
    snprintf(label,sizeof label,"%u ch · %.0f Hz · %u-bit %s PCM",f.mChannelsPerFrame,f.mSampleRate,f.mBitsPerChannel,
             f.mFormatFlags&kAudioFormatFlagIsFloat ? "float":"integer");
    return label;
#endif
}
