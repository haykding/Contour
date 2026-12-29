// Exercise the actual Core Audio callback without opening any devices.
#include "Audio.mm"
#include <cassert>
static void checkLimiter(){
    LookaheadLimiter test;
    for(int rate:{32000,44100,48000,96000,192000,384000,768000}){
        for(double db:{0.,-.5,-3.}){
            test.prepare(rate,db);
            const int delay=test.latency();
            assert(delay==std::lround(rate*.002));
            const double ceiling=pow(10.,db/20);
            double previous=1;
            for(int i=0;i<=rate;i++){
                double l=.25,r=i==2*delay ? -4. : .125;
                double g=test.process(l,r);
                if(i<delay)assert(l==0 && r==0);
                else if(i<2*delay)assert(l==.25 && r==.125 && g==1);
                else if(i<3*delay){
                    assert(g<=previous && previous-g<=1./delay+1e-10);
                    assert(l==.25*g && r==.125*g);
                }else if(i==3*delay){
                    assert(fabs(r+ceiling)<1e-10 && fabs(l*16+r)<1e-12);
                }else assert(g>=previous-1e-12);
                if(i==rate)assert(g>.9999);
                previous=g;
            }
            test.prepare(rate,db);
            for(int i=0;i<rate/2;i++){
                // Dense bursts, decreasing peaks and queue wrap-around.
                double l=5.-4.*(i%(delay+4))/(delay+4),r=-.3*l;
                test.process(l,r);
                assert(std::isfinite(l) && fabs(l)<=ceiling+1e-10 && fabs(r+.3*l)<1e-10);
                if(i<delay)assert(l==0);
            }
        }
    }
    printf("PASS: limiter delay, stereo link, lookahead ramp, release, reset and sample ceiling.\n");
}
static void checkTruePeak(){
    LookaheadLimiter sample,tp;
    for(int rate:{32000,44100,48000,96000,192000}){
        sample.prepare(rate,-1);
        tp.prepare(rate,-1,true);
        assert(tp.latency()==sample.latency()+truePeakDelayFrames());
        assert(tp.outputPeak()==0);
        // A quarter-rate sine at 45 degrees has peaks 3.01 dB above its samples.
        double sampleMax=0,tpMax=0;
        for(int i=0;i<rate/2;i++){
            double a=std::clamp(std::min(i,rate/2-i)/512.,0.,1.);
            double r=(i%4<2 ? .85:-.85)*a,l=-r*.25;
            double x=l,y=r;
            sample.process(x,y);
            tp.process(l,r);
            assert(fabs(l+r*.25)<1e-12);
            if(i>rate/4){
                sampleMax=std::max(sampleMax,std::abs(y));
                tpMax=std::max(tpMax,std::abs(r));
            }
        }
        assert(sampleMax==.85 && sampleMax*sqrt(2.)>1.19);
        assert(fabs(20*log10(tpMax*sqrt(2.))+1.3)<.03);
        assert(fabs(20*log10(tp.outputPeak())+1.3)<.03);
        tp.prepare(rate,-1,true);
        assert(tp.outputPeak()==0);
        for(int i=0;i<tp.latency()+500;i++){
            double x=i==0 ? .1:0,y=0;
            assert(tp.process(x,y)==1);
            assert(x==(i==tp.latency() ? .1:0) && y==0);
        }
        tp.prepare(rate,-1,false);
        assert(tp.latency()==sample.latency() && tp.outputPeak()==0);
    }
    printf("PASS: 8x intersample detection, original sample alignment, stereo gain and reset.\n");
}
static void checkInspect(){
    constexpr int frames=128;
    float src[frames*2],dst[frames*2];
    AudioBufferList in{1,{{2,sizeof src,src}}},out{1,{{2,sizeof dst,dst}}};
    auto block=[&]{render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);};
    current.gain=1;
    for(int rate:{32000,44100,48000,96000,192000}){
        match.prepare(rate);
        for(int i=0;i<frames;i++){
            src[2*i]=.25f;
            src[2*i+1]=0;
        }
        setFrequencyInspect(1000,4,rate);
        block();
        assert(inspection.mix==frames && fabs(dst[0]-.25)<.001);
        const int ramp=std::lround(.012*rate);
        for(int n=frames;n<ramp;n+=frames)block();
        assert(inspection.mix==ramp);
        const auto filter=inspection.active.filter;
        assert(fabs(response(filter,1000,rate)+3)<1e-6);
        assert(response(filter,100,rate)<-30 && response(filter,8000,rate)<-30);
        // The half-power bandwidth in the bilinear-transform frequency domain.
        auto warped=[&](double ratio){return atan(tan(M_PI*1000/rate)*ratio)*rate/M_PI;};
        for(double sign:{-1.,1.})assert(fabs(response(filter,warped(sqrt(1+.125*.125)+sign*.125),rate)+6.0103)<.0001);
        for(int n=0;n<rate/10;n+=frames)block();
        for(float v:dst)assert(fabs(v)<1e-6);
        for(int n=0;n<rate/10;n+=frames){
            for(int i=0;i<frames;i++)src[2*i]=.25*sin(2*M_PI*1000*(n+i)/rate);
            block();
        }
        for(int i=0;i<frames;i++){
            assert(fabs(dst[2*i]-.70794578*src[2*i])<1e-6);
            assert(dst[2*i+1]==0);
        }
        setFrequencyInspect(0,0,0);
        block();
        assert(inspection.mix==ramp-frames);
        setFrequencyInspect(55,1,rate);
        block();
        setFrequencyInspect(0,0,0);
        for(int n=0;n<2*ramp;n+=frames)block();
        assert(!inspection.mix && !inspection.pending.frames && !memcmp(src,dst,sizeof src));
    }
    printf("PASS: Inspect center, Q, rejection, stereo isolation, fades, rapid retrigger and exact restoration.\n");
}
static void checkLevels(){
    constexpr int frames=480;
    float src[2*frames],dst[2*frames],baseline[2*frames];
    AudioBufferList in{1,{{2,sizeof src,src}}},out{1,{{2,sizeof dst,dst}}};
    auto block=[&]{render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);};
    LevelReading value{};
    match.prepare(48000);
    current.gain=1;
    for(int i=0;i<frames;i++){
        src[i*2]=.5*sin(2*M_PI*i/48);
        src[i*2+1]=.125*cos(2*M_PI*i/48);
    }
    for(int mode:{0,1,2}){
        limiting=mode!=0;
        for(int enabled:{0,1}){
            enableLevels(enabled);
            levels.prepare(48000);
            limiter.prepare(48000,-.5,mode==2);
            for(int j=0;j<35;j++)block();
            if(!enabled){
                memcpy(baseline,dst,sizeof dst);
                assert(!readLevels(&value));
                continue;
            }
            assert(memcmp(baseline,dst,sizeof dst)==0);
            assert(readLevels(&value));
            for(auto side:{value.pre,value.post}){
                assert(fabs(side.left.peak-.5)<1e-6 && fabs(side.right.peak-.125)<1e-6);
                assert(fabs(side.left.power-.125)<1e-6 && fabs(side.right.power-.0078125)<1e-6);
                assert(!side.left.overload && !side.right.overload);
            }
        }
    }
    // Inter-sample overload on the right, with neither sample exceeding unity.
    for(int i=0;i<frames;i++){src[2*i]=0;src[2*i+1]=i%4<2 ? .85f:-.85f;}
    resetLevels();
    for(int j=0;j<50;j++)block();
    assert(readLevels(&value) && value.pre.right.maximum>1.18 && !value.pre.right.overload);
    assert(value.post.right.maximum<1 && value.gain<.9 && value.pre.left.maximum<.51);
    memset(src,0,sizeof src);
    for(int j=0;j<40;j++)block();
    assert(readLevels(&value) && value.pre.right.maximum>1 && value.pre.right.power==0);
    resetLevels();block();
    assert(readLevels(&value) && !value.pre.right.maximum && !value.post.right.maximum);
    limiting=false;
    src[0]=1.25;block();src[0]=0;block();
    assert(readLevels(&value) && value.pre.left.overload && value.post.left.overload);
    assert(value.pre.left.peak==1.25 && value.post.left.peak==1 && !value.post.right.overload);
    block();resetLevels();assert(!readLevels(&value));
    enableLevels(0);block();assert(!readLevels(&value));
    blocks=0;clips=0;maximumTP=0;minimumGain=1;meter();
    puts("PASS: stereo peak, RMS, true peak, pre/post overload, reset, gain reduction and bit-identical output.");
}
static void checkCrossfeed(){
    assert(!makeCrossfeed(.31,700,.25,48000).feed);
    for(int rate:{32000,44100,48000,96000,192000,768000}){
        for(double delay:{0.,.25,.5}){
            CrossfeedState a{},b{},mono{};
            a.mix=b.mix=mono.mix=makeCrossfeed(.3,700,delay,rate);
            double sum=0;
            for(int i=0;i<rate/30;i++){
                double x=i==0 ? 1:0,l=x,r=0,u=0,v=x;
                a.process(l,r);
                b.process(u,v);
                assert(l==v && r==u && fabs(l+r-x)<1e-12);
                if(i<lround(delay*.001*rate))assert(r==0);
                if(i==lround(delay*.001*rate))assert(r>0);
                sum+=r;
                double s=i<1000 ? sin(.03*i):0,t=s;
                mono.process(s,t);
                assert(s==t && (i<1000 ? s==sin(.03*i):s==0));
            }
            assert(fabs(sum-.3)<1e-10);
            for(int hz:{100,700,5000}){
                CrossfeedState test{};
                test.mix=a.mix;
                double direct=0,cross=0;
                for(int i=0;i<rate/5;i++){
                    double l=sin(2*M_PI*hz*i/rate),r=0;
                    test.process(l,r);
                    if(i>=rate/10){direct+=l*l;cross+=r*r;}
                }
                auto result=mixResponse(test.mix,hz,rate);
                assert(fabs(result.powerDB-10*log10((direct+cross)*20/rate))<1e-8);
                assert(fabs(result.peakDB-20*log10((sqrt(direct)+sqrt(cross))*sqrt(20./rate)))<1e-8);
            }
        }
    }
    printf("PASS: crossfeed symmetry, delay, mono, silence, stereo power and headroom.\n");
}
// Verify each vector lane against the ordinary scalar cascade, including
// channel-specific sections, empty banks and recursive tails.
static void checkStereoBanks(){
    double maxErr=0;

    for(int rate:{44100,48000,96000,192000})for(int n:{0,1,20,32,51})for(bool split:{false,true}){
        Bank ref{}; StereoBank candidate{};
        ref.gain=candidate.gain=.37;
        ref.n=candidate.n=n;
        ref.split=candidate.split=n/2;
        for(int i=0;i<n;i++){
            auto f=design(i%4,50+i*230, (i%5)-2., i%2 ? 3:0.707,rate,split ? i%3:0);
            ref.f[i]=candidate.f[i]=f;
        }
        for(int i=0;i<16384;++i){
            double l=i<8192 ? .3*sin(.031*i):0,r=i<8192 ? .55*cos(.217*i):0;
            simd_double2 eq;
            auto y=candidate.run(l,r,i%2 ? &eq:nullptr);
            double el,er;
            double a=ref.run(l,0,&el),b=ref.run(r,1,&er);
            const double out[]={a,b},tap[]={el,er};
            assert(!memcmp(&y,out,sizeof out));
            if(i%2)assert(!memcmp(&eq,tap,sizeof tap));
            assert(std::isfinite(y.x)&&std::isfinite(y.y));
            maxErr=std::max({maxErr,fabs(a-y.x),fabs(b-y.y)});
        }
    }
    assert(maxErr<1e-10);
    printf("PASS: stereo playback and ABX banks bit-identical to scalar, 655360 frames, max absolute error %.12g.\n",maxErr);
}
static void checkListening(){
    checkStereoBanks();
    float x[2048]{},y[2048]{};
    AudioBufferList in{1,{{2,sizeof x,x}}},out{1,{{2,sizeof y,y}}};
    auto block=[&](unsigned n=1024){
        in.mBuffers[0].mDataByteSize=out.mBuffers[0].mDataByteSize=n*8;
        render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);
    };
    for(int rate:{44100,48000,96000})for(int mode:{0,1,2})for(bool dry:{false,true}){
        limiting=mode!=0;
        limiter.prepare(rate,-1,mode==2);
        match.prepare(rate);
        configureStereoEQ(nullptr,0,0,-6,1,{});
        setMatchedBypass(dry);
        for(int i=0;i<20;i++)block();
        x[0]=.25;block();x[0]=0;
        int delay=protectionFrames(rate,mode,mode==2);
        for(int i=0;i<1024;i++){
            double expected=i==delay ? (dry?.1252968:.25):0;
            assert(fabs(y[i*2]-expected)<1e-6 && y[i*2+1]==0);
        }
        printf("PASS: %d mode %d bypass %d impulse %d frames %.3f ms\n",rate,mode,dry,delay,1000.*delay/rate);
    }
    setMatchedBypass(false);
    limiting=false;
    match.prepare(48000);
    auto f=design(0,70,6,8,48000,0);
    auto mix=makeCrossfeed(.3,700,.5,48000);
    configureStereoEQ(&f,1,-6,-6,1,mix);
    block();block();
    // A high-Q transient must survive all identical selections sample for sample.
    beginBlind(&f,1,-6,mix,&f,1,-6,mix);
    block();
    Bank ref{};
    ref.f[0]=f;ref.n=1;ref.gain=pow(10.,-6./20);
    ref.crossfeed.mix=mix;
    // Advance the reference by the same silent warm-up block.
    for(int i=0;i<1024;i++){
        double l=ref.run(0,0),r=ref.run(0,1);
        ref.crossfeed.process(l,r);
    }
    for(int i=0;i<12;i++){
        unsigned token=selectBlind(i%2);
        for(int j=0;j<8;j++){
            x[0]=j==0 ? .4:0;
            block(64);
            assert((settledBlind()==token)==(j==7));
            for(int k=0;k<64;k++){
                double l=ref.run(x[2*k],0),r=ref.run(0,1);
                ref.crossfeed.process(l,r);
                assert(float(l)==y[2*k] && float(r)==y[2*k+1]);
            }
        }
    }
    endBlind();block();
    configureEQ(nullptr,0,0,0,1);
    std::fill_n(x,2048,.25f);block();block();
    beginBlind(nullptr,0,0,{},nullptr,0,-6,{});
    block();
    selectBlind(1);block(128);
    for(int i=0;i<128;i++)assert(fabs(y[2*i]-.25*(1+(pow(10.,-.3)-1)*(i+1)/512.))<1e-7);
    endBlind();block(512);assert(!blind.active && y[1022]==.25f);
    limiting=true;limiter.prepare(48000,-1,true);
    beginBlind(nullptr,0,18,{},nullptr,0,18,{});
    block();block();assert(blindProtection());
    for(int b:{0,1,1,0}){
        auto token=selectBlind(b);
        block(676);assert(settledBlind()!=token);
        block(1);assert(settledBlind()==token);
    }
    endBlind();block();
    printf("PASS: warm identical ABX, crossfeed, equal ramps, mid-switch cancel, protection flag and delayed receipt.\n");
}
int main(){
    checkCrossfeed();
    // Each toggle creates a fresh aggregate that must start without a playing source.
    @autoreleasepool {
        NSDictionary *previous=nil;
        for(int i=0;i<10;i++){
            NSString *tapUID=NSUUID.UUID.UUIDString;
            NSDictionary *config=monitorConfig(@"output",tapUID);
            assert([config[@kAudioAggregateDeviceTapAutoStartKey] isEqual:@NO]);
            assert(![config[@"uid"] isEqual:previous[@"uid"]]);
            assert([config[@"taps"][0][@"uid"] isEqual:tapUID]);
            previous=config;
        }
    }

    checkInspect();
    checkLevels();
    checkLimiter();
    checkTruePeak();
    // Table 2 anchors and a midpoint in log frequency.
    assert(fabs(programmeDB(1000*pow(10.,-1.7))+13.4)<1e-9);
    assert(fabs(programmeDB(1000)+.1)<1e-9);
    assert(fabs(programmeDB(1000*pow(10.,.05))+.2)<1e-9);
    assert(fabs(programmeDB(10000)+11.9)<1e-9);
    assert(fabs(programmeDB(1000*pow(10.,1.3))+21.6)<1e-9);
    // Compare the frequency-domain weights with settled K-filtered tones.
    for(int rate:{32000,44100,48000,96000,192000}){
        for(double hz:{100.,1000.,10000.}){
            double weight=0,total=0;
            iecReferenceWeights(&hz,1,rate,&weight);
            LoudnessMatch ref;
            ref.prepare(rate);
            for(int i=0;i<rate;i++){
                double e=ref.energy(sin(2*M_PI*hz*i/rate),0);
                if(i>=rate/2)total+=e;
            }
            double level=hz==100 ? -.9:hz==1000 ? -.1:-11.9;
            assert(fabs(weight-4*total/rate*pow(10.,level/10))<1e-7);
        }
    }
    // Reference S readings from FFmpeg ebur128 at t=4.0, stereo.
    for(int rate:{32000,44100,48000,96000,192000}){
        match.prepare(rate);
        for(int i=0;i<4*rate;i++){
            double t=2*M_PI*i/rate;
            double l=.12*sin(63*t)+.06*sin(1000*t),r=.08*sin(4000*t);
            match.sample(l,l*.5,0);match.sample(r,r*.5,1);
            match.finishFrame();
        }
        auto result=match.reading;
        printf("%d Hz %.3f LUFS, compensation %.3f dB\n",rate,result.dryLUFS,result.gainDB);
        if(result.mode!=2 || fabs(result.dryLUFS+(rate>=96000?19.3:19.2))>.055 ||
           fabs(result.gainDB+6.0206)>.0001 || fabs(result.wetLUFS-result.dryLUFS-result.gainDB)>.0001)return 1;
    }
    match.prepare(48000);
    float src[1920],dst[1920];
    for(int i=0;i<960;i++)src[i*2]=src[i*2+1]=0.2*sin(2*M_PI*i/48);
    AudioBufferList input{1,{{2,sizeof src,src}}},output{1,{{2,sizeof dst,dst}}};
    auto run=[&]{ render(0,nullptr,&input,nullptr,&output,nullptr,nullptr); };
    configureEQ(nullptr,0,0,0,0);run();run();
    for(int i=0;i<1920;i++)assert(src[i]==dst[i]);
    // Use a bin-centered stereo signal. Opposite phase must not cancel.
    float spectrumBins[320];
    enableSpectrum(1);
    for(int block=0;block<12;block++){
        for(int i=0;i<960;i++){
            src[2*i]=.5f*sin(2*M_PI*(i+960*block)*171/8192);
            src[2*i+1]=-src[2*i];
        }
        run();
        for(int i=0;i<1920;i++)if(src[i]!=dst[i])return 11;
    }
    if(!readSpectrum(spectrumBins,320,48000,23952))return 12;
    auto strongest=std::max_element(spectrumBins,spectrumBins+320);
    double found=10*pow(2395.2,(strongest-spectrumBins)/319.);
    printf("Spectrum peak %.1f Hz at %.3f dBFS\n",found,*strongest);
    if(fabs(found-1002)>16 || fabs(*strongest+6.0206)>.01)return 13;
    if(readSpectrum(spectrumBins,320,48000,23952))return 14;
    std::fill_n(src,1920,0.f);
    for(int j=0;j<10;j++)run();
    if(!readSpectrum(spectrumBins,320,48000,23952))return 15;
    for(float x:spectrumBins)if(!std::isfinite(x) || x>-90)return 16;
    enableSpectrum(0);run();
    if(readSpectrum(spectrumBins,320,48000,23952))return 17;
    for(int i=0;i<960;i++)src[i*2]=src[i*2+1]=0.2*sin(2*M_PI*i/48);
    blocks=0;run();run();
    Filter band=design(0,1000,6,1,48000,1);
    configureEQ(&band,1,-6,0,0);run();run();
    for(int i=0;i<1920;i+=2){
        assert(fabs(dst[i]-src[i])<1e-5);
        assert(fabs(dst[i+1]-src[i+1]*pow(10.,-6./20))<1e-5);
    }
    assert(health()==1 && meter()>0);
    assert(meter()==0 && renderedBlocks()==4);
    src[0]=NAN;src[3]=INFINITY;run();
    for(float sample:dst) assert(std::isfinite(sample));
    src[0]=0;src[3]=src[2]; // Restore both sine channels after the invalid-input test.
    // Compare the actual time-domain output of all 37 slots against their product.
    Filter chain[37];
    for(int i=0;i<37;i++) chain[i]=design(0,1000,0.2,1,48000,0);
    configureEQ(chain,37,-7.4,-6,0);run();run();run();
    assert(current.n==37);
    for(int i=0;i<1920;i+=2)assert(fabs(dst[i]-src[i])<0.0001);
    // Switch a stereo EQ to an attenuated dry signal and back without
    // stopping the callback. Verify the dry path and both ends of the fade.
    setMatchedBypass(1);run();
    if(current.n!=37 || dryMix!=512 || fade)return 2;
    for(int i=0;i<1920;i++){
        const double mix=std::min(1.,(i/2+1)/512.);
        assert(fabs(dst[i]-src[i]*(1+mix*(pow(10.,-6./20)-1)))<1e-4);
    }
    setMatchedBypass(0);
    configureEQ(chain,20,-4,0,0);run();run();
    assert(current.n==20 && fade==0);
    for(int i=0;i<1920;i++)assert(fabs(dst[i]-src[i])<1e-4);
    // Bypass must track the *inaudible* wet path and its stereo power.
    configureEQ(&band,1,-6,-10,0);setMatchedBypass(1);
    for(int i=0;i<165;i++)run();
    double expected=sqrt((1+pow(10.,-.6))/2);
    if(matchReading().mode!=2 || fabs(match.gain-expected)>.0001)return 3;
    for(int i=0;i<1920;i++)if(fabs(dst[i]-expected*src[i])>1e-5)return 4;
    double last=match.gain;
    std::fill_n(src,1920,0.f);
    for(int i=0;i<175;i++)run();
    if(matchReading().mode!=3 || fabs(match.gain-last)>.0001)return 5;
    for(int i=0;i<960;i++)src[i*2]=src[i*2+1]=.15*sin(2*M_PI*i/480);
    for(int i=0;i<170;i++)run();
    if(fabs(match.gain-sqrt((1+pow(10.,response(band,100,48000)/10))/2)*pow(10.,-.3))>.0001)return 6;
    configureEQ(nullptr,0,6,0,0);run();
    if(match.count!=0)return 7;
    for(int i=0;i<165;i++)run();
    if(match.gain!=1)return 8;
    setMatchedBypass(0);run();
    printf("PASS: live match, bypass tracking, silence, tone changes, reset and unity ceiling.\n");
    // IEC mode ignores program changes, including silence, for longer than
    // the adaptive window. An edit while dry must ramp to the new offset.
    configureEQ(&band,1,-6,-4.25,1);setMatchedBypass(1);
    for(int block=0;block<600;block++){
        double hz=block<200 ? 100: block<400 ? 0:8000;
        for(int i=0;i<960;i++)src[i*2]=src[i*2+1]=.15*sin(2*M_PI*i*hz/48000);
        run();
        assert(match.count==0 && matchReading().mode==4 && fabs(matchReading().gainDB+4.25)<1e-9);
        if(block)for(int i=0;i<1920;i++)assert(fabs(dst[i]-src[i]*pow(10.,-4.25/20))<1e-6);
    }
    configureEQ(&band,1,-10,-8.25,1);run();
    assert(match.gain<pow(10.,-4.25/20) && match.gain>pow(10.,-8.25/20));
    for(int i=0;i<5;i++)run();
    assert(fabs(matchReading().gainDB+8.25)<1e-9);
    setMatchedBypass(0);run();
    puts("PASS: IEC programme spectrum, K weighting, fixed bypass, edit ramp.");
    // Run across smaller blocks, including a new configuration during a fade.
    input.mBuffers[0].mDataByteSize=output.mBuffers[0].mDataByteSize=64*8;
    configureEQ(nullptr,0,-12,0,0);run();
    assert(fade==448);
    configureEQ(nullptr,0,-3,0,0);
    for(int i=0;i<16;i++)run();
    assert(fade==0 && current.n==0 && fabs(current.gain-pow(10.,-3./20))<1e-10);
    configureEQ(nullptr,0,12,0,0);
    std::fill_n(src,1920,0.9f);
    for(int i=0;i<9;i++)run();
    assert(meter()>1 && dst[0]==1 && clippedFrames()>0);
    clips=0;
    limiting=true;
    limiter.prepare(48000,-0.5);
    for(int j=0;j<12;j++){
        run();
        for(float sample:dst)assert(fabs(sample)<=pow(10.,-.5/20)+1e-7);
    }
    assert(dst[0]>.94 && meter()<1 && clippedFrames()==0);
    assert(takeMinimumGain()<.3 && takeMinimumGain()==1);
    setMatchedBypass(1);
    for(int j=0;j<10;j++)run();
    assert(clippedFrames()==0 && dst[0]>0);
    setMatchedBypass(0);
    limiting=false;
    for(unsigned bytes:{0u,4u,12u,511u}){
        status=0;
        input.mBuffers[0].mDataByteSize=output.mBuffers[0].mDataByteSize=bytes;
        run();assert(health()==-1);
    }
    input.mBuffers[0].mDataByteSize=sizeof src;
    run();assert(health()==-1);
    output.mBuffers[0].mDataByteSize=sizeof dst;
    status=0;
    input.mBuffers[0].mNumberChannels=1;
    run();assert(health()==-1);
    for(float sample:dst)assert(sample==0);
    input.mBuffers[0].mNumberChannels=2;
    // Process an off-center signal through the real callback. Check both ramp
    // directions, exact matched bypass and eventual silence after the tail.
    match.prepare(48000);
    configureEQ(nullptr,0,0,0,1);
    for(int i=0;i<960;i++){src[2*i]=.5f;src[2*i+1]=0;}
    run();run();
    configureStereoEQ(nullptr,0,0,0,1,makeCrossfeed(.3,700,.5,48000));
    run();
    for(int i=0;i<960;i++){
        assert(fabs(dst[2*i]+dst[2*i+1]-.5)<1e-6);
        if(i<24)assert(dst[2*i+1]==0);
        if(i)assert(fabs(dst[2*i+1]-dst[2*i-1])<.001);
    }
    assert(fabs(dst[1919]-.15)<1e-6);
    setMatchedBypass(1);run();
    assert(dst[1918]==.5f && dst[1919]==0);
    setMatchedBypass(0);run();
    assert(fabs(dst[1919]-.15)<1e-6);
    configureEQ(nullptr,0,0,0,1);
    run();
    for(int i=1;i<960;i++)assert(fabs(dst[2*i+1]-dst[2*i-1])<.001);
    assert(dst[1919]==0);
    std::fill_n(src,1920,0.f);
    run();
    for(float value:dst)assert(value==0);
    printf("PASS: crossfeed callback, enable/disable fades and matched bypass.\n");
    // Check the extremes of the editor range for finite, stable coefficients.
    int combinations=0;
    for(double rate:{32000.,44100.,48000.,88200.,96000.,176400.,192000.})
    for(int kind=0;kind<4;kind++)
    for(double hz:{10.,20.,120.,1000.,4000.,16000.,24000.})
    for(double gain:{-24.,-6.,0.,6.,24.})
    for(double q:{0.1,0.707,1.,8.,30.}){
        auto f=design(kind,hz,gain,q,rate,0);
        assert(fabs(f.a2)<1 && 1+f.a1+f.a2>0 && 1-f.a1+f.a2>0);
        assert(std::isfinite(response(f,hz,rate)));
        Bank b{};b.n=1;b.f[0]=f;b.gain=1;
        for(int i=0;i<2048;i++)assert(std::isfinite(b.run(i==0?1:0,0)));
        combinations++;
    }
    printf("PASS: stereo rendering, invalid input, 37 filters, fades, clipping and %d stability cases.\n",combinations);
    checkListening();
}
