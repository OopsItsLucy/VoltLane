// Android only. Every handle belongs to one operation or one read session.
// JNIEnv handles remain on the Java caller's thread. No secrets go to strings.
#include <jni.h>
#include <stdint.h>
#include <string.h>
#include "_cgo_export.h"
#define API(n) Java_io_github_oopsitslucy_voltlane_RadioNative_##n
#define ENTER JNIEnv *e, jobject ignored
static void erase(unsigned char *buf, unsigned n){volatile unsigned char *p=buf; while(n--)*p++=0;}
JNIEXPORT jlong JNICALL API(open)(ENTER, jint mode, jstring id, jstring operation,
 jdouble a, jdouble b, jdouble lat, jdouble lon, jlong planId, jint mask, jint first,
 jint last, jboolean once, jboolean enabled, jbyteArray title, jbyteArray secret) {
 if(!secret || (*e)->GetArrayLength(e,secret)!=32 || !id || !operation || !title) return 0;
 if((*e)->GetStringLength(e,id)!=17 || (*e)->GetStringLength(e,operation)>40 || (*e)->GetArrayLength(e,title)>120) return 0;
 char *vin=(char*)(*e)->GetStringUTFChars(e,id,0);
 if(!vin)return 0;
 char *op=(char*)(*e)->GetStringUTFChars(e,operation,0);
 if(!op){(*e)->ReleaseStringUTFChars(e,id,vin);return 0;}
 // JNI strings use modified UTF-8. Transfer schedule titles as standard UTF-8.
 char name[121]={0};
 jsize titleBytes=(*e)->GetArrayLength(e,title);
 (*e)->GetByteArrayRegion(e,title,0,titleBytes,(jbyte*)name);
 unsigned char key[32]={0};
 uintptr_t h=0;
 if(!(*e)->ExceptionCheck(e) && !memchr(name,0,titleBytes)){
  (*e)->GetByteArrayRegion(e,secret,0,32,(jbyte*)key);
  if(!(*e)->ExceptionCheck(e)){
    switch(mode){
     case 0:h=LaneReaderOpen(vin,key,32);break;
     case 1:h=LaneActionOpen(vin,op,a,b,key,32);break;
     case 2:h=SnowStart(vin,op,a,lat,lon,key,32);break;
     case 3:h=SnowStartPair(vin,a,b,key,32);break;
     case 4:h=SnowStartPlan(vin,op,planId,mask,first,last,once,enabled,lat,lon,name,key,32);break;
    }
  }
  erase(key,32);

 }
 erase((unsigned char*)name,sizeof(name));
 (*e)->ReleaseStringUTFChars(e,id,vin);
 (*e)->ReleaseStringUTFChars(e,operation,op);
 return (jlong)h;
}
JNIEXPORT jint JNICALL API(begin)(ENTER, jlong h, jint kind){
 return h ? LaneReaderBegin((uintptr_t)h,kind) : -1;
}
JNIEXPORT jint JNICALL API(pump)(ENTER,jint mode,jlong h,jbyteArray buffer,jint used){
 if(!h || !buffer) return -1;
 jsize n=(*e)->GetArrayLength(e,buffer);
 if(n<1 || n>100000 || used<0 || used>n)return -1;
 jbyte *b=(*e)->GetByteArrayElements(e,buffer,NULL);
 if(!b)return -1;
 int r=-1;
 unsigned char *v=(unsigned char*)b;
 switch(mode){
    case 0:r=LaneReaderTake(h,v,n);break;
    case 1:r=LaneActionTake(h,v,n);break;
    case 2:r=SnowNext(h,v,used,n);break;
    case 3:r=LaneReaderAccept(h,v,used);break;
    case 4:r=LaneActionAccept(h,v,used);break;
    case 5:r=LaneMonitorIssue(v,used);break;
 }
 (*e)->ReleaseByteArrayElements(e,buffer,b,mode>=3 ? JNI_ABORT:0);
 return r;
}
JNIEXPORT jbyteArray JNICALL API(offer)(ENTER,jbyteArray pk,jboolean driver) {
 if(!pk || (*e)->GetArrayLength(e,pk)!=65)return NULL;
 unsigned char key[65],data[256];
 (*e)->GetByteArrayRegion(e,pk,0,65,(jbyte*)key);
 if((*e)->ExceptionCheck(e))return NULL;
 int n=driver ? LaneDriverOffer(key,65,data,sizeof(data)):LaneMonitorOffer(key,65,data,sizeof(data));
 if(n<=0 || n>sizeof(data))return NULL;
 jbyteArray out=(*e)->NewByteArray(e,n);
 if(out)(*e)->SetByteArrayRegion(e,out,0,n,(jbyte*)data);
 return out;
}
JNIEXPORT void JNICALL API(close)(ENTER,jlong h,jboolean reader) {
 if(h){ if(reader) LaneReaderClose(h);else SnowClose(h); }
}
