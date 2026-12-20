#import <CoreAudio/CATapDescription.h>
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#include "Audio.h"
#include "Loudness.h"
#include <cmath>
#include <algorithm>
#include <atomic>
#include <mutex>
#include <unistd.h>
#include "Spectrum.h"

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
constexpr int filterCapacity=35; // 32 editable bands plus bass, mid and treble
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
static Bank current{},nextBank{},pending{};
static std::mutex guard;
static bool changed=false;
static int fade=0;
static LoudnessMatch match;
static double pendingSeed=1;
static int dryMix=0;
static std::atomic<bool> bypass{false};
static MatchReading published{};
void setMatchedBypass(int enabled){bypass.store(enabled!=0);}
MatchReading matchReading(){
    std::lock_guard lock(guard);
    return published;
}
static std::atomic<int> status{0};
static std::atomic<float> peak{0};
static std::atomic<unsigned> blocks{0};
unsigned renderedBlocks(){return blocks.load();}
void configureEQ(const Filter *filters,int count,double db,double initialDryDB){
    std::lock_guard lock(guard);
    pendingSeed=pow(10.,std::min(initialDryDB,0.)/20);
    pending={};
    pending.n=std::clamp(count,0,filterCapacity);
    if(pending.n) std::copy_n(filters,pending.n,pending.f);
    pending.gain=pow(10.,db/20);
    changed=true;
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
    const bool dry=bypass.load();
    if(guard.try_lock()){
        if(!fade && changed){
            nextBank=pending;changed=false;fade=512;
            match.reset(pendingSeed,dryMix==0);
        }
        published=match.reading;
        guard.unlock();
    }
    float high=0;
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
        if(!transitioning)match.sample(x,std::clamp(y,-1.,1.),i%2);
        if(!(i%2))dryMix=std::clamp(dryMix+(dry ? 1:-1),0,512);
        if(dryMix)y+=(x*match.gain-y)*(dryMix/512.);
        if(i%2 && !transitioning)match.finishFrame();
        high=std::max(high,float(fabs(y)));
        ((float*)dst.mData)[i]=std::clamp(y,-1.,1.);
    }
    spectrum.push((float*)dst.mData,int(dst.mDataByteSize/(2*sizeof(float))));
    peak=std::max(peak.load(),high);
    if(status>=0)status=1;
    ++blocks;
    return 0;
}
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
    status=0;peak=0;blocks=0;
}
int startEQ(){
    stopEQ();
    current=pending;changed=false;fade=0;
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
    NSDictionary *config=@{@"name":@"Contour Monitor",@"uid":NSUUID.UUID.UUIDString,@"private":@YES,@"stacked":@NO,@"master":uid,@"subdevices":@[@{@"uid":uid}],@"taps":@[@{@"uid":desc.UUID.UUIDString,@"drift":@YES}],@"tapautostart":@YES};
    match.prepare(format.mSampleRate);
    match.reset(pendingSeed,true);
    published=match.reading;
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
