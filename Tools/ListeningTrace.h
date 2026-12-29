// Offline only. The benchmark is single-threaded. Mach task counters bracket
// the clock reads as well as render(), so a switch is corroborating evidence,
// not an exact timestamp or proof of what displaced the thread.
#pragma once
#include <mach/mach.h>
#include <vector>

static task_events_info_data_t events(){
    task_events_info_data_t e{};
    mach_msg_type_number_t n=TASK_EVENTS_INFO_COUNT;
    auto result=task_info(mach_task_self(),TASK_EVENTS_INFO,(task_info_t)&e,&n);
    assert(result==KERN_SUCCESS);
    return e;
}

struct Trace {
    double wall,cpu;
    int switches,faults,pageins;
    unsigned frames;
    bool fading;
    double startLag,wakeLag;
};

static void report(const std::vector<Trace>& rows,int rate){
    for(unsigned size:{64,128,256}){
        const double budget=size*1e6/rate;
        for(bool fade:{false,true}){
            std::vector<double> cpu,wall;
            int late=0,switched=0,over=0;
            for(size_t i=0;i<rows.size();++i){
                const auto &r=rows[i];
                if(r.frames!=size || r.fading!=fade)continue;
                cpu.push_back(r.cpu);
                wall.push_back(r.wall);
                switched+=r.switches>0;
                over+=r.cpu>=budget;
                if(r.wall>=budget){
                    ++late;
                    printf("miss i=%zu frames=%u fade=%d wall_us=%.3f cpu_us=%.3f csw=%d faults=%d pageins=%d\n",
                           i,size,fade,r.wall,r.cpu,r.switches,r.faults,r.pageins);
                }
            }
            if(cpu.empty())continue;
            std::sort(cpu.begin(),cpu.end());
            std::sort(wall.begin(),wall.end());
            auto n=cpu.size();
            printf("trace frames=%u fade=%d n=%zu budget_us=%.3f cpu50_us=%.3f cpu99_us=%.3f cpuMax_us=%.3f wall99_us=%.3f wallMax_us=%.3f switched=%d late=%d cpuOver=%d\n",
                   size,fade,n,budget,cpu[n/2],cpu[n*99/100],cpu.back(),wall[n*99/100],wall.back(),switched,late,over);
        }
    }
}

static void reportPacing(const std::vector<Trace>& rows,int rate,int skipped){
    std::vector<double> lag, wake, setup;
    int wokeLate=0,setupLate=0,runLate=0,overCPU=0,switched=0;
    int lateStart=0,lateEnd=0;
    for(size_t i=0;i<rows.size();++i){
        const auto &r=rows[i];
        const double budget=r.frames*1e6/rate;
        if(r.startLag+r.wall>=budget){
            // Mutually exclusive stage at which the deadline was crossed.
            // A long wall interval may include preemption or probe overhead.
            if(r.wakeLag>=budget)++wokeLate;
            else if(r.startLag>=budget)++setupLate;
            else ++runLate;
            overCPU+=r.cpu>=budget;
            switched+=r.switches>0;
            printf("lateEnd i=%zu fade=%d lag_us=%.3f wall_us=%.3f cpu_us=%.3f csw=%d faults=%d pageins=%d wake_us=%.3f setup_us=%.3f\n",
                   i,r.fading,r.startLag,r.wall,r.cpu,r.switches,r.faults,r.pageins,r.wakeLag,r.startLag-r.wakeLag);
        }
        wake.push_back(r.wakeLag);
        setup.push_back(r.startLag-r.wakeLag);
        lag.push_back(r.startLag);
        lateStart+=r.startLag>=budget;
        lateEnd+=r.startLag+r.wall>=budget;
    }
    std::sort(lag.begin(),lag.end());
    std::sort(wake.begin(),wake.end());
    std::sort(setup.begin(),setup.end());
    const auto p99=lag.size()*99/100;
    printf("deadline wake=%d setup=%d render=%d cpuOver=%d switched=%d wake99_us=%.3f setup99_us=%.3f\n",
           wokeLate,setupLate,runLate,overCPU,switched,wake[p99],setup[p99]);
    printf("paced n=%zu start50_us=%.3f start99_us=%.3f startMax_us=%.3f lateStart=%d lateEnd=%d skipped=%d\n",
           lag.size(),lag[lag.size()/2],lag[lag.size()*99/100],lag.back(),lateStart,lateEnd,skipped);
}
