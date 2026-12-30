// Offline compiler for the pinned, published LTS grammar. Invoke through
// build_phone_grammar.py. No user data, typed messages or benchmark fixtures.
// The representation follows librime-octagram 57d18b9 and Darts-clone 0.32.
#include <algorithm>
#include <array>
#include <iostream>
#include <fstream>
#include <vector>
#include <cstdint>
#include <cstring>
#include <stdexcept>
#include <unordered_map>
using namespace std;
using u8=uint8_t;
using u32=uint32_t;
using u64=uint64_t;
constexpr u32 MaxDepth=48;
void require(bool good,const char *what) { if (!good) throw runtime_error(what); }
struct Reader {
    u32 count=0;
    vector<u32> data;
    vector<u8> head,next;
    array<u8,MaxDepth+1> buf{};
    explicit Reader(const char *file) {
        ifstream in(file,ios::binary|ios::ate);
        int64_t len=in.tellg();in.seekg(0);
        char header[44]{};
        in.read(header,sizeof(header));
        require(in && !memcmp(header,"Rime::Grammar/1.0",18),"Unsupported format");
        memcpy(&count,header+36,sizeof(count));
        u32 offset;memcpy(&offset,header+40,4);
        require(count && count<(1u<<28)&& count%256==0 && len==44+int64_t(count)*4 && offset==4,"Wrong table size");
        data.resize(count);
        in.read(reinterpret_cast<char*>(data.data()),count*4);require(bool(in),"Data incomplete");
        head.assign(count,0);
        next.assign(count,0);
        for(u32 i=count;i-->1;){
            auto u=data[i]; auto label=u&0xffu;
            if(label && !(u>>31)){
                u32 base=i^label;
                next[i]=head[base];head[base]=label;
            }
        }
    }
    template<class F>void visit(F &f,u32 node=0,u32 len=0) {
        require(len<=MaxDepth && node<count,"Invalid grammar path");
        u32 u=data[node],base=node^((u>>10)<<((u&512)>>6));
        require(base<count,"Invalid grammar offset");
        if(u&256) {
            require((data[base]>>31)==1,"Missing terminal");
            buf[len]=0;
            f(buf.data(),len,data[base]&0x7fffffffu);
        }
        if(!head[base])return;
        u8 first=head[base];
        if(!next[base^first]){
            buf[len]=first;visit(f,base^first,len+1);return;
        }
        u8 children[256]; int n=0;
        for(u32 code=first;code;code=next[base^code]) children[n++]=code;
        std::sort(children,children+n);
        for(int i=0;i<n;i++){
            buf[len]=children[i];visit(f,base^children[i],len+1);
        }
    }
};
int chars(const u8 *s,int n) {
    int num=0;
    for(int i=0;i<n;num++) {
        int a=s[i];
        i+=a<128?1:(a>>4==14?1+(a&15):2);
        require(i<=n,"Invalid token boundary");
    }
    return num;
}

#include "darts.h"

#include <string>
int main(int argc,char** argv) {
 if(argc!=3) return 1;
 try {
    Reader r(argv[1]);constexpr int choice=366;
    vector<char> items;
    vector<int> values;
    vector<u32> offsets;
    items.reserve(210000000);values.reserve(23000000);offsets.reserve(23000000);
    array<unsigned,65536> freq;freq.fill(40);int code,rating;
    ifstream bias("scores");
    while(bias>>code>>rating)freq.at(code)=rating;
    array<u32,65536> uplift{};
    ifstream u("uni");while(u>>code>>rating)uplift.at(code)=rating;
    unordered_map<u32,int> bi;
    ifstream b("bi");u32 duo;while(b>>duo)bi[duo]=1;
    require(!bi.empty() && bias.eof() && u.eof() && b.eof(),"Incomplete selection data");
    auto fn=[&](const u8 *s,int n,u32 v) {
        int k=chars(s,n);
        int sum=0;
        if(n==k*2)for(int j=0;j<n;j+=2)sum+=freq[s[j]*256+s[j+1]];
        else sum=k*70;
        int bias=0;bool phrase=false;
        if(n==k*2) for(int j=0;j<n;j+=2){
            u32 h=s[j]*256+s[j+1];bias+=uplift[h];
            if(j>=2&&(uplift[h]!=0) && bi.count((u32(s[j-2])<<24)+(s[j-1]<<16)+h))phrase=true;
        }
        // Keep short context on both sides of an in-domain word, then
        // spend any remaining capacity on other very common collocations.
        int evidence=0;
        if(n==k*2) for(int j=0;j<n;j+=2) evidence+=uplift[s[j]*256+s[j+1]]>0;
        bool accept=k<=2 || (k==3 && (phrase || sum+bias>=217||v>=139000)) ||
           (k==4&&( (phrase && (evidence>=3||sum+bias>=280)) ||
             sum+2*bias+clamp((int(v)-170000)/700,-12,18)>=choice || v>=194000)) ||
           (k==5&&((phrase&&(evidence>=4||sum+bias>=355))|| sum+2*bias>=choice*5/4-15 || v!=223327)) ||
           k>=6;
        if(!accept) return;
        // Under the shipped -14 / -6 penalties these scores never help.
        if(v<=80000)return;
        require(offsets.size()<50000000,"Too many paths");
        // Quarter-unit log score quantisation increases shared suffixes.
        offsets.push_back(items.size()); values.push_back(((v+1250)/2500)*2500);
        items.insert(items.end(),s,s+n+1);
    };
    r.visit(fn);
    cout<<"retained "<<values.size()<<endl;
    vector<const char*> keys;
    for(auto n:offsets)keys.push_back(items.data()+n);
    require(!values.empty(),"Empty");
    Darts::DoubleArray trie;
    require(trie.build(keys.size(),keys.data(),nullptr,values.data())==0,"Trie build error");
    cout<<"bytes "<<trie.total_size()+44<<endl;
    for(u32 i=0;i<keys.size();++i)
        require(trie.exactMatchSearch<int>(keys[i])==values[i],"Weight mismatch");
    char header[44]={};
    memcpy(header,"Rime::Grammar/1.0",17);
    u32 count=trie.size(),off=4;
    memcpy(header+36,&count,4);
    memcpy(header+40,&off,4);
    ofstream out(argv[2],ios::binary);
    out.write(header,44);out.write(reinterpret_cast<const char*>(trie.array()),trie.total_size());out.close();
    require(bool(out),"Write failed");
 }catch(const exception &e){cerr<<e.what()<<endl;return 1;}
}
