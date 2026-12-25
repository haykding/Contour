// Offline fit on the measurement's logarithmically spaced samples.
// Keep this out of the audio callback. Reuse the exact playback biquads.
#include <vector>
static int fitResponse(const double *hz,const double *db,int count,double rate,EQBand *out,int capacity,double low,double high,bool smart,const double *tolerance=nullptr,const int *noBoost=nullptr){
    while(count>0 && hz[count-1]>rate*.499) --count;
    if(count<3 || capacity<2) return 0;
    const double lo=std::max(low,hz[0]),hi=std::min(high,hz[count-1]);
    if(lo>=hi)return 0;
    std::vector<double> residual(db,db+count);
    bool cuts=std::all_of(db,db+count,[](double x){return x>=0;});
    // residual = achieved correction minus requested correction. Keep the
    // legacy score unchanged when no regional choices were made.
    auto error=[&](int i,double e){
        if(!tolerance)return e;
        return std::copysign(std::max(0.,fabs(e)-tolerance[i]),e);
    };
    auto cost=[&](int i,double e){
        double outside=error(i,e);
        double boost=noBoost && noBoost[i] ? std::max(0.,e-db[i]):0.;
        return outside*outside+16*boost*boost;
    };
    if(tolerance){
        bool inside=true;
        for(int i=0;i<count;++i)if(fabs(db[i])>tolerance[i]){inside=false;break;}
        if(inside)return 0;
    }
    auto apply=[&](EQBand b,double sign){
        auto f=design(b.kind,b.hz,b.gain,b.q,rate,0);
        for(int i=0;i<count;++i) residual[i]+=sign*response(f,hz[i],rate);
    };
    auto loss=[&](EQBand b){
        auto f=design(b.kind,b.hz,b.gain,b.q,rate,0);
        double sum=0;
        for(int i=0;i<count;++i){
            double e=residual[i]+response(f,hz[i],rate);
            sum+=cost(i,e);
        }
        return sum+.025*b.gain*b.gain;
    };
    auto refine=[&](EQBand b,double step){
        double best=loss(b);
        for(int pass=0;pass<5;pass++,step*=.55){
            for(int round=0;round<5;round++){
                double before=best;
                for(int param=0;param<3;param++){
                    for(int direction:{-1,1}){
                        EQBand trial=b;
                        double d=step*direction;
                        if(param==0) trial.gain=std::clamp(b.gain+d*6,-13.,cuts?0.:13.);
                        if(param==1) trial.hz=std::clamp(b.hz*exp(d/std::max(1.,b.q)),lo,hi);
                        if(param==2) trial.q=std::clamp(b.q*exp(d),b.kind ? .5:.3,b.kind ? (cuts?.707:.95):8.);
                        double score=loss(trial);
                        if(score<best){b=trial;best=score;}
                    }
                }
                if(before==best)break;
            }
        }
        return b;
    };
    // Fit the two ends first. Add peaks at the largest remaining errors.
    int n=0;
    auto append=[&](EQBand b){
        out[n++]=b;
        apply(b,1);
    };
    if(low<=hz[0])append(refine({std::clamp(75.,lo,hi),-db[0],.707,2},.36));
    if(high>=hz[count-1])append(refine({std::max(lo,hz[count-1]*.75),-db[count-1],.707,3},.36));
    while(n<capacity){
        // Keep out-of-range zero targets in the loss to suppress filter tails.
        int k=-1;
        auto priority=[&](int i){
            double e=error(i,residual[i]);
            return cuts ? e:fabs(e);
        };
        for(int i=0;i<count;i++){
            if(hz[i]<lo || hz[i]>hi)continue;
            if(k<0 || priority(i)>priority(k))k=i;
        }
        if(k<0)break;
        if(priority(k)<.35) break;
        EQBand best{hz[k],0,1,0};
        for(double q:{.7,2.,5.,8.}){
            auto b=refine({hz[k],std::clamp(-residual[k],-13.,13.),q,0},.3);
            if(loss(b)<loss(best))best=b;
        }
        if(fabs(best.gain)<.05)break;
        if(smart){
            // Stop when the next peak buys less than 0.02 dB RMS in range.
            auto filter=design(best.kind,best.hz,best.gain,best.q,rate,0);
            double before=0,after=0;
            int points=0;
            for(int i=0;i<count;i++)if(hz[i]>=lo && hz[i]<=hi){
                double e=residual[i],next=e+response(filter,hz[i],rate);
                before+=cost(i,e); after+=cost(i,next); ++points;
            }
            if(!points || sqrt(before/points)-sqrt(after/points)<.02)break;
        }
        append(best);
        if(n%4==0) for(int i=0;i<n;i++){
            apply(out[i],-1);
            out[i]=refine(out[i],.15);
            apply(out[i],1);
        }
    }
    // Refit in context, accounting for the overlap of neighboring filters.
    for(double step:{.18,.12,.08,.05,.03}){
        for(int i=0;i<n;i++){
            apply(out[i],-1);
            out[i]=refine(out[i],step);
            apply(out[i],1);
        }
    }
    std::sort(out,out+n,[](EQBand a,EQBand b){return a.hz<b.hz;});
    return n;
}

