#include "core.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <initializer_list>
#include <iterator>
#include <map>
#include <set>
#include <string_view>

// Compares the numbers, codes, links and names of a message with its translation.
// "1 月 5 日" and "January 5", "3 万" and "30,000" or "8 折" and "20% off" are one
// detail in two spellings. Every detail lists the forms that count as equal, and
// each text has to account for whatever the other one states in digits.
// Units, word order and the meaning of a sentence are not checked.
namespace sy {
namespace {
using Wide=std::u32string;
using View=std::u32string_view;

bool digit(char32_t c){return c>='0' && c<='9';}
bool upper(char32_t c){return c>='A' && c<='Z';}
bool letter(char32_t c){return upper(c) || (c>='a' && c<='z');}
bool in(View set,char32_t c){return c && set.find(c)!=View::npos;}
Text plain(double v){char b[40];std::snprintf(b,sizeof(b),"%.12g",v);return b;}

// Full-width letters, digits and signs become ASCII, except where they end a clause.
Wide decode(const Text& t){
    Wide s;
    for(size_t i=0;i<t.size();){
        const uint8_t b=uint8_t(t[i++]);
        int more=b<0xC0?0:b<0xE0?1:b<0xF0?2:3;
        char32_t c=more?b&(0x3F>>more):b;
        for(;more && i<t.size() && (uint8_t(t[i])&0xC0)==0x80;--more)c=c<<6|(uint8_t(t[i++])&0x3F);
        if(c>0xFF00 && c<0xFF5F && !in(U"，；！？（）",c))c-=0xFEE0;
        else if(c==0x3000 || c==0xA0 || c==0x2009 || c==0x202F)c=' ';
        else if(c==0x2010 || c==0x2011)c='-';
        else if(c==0x2019)c='\'';
        else if(c==0xBD){s+=!s.empty() && digit(s.back())?U".":U"0.";c='5';}
        const View plain=U"一二三四五六七八九十百千";
        const auto formal=View(U"壹贰叁肆伍陆柒捌玖拾佰仟").find(c);
        if(formal!=View::npos)c=plain[formal];
        for(char32_t one:{U'①',U'Ⅰ'})if(c>=one && c<one+9)c=plain[c-one];
        if(c==U'廿' || c==U'卅'){s+=c==U'廿'?U'二':U'三';c=U'十';}
        s+=c;
    }
    return s;
}

int numeral(char32_t c){
    const auto i=View(U"零一二三四五六七八九").find(c);
    return i<10?int(i):in(U"两俩",c)?2:c==U'仨'?3:c==U'〇'?0:-1;
}
// The 千 in 3 千克 and the 百 in 百分之 don't multiply.
double unit(const Wide& s,size_t i){
    const View rest=View(s).substr(std::min(i,s.size()),3);
    const char32_t c=rest.empty()?0:rest[0],next=rest.size()>1?rest[1]:0;
    if((c==U'千' && in(U"克米瓦卡赫伏焦帕兆",next)) || (c==U'百' && next==U'分' && rest.size()>2 && in(U"之百点比",rest[2])))return 0;
    return c==U'十'?10:c==U'百'?100:c==U'千'?1e3:c==U'万'?1e4:c==U'亿'?1e8:0;
}
// 1299, 1,299.50. A version or date like 2026.1.5 has the value of its first number.
double typed(const Wide& s,size_t& i,Text& raw){
    auto d=[&](size_t k){return k<s.size() && digit(s[k]);};
    double v=0,part=0,place=1;
    auto take=[&]{for(;d(i);++i){v=v*10+double(s[i]-'0');raw+=char(s[i]);}};
    take();
    if(raw.size()<4 && raw[0]!='0')
        while(i<s.size() && s[i]==',' && d(i+1) && d(i+2) && d(i+3) && !d(i+4)){++i;take();}
    int dots=0;
    for(;i<s.size() && s[i]=='.' && d(i+1);++dots)
        for(raw+='.',++i;d(i);++i){part=part*10+double(s[i]-'0');place*=10;raw+=char(s[i]);}
    return dots==1?v+part/place:v;
}
// 12, 350 万, 2万5千, 一百二, 两千零八, 十几万. "raw" keeps the digits that were typed first,
// "scale" is what a unit made of them.
double amount(const Wide& s,size_t& i,Text& raw,double& scale){
    double total=0,part=0,held=-1,last=1,first=0;
    bool zero=false;
    for(;;){
        size_t k=i;
        while(held>=0 && k<s.size() && s[k]==' ')++k;
        if(k<s.size() && (in(U"多余来几",s[k]) || (s[k]==U'个' && k+1<s.size() && s[k+1]==U'亿')))++k;
        if(k!=i && unit(s,k)>=100)i=k;
        const char32_t c=i<s.size()?s[i]:0;
        const int d=numeral(c);
        if(held<0 && digit(c)){
            Text ignored;
            held=typed(s,i,raw.empty()?raw:ignored);
        }else if(held<0 && (d>0 || (!d && last==1))){held=d;++i;}
        else if(held<0 && !d && i+1<s.size() && numeral(s[i+1])>0){zero=true;++i;}
        else if(const double u=unit(s,i)){
            if(u<1e4)part+=(held<0?1:held)*u;
            else{
                if(held>0)part+=held;
                if(!part && !total)part=1;
                total=u>1e4?(total+part)*u:total+part*u;
                part=0;
            }
            held=-1;last=u;zero=false;++i;
        }else break;
        if(!first)first=held>0?held:1;
    }
    if(held>=0)part+=last>10 && held<10 && !zero?held*last/10:held;
    scale=last>10?(total+part)/first:1;
    return total+part;
}

// The same amount in a smaller unit. 90 分钟 is an hour and a half, 10 斤 are 5 kilos or 11 pounds.
const struct {View name;double times;} units[]={
    {U"倍",100},{U"成",10},{U"分糖",10},{U"分熟",10},{U"分饱",10},{U"斤",500},{U"斤",.5},{U"斤",1.1},{U"毛",10},{U"毛",.1},{U"角",10},{U"角",.1},{U"千",1e3},
    {U"年",12},{U"季度",3},{U"个季度",3},{U"个月",30},{U"周",7},{U"星期",7},{U"个星期",7},{U"天",24},
    {U"小时",60},{U"个小时",60},{U"个钟",60},{U"刻",15},{U"分钟",60},
    {U"century",100},{U"centuries",100},{U"decade",10},{U"year",12},{U"month",30},{U"week",7},{U"day",24},
    {U"hour",60},{U"minute",60},{U"dozen",12},{U"grand",1e3}};

// 5K is a run of 5 km, but 3w is never 3
const struct {View name;const char* sign;} signs[]={
    {U"公里","k"},{U"千米","k"},{U"km","k"},{U"kilomet","k"},{U"karat","k"},{U"carat","k"},{U"瓦","w"},{U"watt","w"}};

const struct {View name;double month,day;} holidays[]={
    {U"New Year",1,1},{U"Valentine",2,14},{U"Women's Day",3,8},{U"May Day",5,1},{U"Labor Day",5,1},{U"Labour Day",5,1},
    {U"Children's Day",6,1},{U"National Day",10,1},{U"Singles",11,11},{U"Christmas",12,25}};

const std::map<Text,double>& spoken(){
    static const auto words=[]{
        std::map<Text,double> m;
        auto put=[&](std::string_view line,double v,double step){
            for(size_t i=0;i<line.size();v+=step){
                const size_t end=std::min(line.find(' ',i),line.size());
                m[Text(line.substr(i,end-i))]=v;
                i=end+1;
            }
        };
        put("zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen",0,1);
        put("first second third fourth fifth sixth seventh eighth ninth tenth eleventh twelfth thirteenth fourteenth fifteenth sixteenth seventeenth eighteenth nineteenth",1,1);
        put("twenty thirty forty fifty sixty seventy eighty ninety",20,10);
        put("twentieth thirtieth fortieth fiftieth sixtieth seventieth eightieth ninetieth",20,10);
        put("twenties thirties forties fifties sixties seventies eighties nineties",20,10);
        put("once twice thrice",1,1);
        put("double triple quadruple",2,1);
        put("doubled tripled quadrupled",2,1);
        put("ii iii iv",2,1);
        put("both couple pair",2,0);
        m["dozen"]=12;
        return m;
    }();
    return words;
}
double magnitude(Text w){
    if(!w.empty() && w.back()=='s')w.pop_back();
    return w=="hundred"?100:w=="thousand"?1e3:w=="million"?1e6:w=="billion"?1e9:w=="trillion"?1e12:0;
}
// Jan, Sept, Tues and Fridays are fine too. Returns 0 for other words.
int calendar(const Text& w,std::string_view names){
    for(size_t i=0,n=1;i<names.size();++n){
        const size_t end=std::min(names.find(' ',i),names.size());
        const Text name(names.substr(i,end-i));
        if(w==name || w==name+"s" || (w.size()>2 && w.size()<6 && name.compare(0,w.size(),w)==0))return int(n);
        i=end+1;
    }
    return 0;
}

struct Detail {
    enum Kind {Number,Half,Quarter,Month,Exact} kind=Number;
    size_t from=0,to=0;
    double value=0,scale=1;
    double month=0;  // of a day. "1 月 5 到 8 日" hands it on to the 8
    Text digits;     // without separators, empty for Chinese numerals
    bool spelled=false; // the digits of an English word
    bool firm=false;    // the other text has to account for it
    std::vector<Text> forms;
    void add(const Text& form){forms.push_back(form);}
    void add(double v){forms.push_back(plain(v));}
    void day(double m,double n){if(m>=1 && m<=12 && n>=1 && n<=31)add("d"+plain(m)+"."+plain(n));}
    // Without "a.m." or 24 hours, 3:30 may be in either half of the day.
    void clock(double h,double m,bool morning=false){
        if(!(h>=0 && h<25 && m>=0 && m<60) || h!=std::floor(h) || m!=std::floor(m))return;
        add("t"+plain(std::fmod(h,morning?12:24)*60+m));
        if(h<13 && !morning)add("t"+plain(std::fmod(h+12,24)*60+m));
        if(!m)add(h);
        if(!m && h>12)add(h-12);
    }
};

class Reader {
    Wide s;
    bool source;
    std::vector<Detail> list;

