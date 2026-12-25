#pragma once
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#include <fcntl.h>
#include <sys/file.h>
#include <unistd.h>

// Control thread only. Older builds do not take the lock, so also check
// Core Audio before creating a tap that would mute their monitor output.
namespace LiveOwner {
constexpr int busy = -61001, unavailable = -61002;
inline bool conflict(NSString *bundle, pid_t pid, bool input, bool output) {
    return pid>0 && pid!=getpid() && input && output &&
        ([bundle isEqualToString:@"local.haykding.Contour"] ||
         [bundle hasPrefix:@"local.haykding.Contour."]);
}
template<class T> T readProperty(AudioObjectID id, AudioObjectPropertySelector key) {
    AudioObjectPropertyAddress addr={key,kAudioObjectPropertyScopeGlobal,0};
    T value{}; UInt32 bytes=sizeof(value);
    if (AudioObjectGetPropertyData(id,&addr,0,nullptr,&bytes,&value)) return {};
    return value;
}
inline int scan() {
    AudioObjectPropertyAddress list={kAudioHardwarePropertyProcessObjectList,kAudioObjectPropertyScopeGlobal,0};
    for (int attempt=0;attempt<3;attempt++) {
        UInt32 size=0;
        if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject,&list,0,nullptr,&size)) continue;
        if (!size) return 0;
        NSMutableData *data=[NSMutableData dataWithLength:size];
        auto ids=static_cast<AudioObjectID *>(data.mutableBytes);
        if (AudioObjectGetPropertyData(kAudioObjectSystemObject,&list,0,nullptr,&size,ids)) continue;
        for (UInt32 i=0;i<size/sizeof(AudioObjectID);i++) {
            auto id=ids[i];
            if (!readProperty<UInt32>(id,kAudioProcessPropertyIsRunningInput) ||
                !readProperty<UInt32>(id,kAudioProcessPropertyIsRunningOutput)) continue;
            NSString *bundle=CFBridgingRelease(readProperty<CFStringRef>(id,kAudioProcessPropertyBundleID));
            if (conflict(bundle,readProperty<pid_t>(id,kAudioProcessPropertyPID),true,true)) return busy;
        }
        return 0;
    }
    return unavailable;
}
struct Lease {
    int fd=-1;
    Lease()=default;
    Lease(const Lease&)=delete;
    Lease& operator=(const Lease&)=delete;
    ~Lease(){release();}
    void release(){if(fd>=0){close(fd);fd=-1;}}
    int acquire(NSString *path,int (*inspect)()=scan){
        if(fd>=0)return busy;
        fd=open(path.fileSystemRepresentation,O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
        if(fd<0)return unavailable;
        int result=flock(fd,LOCK_EX|LOCK_NB)==0 ? inspect() :
            (errno==EWOULDBLOCK ? busy:unavailable);
        if(result)release();
        return result;
    }
};
}
