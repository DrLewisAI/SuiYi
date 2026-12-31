#include "PhoneSegments.h"
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>

// Read-only SYT2 tables, built only from the bundled general lexicon.
// Lower scores are better. Offsets/lengths are checked before every lookup.
namespace {
constexpr int maxKeys = 64, maxPiece = 25, inf = 1000000;
struct Node {
    uint32_t first;
    uint16_t cost;
    uint8_t count, flags;
    char key() const { return char(flags & 127); }
    bool single() const { return (flags & 128) != 0; }
};
static_assert(sizeof(Node) == 8);

struct Trie {
    const uint8_t *bytes = nullptr;
    uint32_t count = 0;
    bool load(const uint8_t *data, size_t length) {
        if (!data || length < 16 || std::memcmp(data, "SYT2", 4)) return false;
        std::memcpy(&count, data + 4, sizeof(count));
        bytes = data + 8;
        return count && length - 8 == size_t(count) * sizeof(Node);
    }
    Node at(uint32_t index) const {
        Node result{};
        if (index < count) std::memcpy(&result, bytes + size_t(index) * 8, 8);
        return result;
    }
    bool hasChildren(Node n) const {
        return n.first > 0 && n.first < count && n.count <= 26 && n.count <= count - n.first;
    }
    uint32_t child(Node parent, char ch) const {
        if (!hasChildren(parent)) return 0;
        for (uint32_t i = parent.first; i < parent.first + parent.count; ++i) {
            char c = char(bytes[size_t(i) * 8 + 7] & 127);
            if (c >= ch) return c == ch ? i : 0;
        }
        return 0;
    }
    Node walk(const char *key, int length) const {
        Node n = at(0);
        for (int i = 0; i < length; ++i) {
            uint32_t next = child(n, key[i]);
            if (!next) return {};
            n = at(next);
        }
        return n;
    }

    // Exact segmentation cost for the literal path or a nearby tap path.
    int score(const char *raw, int length, bool wordsOnly = false) const {
        int best[maxKeys + 1];
        std::fill_n(best, length + 1, inf);
        best[0] = 0;
        for (int i = 0; i < length; ++i) {
            if (best[i] == inf) continue;
            Node n = at(0);
            for (int j = i; j < std::min(i + maxPiece, length); ++j) {
                uint32_t next = child(n, raw[j]);
                if (!next) break;
                n = at(next);
                if (n.cost && (!wordsOnly || (!n.single() && n.cost<=880))) best[j+1] = std::min(best[j+1], best[i] + n.cost + 35);
            }
        }
        return best[length];
    }
};
int validLength(const char *raw, int min, int max) {
    if (!raw) return 0;
    int size = int(strnlen(raw, max + 1));
    if (size < min || size > max) return 0;
    for (int i = 0; i < size; ++i) if (raw[i] < 'a' || raw[i] > 'z') return 0;
    return size;
}

struct Path {
    int score = inf;
    std::string spelling, parts;
    int alternate = inf;
    void offer(int cost, const Path &left, const char *piece, int length) {
        if (cost >= alternate) return;
        bool same = static_cast<int>(spelling.size()) == static_cast<int>(left.spelling.size()) + length &&
                    spelling.compare(0,left.spelling.size(),left.spelling)==0 &&
                    spelling.compare(left.spelling.size(),length,piece,length)==0;
        if (cost < score) {
            if (!same) alternate = score;
            score = cost;
            spelling = left.spelling;
            spelling.append(piece,length);
            parts = left.parts;
            if (!parts.empty()) parts.push_back(' ');
            parts.append(piece,length);
        } else if (!same) alternate = cost;
        if (left.alternate < inf)
            alternate = std::min(alternate,left.alternate + cost - left.score);
    }
};

bool adjacent(char a, char b) {
    static const auto table = [] {
        std::array<uint32_t,26> masks{};
        const std::string row[] = {"qwertyuiop","asdfghjkl","zxcvbnm"};
        const int pad[] = {0,1,3};
        for (int i=0;i<3;i++) for (int x=0;x<(int)row[i].size();x++)
            for (int j=0;j<3;j++) for (int y=0;y<(int)row[j].size();y++)
                if (std::abs(i-j)<=1 && std::abs(2*x+pad[i]-2*y-pad[j])<=2)
                    masks[row[i][x]-'a'] |= 1u << (row[j][y]-'a');
        return masks;
    }();
    return b >= 'a' && b <= 'z' && (table[a-'a'] & (1u<<(b-'a')));
}

// One-edit word lookup reuses the same trie as sentence correction. Keep
// traversal prefix-local and allocation-free. In particular, a missing key
// costs a short branch walk instead of 26 full dictionary probes per position.
struct WordSearch {
    const Trie& trie;
    const char *raw;
    int size;
    char key[maxPiece+1]{}, top[maxPiece+1]{};
    int winner = inf, second = inf;

