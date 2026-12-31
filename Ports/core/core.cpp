#include "core.h"
#include "PhoneSegments.h"
#include <algorithm>
#include <array>
#include <cstring>
#include <limits>

namespace sy {
namespace {
uint32_t little(const uint8_t* p){
    return p[0]|(uint32_t(p[1])<<8)|(uint32_t(p[2])<<16)|(uint32_t(p[3])<<24);
}
size_t prior(const Text& s,size_t i){
    if(i) do {--i;} while(i && (uint8_t(s[i])&192)==128);
    return i;
}
size_t after(const Text& s,size_t i){
    if(i<s.size()) do {++i;} while(i<s.size() && (uint8_t(s[i])&192)==128);
    return i;
}
bool ends(const Text& s, std::string_view w) {
    return s.size()>=w.size() && s.compare(s.size()-w.size(),w.size(),w)==0;
}
int context(const Text& prefix,const Text& word,bool last) {
    if(!prefix.empty()){
        auto tail=prefix.substr(prior(prefix,prefix.size()));
        if (word=="九点" && (Text("上午早晚天夜到在约").find(tail)!=Text::npos || ends(prefix,"凌晨"))) return -470;
        if (word=="西安" && Text("去到从在回往住离").find(tail)!=Text::npos) return -325;
    }
    return last && (word=="吧" || word=="吗" || word=="呢") ? -95:0;
}
constexpr size_t maxKeys=64;
constexpr size_t maxBytes=4096;
Result done(){return {true,{},{}};}
}
Dictionary::Dictionary(const uint8_t* d,size_t n,const uint8_t* s,size_t size):
    data(d),segments(s),length(n),segmentSize(size){
    if(!d || n<12 || n>UINT32_MAX || std::memcmp(d,"SYP1",4)) return;
    const unsigned groups=little(d+4);
    if(groups>(n-12)/4 || little(d+8)!=12+groups*4 || little(d+8+groups*4)!=n)return;
    count=groups;
}
std::vector<Dictionary::Word> Dictionary::lookup(std::string_view key,size_t limit)const {
    size_t lo=0,hi=count;
    while(lo<hi){
        const size_t mid=lo+(hi-lo)/2, a=little(data+8+mid*4), b=little(data+12+mid*4);
        if(a>=b || b>length || a<12+count*4 || data[a]>=b-a)return {};
        std::string_view other(reinterpret_cast<const char*>(data+a+1),data[a]);
        if(other<key){lo=mid+1;continue;}
        if(other>key){hi=mid;continue;}
        std::vector<Word> list;
        size_t at=a+1+data[a];
        while(at+3<=b && list.size()<limit){
            int score=data[at]+256*data[at+1];size_t size=data[at+2];at+=3;
            if(!size || size>b-at)return {};
            list.push_back({Text(reinterpret_cast<const char*>(data+at),size),score});
            at+=size;
        }
        return list;
    }
    return {};
}

Choices Dictionary::decode(const Text& code)const {
    const auto n=code.size();
    if(!n || n>maxKeys || !count)return {};
    std::vector<std::vector<Word>> routes(n+1);
    routes[0].push_back({"",0});
    std::vector<std::pair<size_t,std::vector<Word>>> prefixes;
    auto offer=[](std::vector<Word>& list, Word word){
        auto it=std::find_if(list.begin(),list.end(),[&](const Word& old){return old.text==word.text;});
        if(it!=list.end()){if(it->cost<=word.cost)return;list.erase(it);}
        list.insert(std::upper_bound(list.begin(),list.end(),word.cost,
            [](int cost,const Word& x){return cost<x.cost;}),std::move(word));
        if(list.size()>5)list.pop_back();
    };
    for(size_t i=0;i<n;i++){
        if(routes[i].empty())continue;
        if(code[i]=='\''){
            if(i>0 && code[i-1]!='\'')routes[i+1]=routes[i];
            continue;
        }
        for(size_t end=i+1;end<=std::min(n,i+44);++end){
            if(code[end-1]=='\'')break;
            auto words=lookup(std::string_view(code).substr(i,end-i),i==0?42:4);
            if(words.empty())continue;
            for(const auto& prev:routes[i]){
                for(size_t j=0;j<std::min<size_t>(words.size(),4);++j){
                    const auto& w=words[j];
                    int cost=prev.cost+w.cost+context(prev.text,w.text,end==n);
                    if(routes[end].size()<5 || cost<routes[end].back().cost)
                        offer(routes[end],{prev.text+w.text,cost});
                }
            }
            if(!i)prefixes.emplace_back(end,std::move(words));
        }
    }
    Choices result;
    auto add=[&](const Text& text,size_t used){
        if(!text.empty() && result.size()<45 &&
          std::none_of(result.begin(),result.end(),[&](const auto& item){return item.text==text;}))
            result.push_back({text,used});
    };
    // Explicit syllable boundaries disambiguate places from single syllables.
    if(code=="xi'an") add("西安",n);
    if(code=="chang'an") add("长安",n);
    if(code=="tian'anmen") add("天安门",n);
    const bool direct=!prefixes.empty() && prefixes.back().first==n;
    auto& exact=routes[n];
    auto shortcuts=n>1 && n<=16?lookup("@"+code,12):std::vector<Word>{};
    if(!exact.empty())add(exact.front().text,n);
    if(exact.empty())for(const auto& x:shortcuts)add(x.text,n);
    if(direct)for(size_t k=0;k<std::min<size_t>(5,prefixes.back().second.size());k++)
        add(prefixes.back().second[k].text,n);
    if(!direct)for(const auto& x:exact)if(x.cost-exact.front().cost<=95)add(x.text,n);
    if(exact.empty() || n<=3){
        for(const auto& x:lookup("~"+code,5))add(x.text,n);
        if(exact.empty())for(size_t i=n-1;i>0;--i)if(!routes[i].empty()){
            auto pred=lookup("~"+code.substr(i),3);
            for(const auto& x:pred)add(routes[i].front().text+x.text,n);
            if(!pred.empty())break;
        }
    }
    for(auto it=prefixes.rbegin();it!=prefixes.rend();++it)add(it->second.front().text,it->first);
    for(const auto& w:exact)add(w.text,n);
    for(const auto& w:shortcuts)add(w.text,n);
    for(auto it=prefixes.rbegin();it!=prefixes.rend();++it)for(auto& w:it->second)add(w.text,it->first);
    return result;
}
Choices Dictionary::candidates(const Text& raw)const{
    if(raw.size()>maxKeys || raw.empty() || raw.find_first_not_of("abcdefghijklmnopqrstuvwxyz'")!=Text::npos)return {};
    auto list=decode(raw);
    if(!segments || raw.size()<5 || raw.find('\'')!=Text::npos)return list;
    if(SYPhoneWholeWords(segments,segmentSize,raw.c_str()))return list;
    char fixes[4*65]={};int32_t scores[4]={};
    int count=SYPhoneRepairs(segments,segmentSize,raw.c_str(),fixes,sizeof(fixes),scores,4);
    for(int i=0;i<count;i++){
        Text spelling(fixes+65*i);
        auto alt=decode(spelling);
        if(alt.empty() || alt.front().used!=spelling.size())continue;
        auto& word=alt.front().text;
        if(std::any_of(list.begin(),list.end(),[&](const Choice& c){return c.text==word;}))continue;
        // An exact choice always remains available. Never silently replace the spelling.
        const bool partial=list.empty() || list.front().used<raw.size();
        list.insert(list.begin()+(partial?0:1),Choice{word,raw.size(),true});
        break;
    }
    return list;
}
void Session::changed() {
    ++epoch;waiting=false;committing=false;notice.clear();versions.clear();version=0;
}
void Session::reset() {
    changed();latin=false;translate=false;draft.clear();raw.clear();choices.clear();
    spellingCaret=caret=0;
}
void Session::refresh(){
    choices.clear();
    if(raw.empty())return;
    if(primary)choices=primary(raw);
    auto extra=dict.candidates(raw);
    for(auto& c:extra){
        if(choices.size()>=45)break;
        if(std::none_of(choices.begin(),choices.end(),[&](auto& old){return old.text==c.text;})){
            if(c.repair && !choices.empty())choices.insert(choices.begin()+1,std::move(c));
            else choices.push_back(std::move(c));
        }
    }
}
Result Session::emit(const Text& s){
    if(!translate)return {true,s,{}};
    if(s.size()+draft.size()>maxBytes){notice="草稿已满";return done();}
    draft.insert(caret,s);caret+=s.size();changed();
    return done();
}
Result Session::choose(size_t n){
    if(n>=choices.size()){notice="没有这个候选";return done();}
    auto c=choices[n];
    if(!c.used || c.used>raw.size() || (translate && c.text.size()+draft.size()>maxBytes)){
        notice="请缩短草稿";return done();
    }
    if(translate)changed();
    raw.erase(0,c.used);spellingCaret=raw.size();refresh();
    return emit(c.text);
}
Result Session::start(bool rewrite){
    if(!translate || !raw.empty() || waiting || draft.find_first_not_of(" \r\t\n")==Text::npos)return done();
    if(rewrite && versions.empty())return done();
    if(versions.size()>=12){notice="本句已有 12 个版本，请翻页选择";return done();}
    waiting=true;notice.clear();
    return {true,{},Request{++epoch,draft,versions}};
}
bool Session::receive(uint64_t id,Text text,const Text& error){
    if(!waiting || epoch!=id)return false;
    waiting=false;
    if(!error.empty() || text.empty()){notice=error.empty()?"未收到译文":error;return false;}
    if(std::find(versions.begin(),versions.end(),text)!=versions.end()){
        notice="表达重复，请再试一次";return false;
    }
    versions.push_back(std::move(text));version=versions.size()-1;notice.clear();return true;
}
Result Session::act(Command op,int index,const Text& value){
    switch(op){
    case Command::Translate:
        translate=!translate;
        if(waiting){++epoch;waiting=false;}
        notice.clear();return done();
    case Command::Language:{
        auto s=raw;raw.clear();spellingCaret=0;refresh();latin=!latin;
        return s.empty()?done():emit(s);
    }
    case Command::Clear:reset();return done();
    case Command::Escape:
        if(!raw.empty()){raw.clear();spellingCaret=0;refresh();notice.clear();return done();}
        if(!translate)return {};
        reset();return done();
    case Command::Move:
        if(!raw.empty()){
            if(index<0 && spellingCaret)--spellingCaret;
            if(index>0 && spellingCaret<raw.size())++spellingCaret;
        }else if(translate)caret=index<0?prior(draft,caret):after(draft,caret);
        else return {};
        return done();
    case Command::Back:
        if(!raw.empty()){
            if(spellingCaret)raw.erase(--spellingCaret,1);
            else notice="已到拼音开头";
            refresh();return done();
        }
        if(!translate)return {};
        if(caret){size_t pos=prior(draft,caret);draft.erase(pos,caret-pos);caret=pos;changed();}
        return done();
    case Command::Select:return choose(size_t(index));
    case Command::Previous:case Command::Next:
        if(translate && !versions.empty()){
            if(op==Command::Previous && version) --version;
            if(op==Command::Next && version+1<versions.size())++version;
            notice.clear();
        }
        return done();
    case Command::Rewrite:return start(true);
    case Command::Submit:
        if(!raw.empty())return choose(0);
        if(hasPreview())return done();
        return start(false);
    case Command::Insert:
        if(!translate || !raw.empty() || waiting || committing || !hasPreview())return done();
        committing=true;
        return {true,preview(),{}};
    case Command::Enter:
        if(!raw.empty()){
            auto s=raw;raw.clear();spellingCaret=0;refresh();return emit(s);
        }
        if(!translate)return {};
        return act(hasPreview()?Command::Insert:Command::Submit);
    case Command::Space:
        if(!raw.empty())return choose(0);
        if(latin)return emit(" ");
        if(!translate)return {};
        return act(hasPreview()?Command::Insert:Command::Submit);
    case Command::Literal:
        if(!raw.empty()){
            if(choices.empty() || choices.front().used!=raw.size()){notice="请先选词";return done();}
            auto result=choose(0);
            if(!translate)result.output+=value;
            else if(notice.empty())emit(value);
            return result;
        }
        return emit(value);
    case Command::Letter:
        if(latin)return emit(value);
        if(value.size()!=1 || (value[0]!='\'' && (value[0]<'a'||value[0]>'z')))return {};
        if(raw.size()>=maxKeys){notice="请先选词";return done();}
        if(translate)changed();
        raw.insert(spellingCaret,value);++spellingCaret;notice.clear();refresh();return done();
    }
    return {};
}
}

