#include "../LiveOwner.h"
#include <cassert>
#include <spawn.h>
#include <sys/wait.h>
extern char **environ;
int main(int argc,char **argv){ @autoreleasepool {
    using namespace LiveOwner;
    if(argc==2 && !strcmp(argv[1],"--inspect")){
        printf("Read-only ownership status %d\n",scan());return 0;
    }
    if(argc==3 && !strcmp(argv[1],"--contender")){
        Lease child;
        return child.acquire(@(argv[2]),[](){return 0;})==busy ? 0 : 1;
    }
    auto pid=getpid()+1;
    assert(conflict(@"local.haykding.Contour",pid,true,true));
    assert(conflict(@"local.haykding.Contour.HybridStage7",pid,true,true));
    assert(!conflict(@"local.haykding.Contour.Program19",getpid(),true,true));
    assert(!conflict(@"local.haykding.Contour.Program19",pid,false,false));
    assert(!conflict(@"local.haykding.Contour.Program19",pid,false,true));
    assert(!conflict(@"local.haykding.ContourOther",pid,true,true));
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    Lease a,b;
    auto clear=[](){return 0;};
    assert(a.acquire(path,[](){return busy;})==busy);
    assert(b.acquire(path,[](){return unavailable;})==unavailable);
    for(int i=0;i<100;i++){
        assert(a.acquire(path,clear)==0);
        assert(b.acquire(path,clear)==busy);
        if(i==0){
            pid_t child=0;
            char *args[]={argv[0],const_cast<char*>("--contender"),
                          const_cast<char*>(path.fileSystemRepresentation),nullptr};
            assert(posix_spawn(&child,args[0],nullptr,nullptr,args,environ)==0);
            int status=0;
            assert(waitpid(child,&status,0)==child && WIFEXITED(status) && WEXITSTATUS(status)==0);
        }
        a.release();
        assert(b.acquire(path,clear)==0);
        b.release();
    }
    unlink(path.fileSystemRepresentation);
    puts("PASS duplicate, idle, self, unrelated, failed checks and 100 lock handoffs");
}}
