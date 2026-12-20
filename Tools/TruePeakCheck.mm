// Offline stereo Float32 pipe for the independent reconstruction test.
#include "../Audio.mm"
#include <cstdio>
int main(int argc,char **argv){
    if(argc!=2)return 1;
    limiting=true;
    current.gain=1;
    match.prepare(44100);
    limiter.prepare(44100,-1,!strcmp(argv[1],"true"));
    float src[1024],dst[1024];
    int block=0;
    const int sizes[]={64,127,256,511,512};
    while(size_t n=fread(src,2*sizeof(float),sizes[block++%5],stdin)){
        unsigned bytes=unsigned(n*2*sizeof(float));
        AudioBufferList in{1,{{2,bytes,src}}},out{1,{{2,bytes,dst}}};
        render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);
        if(fwrite(dst,2*sizeof(float),n,stdout)!=n)return 2;
    }
    fprintf(stderr,"%.4f",20*log10(truePeakMaximum()));
    return ferror(stdin) || clippedFrames()!=0;
}
