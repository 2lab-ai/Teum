#include <jni.h>
#include <stdlib.h>
#include <string.h>
#include "teum.h"
#define JNI(type, method) JNIEXPORT type JNICALL Java_ai_twolab_teum_Native_##method
#define ENV JNIEnv *e, jobject self

JNI(jbyteArray,invoke)(ENV,jbyteArray bytes) {
    jsize n=(*e)->GetArrayLength(e,bytes);
    char *input=malloc((size_t)n+1);
    if (!input) return NULL;
    (*e)->GetByteArrayRegion(e,bytes,0,n,(jbyte *)input);
    input[n]=0;
    char *result=teum_call(input);
    free(input);
    if (!result) return NULL;
    size_t len=strlen(result);
    jbyteArray output=len>INT32_MAX?NULL:(*e)->NewByteArray(e,(jsize)len);
    if (output) (*e)->SetByteArrayRegion(e,output,0,(jsize)len,(jbyte *)result);
    teum_free(result);
    return output;
}
JNI(jint,count)(ENV,jbyteArray bytes) {
    jsize n=(*e)->GetArrayLength(e,bytes);
    jbyte *p=(*e)->GetByteArrayElements(e,bytes,NULL);
    if (!p) return 0;
    jint count=teum_note_chars((const uint8_t *)p,n);
    (*e)->ReleaseByteArrayElements(e,bytes,p,JNI_ABORT);
    return count;
}
JNI(jboolean,contains)(ENV,jbyteArray text,jbyteArray query) {
    jsize n=(*e)->GetArrayLength(e,text),m=(*e)->GetArrayLength(e,query);
    jbyte *a=(*e)->GetByteArrayElements(e,text,NULL);
    if (!a) return JNI_FALSE;
    jbyte *b=(*e)->GetByteArrayElements(e,query,NULL);
    int ok=0;
    if (b) {
        ok=teum_contains((const uint8_t *)a,n,(const uint8_t *)b,m);
        (*e)->ReleaseByteArrayElements(e,query,b,JNI_ABORT);
    }
    (*e)->ReleaseByteArrayElements(e,text,a,JNI_ABORT);
    return ok;
}
JNI(jboolean,visible)(ENV,jint n,jboolean media,jboolean deleted){return teum_note_visible(n,0,media,deleted);}
JNI(jint,slot)(ENV,jint h,jint m,jint width){return teum_day_slot(h,m,width);}
JNI(jint,intensity)(ENV,jint n){return teum_intensity(n);}
JNI(jboolean,alarmValid)(ENV,jint h,jint m,jint mask){return teum_alarm_valid(h,m,mask);}
JNI(jboolean,evening)(ENV,jint hour){return teum_alarm_evening(hour);}
JNI(jint,weekday)(ENV,jint day,jint first){return teum_weekday_index(day,first);}
JNI(jboolean,expired)(ENV,jdouble stamp,jdouble now){return teum_should_purge(stamp,now);}
JNI(jint,days)(ENV,jint today,jint target){return teum_dday(today,target);}
JNI(jboolean,join)(ENV,jint a,jint b,jint limit,jdouble gap,jdouble maxGap,jboolean same,jboolean media){
    return teum_join(a,b,limit,gap,maxGap,same,media);
}
JNI(jboolean,matches)(ENV,jlong stamp,jlong from,jlong to,jint n,jint min,jint max,jint day,jint mask){
    return teum_matches(stamp,from,to,n,min,max,day,mask);
}
JNI(jintArray,streak)(ENV,jintArray days,jint today){
    jsize n=(*e)->GetArrayLength(e,days);
    jint *data=(*e)->GetIntArrayElements(e,days,NULL);
    if (!data) return NULL;
    int32_t result[10];
    teum_streak(data,n,today,result);
    (*e)->ReleaseIntArrayElements(e,days,data,JNI_ABORT);
    jint out[4]={result[0],result[1],0,0};
    for (int i=0;teum_milestone(i);i++){
        int goal=teum_milestone(i);
        if (goal>result[0]){out[2]=goal;break;}
        out[3]=goal;
    }
    jintArray values=(*e)->NewIntArray(e,4);
    if(values) (*e)->SetIntArrayRegion(e,values,0,4,out);
    return values;
}
static void erase_bytes(void *buffer, size_t size) {
    volatile unsigned char *bytes=buffer;
    while (size--) *bytes++=0;
}
JNI(jbyteArray,crypt)(ENV,jboolean encrypt,jbyteArray key,jbyteArray data) {
    if (!key || !data || (*e)->GetArrayLength(e,key)!=32) return NULL;
    const jsize n=(*e)->GetArrayLength(e,data);
    if (encrypt ? n>INT32_MAX-TEUM_BACKUP_OVERHEAD : n<TEUM_BACKUP_OVERHEAD) return NULL;
    const jsize capacity=encrypt ? n+TEUM_BACKUP_OVERHEAD : n;
    const jsize result_len=encrypt ? capacity : n-TEUM_BACKUP_OVERHEAD;
    uint8_t raw_key[32];
    uint8_t *buffer=malloc((size_t)capacity);
    if (!buffer) return NULL;
    (*e)->GetByteArrayRegion(e,key,0,32,(jbyte *)raw_key);
    (*e)->GetByteArrayRegion(e,data,0,n,(jbyte *)buffer);
    jbyteArray output=NULL;
    if (teum_backup_crypt(encrypt,raw_key,32,buffer,capacity)) {
        output=(*e)->NewByteArray(e,result_len);
        if (output) (*e)->SetByteArrayRegion(e,output,0,result_len,(jbyte *)buffer);
    }
    erase_bytes(raw_key,32);
    erase_bytes(buffer,capacity);
    free(buffer);
    return output;
}
