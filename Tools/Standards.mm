// Offline probe of the production filters, rolling meter and true peak detector.
// No device start, system tap or changes to user preferences.
#include "../Audio.mm"
#include <cstdio>
#include <cstdlib>
#include <cstring>

int main(int argc,char **argv){
    LoudnessMatch meter;
    meter.prepare(48000);
    if(argc==1){
        for(auto s:{meter.shelf,meter.highpass})
            for(double v:{s.b0,s.b1,s.b2,s.a1,s.a2})printf("%.17g\n",v);
        for(int i=-1;i<=61;i++)printf("%.17g\n",programmeDB(1000*pow(10.,(i-34)/20.)));
        for(int rate:{32000,44100,48000,96000,192000}){
            for(double hz:{100.,1000.,10000.}){
                double weight;
                iecReferenceWeights(&hz,1,rate,&weight);
                printf("%.17g\n",10*log10(weight));
            }
        }
        return 0;
    }
    const int channels=atoi(argv[1]);
    if(channels!=1 && channels!=2 && channels!=5 && channels!=6)return 2;
    const bool tp=argc==3 && !strcmp(argv[2],"peak");
    TruePeakDetector detector;
    detector.prepare();
    LoudnessMatch extra,surround; surround.prepare(48000);
    extra.prepare(48000);
    float input[6];
    double peak=0,energy=0;
    int frames=0;
    while(fread(input,sizeof(float),channels,stdin)==size_t(channels)){
        double l=input[0],r=channels==1 ? 0:input[1];
        if(tp){
            peak=std::max(peak,detector.push(l,r));
            continue;
        }
        // Independent 10 ms analysis blocks for offline gating and maxima.
        energy+=meter.energy(l,0)+meter.energy(r,1);
        if(channels>2){
            // Test harness only. WAV order L R C [LFE] Ls Rs.
            energy+=surround.energy(input[2],0)+1.41*(surround.energy(input[channels-2],1)+surround.energy(input[channels-1],2));
        }
        // Exercise the real 100 ms rolling stereo meter as a separate path.
        extra.sample(l,l,0);
        extra.sample(r,r,1);
        extra.finishFrame();
        if(++frames%480==0){
            printf("%.15g %.15g\n",energy/480,extra.reading.dryLUFS);
            energy=0;
        }
    }
    if(tp){
        for(int i=0;i<2*TruePeakDetector::delay;i++){
            double l=0,r=0;
            peak=std::max(peak,detector.push(l,r));
        }
        printf("%.15g\n",20*log10(peak));
    }
    return ferror(stdin) ? 1:0;
}