    char32_t at(size_t i)const{return i<s.size()?s[i]:0;}
    bool has(size_t i,View w)const{return i<s.size() && s.compare(i,w.size(),w)==0;}
    bool behind(size_t i,View w)const{return i>=w.size() && s.compare(i-w.size(),w.size(),w)==0;}
    bool any(size_t i,std::initializer_list<View> words)const{
        return std::any_of(words.begin(),words.end(),[&](View w){return has(i,w);});
    }
    bool after(size_t i,std::initializer_list<View> words)const{
        return std::any_of(words.begin(),words.end(),[&](View w){return behind(i,w);});
    }
    size_t blank(size_t i)const{while(at(i)==' ')++i;return i;}
    size_t back(size_t i)const{while(i && s[i-1]==' ')--i;return i;}
    Text word(size_t i)const{
        Text w;
        for(;letter(at(i));++i)w+=char(s[i]|32);
        return w;
    }
    Text ascii(size_t from,size_t to)const{
        Text t;
        for(;from<to;++from)t+=char(s[from]);
        return t;
    }
    Detail& put(Detail::Kind kind,size_t from,size_t to,double value=0){
        list.emplace_back();
        auto& d=list.back();
        d.kind=kind;d.from=from;d.to=to;d.value=value;
        return d;
    }

