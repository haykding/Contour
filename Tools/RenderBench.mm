// Offline callback benchmark. Run from the repository root with -O2.
#include "../Audio.mm"
#include <ctime>
#include <cassert>
int main(int argc,char **argv){
    const bool meters=argc>1 && !strcmp(argv[argc-1],"--meters");
    const bool tp=argc>1 && !strcmp(argv[1],"--true-peak");
    const bool stress=argc>1 && !strcmp(argv[argc-1],"--stress");
    limiting=tp || stress || (argc>1 && !strcmp(argv[1],"--limiter"));
    double hz[700],raw[700];
    int n=0;
    FILE *file=fopen("Assets/HD660S2.csv","r");
    if(!file)return 1;
    char header[64];
    fgets(header,sizeof header,file);
    while(n<700 && fscanf(file,"%lf,%lf",hz+n,raw+n)==2)n++;
    fclose(file);
    assert(n==695);
    for(int rate:{44100,48000,96000,192000}){
        EQBand bands[20];
        int count=fitFlat(hz,raw,n,rate,bands,20,20,20000);
        assert(count==20);
        Filter filters[20];
        for(int j=0;j<count;j++)filters[j]=design(bands[j].kind,bands[j].hz,bands[j].gain,bands[j].q,rate,0);
        constexpr int frames=256; const int loops=meters ? 3000:12000;
        float src[frames*2],dst[frames*2],bins[320];
        for(int i=0;i<frames;i++){
            src[2*i]=.3*sin(2*M_PI*i/64);
            src[2*i+1]=.25*cos(2*M_PI*i/32);
            if(stress)src[2*i]=i<128 ? .99f : -.99f;
        }
        AudioBufferList in{1,{{2,sizeof src,src}}},out{1,{{2,sizeof dst,dst}}};
        match.prepare(rate);
        limiter.prepare(rate,-0.5,tp);
        configureEQ(filters,count,stress ? 12 : -16,-12,0);
        levels.prepare(rate);
        for(int active:{0,1}){
            enableLevels(meters && active);
            enableSpectrum(meters ? 0:active);
            int stride=std::lround(rate/(24.*frames));
            auto run=[&](int i){
                render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);
                if(meters && active && i%std::max(1,rate/(30*frames))==0){LevelReading v{};readLevels(&v);}
                if(!meters && active && i%stride==0)readSpectrum(bins,320,rate,20000);
            };
            for(int i=0;i<200;i++)run(i);
            double times[5];
            for(double &us:times){
                auto start=clock();
                for(int i=0;i<loops;i++)run(i);
                us=(clock()-start)*1e6/CLOCKS_PER_SEC/loops;
            }
            std::sort(times,times+5);
            assert(current.n==20 && std::isfinite(dst[10]));
            const double gain=takeMinimumGain();
            if(stress)fprintf(stderr,"%d Hz reduction %.2f dB, %u clipped frames\n",rate,-20*log10(gain),clippedFrames());
            assert(clippedFrames()==0 && (stress ? gain<.99 : gain==1));
            printf("%d Hz %s %d %.3f us/block %.3f%% core\n",rate,meters ? "meters":"FFT",active,times[2],times[2]*rate/frames/10000);
        }
    }
}
