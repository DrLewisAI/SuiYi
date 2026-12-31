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
    // One number in two spellings, or a detail that did change.
    const struct {bool kept;const char *source,*translation;} details[]={
        {true,"订单 AB-729 已经发货，一共 3 件，合计 1299 元，预计 1 月 5 日送到","Order AB-729 has shipped. It's 3 items in total, coming to 1,299 yuan, and it's expected to arrive on January 5."},
        {true,"会议改到下午两点，还是三楼的大会议室","The meeting has been moved to 2 p.m., still in the large conference room on the third floor."},
        {true,"三个人来，带 2 瓶水","3 people are coming with two bottles of water"},
        {true,"共３件，¥1,299.50","3 items, ¥1299.5"},
        {true,"我们有 3 万用户，预算 2 到 3 万","We have 30,000 users and a budget of 20k to 30k"},
        {true,"月薪1w2，打 8 折","12,000 a month, 20% off"},
        {true,"15:30 开始，三点半见","It starts at 3:30 PM, see you at half past three"},
        {true,"2026.1.5 截止，12/31 前给我","Due January 5, 2026, get it to me by December 31"},
        {true,"周5下午，第3季度，2号航站楼","Friday afternoon, Q3, T2"},
        {true,"大概 1 小时 30 分钟，身高 1 米 75","About an hour and a half, 175 cm tall"},
        {true,"每天 2 次，每次 1 片","Take a tablet twice a day"},
        {true,"电话 138-0000-1234","Call 13800001234"},
        {true,"666，@小美 100% 同意","Awesome, @Xiaomei I totally agree"},
        {false,"订单 AB-729，3 件，1299 元，1 月 5 日到","Order AB-792, 3 items, 1,299 yuan, arrives January 5"},
        {false,"订单 AB-729，3 件，1299 元，1 月 5 日到","Order AB-729, 4 items, 1,299 yuan, arrives January 5"},
        {false,"订单 AB-729，3 件，1299 元，1 月 5 日到","Order AB-729, 3 items, 12,990 yuan, arrives January 5"},
        {false,"订单 AB-729，3 件，1299 元，1 月 5 日到","Order AB-729, 3 items, 1,299 yuan, arrives January 6"},
        {false,"订单 AB-729，3 件，1299 元，1 月 5 日到","Order AB-729, 3 items, arrives January 5"},
        {false,"我们有 3 万用户","We have 3,000 users"},
        {false,"打 8 折","80% off"},
        {false,"三点半见","See you at 4:30"},
        {false,"15:30 开始","It starts at 3:50 PM"},
        {false,"每天 2 次，每次 1 片，连吃 7 天","2 times a day, 2 tablets each time, for 7 days"},
        {false,"血压 135/88","Blood pressure is 135"},
        {false,"密码 8k2m","The password is 8k9m"},
        {false,"升级到 v2.4.1","Upgrade to v2.4.10"},
        {false,"电话 400-800-1234","Call 400-800-1243"},
        {false,"看 https://example.com/a?id=12&x=3","See https://example.com/a?id=13&x=3"},
        {false,"发到 a@example.com","Send it to b@example.com"},
        {false,"好","The code is 4471"},
        {false,"好",""}};
    for(auto& d:details)if(preservesDetails(d.source,d.translation)!=d.kept){
        std::cout<<(d.kept?"BLOCKED ":"MISSED ")<<d.source<<" => "<<d.translation<<std::endl;
        assert(false);
    }
    // Marks typed on a US keyboard in Chinese mode. \b is Backspace.
    const struct {const char *keys,*text;} typing[]={
        {"3.5","3.5"},{"12:30:05","12:30:05"},{"2026.1.5","2026.1.5"},{"50%","50%"},{"1/2","1/2"},
        {"35,20;","35，20；"},{"3..","3.。"},{"3.\b.","3。"},{"35\b.","3."},{"5\b.","。"},{"a.b:","a。b："},
        {".:,;?!","。：，；？！"},{"\\()[]<>","、（）【】《》"},{"^_$`","……——￥·"},{"~@#%&*-=+/{}|","~@#%&*-=+/{}|"},
        {"\"3.5\"","“3.5”"},{"\"'a'\"\"","“‘a’”“"}};
    for(auto& t:typing){
        Punctuation marks;Text out;
        for(const char* c=t.keys;*c;++c){
            if(*c=='\b'){
                marks.erased();
                while(!out.empty() && (out.back()&0xC0)==0x80)out.pop_back();
                if(!out.empty())out.pop_back();
                continue;
            }
            auto mark=marks.mark(*c);
            if(mark.empty())mark=Text(1,*c);
            marks.typed(mark);out+=mark;
        }
        if(out!=t.text){std::cout<<"TYPED "<<t.keys<<" => "<<out<<std::endl;assert(false);}
    }
    Punctuation marks;
    marks.typed("你好“第3");assert(marks.mark('.').empty() && marks.mark('"')=="”");
    marks.entered();assert(marks.mark('.').empty() && marks.mark('"')=="“");
    marks.moved();assert(marks.mark('.')=="。" && marks.mark(':')=="：");
    marks.typed("他说“‘好’”，“");assert(marks.mark('"')=="”" && marks.mark('\'')=="‘");
    marks.typed("好”");assert(marks.mark('"')=="“");
    const Text broken="\xE5\xBC 12 \xFF\xF0\x9F 3";
    assert(preservesDetails(broken,broken));
    for(Service service:{Service::Helium,Service::DeepSeek}){
        auto j=nlohmann::json::parse(body(service,first));
        if(service==Service::Helium)assert(j.at("contents").is_array() && j.at("systemInstruction").at("parts").is_array());
        else assert(j.at("messages").is_array());
        assert(decodeReply(service,"bad response").empty());
    }
    assert(decodeReply(Service::DeepSeek,R"({"choices":[{"message":{"content":"{\"text\":\"OK\"}"}}]})")=="OK");
    assert(decodeReply(Service::Helium,R"({"candidates":[{"content":{"parts":[{"text":"{\"text\":\"OK\"}"}]}}]})")=="OK");
    std::cout<<"PASS composition, draft, cancellation, history, insertion, request/response, details, marks\n";
}
