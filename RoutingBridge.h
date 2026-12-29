// Included by Audio.mm after the HAL property reader. All reads are snapshots.
#include <libproc.h>
#include <vector>

static long long routeLaunch(int pid,int *parent=nullptr){
    proc_bsdinfo info{};
    if(pid<=1 || proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,sizeof info)!=sizeof info)return 0;
    if(parent)*parent=info.pbi_ppid;
    return info.pbi_start_tvsec*1000000LL+info.pbi_start_tvusec;
}

// Accept only a nested executable whose actual ancestor is in the same app.
// A shared bundle prefix, process name or recycled PID alone is insufficient.
static NSString *routeIdentity(AudioObjectID object,RouteProcess &row){
    int pid=get<pid_t>(object,kAudioProcessPropertyPID),parent=0;
    auto launch=routeLaunch(pid,&parent);
    if(!launch || pid==getpid())return nil;
    char path[PROC_PIDPATHINFO_MAXSIZE]={};
    if(proc_pidpath(pid,path,sizeof path)<=0)return nil;
    NSString *exe=@(path);
    NSRange app=[exe rangeOfString:@".app/Contents/"];
    if(app.location==NSNotFound)return nil;
    NSString *prefix=[exe substringToIndex:NSMaxRange(app)];
    row={object,pid,pid,launch,launch};
    for(int depth=0;depth<12 && parent>1;depth++){
        int next=0;
        auto birth=routeLaunch(parent,&next);
        if(!birth || birth>row.ownerLaunch || proc_pidpath(parent,path,sizeof path)<=0 ||
           ![@(path) hasPrefix:prefix])break;
        row.owner=parent;row.ownerLaunch=birth;parent=next;
    }
    if(row.owner==getpid() || routeLaunch(pid)!=launch)return nil;
    NSString *name=prefix.stringByDeletingLastPathComponent.lastPathComponent.stringByDeletingPathExtension;
    if(row.owner==pid && ![exe hasPrefix:[prefix stringByAppendingString:@"MacOS/"]])
        return exe.lastPathComponent;
    return name;
}

int routeProcesses(void (^visit)(RouteProcess,const char *)){
#ifdef CONTOUR_QA
    return 0;
#else
    AudioObjectPropertyAddress a={kAudioHardwarePropertyProcessObjectList,kAudioObjectPropertyScopeGlobal,0};
    UInt32 size=0;
    if(AudioObjectGetPropertyDataSize(kAudioObjectSystemObject,&a,0,nullptr,&size) ||
       size%sizeof(AudioObjectID) || size>65536)return 0;
    std::vector<AudioObjectID> ids(size/sizeof(AudioObjectID));
    if(size && AudioObjectGetPropertyData(kAudioObjectSystemObject,&a,0,nullptr,&size,ids.data()))return 0;
    if(size!=ids.size()*sizeof(AudioObjectID))return 0;
    for(auto object:ids){
        RouteProcess row{};
        NSString *name=routeIdentity(object,row);
        if(name.length)visit(row,name.UTF8String);
    }
    return 1;
#endif
}

void routeInput(void (^visit)(const char *)){
#ifndef CONTOUR_QA
    auto id=get<AudioObjectID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultInputDevice);
    if(!id)return;
    NSString *name=CFBridgingRelease(get<CFStringRef>(id,kAudioObjectPropertyName));
    if(name.length)visit(name.UTF8String);
#endif
}

int routeVoiceMode(unsigned output){
#ifdef CONTOUR_QA
    return 0;
#else
    if(!output)return -1;
    auto type=get<UInt32>(output,kAudioDevicePropertyTransportType);
    if(!type)return -1;
    if(type!=kAudioDeviceTransportTypeBluetooth && type!=kAudioDeviceTransportTypeBluetoothLE)return 0;
    double rate=get<double>(output,kAudioDevicePropertyNominalSampleRate);
    if(!(rate>0))return -1;
    if(rate<32000)return 1;
    AudioObjectPropertyAddress a={kAudioDevicePropertyStreams,kAudioDevicePropertyScopeOutput,0};
    UInt32 size=sizeof(AudioStreamID);
    AudioStreamID stream=0;
    if(AudioObjectGetPropertyData(output,&a,0,nullptr,&size,&stream) || !stream)return -1;
    auto channels=get<AudioStreamBasicDescription>(stream,kAudioStreamPropertyPhysicalFormat).mChannelsPerFrame;
    return channels==1 ? 1 : channels==2 ? 0 : -1;
#endif
}
