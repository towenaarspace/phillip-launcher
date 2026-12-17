// Private, single-model adapter for Melee Unlocked 1.0.19's ONNX calls.
// The native arm64 worker owns the session and the Intel host owns game state.
#include "onnxruntime_c_api.h"
#include <sys/socket.h>
#include <pthread.h>
#include <stdlib.h>
#include <unistd.h>
#include <string.h>
#include <errno.h>

struct OrtValue { void *data; uint32_t size; int owned; };
static int fd=-1;
static char *metadata, *names[32];
static size_t count;
static pthread_mutex_t lock=PTHREAD_MUTEX_INITIALIZER;
static OrtStatus *error(void){return (OrtStatus*)&fd;}
static const char *message(const OrtStatus *s){return "Phillip model connection failed";}
static int transfer(void *buf,size_t len,int sending){
    while(len){
        ssize_t n=sending?send(fd,buf,len,0):recv(fd,buf,len,0);
        if(n<0 && errno==EINTR)continue;
        if(n<=0)return 0;
        buf=(char*)buf+n;
        len-=n;
    }
    return 1;
}
static int send32(uint32_t v){return transfer(&v,4,1);}
static int sendname(const char *name){
    size_t n=strlen(name);
    return n<=512 && send32(n) && transfer((void*)name,n,1);
}
static void *receive(uint32_t *len){
    if(!transfer(len,4,0)||!*len||*len>16777216)return NULL;
    char *data=calloc(*len+1,1);
    if(data && transfer(data,*len,0))return data;
    free(data);return NULL;
}
static OrtStatus *init(OrtLoggingLevel level,const char *id,OrtEnv **out){
    const char *s=getenv("PHILLIP_MODEL_FD");
    if(!s || (fd=atoi(s))<3)return error();
    int yes=1;setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof yes);
    struct timeval t={10,0};
    setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&t,sizeof t);
    setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&t,sizeof t);
    uint32_t n,len;
    if(!send32(0)||!(metadata=receive(&len))||!transfer(&n,4,0)||n>32)return error();
    count=n;
    for(size_t i=0;i<count;i++)if(!(names[i]=receive(&len)))return error();
    *out=(OrtEnv*)&fd;return NULL;
}
static OrtStatus *session(const OrtEnv *e,const char *file,const OrtSessionOptions *opt,OrtSession **out){
    *out=(OrtSession*)&fd;return NULL;
}
static OrtStatus *inputs(const OrtSession *s,size_t *n){*n=count;return NULL;}
static OrtStatus *name(const OrtSession *s,size_t i,OrtAllocator *a,char **out){
    if(i>=count)return error();
    *out=strdup(names[i]);return *out?NULL:error();
}
static OrtStatus *meta(const OrtSession *s,OrtModelMetadata **out){*out=(OrtModelMetadata*)&fd;return NULL;}
static OrtStatus *lookup(const OrtModelMetadata *m,OrtAllocator *a,const char *key,char **out){
    if(strcmp(key,"slippi_ai"))return error();
    *out=strdup(metadata);return *out?NULL:error();
}
static void release(OrtAllocator *a,void *p){free(p);}
static OrtAllocator allocator={.version=ORT_API_VERSION,.Free=release};
static OrtStatus *allocDefault(OrtAllocator **a){*a=&allocator;return NULL;}
static OrtStatus *options(OrtSessionOptions **o){*o=(OrtSessionOptions*)&fd;return NULL;}
static OrtStatus *threads(OrtSessionOptions *o,int n){return NULL;}
static OrtStatus *level(OrtSessionOptions *o,GraphOptimizationLevel l){return NULL;}
static OrtStatus *memory(OrtAllocatorType a,OrtMemType b,OrtMemoryInfo **out){*out=(OrtMemoryInfo*)&fd;return NULL;}
static OrtStatus *tensor(const OrtMemoryInfo *m,void *data,size_t len,const int64_t *shape,size_t rank,ONNXTensorElementDataType type,OrtValue **out){
    if(len>16777216 || !(*out=calloc(1,sizeof(OrtValue))))return error();
    **out=(OrtValue){data,len,0};return NULL;
}
static OrtStatus *data(OrtValue *v,void **out){*out=v->data;return NULL;}
static void drop(OrtValue *v){if(v && v->owned)free(v->data);free(v);}
static OrtStatus *run(OrtSession *s,const OrtRunOptions *r,const char *const *in,const OrtValue *const *vals,size_t ni,const char *const *out,size_t no,OrtValue **results){
    pthread_mutex_lock(&lock);
    int ok=ni==count && no<=32 && send32(ni);
    for(size_t i=0;ok && i<ni;i++)
        ok=sendname(in[i]) && send32(vals[i]->size) && transfer(vals[i]->data,vals[i]->size,1);
    ok=ok && send32(no);
    for(size_t i=0;ok && i<no;i++)ok=sendname(out[i]);
    for(size_t i=0;ok && i<no;i++){
        OrtValue *v=results[i]=calloc(1,sizeof(OrtValue));
        if(!v){ok=0;break;}
        v->owned=1;
        ok=(v->data=receive(&v->size))!=NULL;
    }
    pthread_mutex_unlock(&lock);
    return ok?NULL:error();
}
#define EMPTY(T) static void drop##T(Ort##T *unused){}
EMPTY(Session) EMPTY(SessionOptions) EMPTY(ModelMetadata) EMPTY(MemoryInfo) EMPTY(Status) EMPTY(Env)
static const OrtApi api={
 .CreateEnv=init,.CreateSession=session,.CreateSessionOptions=options,.SetIntraOpNumThreads=threads,
 .SetInterOpNumThreads=threads,.SetSessionGraphOptimizationLevel=level,.GetAllocatorWithDefaultOptions=allocDefault,
 .SessionGetInputCount=inputs,.SessionGetInputName=name,.SessionGetModelMetadata=meta,
 .ModelMetadataLookupCustomMetadataMap=lookup,.CreateCpuMemoryInfo=memory,.CreateTensorWithDataAsOrtValue=tensor,
 .GetTensorMutableData=data,.Run=run,.ReleaseValue=drop,.ReleaseStatus=dropStatus,.GetErrorMessage=message,
 .ReleaseSession=dropSession,.ReleaseSessionOptions=dropSessionOptions,.ReleaseModelMetadata=dropModelMetadata,
 .ReleaseMemoryInfo=dropMemoryInfo,.ReleaseEnv=dropEnv
};
static const OrtApi *get(uint32_t v){return v==ORT_API_VERSION?&api:NULL;}
static const char *version(void){return "Phillip native worker";}
const OrtApiBase *OrtGetApiBase(void){static const OrtApiBase base={get,version};return &base;}
