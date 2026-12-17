#include "phillip_ai.h"
#include <cstdio>
#include <cstdarg>
#include <chrono>
#include <string>
#include <thread>
namespace host {
void log(const char* fmt,...){va_list ap; va_start(ap,fmt);vfprintf(stderr,fmt,ap);va_end(ap);fprintf(stderr,"\n");}
double now_seconds(){return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();}
namespace updater {bool fetch_verified(const std::string&,const std::string&,const std::string&,std::string*){return false;}}
}
namespace yougame {bool active(){return false;}}
int main(){
 if(!phillip_ai::available(0))return 3;
 MuGhostObs o{};o.version=MU_GHOST_VERSION;o.pro=0;o.slot=1;o.self.kind=1;o.opp.kind=18;o.stage=31;
 o.self.motion=o.opp.motion=14;o.self.num[5]=o.opp.num[5]=4;
 MuGhostAct a{}; int active=0;
 for(int i=0;i<90;i++){o.frame=i;o.reset=(i==0);if(!phillip_ai::act(o,a))return 4;
 if(i>25 && (a.lx||a.ly||(a.buttons&65535)))active++;
 std::this_thread::sleep_for(std::chrono::milliseconds(16));}
 fprintf(stderr,"Active controller frames %d\n",active);return active?0:5;
}