    // Links, addresses and @names have to stay as they are. A Chinese name may be spelled out.
    bool reference(size_t& i){
        size_t end=i;
        const auto w=word(i);
        auto name=[&](size_t k){return letter(at(k)) || digit(at(k)) || at(k)=='_';};
        if((w=="http" || w=="https") && has(i+w.size(),U"://")){
            while(at(end)>32 && at(end)<127)++end;
            const bool open=s.find(U'(',i)<end;
            while(in(U",.;:!?'\">]}",at(end-1)) || (!open && at(end-1)==')'))--end;
        }else{
            while(name(end) || in(U".+%-",at(end)))++end;
            if(at(end)!='@')return false;
            const bool address=end>i;
            for(++end;name(end) || (in(U".-",at(end)) && (address || at(end)=='-') && name(end+1));)++end;
            if(at(end-1)=='@' && (address || at(end)<128))return false;
        }
        auto& d=put(Detail::Exact,i,end);
        d.firm=at(end-1)!='@';
        d.add(ascii(i,end));
        i=end;
        return true;
    }
    // SF-2024-001, 8k2m, 729-AB: letters and digits that only make sense together.
    bool code(size_t& i){
        auto inner=[&](size_t k){return letter(at(k)) || digit(at(k));};
        size_t end=i,parts=1;
        for(;inner(end) || (end>i && in(U"-_",at(end)) && inner(end+1));++end)parts+=in(U"-_",s[end]);
        bool digits=false,mixed=false,capital=false,tail=false;
        for(size_t a=i,b;a<end;a=b+1){
            size_t turns=0,small=0;
            bool letters=true;
            for(b=a;b<end && inner(b);++b){
                if(digit(s[b]))letters=false;else small+=!upper(s[b]);
                // The x in 12x18 and the v in 1v1 are no letters of a code.
                if(b>a && digit(s[b])!=digit(s[b-1]) && !in(U"xXvV",s[b]) && !in(U"xXvV",s[b-1]))++turns;
            }
            // iPhone15Pro and S24Ultra are a name and a word. 1w2, 4k60 and 1h20min are numbers.
            size_t k=a;
            while(digit(at(k)))++k;
            const char32_t joint=at(k)|32;
            const bool loose=letter(s[a])?turns==2 && small>1:digit(at(k+1)) &&
                ((turns==2 && in(U"kwh",joint)) || (turns==3 && joint=='h' && in(U"mn",s[b-1]|32)));
            digits|=!letters;mixed|=turns>1 && !loose;tail|=turns==1 && !small;
            capital|=letters && !small && word(a)!="am" && word(a)!="pm";
        }
        if(!digits || !(mixed || (capital && (parts>2 || (parts>1 && (tail || digit(s[i])))))))return prefixed(i);
        auto t=ascii(i,end);
        auto& d=put(Detail::Exact,i,end);
        d.firm=t!="u1s1"; // slang for "honestly"
        d.add(t);
        if(std::none_of(t.begin(),t.end(),[](char c){return c>='a' && c<='z';}))for(auto& c:t)if(upper(c))c|=32;
        d.add(t);
        i=end;
        return true;
    }
    // T1, AB-729, iPhone15, Q3: letters that lead a number name it.
    bool prefixed(size_t& i){
        const auto w=word(i);
        const size_t from=i,k=i+w.size(),dash=in(U"-_",at(k));
        if(w.empty() || !digit(at(k+dash)) || Text(" am pm x rmb cny usd eur gbp hkd jpy ").find(" "+w+" ")!=Text::npos)return false;
        const bool small=!upper(s[k-1]);
        if(dash && small && (w.size()>2 || behind(i,U"-")))return false; // mid-90s, 3-in-1
        i=k+dash;
        number(i,from);
        auto& d=list.back();
        // "iPhone15" is also "the 15", P3 page 3 and S925 "925 silver". A translation may write T2 for 2 号航站楼.
        const bool one=w.size()==1,dotted=d.digits.find('.')!=d.digits.rfind('.');
        const bool keep=dotted || (small && w.size()>2) || (one && in(U"hpqv",w[0]) && d.digits.size()<4) || (source?one && d.digits.size()>2:d.digits.size()<3);
        if(!keep)d.forms.clear();
        d.add(w+d.digits);
        d.add(w+d.digits+word(i+1)); // S24 FE and S24FE
        d.kind=Detail::Exact;
        d.firm=w!="covid"; // 新冠
        return true;
    }
    void number(size_t& i,size_t from){
        Text raw;
        double scale;
        const double v=amount(s,i,raw,scale);
        const size_t dot=raw.find('.');
        const bool dotted=dot!=raw.rfind('.');
        double month=0,day=0;
        if(dotted && (v>1900 || (v>19 && v<40))){ // 2026.1.5 is January 5 too, v2.4.1 is not
            char* rest;
            month=double(std::strtol(raw.c_str()+dot+1,&rest,10));
            day=double(std::strtol(rest+1,&rest,10));
            if(*rest)day=0;
            auto& d=put(Detail::Exact,from,i);
            d.add(v);d.add(2000+v);d.add("m"+plain(month));
        }
        auto& d=put(Detail::Number,from,i,v);
        d.day(month,day);
        d.scale=scale;d.digits=raw;
        d.firm=(v!=0 && (v!=1 || !source)) || raw=="00"; // "a" and "the" may stand for 1
        if(scale==1){
            const bool key=dotted || (dot==Text::npos && raw.size()>2 && raw[0]=='0');
            if(key || raw.size()>6)d.add("#"+raw);
            if(key || raw.size()>12){d.kind=Detail::Exact;d.firm=true;return;}
            // 12.25, 618 and 1212 can be days, 8.30 a time and 2026.1 a month.
            if(dot!=Text::npos){
                const double whole=std::floor(v),part=std::atof(raw.c_str()+dot+1);
                if(raw.size()-dot<4)d.day(whole,part);
                if(raw.size()-dot==3)d.clock(whole,part);
                if(v>1900 && v<2100)d.add(whole);
            }else if(raw.size()==3 || raw.size()==4)d.day(std::floor(v/100),std::fmod(v,100));
        }
        d.add(v);
        if(scale!=1 || suffix(d,i))return;
        for(;;){
            const size_t next=at(i)=='-'?i+1:blank(i);
            const auto name=word(next);
            const double u=magnitude(name);
            if(!u)break;
            d.value*=u;d.scale*=u;d.forms={plain(d.value)};d.firm=true;
            i=d.to=next+name.size();
        }
        while(letter(at(i)))++i; // the unit in 256GB-512GB doesn't start a code
    }
    // 5k, 3w (万) and 1w2, which is 12,000. But 3m may be 3 meters.
    bool suffix(Detail& d,size_t& i){
        const auto w=word(i);
        const double v=d.value,u=w=="k"?1e3:w=="w"?1e4:w=="m" || w=="mn"?1e6:w=="b" || w=="bn"?1e9:0;
        if(!u)return false;
        i+=w.size();
        if(u<1e5){
            d.value*=u;
            if(digit(at(i)) && !digit(at(i+1)))d.forms={plain(d.value+=double(s[i++]-'0')*u/10)};
            else d.forms={plain(d.value),plain(v)+w};
            d.firm|=!d.digits.empty();
        }else d.add(v*u);
        d.scale=u;d.to=i;
        return true;
    }
    void numerals(size_t& i){
        const size_t from=i;
        size_t k=i;
        double scale=1;
        Text raw;
        while(numeral(at(k))>=0)++k;
        auto& d=put(Detail::Number,from,k);
        if(k-i>1 && k-i<13){ // 三四万, 八五折, 二零二六
            Text run;
            for(;i<k;++i){
                run+=char('0'+numeral(s[i]));
                const Wide one=s[i]+s.substr(k,8);
                size_t used=0;
                d.add(d.value=amount(one,used,raw,scale));
                d.to=k+used-1;
            }
            if(d.to==k)d.add(d.value=std::atof(run.c_str()));
        }else if(k-i<13){
            d.add(d.value=amount(s,i,raw,scale));
            if(numeral(at(i))>0 && numeral(at(i-1))>0){ // 十二三
                const Wide other=s.substr(from,i-1-from)+s[i];
                size_t used=0;
                d.add(amount(other,used,raw,scale));
                ++i;
            }
            d.to=i;
        }
        d.scale=scale;
        i=d.to;
        if(i-from==1)suffix(d,i); // 两w
        if(has(from,U"十一"))d.day(10,1); // National Day
    }
    // thirty-five, two hundred and fifty, a million, half an hour, Friday, noon
    void english(size_t& i){
        const size_t from=i;
        auto value=[](Text w){
            const auto& words=spoken();
            auto it=words.find(w);
            if(it==words.end() && w.size()>4 && w.compare(w.size()-4,4,"fold")==0)it=words.find(w.substr(0,w.size()-4));
            if(it==words.end() && !w.empty() && w.back()=='s'){w.pop_back();it=words.find(w);}
            return it==words.end()?-1:it->second;
        };
        double total=0,part=0,scale=1;
        bool found=false;
        for(size_t k=i;;){
            const auto w=word(k);
            const double u=magnitude(w),n=value(w),rest=std::fmod(part,100);
            if(u==100)part=(part?part:1)*u;
            else if(u){total+=(part || total?part:1)*u;part=0;}
            else if(n>=0 && (!found || (n>0 && (!rest || (rest>=20 && n<10 && !std::fmod(rest,10))))))part+=n;
            else if(found && scale>1 && w=="and" && value(word(k+4))>=0){k+=4;continue;}
            else break;
            if(u)scale=u;
            found=true;
            i=k+w.size();
            if(!in(U" -",at(i)) || !letter(at(i+1)))break;
            k=i+1;
        }
        if(found){
            auto& d=put(Detail::Number,from,i,total+part);
            d.scale=scale;d.digits=plain(d.value);d.spelled=true;d.add(d.value);
            return;
        }
        for(auto& h:holidays)if(has(from,h.name)){
            i=from+h.name.size();
            auto& d=put(Detail::Exact,from,i);
            d.day(h.month,h.day);d.add("m"+plain(h.month));
            return;
        }
        const auto w=word(from);
        i=from+w.size();
        if(w=="half" || w=="quarter" || w=="quarters"){
            const bool half=w=="half";
            i+=has(i,U" a ")?2:has(i,U" an ")?3:0;
            share(put(half?Detail::Half:Detail::Quarter,from,i,half?.5:.25));
            if(const double u=magnitude(word(blank(i))))list.back().add(list.back().value*u);
        }else if(w=="midnight" || w=="noon" || w=="midday"){
            auto& d=put(Detail::Number,from,i,12);
            d.clock(12,0);
            if(w=="midnight"){d.add(0.);d.add(24);}
        }else if(w=="clock" && behind(from,U"round the "))put(Detail::Number,from,i,24).add(24);
        else if(w=="a" || w=="an"){ // an hour and a half, but no 1 of its own
            if(at(i)==' ' && std::any_of(std::begin(units),std::end(units),[&](auto& u){return letter(u.name[0]) && has(i+1,u.name);}))
                put(Detail::Number,from,i,1);
        }else if(w=="decade")put(Detail::Number,from,i,10).add(10);
        else if(w=="police")put(Detail::Number,from,i,110).add(110); // who to call
        else if(w=="fire")put(Detail::Number,from,i,119).add(119);
        else if(w=="ambulance")put(Detail::Number,from,i,120).add(120);
        else if(upper(at(from))){
            const int m=calendar(w,"january february march april may june july august september october november december");
            const int day=calendar(w,"monday tuesday wednesday thursday friday saturday sunday");
            if(m)put(Detail::Month,from,i,m).add("m"+plain(m));
            else if(day)put(Detail::Exact,from,i).add("w"+plain(day));
        }
    }
    static void share(Detail& d){
        const double percent=d.value*100;
        d.add(d.value);d.add(percent);
        d.add("off"+plain(100-percent));d.add("pay"+plain(percent));
    }
    bool meridiem(size_t i,char32_t c)const{
        i=blank(i);
        return (at(i)|32)==c && (at(i+1+(at(i+1)=='.'))|32)=='m';
    }
    bool week(size_t i)const{return after(i,{U"周",U"星期",U"礼拜"});}