    void offer(Node n, int depth, int penalty) {
        if (!n.cost || n.single() || n.cost > 880) return;
        int cost = n.cost + penalty;
        key[depth] = 0;
        if (!std::strcmp(key, top)) {
            winner = std::min(winner,cost);
            return;
        }
        if (cost < winner) {
            second = winner;
            winner = cost;
            std::memcpy(top,key,depth+1);
        } else { second = std::min(second,cost); }
    }
    void suffix(Node n, int pos, int depth, int penalty) {
        if (depth + size - pos > maxPiece) return;
        for (; pos < size; ++pos) {
            uint32_t next = trie.child(n,raw[pos]);
            if (!next) return;
            key[depth++]=raw[pos];
            n=trie.at(next);
        }
        offer(n,depth,penalty);
    }
    void run() {
        Node n=trie.at(0);
        for (int i=0; i<size; ++i) {
            if (!i || raw[i]!=raw[i-1])
                suffix(n,i+1,i,i+1<size && raw[i]==raw[i+1] ? 12 : 82);
            if (i+1<size && raw[i]!=raw[i+1]) {
                uint32_t a=trie.child(n,raw[i+1]);
                uint32_t b=a ? trie.child(trie.at(a),raw[i]) : 0;
                if (b) {
                    key[i]=raw[i+1]; key[i+1]=raw[i];
                    suffix(trie.at(b),i+2,i+2,0);
                }
            }
            if (!trie.hasChildren(n)) break;
            for (uint32_t k=n.first; k<n.first+n.count; ++k) {
                Node child=trie.at(k);
                char c=child.key();
                if (c<'a' || c>'z') continue;
                key[i]=c;
                if (c!=raw[i] && adjacent(raw[i],c)) suffix(child,i+1,i+1,42);
                if (trie.child(child,raw[i])) suffix(child,i,i+1,60);
            }
            uint32_t same=trie.child(n,raw[i]);
            if (!same) break;
            key[i]=raw[i];
            n=trie.at(same);
        }
    }
};

struct Search {
    const Trie& trie;
    const char *raw;
    int size, budget, start=0;
    std::array<std::array<Path,6>,maxKeys+1> dp{};
    char key[maxPiece+1]{};
    int visits = 0;

    using TapCost = std::array<std::array<uint16_t,26>,maxKeys>;
    const TapCost *touches = nullptr;
    bool allowGap = false;