void sy::Session::confirmInsertion(bool success){
    if(!committing)return;
    committing=false;
    if(success){bool wasLatin=latin;reset();latin=wasLatin;}
    else notice="未确认填入，请核对输入框";
}

sy::Text sy::Punctuation::mark(char key)const{
    switch(key){
    case '.':return digits?"":"。";
    case ':':return digits?"":"：";
    case ',':return "，";
    case ';':return "；";
    case '?':return "？";
    case '!':return "！";
    case '\\':return "、";
    case '(':return "（";
    case ')':return "）";
    case '[':return "【";
    case ']':return "】";
    case '<':return "《";
    case '>':return "》";
    case '^':return "……";
    case '_':return "——";
    case '$':return "￥";
    case '`':return "·";
    case '"':return twofold?"”":"“";
    case '\'':return single?"’":"‘";
    default:return {};
    }
}
void sy::Punctuation::typed(std::string_view text){
    size_t start=text.size();
    while(start && text[start-1]>='0' && text[start-1]<='9')--start;
    digits=unsigned(text.size()-start)+(start?0:digits);
    auto last=[&](std::string_view open,std::string_view close,bool& state){
        auto a=text.rfind(open),b=text.rfind(close);
        if(a!=b)state=b==Text::npos||(a!=Text::npos&&a>b);
    };
    last("“","”",twofold);last("‘","’",single);
}
