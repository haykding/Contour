// Compile the production property readers with synthetic OS functions only.
#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>
#include <libproc.h>
#include "../../Audio.h"
#include <cassert>
#include <vector>

static UInt32 transport=kAudioDeviceTransportTypeBluetooth,channels=2;
static double rate=48000;
static bool recycled=false,missing=false;
static int reads=0;

static int pidInfo(int pid,int,uint64_t,void *data,int size){
    auto &info=*static_cast<proc_bsdinfo *>(data);
    info.pbi_ppid=pid==12 || pid==13 ? 11 : 1;
    info.pbi_start_tvsec=pid;
    if(pid==12 && recycled && ++reads>1)info.pbi_start_tvsec++;
    return size;
}
static int pidPath(int pid,void *data,int size){
    const char *path=pid==11 ? "/Apps/Calls.app/Contents/MacOS/Calls" :
                     pid==12 ? "/Apps/Calls.app/Contents/Helpers/Media.app/Contents/MacOS/Media" :
                     pid==13 ? "/Apps/Calls.app2.app/Contents/MacOS/Else" : "/bin/service";
    return snprintf(static_cast<char *>(data),size,"%s",path);
}
template<class T> static T get(AudioObjectID id,AudioObjectPropertySelector property){
    if constexpr(std::is_same_v<T,AudioStreamBasicDescription>){
        AudioStreamBasicDescription desc{};desc.mChannelsPerFrame=channels;return desc;
    }else if constexpr(std::is_same_v<T,CFStringRef>){
        assert(id==98 && property==kAudioObjectPropertyName);
        return (CFStringRef)CFRetain(CFSTR("Fixture microphone"));
    }else{
        switch(property){
            case kAudioProcessPropertyPID:return id;
            case kAudioDevicePropertyTransportType:return transport;
            case kAudioDevicePropertyNominalSampleRate:return rate;
            case kAudioHardwarePropertyDefaultInputDevice:return 98;
            default:abort();
        }
    }
}
static int propertySize(unsigned,const AudioObjectPropertyAddress *,int,void *,UInt32 *bytes){
    *bytes=4*sizeof(AudioObjectID);return missing ? -1 : 0;
}
static int propertyData(unsigned,const AudioObjectPropertyAddress *a,int,void *,UInt32 *bytes,void *output){
    if(missing)return -1;
    if(a->mSelector==kAudioDevicePropertyStreams){
        *static_cast<AudioStreamID *>(output)=99;
    }else{
        assert(a->mSelector==kAudioHardwarePropertyProcessObjectList);
        const AudioObjectID ids[]={11,12,13,14};
        assert(*bytes==sizeof(ids));memcpy(output,ids,sizeof(ids));
    }
    return 0;
}

#define AudioObjectGetPropertyDataSize propertySize
#define AudioObjectGetPropertyData propertyData
#define proc_pidinfo pidInfo
#define proc_pidpath pidPath
#define getpid() 88
#include "../../RoutingBridge.h"

int main(){
    @autoreleasepool {
        std::vector<RouteProcess> rows;
        auto out=&rows;
        auto visit=^(RouteProcess row,const char *name){
            if(row.pid==12)assert(!strcmp(name,"Calls"));
            out->push_back(row);
        };
        assert(routeProcesses(visit)==1 && rows.size()==3);
        assert(rows[0].owner==11 && rows[1].owner==11 && rows[2].owner==13);
        assert(rows[1].launch==12000000 && rows[1].ownerLaunch==11000000);
        recycled=true;rows.clear();
        assert(routeProcesses(visit)==1 && rows.size()==2 && rows[1].pid==13);
        __block bool input=false;
        routeInput(^(const char *value){input=!strcmp(value,"Fixture microphone");});
        assert(input && routeVoiceMode(1)==0);
        channels=1;assert(routeVoiceMode(1)==1);
        channels=2;rate=16000;assert(routeVoiceMode(1)==1);
        transport=kAudioDeviceTransportTypeUSB;assert(routeVoiceMode(1)==0);
        transport=kAudioDeviceTransportTypeBluetoothLE;rate=48000;
        missing=true;
        assert(routeVoiceMode(1)==-1 && routeProcesses(visit)==0);
        puts("PASS simulated HAL, app ancestry, PID reuse, default input, Bluetooth formats and unavailable data");
    }
}