    void step(Node node,int pos,int depth,int edit,int edits=0,int gap=0) {
        if (++visits>70000 || depth>maxPiece || pos>size) return;
        const int changes = touches ? edits : (edit!=0);
        if (node.cost && pos>start && (touches || !edit || (depth>=3 && pos-start>=2 && node.cost<=910))) {
            // Normal decoding uses six slots for 0...5 replacements. Only
            // the fallback search splits them into 0...2 taps x 0...1 gap.
            const int stride=allowGap ? 2:1;
            for (int k=0;k+changes<=budget;++k) {
              for (int g=0;g+gap<stride;++g) {
                auto &prev = dp[start][k*stride+g];
                if (prev.score==inf) continue;
                dp[pos][(k+changes)*stride+g+gap].offer(prev.score + node.cost + edit + 35,prev,key,depth);
              }
            }
        }
        if (pos>=size || depth>=maxPiece) return;
        if (uint32_t i=trie.child(node,raw[pos])) {
            key[depth]=raw[pos];
            step(trie.at(i),pos+1,depth+1,edit,edits,gap);
        }
        // Traverse the supported neighbours in parallel with the literal
        // path, including across word boundaries. Never manufacture a key
        // offset for a missing tap or infer taps from the desired output.
        if (touches) {
            if ((edits>=budget && (!allowGap || gap)) || !trie.hasChildren(node)) return;
            const auto &row=(*touches)[pos];
            for (uint32_t i=node.first;i<node.first+node.count;++i) {
                Node child=trie.at(i);
                char c=child.key();
                if (c<'a' || c>'z') continue;
                key[depth]=c;
                if (allowGap && !gap && (trie.child(child,raw[pos]) || (depth && child.cost)))
                    step(child,pos,depth+1,edit+205,edits,1);
                if (edits<budget && c!=raw[pos] && row[c-'a'])
                    step(child,pos+1,depth+1,edit+row[c-'a'],edits+1,gap);
            }
            return;
        }
        if (edit) return;
        // Extra key (especially a doubled letter) or reversed neighbours.
        bool repeated = (pos && raw[pos]==raw[pos-1]) || (pos+1<size && raw[pos]==raw[pos+1]);
        step(node,pos+1,depth,repeated ? 155 : 360);
        if (pos+1<size && raw[pos]!=raw[pos+1] && depth+2<=maxPiece) {
            auto i=trie.child(node,raw[pos+1]);
            if (auto j=i ? trie.child(trie.at(i),raw[pos]) : 0) {
                key[depth]=raw[pos+1]; key[depth+1]=raw[pos];
                step(trie.at(j),pos+2,depth+2,152);
            }
        }
        if (!trie.hasChildren(node)) return;
        for (uint32_t i=node.first;i<node.first+node.count;++i) {
            auto next=trie.at(i);
            const char letter = next.key();
            if (letter<'a' || letter>'z') continue;
            key[depth]=letter;
            if (letter!=raw[pos] && adjacent(raw[pos],letter)) step(next,pos+1,depth+1,246);
            // Missing letter inside a word, or just before the next word.
            // A suffix still has to match. Do not invent a trailing letter.
            if (trie.child(next,raw[pos]) || (next.cost && depth>=2))
                step(next,pos,depth+1,222);
        }
    }
    bool populate(int width) {
        dp[0][0].score=0;
        for (start=0;start<size;start++) {
            bool reachable=false;
            for (int i=0;i<width;++i) reachable |= dp[start][i].score<inf;
            if (!reachable) continue;
            step(trie.at(0),start,0,0);
            if (visits>70000) return false;
        }
        return true;
    }
    const Path *run(int additionalTap=140) {
        if (!populate(budget+1)) return nullptr;
        auto &end=dp[size];
        // Each extra edit needs independent support. An unobserved
        // insertion carries a higher penalty than a measured boundary hit.
        int extraCost=touches ? additionalTap : 365;
        int index=1;
        for (int i=2;i<=budget;++i) {
            int extra=(i-1)*extraCost;
            end[i].score=std::min(inf,end[i].score+extra);
            end[i].alternate=std::min(inf,end[i].alternate+extra);
            if (end[i].score<end[index].score) index=i;
        }
        Path &winner=end[index];
        for (int i=1;i<=budget;++i)
            if (i!=index) winner.alternate=std::min(winner.alternate,end[i].score);
        if (winner.score==inf || winner.spelling==raw || winner.score>=end[0].score+50) return nullptr;
        return &winner;
    }
};
}


