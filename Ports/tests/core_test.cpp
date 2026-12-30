#include "core.h"
#include <cassert>
#include <iostream>
#include <fstream>
#include <iterator>
#include <chrono>
#include <algorithm>
#include <json.hpp>
using namespace sy;
using C=Command;
static std::vector<uint8_t> file(const char* p){
    std::ifstream in(p,std::ios::binary);assert(in);
    return {std::istreambuf_iterator<char>(in),{}};
}
int main(int argc,char** argv){
    assert(argc==3);
    auto bytes=file(argv[1]),s=file(argv[2]);
    Dictionary d(bytes.data(),bytes.size(),s.data(),s.size()); assert(d.available());
    assert(!Dictionary(bytes.data(),21,nullptr,0).available());
    Session m(d);
    auto spell=[&](Text input){
        for(char c:input){
            auto action=m.act(C::Letter,0,Text(1,c));
            assert(action.handled && action.output.empty() && !action.request.id);
        }
    };
    std::vector<long long> times;
    for(auto phrase:{"nihao","shurufa","kuajingdianshang","mingtianjidiankaihui","nihaoo","zhongwem","shurfa","wozaijia","shangwujiudian","zhongguo","xi'an","zaijian","xiexie","xinaqi","fahuo","shoudao","nihaoshijie","womenmingtianzaoshangjiudianjian"}){
        auto begin=std::chrono::steady_clock::now();
        spell(phrase);
        auto delta=std::chrono::steady_clock::now()-begin;
        times.push_back(std::chrono::duration_cast<std::chrono::microseconds>(delta).count());
        std::cout<<phrase<<": ";
        for(size_t i=0;i<std::min<size_t>(3,m.choices.size());i++)std::cout<<m.choices[i].text<<" ";
        std::cout<<"\n";
        m.reset();
    }
    spell("xi'an");assert(m.act(C::Space).output=="西安");
    spell("zhongwem");m.act(C::Back);spell("n");assert(m.act(C::Space).output=="中文");
    spell("nihao");assert(m.act(C::Space).output=="你好");
    assert(!m.act(C::Back).handled);
    spell("ai");assert(m.act(C::Language).output=="ai");assert(m.act(C::Letter,0,"A").output=="A");
    m.act(C::Language);
    m.act(C::Translate);spell("fahuo");m.act(C::Space);assert(m.draft=="发货" && !m.hasPreview());
    auto first=m.act(C::Space).request;assert(first.id && m.busy());
    assert(!m.act(C::Space).request.id);
    m.act(C::Back);assert(!m.receive(first.id,"Stale",{}));
    m.act(C::Literal,0,"货");auto next=m.act(C::Submit).request;
    assert(m.receive(next.id,"Ship it.",{}));
    auto rewrite=m.act(C::Rewrite).request;
    assert(rewrite.previous.size()==1 && m.receive(rewrite.id,"Send it out.",{}));
    m.act(C::Previous);assert(m.preview()=="Ship it.");
    m.act(C::Next);assert(m.act(C::Insert).output=="Send it out.");
    assert(m.act(C::Insert).output.empty());m.confirmInsertion(true);
    assert(!m.translate && m.act(C::Insert).output.empty());
    m.act(C::Translate);m.act(C::Literal,0,"好🙂");m.act(C::Back);assert(m.draft=="好");
    auto pending=m.act(C::Submit).request;m.reset();assert(!m.receive(pending.id,"Late",{}));
    assert(preservesDetails("运费 18，订单 AB-729","Shipping for AB-729 is 18."));
    assert(!preservesDetails("订单 AB-729","Order XY-729"));
    assert(!preservesDetails("30.5","30.6"));
    for(Service service:{Service::Helium,Service::DeepSeek}){
        auto j=nlohmann::json::parse(body(service,first));
        if(service==Service::Helium)assert(j.at("contents").is_array() && j.at("systemInstruction").at("parts").is_array());
        else assert(j.at("messages").is_array());
        assert(decodeReply(service,"bad response").empty());
    }
    assert(decodeReply(Service::DeepSeek,R"({"choices":[{"message":{"content":"{\"text\":\"OK\"}"}}]})")=="OK");
    assert(decodeReply(Service::Helium,R"({"candidates":[{"content":{"parts":[{"text":"{\"text\":\"OK\"}"}]}}]})")=="OK");
    std::cout<<"PASS composition, draft, cancellation, history, insertion, request/response, details\n";
}