    // What follows a number decides which other numbers may stand for it.
    void measure(Detail& d,double v,size_t i){
        i=blank(i);
        const size_t percent=at(i)=='%'?1:word(i)=="percent"?7:has(i,U"per cent")?8:0;
        if(has(i,U"月")){d.add("m"+plain(v));d.firm|=!d.digits.empty();}
        if(any(i,{U"点",U"时"}))d.clock(v,0);
        if(meridiem(i,'a') || meridiem(i,'p'))d.clock(v,0,meridiem(i,'a'));
        if(has(i,U"折") && !has(i,U"折叠")){
            const double pay=v<10?v*10:v;
            d.forms={"off"+plain(100-pay),"pay"+plain(pay)};
            d.firm|=!d.digits.empty();
        }
        if(percent){
            d.add((word(blank(i+percent))=="of"?"pay":"off")+plain(v));
            if(v==100)d.firm=false; // "100%" is also just emphasis
        }
        if(v<1 && any(i,{U"元",U"块",U"美元",U"美金",U"刀",U"欧"}))d.add(v*100);
        if(v==10 && in(U"几来多",at(i)))d.add(12); // a dozen or so
        if(in(U"来多余",at(i)))i=blank(i+1);
        const size_t name=i+(at(i)=='-');
        if(!behind(back(d.from),U"第"))for(auto& u:units)if(has(name,u.name))d.add(v*u.times);
        for(auto& u:signs)if(has(name,u.name))d.add(plain(v)+u.sign);
    }
    static bool range(const Wide& gap){
        if(gap.size()>8)return false;
        for(View w:{U"-",U"–",U"—",U"~",U"到",U"至",U"、",U" to ",U" or ",U" and "})
            if(gap.find(w)!=Wide::npos)return true;
        return false;
    }
    static void date(Detail& d,double m,double n){
        d.day(m,n);
        d.month=m;
        d.firm|=!d.digits.empty();
    }
    // What two numbers mean next to each other: 3:30, 5 January, 2 到 3 万, 1 米 75, two and a half
    void relate(Detail& a,Detail& b){
        if(a.kind==Detail::Exact || b.kind==Detail::Exact || b.from-a.to>24)return;
        const Wide gap=s.substr(a.to,b.from-a.to);
        Wide mark;
        for(char32_t c:gap)if(c!=' ')mark+=c;
        auto both=[&](double v){a.add(v);b.add(v);};
        if(a.kind==Detail::Month || b.kind==Detail::Month){
            const bool leads=a.kind==Detail::Month;
            if(gap.size()<(leads?6:9))date(leads?b:a,leads?a.value:b.value,leads?b.value:a.value);
            return;
        }
        if(b.kind==Detail::Half){
            const bool also=gap.size()>6 && gap.compare(gap.size()-7,7,U" and a ")==0;
            const double v=a.value+.5;
            if(mark==U"点"){b.forms.clear();a.clock(a.value,30);b.clock(a.value,30);}
            else if(also || (mark.size()<4 && in(U"个年天月周时倍斤里米块岁",mark.empty()?0:mark.back()) && !has(b.to,U"价"))){
                const size_t i=mark==U"个" || gap.size()==7?b.to:a.to;
                b.forms.clear();
                both(v);measure(a,v,i);measure(b,v,i);
            }
            return;
        }
        if(b.kind==Detail::Quarter && gap.size()==1){both(a.value/4);both(a.value*25);}
        const bool to=gap==U" to ";
        if((to || gap==U" past " || gap==U" after ") && b.value<13){ // half past three
            const double m=a.value<1?a.value*60:a.value,h=to?b.value-1+(b.value==1?12:0):b.value;
            for(auto* d:{&a,&b})d->clock(h,to?60-m:m);
        }
        if(b.kind!=Detail::Number)return;
        if(range(gap)){
            if(b.scale>1 && a.scale==1)a.add(a.value*b.scale);
            if(a.month)date(b,a.month,b.value);
            if(week(a.from) && b.value<8)b.add("w"+plain(b.value));
            measure(a,a.value,b.to);
        }
        if(b.scale!=1)return;
        const double whole=a.value+b.value/(b.digits.size()>1 || b.value>9?100:10);
        if((mark==U":" || gap==U" ") && b.digits.size()==2)
            for(auto* d:{&a,&b})d->clock(a.value,b.value,meridiem(b.to,'a'));
        if(mark==U"点" || mark==U"时")for(auto* d:{&a,&b})d->clock(a.value,b.value);
        if((mark==U":" || mark==U"点") && !b.value)b.firm=false;
        if(mark.size()==1 && in(U"点块元米度",mark[0]))both(whole);
        if(mark==U"米")both(whole*100);
        if(mark==U"斤"){measure(a,whole,a.to);measure(b,whole,a.to);}
        if(mark==U"月")date(b,a.value,b.value);
        if(mark==U"-" || mark==U"/" || mark==U"·"){
            if(a.digits.size()==4){date(b,b.value,0);b.add("m"+plain(b.value));} // 2026-01
            else{a.day(a.value,b.value);b.day(a.value,b.value);}
        }
        if(mark==U"/" && b.value){
            both(a.value/b.value);
            if(a.value==24 && b.value==7)a.firm=b.firm=false;
        }
        if(a.value==b.value && (mark==U"/" || (mark==U"-" && a.value==50)))a.firm=b.firm=false; // 10/10, 50-50
        if(mark==U"。")both(a.value+b.value/std::pow(10,double(b.digits.size())));
        if(mark==U"，" && b.digits.size()==3 && a.value<1000)both(a.value*1000+b.value);
        if(gap.size()<12 && any(blank(a.to),{U"小时",U"个小时",U"h"}) && (gap==U"h" || any(blank(b.to),{U"分",U"m"}))){
            both(a.value*60+b.value);both(a.value+b.value/60);
        }
    }
    // 666, 2333 and 3q are said for their sound. 90 后 and 4S 店 have names without a number.
    bool idiom(const Detail& d)const{
        const auto& n=d.digits;
        const auto w=word(d.to);
        const size_t from=back(d.from),to=blank(d.to);
        if(in(U"元块个件人米斤台张次天号年月公只套箱份%",at(to)))return false;
        if((n.size()==2 && has(to,U"后")) || (w=="s" && has(blank(d.to+1),U"店")) || (n=="3" && w=="q"))return true;
        if((n=="88" || n=="886" || n=="520" || n=="1314") && (!from || in(U"，。！？；、…（,.!?;~\n",s[from-1])))return true;
        if(n.size()>2 && in(U"256",n[0]) && n.find_first_not_of(n[0]=='2'?'3':n[0],1)==Text::npos)return true;
        return n=="6" && (after(from,{U"太",U"真",U"老"}) || has(to,U"啊"));
    }
    void context(Detail& d){
        if(d.kind!=Detail::Number && d.kind!=Detail::Half)return;
        measure(d,d.value,d.to);
        if(d.kind==Detail::Half){
            if(has(d.to,U"个月"))d.add(2); // weeks
            if(has(d.to,U"年") && after(d.from,{U"上",U"下"}))d.add(behind(d.from,U"上")?"h1":"h2");
            return;
        }
        const auto& n=d.digits;
        if(week(d.from) && d.value<8){d.add("w"+plain(d.value));d.firm|=!n.empty();}
        if(d.value<4 && after(d.from,{U"初",U"高"}))d.add(d.value+(behind(d.from,U"初")?6:9)); // school years
        if(d.value<100 && (n.size()==2 || d.value>49) && (any(blank(d.to),{U"年",U"后"}) || at(d.to)=='s' || behind(d.from,U"'"))){
            d.add(1900+d.value);d.add(2000+d.value);
        }
        if(behind(d.from,U"千分之"))d.add(d.value/10);
        if(behind(d.from,U"万分之"))d.add(d.value/100);
        if(has(d.to,U"倍") && behind(d.from,U"了"))d.add(d.value+1); // 涨了两倍 is tripled
        if(behind(d.from,U"双")){d.day(d.value,d.value);d.firm=false;} // 双11
        if(n=="51")d.day(5,1);
        if(n=="996"){d.add(9);d.add(6);}
        if(n=="711"){d.add(7);d.add(11);}
        if(idiom(d))d.firm=false;
        if(n.empty())return;
        // Terminal 1 may be T1, "basement level 2" and "the second basement" B2.
        size_t i=d.from;
        for(int words=0;words<2;++words){
            while(i && in(U" .-",s[i-1]))--i;
            size_t from=i;
            while(from && letter(s[from-1]))--from;
            if(from==i)break;
            const auto w=word(from);
            if(!words)d.add(w+n);
            d.add(w.substr(0,1)+n);
            i=from;
        }
        for(i=d.to;letter(at(i));)++i;
        const auto next=word(blank(i));
        if(!next.empty())d.add(next.substr(0,1)+n);
    }
    // 138-0000-1234 is 13800001234.
    void phone(size_t k){
        auto part=[&](size_t n){
            const auto& t=list[n].digits;
            return t.size()>2 && t.find('.')==Text::npos && list[n].to-list[n].from==t.size();
        };
        Text all=list[k].digits;
        size_t end=k;
        while(part(k) && end-k<4 && end+1<list.size() && part(end+1) && list[end+1].from-list[end].to==1 && in(U" -",s[list[end].to]))
            all+=list[++end].digits;
        if(end>k && all.size()>6)for(size_t n=k;n<=end;++n){list[n].add("#"+all);list[n].firm=true;}
    }
public:
    Reader(const Text& text,bool source):s(decode(text)),source(source){}
    std::vector<Detail> read(){
        // Words that mean a number without spelling it.
        static const struct {View word;double value;} meant[]={
            {U"全天",24},{U"随时",24},{U"中午",12},{U"午夜",12},{U"半夜",12},{U"腊月",12},{U"翻倍",2},{U"翻番",2},{U"双",2},{U"元旦",1}};
        for(size_t i=0;i<s.size();){
            const char32_t c=s[i];
            const auto known=std::find_if(std::begin(meant),std::end(meant),[&](auto& m){return has(i,m.word);});
            if(known!=std::end(meant)){
                auto& d=put(Detail::Number,i,i+known->word.size(),known->value);
                d.add(d.value);
                if(d.value==12)d.clock(12,0);
                i=d.to;
            }else if(letter(c) || digit(c) || c=='@'){
                if(reference(i) || code(i))continue;
                if(digit(c))number(i,i);else if(letter(c))english(i);else ++i;
            }else if(c==U'半' || has(i,U"对折")){
                auto& d=put(Detail::Half,i,i+(c==U'半'?1:2),.5);
                share(d);
                i=d.to;
            }
            else if(numeral(c)>=0 || unit(s,i))numerals(i);
            else ++i;
        }
        for(size_t k=0;k+1<list.size();++k)relate(list[k],list[k+1]);
        for(auto& d:list)context(d);
        for(size_t k=0;k<list.size();++k)phone(k);
        return std::move(list);
    }
};
bool covers(const std::vector<Detail>& known,const std::vector<Detail>& stated){
    std::set<Text> forms;
    for(auto& d:known)forms.insert(d.forms.begin(),d.forms.end());
    return std::all_of(stated.begin(),stated.end(),[&](const Detail& d){
        return !d.firm || std::any_of(d.forms.begin(),d.forms.end(),[&](const Text& f){
            return forms.count(f) || (f[0]=='@' && forms.count("@"));
        });
    });
}
}
bool preservesDetails(const Text& source,const Text& translation){
    auto a=Reader(source,true).read();
    const auto b=Reader(translation,false).read();
    // "a" may stand for 1 and "7 pm" for 19:00, but either leaves fewer numbers than there were.
    auto typed=[](const std::vector<Detail>& list){
        return std::count_if(list.begin(),list.end(),[](const Detail& d){return !d.digits.empty() && !d.spelled;});
    };
    if(typed(b)>=typed(a))
        for(auto& d:a)d.firm|=!d.digits.empty() && d.kind==Detail::Number && (d.value==0 || d.value==1);
    return !translation.empty() && covers(a,b) && covers(b,a);
}
}