// Evaluate a local error with its best exact context on both sides. A
// missing letter may belong to a single-character syllable, or a transposed
// pair may straddle two different words. Do not force either to sit in a
// long dictionary word. The amount of work is bounded by key count and
// trie depth, and never requires reading the host or materializing a corpus.
namespace {
struct SingleEdit {
    const Trie &trie;
    const char *raw;
    int n;
    int prefix[maxKeys+1],suffix[maxKeys+1];
    static constexpr int choices=4;
    struct Option {
        int score=inf,kind=0;
        char code[maxKeys+1]{};
    };
    Option top[choices];
    void send(int pos,int score,int kind,char letter=0) {
        if (score>=top[choices-1].score || score>=prefix[n]+125) return;
        const int length=n+(kind==1)-(kind==4);
        if (length>maxKeys || length<2 || pos<0 || pos>=n) return;
        Option entry{};
        std::memcpy(entry.code,raw,pos);
        if (kind==2) {
            if (pos+1>=n || raw[pos]==raw[pos+1]) return;
            entry.code[pos]=raw[pos+1];entry.code[pos+1]=raw[pos];
            std::memcpy(entry.code+pos+2,raw+pos+2,n-pos-2);
        } else if (kind==4) {
            std::memcpy(entry.code+pos,raw+pos+1,n-pos-1);
        } else {
            entry.code[pos]=letter;
            int head=pos+(kind==3);
            std::memcpy(entry.code+pos+1,raw+head,n-head);
        }
        entry.code[length]=0;
        entry.kind=kind;entry.score=score;
        for(int j=0;j<choices;j++) if(!std::strcmp(top[j].code,entry.code)){
            if (top[j].score<=score) return;
            for (int k=j;k+1<choices;k++) top[k]=top[k+1];
            top[choices-1]=Option{};
            break;
        }
        for(auto& candidate:top) if(entry.score<candidate.score) std::swap(entry,candidate);
    }
    void finish(int left,int pos,int right,Node node,int penalty,int kind,char c=0) {
        for (int j=right;j<=n;++j) {
            if (node.cost && suffix[j]<inf) {
                const int value=prefix[left]+node.cost+35+penalty+suffix[j];
                send(pos,value,kind,c);
            }
            if(j==n) break;
            auto k=trie.child(node,raw[j]);
            if(!k) break;
            node=trie.at(k);
        }
    }
    void run() {
        std::fill_n(prefix,n+1,inf);std::fill_n(suffix,n+1,inf);
        prefix[0]=suffix[n]=0;
        for (int i=0;i<n;++i) {
            if(prefix[i]==inf) continue;
            Node node=trie.at(0);
            for(int j=i;j<n;++j){
                auto at=trie.child(node,raw[j]);
                if(!at)break;
                node=trie.at(at);
                if(node.cost) prefix[j+1]=std::min(prefix[j+1],prefix[i]+node.cost+35);
            }
        }
        if (prefix[n]<n*63) return;
        for (int i=n-1;i>=0;--i) {
            Node node=trie.at(0);
            for(int j=i;j<n;++j){
                auto at=trie.child(node,raw[j]);
                if(!at)break;
                node=trie.at(at);
                if(node.cost) suffix[i]=std::min(suffix[i],suffix[j+1]+node.cost+35);
            }
        }
        for(int start=0;start<n;++start) {
            if(prefix[start]==inf) continue;
            Node node=trie.at(0);
            for(int i=start;i<n;++i) {
                if (!trie.hasChildren(node))break;
                for(uint32_t k=node.first;k<node.first+node.count;++k){
                    const Node next=trie.at(k);
                    const char c=next.key();
                    if(c<'a'||c>'z')continue;
                    // Require at least one literal letter on this token.
                    if(n<maxKeys && (trie.child(next,raw[i]) || (next.cost && i>start)))
                        finish(start,i,i,next,192,1,c);
                    if(c!=raw[i] && adjacent(raw[i],c) && (i>start || i+1<n))
                        finish(start,i,i+1,next,257,3,c);
                }
                if(i+1<n && raw[i]!=raw[i+1]) {
                    uint32_t first=trie.child(node,raw[i+1]);
                    if(first) {
                        Node at=trie.at(first);
                        if(auto second=trie.child(at,raw[i]))
                            finish(start,i,i+2,trie.at(second),142,2);
                        if(at.cost && i>start) {
                            Node tail=trie.at(0);
                            for(int j=i+1;j<n;++j){
                                uint32_t z=trie.child(tail,j==i+1?raw[i]:raw[j]);
                                if(!z)break;
                                tail=trie.at(z);
                                if(tail.cost && suffix[j+1]!=inf)
                                    send(i,prefix[start]+at.cost+tail.cost+212+suffix[j+1],2);
                            }
                        }
                    }
                }
                if(i+1<n && (i>start || trie.child(node,raw[i+1]))) {
                    const bool repeat=raw[i]==raw[i+1] || (i && raw[i]==raw[i-1]);
                    finish(start,i,i+1,node,repeat?170:355,4);
                }
                auto current=trie.child(node,raw[i]);
                if(!current)break;
                node=trie.at(current);
            }
        }
    }
};
}
extern "C" int SYPhoneRepairs(const uint8_t *data,size_t length,const char *input,
                              char *output,int capacity,int32_t *scores,int count) {
    Trie trie;
    int m=validLength(input,5,maxKeys);
    if(!m||!output||!scores||count<1||count>4||capacity<count*(maxKeys+1)||!trie.load(data,length))return 0;
    SingleEdit search{trie,input,m};
    search.run();
    int used=0;
    for(const auto& x:search.top) {
        if(used>=count || x.score==inf)break;
        std::memcpy(output+used*(maxKeys+1),x.code,maxKeys+1);
        scores[used]=int32_t(8*x.score+x.kind);
        ++used;
    }
    return used;
}