int fitFlat(const double *hz,const double *db,int count,double rate,EQBand *out,int capacity,double low,double high){
    return fitResponse(hz,db,count,rate,out,capacity,low,high,false);
}
int fitSmart(const double *hz,const double *db,int count,double rate,EQBand *out,int capacity,double low,double high){
    return fitResponse(hz,db,count,rate,out,capacity,low,high,true);
}

int fitRegional(const double *hz,const double *db,int count,double rate,EQBand *out,int capacity,double low,double high,int smart,const double *tolerance,const int *noBoost){
    return fitResponse(hz,db,count,rate,out,capacity,low,high,smart!=0,tolerance,noBoost);
}

// Enforce a peak limit on the actual cascade. Search the whole digital band,
// including DC and Nyquist, and refine the local maxima between grid points.
static std::pair<double,double> peakOf(const EQBand *bands,int n,double rate,double direction){
    std::vector<Filter> filters;
    std::vector<double> xs{0,rate/2};
    for(int i=0;i<n;i++){
        auto b=bands[i];
        filters.push_back(design(b.kind,b.hz,b.gain,b.q,rate,0));
        xs.push_back(b.hz);
    }
    for(int j=0;j<=2048;j++){
        double x=j/2048.;
        xs.push_back(rate*.5*x*x);
    }
    std::sort(xs.begin(),xs.end());
    auto db=[&](double hz){
        double sum=0;
        for(auto f:filters) sum+=response(f,hz,rate);
        return direction*sum;
    };
    std::vector<double> ys;
    std::pair<double,double> peak{-1e9,0};
    for(double x:xs){
        ys.push_back(db(x));
        peak=std::max(peak,std::make_pair(ys.back(),x));
    }
    for(size_t i=1;i+1<xs.size();i++){
        if(ys[i]<ys[i-1] || ys[i]<=ys[i+1] || ys[i]<peak.first-.5)continue;
        double lo=xs[i-1],hi=xs[i+1];
        for(int k=0;k<20;k++){
            double x=(2*lo+hi)/3,y=(lo+2*hi)/3;
            if(db(x)>db(y))hi=y;else lo=x;
        }
        double x=(lo+hi)/2;
        peak=std::max(peak,std::make_pair(db(x),x));
    }
    return peak;
}

// A negative cut means the original boost-only policy. Constrain the actual
// cascade in both directions because correcting one extreme can move the other.
void limitFit(EQBand *bands,int count,double rate,double boost,double cut){
    if(count<=0)return;
    if(boost==0 || cut==0){
        for(int i=0;i<count;i++){
            auto &b=bands[i];
            if(boost==0)b.gain=std::min(0.,b.gain);
            if(cut==0)b.gain=std::max(0.,b.gain);
            if(b.kind)b.q=std::min(.707,b.q);
        }
        if(boost==0 && cut<=0)return;
    }
    for(int step=0;step<48;step++){
        double direction=1,limit=boost;
        auto [peak,hz]=peakOf(bands,count,rate,1);
        if(cut>=0){
            auto trough=peakOf(bands,count,rate,-1);
            if(trough.first-cut>peak-boost){
                direction=-1;limit=cut;peak=trough.first;hz=trough.second;
            }
        }
        if(peak<=limit+1e-8)return;
        int which=-1;
        double best=0;
        for(int i=0;i<count;i++){
            auto b=bands[i];
            double g=direction*response(design(b.kind,b.hz,b.gain,b.q,rate,0),hz,rate);
            if(g>best){best=g;which=i;}
        }
        if(which<0)break;
        auto &b=bands[which];
        b.gain*=std::max(0.,1.-(peak-limit+.003)/best);
    }
    // Conservative fallback for strongly overlapping filters. Monotonic
    // shelves and peaking filters cannot exceed their individual gains.
    double positive=0,negative=0;
    for(int i=0;i<count;i++){
        if(bands[i].gain>0)positive+=bands[i].gain;
        else negative-=bands[i].gain;
    }
    for(int i=0;i<count;i++){
        auto &b=bands[i];
        if(b.kind)b.q=std::min(.707,b.q);
        if(b.gain>0 && positive>boost)b.gain*=boost/positive;
        if(b.gain<0 && cut>=0 && negative>cut)b.gain*=cut/negative;
    }
}
