#pragma once
#include "CallbackTrace.h"
#include <mach/mach_time.h>
#include <sys/resource.h>
#include <unistd.h>
#include <cstdio>
#include <cstdlib>
#include <string>

// Control thread only. Compile out of normal builds. No profile, track,
// device ID, A/B assignment or raw samples in the diagnostic file.
class CallbackTraceWriter {
    CallbackTrace &queue;
    FILE *file=nullptr;
    void checkpoint(unsigned phase,unsigned clips,unsigned blocks){
        rusage u{};
        getrusage(RUSAGE_SELF,&u);
        const double cpu=u.ru_utime.tv_sec+u.ru_stime.tv_sec+
                         1e-6*(u.ru_utime.tv_usec+u.ru_stime.tv_usec);
        fprintf(file,"phase %u %llu %.6f %u %u\n",phase,
                static_cast<unsigned long long>(mach_absolute_time()),cpu,clips,blocks);
    }
public:
    explicit CallbackTraceWriter(CallbackTrace &q):queue(q){}
    // Only before AudioDeviceStart, with the producer stopped.
    void open(const char *directory,double rate){
        if(!directory || !*directory || file)return;
        std::string name=std::string(directory)+"/callback-XXXXXX";
        int fd=mkstemp(name.data());
        if(fd<0){perror("Contour timing file");return;}
        file=fdopen(fd,"w");
        if(!file){::close(fd);unlink(name.c_str());perror("Contour timing stream");return;}
        queue.dropped.store(0);
        // Touch the ring pages on the control thread.
        for(auto &row:queue.rows)row={};
        mach_timebase_info_data_t timebase{};
        mach_timebase_info(&timebase);
        fprintf(file,"clock %u %u rate %.9g\n",timebase.numer,timebase.denom,rate);
        checkpoint(2,0,0);
        queue.phase.store(2);
    }
    void drain(){
        if(!file)return;
        CallbackTrace::Row r{};
        for(unsigned i=0;i<CallbackTrace::capacity && queue.pop(r);++i){
            fprintf(file,"%llu %llu %llu %.9f %u %u %u %g %g\n",
                    static_cast<unsigned long long>(r.start),static_cast<unsigned long long>(r.end),
                    static_cast<unsigned long long>(r.deadline),r.sample,
                    r.frames,r.phase,r.flags,r.left,r.right);
        }
        if(fflush(file) || ferror(file)){
            queue.phase.store(0);
            fprintf(stderr,"Contour timing write failed. Discard this trace.\n");
            fclose(file);
            file=nullptr;
        }
    }
    // Only after the IOProc stops. Never reuse an incomplete capture.
    void finish(unsigned clips,unsigned blocks){
        queue.phase.store(0);
        if(file){
            checkpoint(0,clips,blocks);
            drain();
            if(file){
                fprintf(file,"dropped %u\n",queue.dropped.load());
                if(fclose(file))perror("Contour timing close");
                file=nullptr;
            }
        }
        queue.consumed.store(queue.written.load());
    }
};
