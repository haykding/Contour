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

constexpr int filterCapacity=37; // 32 parametric plus five personal bands
struct Bank{
    Filter f[filterCapacity]; int n; double gain;
    double state[2][filterCapacity][2];
    double run(double x,int ch){
        // Never allow one bad input sample to poison the recursive state.
        if(!std::isfinite(x))x=0;
        x*=gain;
        for(int i=0;i<n;i++){
            auto &b=f[i];
            if(b.channel && b.channel!=ch+1) continue;
            auto z=state[ch][i];
            double y=b.b0*x+z[0];
            z[0]=b.b1*x-b.a1*y+z[1];
            z[1]=b.b2*x-b.a2*y;
            x=y;
        }
        return x;
    }
};
// The main thread publishes whole tunings. The render thread owns the
// running filter states and publishes complete loudness snapshots back.
struct Tuning { Bank bank; double seed; bool fixedIEC; };
static Latest<Tuning> tunings;
static Latest<MatchReading> readings;
static Bank current{},nextBank{};
static int fade=0;
static LoudnessMatch match;
static LookaheadLimiter limiter;
static bool limiting=false;
static StereoLevels levels;
void enableLevels(int enabled){levels.enable(enabled!=0);}
void resetLevels(){levels.reset();}
int readLevels(LevelReading *result){return levels.read(*result);}
static std::atomic<float> minimumGain{1};
static std::atomic<unsigned> clips{0};
static std::atomic<float> maximumTP{0};
double truePeakMaximum(){return maximumTP.load(std::memory_order_relaxed);}
double truePeakGuardDB(){return LookaheadLimiter::guardDB;}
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
    Tuning update{};
    update.fixedIEC=fixedIEC!=0;
    update.seed=pow(10.,std::min(initialDryDB,0.)/20);
    auto &pending=update.bank;
    pending.n=std::clamp(count,0,filterCapacity);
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
    inspection.beginBlock();
    const bool metering=levels.begin();
    const bool dry=bypass.load();
    if(!fade && tunings.take()){
        nextBank=tunings.value().bank;
        fade=512;
        match.reset(tunings.value().seed,dryMix==0,tunings.value().fixedIEC);
    }
    const bool ramping=match.fixedIEC && match.remaining;
    float high=0;
    double left=0,lowest=1;
    unsigned clipped=0;
    auto *samples=static_cast<float*>(dst.mData);
    for(unsigned i=0;i<src.mDataByteSize/sizeof(float);i++){
        double x=((float*)src.mData)[i];
        if(!std::isfinite(x))x=0;
        double y=current.run(x,i%2);
        const bool transitioning=fade!=0;
        if(fade){
            y+=(nextBank.run(x,i%2)-y)*(513-fade)/512.;
            if(i%2 && !--fade) current=nextBank;
        }
        // Exclude the mixed filter transition from the new measurement.
        if(!match.fixedIEC && !transitioning)match.sample(x,std::clamp(y,-1.,1.),i%2);
        if(!(i%2))dryMix=std::clamp(dryMix+(dry ? 1:-1),0,512);
        if(dryMix)y+=(x*match.gain-y)*(dryMix/512.);
        if(i%2){
            if(match.fixedIEC)match.rampFixed();
            else if(!transitioning)match.finishFrame();
        }
        if(!(i%2)){left=y;continue;}
        if(inspection.mix || inspection.pending.frames)inspection.frame(left,y);
        const double preL=left,preR=y;
        const double gain=limiting ? limiter.process(left,y):1;
        lowest=std::min(lowest,gain);
        const double framePeak=std::max(std::abs(left),std::abs(y));
        high=std::max(high,float(framePeak));
        if(framePeak>1)++clipped;
        samples[i-1]=std::clamp(left,-1.,1.);
        samples[i]=std::clamp(y,-1.,1.);
        if(metering)levels.add(preL,preR,samples[i-1],samples[i],left,y,gain,limiting ? &limiter:nullptr);
    }
    if(metering)levels.publish();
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
void stopEQ(){
    enableSpectrum(0);
    if(proc){AudioDeviceStop(device,proc);AudioDeviceDestroyIOProcID(device,proc);proc=nullptr;}
    if(device){AudioHardwareDestroyAggregateDevice(device);device=0;}
    if(tap){AudioHardwareDestroyProcessTap(tap);tap=0;}
    requests.take();
    inspection={};
    status=0;peak=0;blocks=0;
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
int startEQ(int enableLimiter,double ceilingDB,int truePeak){
    stopEQ();
    // The IOProc has stopped, so we temporarily own its consumer slot.
    // Retain the last tuning on restart even with no new publication.
    tunings.take();
    current=tunings.value().bank;
    fade=0;
    NSString *uid=CFBridgingRelease(get<CFStringRef>(outputID(),kAudioDevicePropertyDeviceUID));
    if(!uid)return -2;
    pid_t pid=getpid();
    AudioObjectPropertyAddress addr={kAudioHardwarePropertyTranslatePIDToProcessObject,kAudioObjectPropertyScopeGlobal,0};
    UInt32 me=0,size=sizeof(me);
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&addr,sizeof(pid),&pid,&size,&me)||!me)return -3;
    CATapDescription *desc=[[CATapDescription alloc] initExcludingProcesses:@[@(me)] andDeviceUID:uid withStream:0];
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
    if(!err)err=AudioDeviceCreateIOProcID(device,render,nullptr,&proc);
    if(!err)err=AudioDeviceStart(device,proc);
    if(err)stopEQ();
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
