// Offline. Compile as Tools/RenderStress.mm with the same framework flags.
#include "../Audio.mm"
#include <cassert>
int main(){
    match.prepare(44100);
    levels.prepare(44100);
    enableLevels(1);
    float src[1024],dst[1024];
    AudioBufferList in{1,{{2,sizeof src,src}}},out{1,{{2,sizeof dst,dst}}};
    auto block=[&](float scale=1){
        for(int i=0;i<1024;i+=2){src[i]=.125f*scale;src[i+1]=-.25f*scale;}
        render(0,nullptr,&in,nullptr,&out,nullptr,nullptr);
    };
    Filter filters[]={{4,0,0,0,0,1},{.5,0,0,0,0,2}};
    configureStagedEQ(filters,2,1,20*log10(.5),0,1,{});
    PathReading p{};
    block();
    assert(!readPathLevels(&p)); // fade
    block();
    LevelReading regular{};
    assert(readLevels(&regular) && readPathLevels(&p));
    assert(!p.dry && p.input.left==.125 && p.input.right==.25);
    assert(p.trim.left==.0625 && p.trim.right==.125);
    assert(p.parametric.left==.25 && p.parametric.right==.125);
    assert(p.personal.left==.25 && p.personal.right==.0625);
    assert(p.beforeInspect.left==p.personal.left && p.pre.right==p.personal.right);
    assert(p.gain==1 && p.post.left==dst[0] && p.post.right==-dst[1]);
    block(.5);
    block(.25);
    assert(readPathLevels(&p) && p.input.left==.0625); // interval peak
    block(5);
    assert(readPathLevels(&p) && p.pre.left==1.25 && p.post.left==1);
    assert(readLevels(&regular) && regular.post.left.overload);
    setMatchedBypass(1);
    block();
    assert(!readPathLevels(&p));
    block();
    assert(readPathLevels(&p) && p.dry && p.parametric.left==0 && p.input.left==.125);
    assert(p.post.left==dst[0] && p.post.right==-dst[1]);
    block();resetLevels();
    assert(!readPathLevels(&p));
    setMatchedBypass(0);
    limiting=true;
    limiter.prepare(44100,-1,true);
    block(8);
    block(8);
    assert(readPathLevels(&p) && !p.dry && p.gain<1 && p.post.left<=1);
    beginBlind(filters,1,0,{},filters,2,0,{});
    block();
    assert(blind.active && !readPathLevels(&p));
    endBlind();
    enableLevels(0);
    block();
    assert(!readPathLevels(&p));
    // Channel-selective filters must be numerically identical either side
    // of the display boundary with and without the meter requested.
    Bank observed{},plain{};
    observed.n=20;
    observed.split=15;
    observed.gain=.5;
    for(int i=0;i<20;i++)observed.f[i]=design(i%4,80+i*200,2.3,1.5,44100,i%3);
    plain=observed;
    for(int i=0;i<8192;i++){
        double middle=0,x=sin(i*.13);
        double expected=plain.run(x,i%2),actual=observed.run(x,i%2,&middle);
        assert(std::isfinite(middle) && expected==actual);
    }
    puts("Stereo path peaks, interval, clamp, bypass, fade, generation and blind isolation passed.");
}
