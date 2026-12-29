#pragma once
#include "Audio.h"
#include "AudioExchange.h"
#include "Limiter.h"

// One render producer and one UI reader. Changing generation discards old
// snapshots without touching audio-owned state from the UI thread.
class StereoLevels {
    struct Power {simd_double2 pre{},post{};};
    std::atomic<unsigned> request{0},interval{0};
    Latest<LevelReading> snapshots;
    LevelReading reading{};
    unsigned currentInterval=0;
    TruePeakDetector input,output;
    Power history[30]{},partial{};
    int hop=480,frames=0,index=0,count=0;

    static void channel(ChannelLevel &v,double sample,double tp,double unclamped){
        v.peak=std::max(v.peak,std::abs(sample));
        v.truePeak=std::max(v.truePeak,std::max(std::abs(sample),tp));
        v.maximum=std::max(v.maximum,v.truePeak);
        if(std::abs(unclamped)>1)v.overload=1;
    }
    void finishPower(){
        history[index]=partial;
        index=(index+1)%30;
        count=std::min(30,count+1);
        frames=0;
        partial={};
        // Re-sum 30 small bins to avoid long-term cancellation error.
        Power total{};
        for(int i=0;i<count;i++){total.pre+=history[i].pre;total.post+=history[i].post;}
        double n=hop*count;
        reading.pre.left.power=total.pre.x/n;
        reading.pre.right.power=total.pre.y/n;
        reading.post.left.power=total.post.x/n;
        reading.post.right.power=total.post.y/n;
    }
public:
    void enable(bool on){
        const unsigned old=request.load();
        if(bool(old&1)!=on)request.store((old+2u) ^ 1u);
    }
    void reset(){request.fetch_add(2);}
    void prepare(double rate){
        hop=std::max(1,int(std::round(rate/100)));
        input.prepare();output.prepare();
        reset();
    }
    unsigned activeGeneration() const {return reading.generation;}
    unsigned generation() const { return request.load(std::memory_order_relaxed); }
    bool begin(){
        const unsigned id=request.load(std::memory_order_relaxed);
        if(!(id&1))return false;
        const unsigned tick=interval.load(std::memory_order_relaxed);
        if(id!=reading.generation){
            reading={};
            reading.generation=id;
            reading.gain=1;
            count=index=frames=0;
            partial={};
            input.clear();output.clear();
        }
        if(tick!=currentInterval){
            currentInterval=tick;
            for(auto *v:{&reading.pre.left,&reading.pre.right,&reading.post.left,&reading.post.right})
                v->peak=v->truePeak=0;
            reading.gain=1;
        }
        return true;
    }
    void add(double l,double r,double outL,double outR,double rawL,double rawR,double gain,const LookaheadLimiter *limiter){
        simd_double2 before{l,r},after{outL,outR},a,b;
        if(limiter && limiter->detectsTruePeak()){
            a=limiter->inputPeaks();
            b=limiter->outputPeaks();
        }else{
            // Interpolate copies only. No extra latency on the playback path.
            input.push(l,r);output.push(outL,outR);
            a=input.lastPeaks();b=output.lastPeaks();
        }
        channel(reading.pre.left,before.x,a.x,before.x);
        channel(reading.pre.right,before.y,a.y,before.y);
        channel(reading.post.left,after.x,b.x,rawL);
        channel(reading.post.right,after.y,b.y,rawR);
        reading.gain=std::min(reading.gain,gain);
        partial.pre+=before*before;
        partial.post+=after*after;
        if(++frames==hop)finishPower();
    }
    void publish(){snapshots.publish(reading);}
    bool read(LevelReading &out){
        if(!snapshots.take())return false;
        const auto &value=snapshots.value();
        if(value.generation!=request.load() || !(value.generation&1))return false;
        out=value;
        interval.fetch_add(1);
        return true;
    }
};

// Independent consumer for the signal path. The Personal inspector can read
// StereoLevels concurrently without shortening these peak windows.
class PathLevels {
    Latest<PathReading> snapshots;
    std::atomic<unsigned> interval{0};
    unsigned current=0;
public:
    PathReading peaks{};
    void begin(unsigned generation,bool dry){
        unsigned tick=interval.load(std::memory_order_relaxed);
        if(tick!=current || generation!=peaks.generation || dry!=peaks.dry){
            peaks={};
            peaks.gain=1;
            peaks.generation=generation;
            peaks.dry=dry;
            current=tick;
        }
    }
    static void add(PathPair &p,double l,double r){
        p.left=std::max(p.left,std::abs(l));
        p.right=std::max(p.right,std::abs(r));
    }
    void publish(){snapshots.publish(peaks);}
    bool read(PathReading &out,unsigned generation){
        if(!snapshots.take())return false;
        auto &value=snapshots.value();
        if(!(generation&1) || value.generation!=generation)return false;
        out=value;
        interval.fetch_add(1,std::memory_order_relaxed);
        return true;
    }
};
