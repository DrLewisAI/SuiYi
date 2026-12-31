#include "core.h"
#include <jni.h>
#include <json.hpp>
using namespace sy;
using J=nlohmann::json;
namespace {
struct Keyboard {
    Dictionary dictionary;
    Session session;
    Keyboard(const uint8_t* a,size_t n,const uint8_t* b,size_t m):dictionary(a,n,b,m),session(dictionary){}
};
Text bytes(JNIEnv* env,jbyteArray b) {
    if(!b)return {};
    jsize len=env->GetArrayLength(b);
    if(len>131072)throw std::length_error("input");
    Text data(len,0);
    env->GetByteArrayRegion(b,0,len,reinterpret_cast<jbyte*>(data.data()));
    return data;
}
jbyteArray toArray(JNIEnv* env,const Text& text) {
    auto result=env->NewByteArray(jsize(text.size()));
    if(result)env->SetByteArrayRegion(result,0,jsize(text.size()),reinterpret_cast<const jbyte*>(text.data()));
    return result;
}
}
extern "C" JNIEXPORT jlong JNICALL Java_org_suiyi_keyboard_Core_open(JNIEnv* e,jclass,jobject a,jobject b) {
    if(!a || !b || e->GetDirectBufferCapacity(a)<12 || e->GetDirectBufferCapacity(b)<16)return 0;
    try{
        auto k=new Keyboard(static_cast<const uint8_t*>(e->GetDirectBufferAddress(a)),e->GetDirectBufferCapacity(a),
                           static_cast<const uint8_t*>(e->GetDirectBufferAddress(b)),e->GetDirectBufferCapacity(b));
        if(!k->dictionary.available()){delete k;return 0;}
        return reinterpret_cast<jlong>(k);
    }catch(...){return 0;}
}
extern "C" JNIEXPORT void JNICALL Java_org_suiyi_keyboard_Core_destroy(JNIEnv*,jclass,jlong ptr){
    delete reinterpret_cast<Keyboard*>(ptr);
}
extern "C" JNIEXPORT jbyteArray JNICALL Java_org_suiyi_keyboard_Core_run(JNIEnv* e,jclass,jlong ptr,jint code,jint arg,jbyteArray input,jlong id,jboolean helium) {
    if(!ptr)return nullptr;
    try {
        auto& s=reinterpret_cast<Keyboard*>(ptr)->session;
        auto service=helium?Service::Helium:Service::DeepSeek;
        Text value=bytes(e,input);
        Result r;
        if(code>=0 && code<=int(Command::Insert)) r=s.act(Command(code),arg,value);
        else if(code==20)s.confirmInsertion(arg!=0);
        else if(code==21){
            auto translation=decodeReply(service,value);
            Text error=translation.empty()?"未收到有效译文，请重试":(!preservesDetails(s.draft,translation)?"数字、链接或编号变化，已保留原文":"");
            s.receive(id,translation,error);
        }else if(code==22)s.receive(id,{},value);
        J candidates=J::array();
        for(auto& c:s.choices)candidates.push_back((c.repair?"↺ ":"")+c.text);
        auto mark=[](Text t,size_t i){return t.insert(i,"│");};
        J state={{"latin",s.latin},{"translate",s.translate},{"waiting",s.waiting},{"raw",s.raw},
                 {"spelling",mark(s.raw,s.spellingCaret)},{"draft",mark(s.draft,s.draftCaret())},
                 {"text",s.preview()},{"message",s.notice},{"index",s.version},{"count",s.versions.size()},
                 {"options",candidates},{"handled",r.handled},{"output",r.output},{"id",r.request.id}};
        if(r.request.id)state["body"]=body(service,r.request);
        return toArray(e,state.dump(-1,' ',false,J::error_handler_t::replace));
    } catch(...){return nullptr;}
}
