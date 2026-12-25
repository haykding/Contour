#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include "TruePeak.h"

// Stereo sample or true-peak protection after the wet/dry crossfade. All storage is
// reserved before playback. The delay and ceiling stay fixed for a session.
class LookaheadLimiter {
    TruePeakDetector detector,monitor;
    bool oversample=false;
    double maximumOutput=0;
    static constexpr int capacity=2048;
    static constexpr int mask=capacity-1;
    struct Frame { double left,right,gain; };
    struct Peak { double level; uint64_t time; };
    Frame history[capacity]{};
    Peak peaks[capacity]{};
    int first=0,end=0,index=0,delay=0;
    uint64_t time=0;
    double ceiling=1,release=0,envelope=1,sum=0,cycleSum=0;
public:
    // Allow for peaks between the 8x grid points and gain interpolation.
    static constexpr double guardDB=0.3;
    static int lookahead(double rate){return std::clamp(int(std::round(rate*.002)),1,capacity-2);}
    int latency() const {return delay+(oversample ? TruePeakDetector::delay : 0);}
    bool detectsTruePeak() const {return oversample;}
    simd_double2 inputPeaks() const {return detector.lastPeaks();}
    simd_double2 outputPeaks() const {return monitor.lastPeaks();}
    double outputPeak() const {return maximumOutput;}
    void prepare(double rate,double ceilingDB,bool truePeak=false){
        oversample=truePeak;
        maximumOutput=0;
        if(oversample){detector.prepare();monitor.prepare();}
        delay=lookahead(rate);
        ceiling=std::pow(10.,(std::clamp(ceilingDB,-3.,0.)-(oversample ? guardDB : 0))/20);
        release=-std::expm1(-1/(rate*.100));
        first=end=index=0;
        time=0;
        envelope=1;
        cycleSum=0;
        sum=delay;
        std::fill_n(history,delay,Frame{0,0,1});
    }
    double process(double &left,double &right){
        // The detector also returns the aligned original frame. No filtering
        // is applied to the audible path when the gain stays at unity.
        const double peak=oversample ? detector.push(left,right) : std::max(std::abs(left),std::abs(right));
        // Decreasing queue of peaks in the delayed frame and its future.
        // Each over-ceiling peak is inserted and removed at most once.
        if(first!=end && peaks[first].time+delay<time)first=(first+1)&mask;
        if(peak>ceiling){
            while(first!=end && peaks[(end-1)&mask].level<=peak)end=(end-1)&mask;
            peaks[end]={peak,time};
            end=(end+1)&mask;
        }
        ++time;
        const double target=first==end ? 1 : ceiling/peaks[first].level;
        envelope=std::min(target,envelope+(1-envelope)*release);
        // Smooth the attack over the lookahead. Every term in this average
        // includes the outgoing frame in its peak window.
        auto &slot=history[index];
        sum+=envelope-slot.gain;
        cycleSum+=envelope;
        const double delayedPeak=std::max(std::abs(slot.left),std::abs(slot.right));
        const double maximum=delayedPeak>ceiling ? ceiling/delayedPeak : 1;
        const double gain=std::clamp(sum/delay,0.,maximum);
        const auto old=slot;
        slot={left,right,envelope};
        if(++index==delay){
            // Rebase once per rotation to bound floating-point drift.
            index=0;
            sum=cycleSum;
            cycleSum=0;
        }
        left=old.left*gain;
        right=old.right*gain;
        if(oversample){
            // Measure the final Float32 stream, including gain modulation.
            double l=float(left),r=float(right);
            maximumOutput=std::max(maximumOutput,monitor.push(l,r));
        }
        return gain;
    }
};