extern "C" int SYPhoneWord(const uint8_t *data, size_t length, const char *input, char *output, int capacity) {
    Trie trie;
    int m=validLength(input,4,24);
    if (!m || !output || capacity<=0 || !trie.load(data,length)) return 0;
    WordSearch search{trie,input,m};
    search.run();
    size_t size=std::strlen(search.top);
    if (!size || size >= size_t(capacity)) return 0;
    std::memcpy(output,search.top,size+1);
    return search.winner <= 715 && search.second > search.winner + 95 ? 2 : 1;
}
extern "C" int SYPhoneWholeWords(const uint8_t *data, size_t length, const char *input) {
    Trie trie;
    int m=validLength(input,1,maxKeys);
    return m && trie.load(data,length) && trie.score(input,m,true)<inf;
}
extern "C" int SYPhoneExactCost(const uint8_t *data, size_t length, const char *input) {
    Trie trie;
    int m=validLength(input,1,maxKeys);
    return m && trie.load(data,length) ? trie.score(input,m) : inf;
}
extern "C" int SYPhoneSegments(const uint8_t *data, size_t length, const char *input, char *output, int capacity) {
    Trie trie;
    int m=validLength(input,7,maxKeys);
    if (!m || !output || capacity<=0 || !trie.load(data,length)) return 0;
    Search search{trie,input,m,m>=16 ? 2:1};
    const Path *path=search.run();
    if (!path || path->parts.size()>=size_t(capacity)) return 0;
    std::memcpy(output,path->parts.c_str(),path->parts.size()+1);
    const int margin=std::min(search.dp[m][0].score,path->alternate)-path->score;
    return margin>=86 && path->score < m*193 ? 2 : 1;
}

static bool readTaps(Search::TapCost& costs, int m, const uint8_t *taps, size_t n) {
    if (!taps || !n || n>maxKeys*3*3 || n%3!=0) return false;
    for (size_t i=0;i<n;i+=3) {
        uint8_t pos=taps[i], code=taps[i+1];
        if (pos>=m || code<'a' || code>'z' || !taps[i+2]) return false;
        costs[pos][code-'a']=2*taps[i+2];
    }
    return true;
}

extern "C" int SYPhoneMixed(const uint8_t *data, size_t length, const char *input,
                            const uint8_t *taps, size_t n, char *output, int capacity) {
    Trie trie;
    int m=validLength(input,8,maxKeys-1);
    Search::TapCost costs{};
    if (!m || !output || capacity<=m+1 || !trie.load(data,length) || !readTaps(costs,m,taps,n)) return 0;
    Search search{trie,input,m,2};
    search.touches=&costs;
    search.allowGap=true;
    if (!search.populate(6)) return 0;
    auto& paths=search.dp[m];
    // Keep single-error explanations competitive. Additional touch changes
    // must each pay a penalty, even if all taps landed right on a border.
    for (int i=4;i<6;++i) {
        paths[i].score+=145;
        paths[i].alternate+=145;
    }
    int best=paths[3].score<=paths[5].score ? 3:5;
    const auto& choice=paths[best];
    if (choice.spelling.size()!=size_t(m+1) || choice.score>m*200+300) return 0;
    int competitor=choice.alternate;
    for (int i=0;i<6;++i)
        if (i!=best && paths[i].spelling!=choice.spelling) competitor=std::min(competitor,paths[i].score);
    if (choice.score>=competitor) return 0;
    std::memcpy(output,choice.spelling.c_str(),m+2);
    return choice.score+140<competitor ? 2:1;
}

extern "C" int SYPhoneSpatial(const uint8_t *data, size_t length, const char *input,
                              const uint8_t *taps, size_t n, char *output, int capacity) {
    Trie trie;
    int m=validLength(input,4,maxKeys);
    Search::TapCost costs{};
    if (!m || !output || capacity<=m || !trie.load(data,length) || !readTaps(costs,m,taps,n)) return 0;
    // Keep the conservative search separate. New paths with four or
    // five changes must not crowd out a clear single-slip repair by
    // shrinking its margin. Widen only when the first pass is uncertain.
    int base=m>=14 ? 3 : (m>=8 ? 2:1);
    int wide=std::min(5,1+(m-1)/4);
    bool found=false;
    for (int pass=0;pass<2;++pass) {
        if (pass && (wide<=base || n/3<size_t(base+1))) break;
        Search search{trie,input,m,pass ? wide:base};
        search.touches=&costs;
        const Path *path=search.run(pass ? 110:140);
        if (!path || path->score>=std::max(1050,m*204) || path->spelling.size()!=size_t(m)) continue;
        bool strong=path->score+45<search.dp[m][0].score && path->score+78<path->alternate;
        if (strong || !found) std::memcpy(output,path->spelling.c_str(),m+1);
        if (strong) return 2;
        found=true;
    }
    return found ? 1:0;
}
