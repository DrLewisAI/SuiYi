#pragma once
#include <cstdint>
#include <functional>
#include <string>
#include <string_view>
#include <vector>

namespace sy {
using Text=std::string;
struct Choice { Text text; size_t used; bool repair=false; };
using Choices=std::vector<Choice>;

// Dictionary bytes are supplied by each platform and outlive the decoder.
class Dictionary {
    const uint8_t *data, *segments;
    size_t length, segmentSize;
    unsigned count=0;
    struct Word { Text text; int cost; };
    std::vector<Word> lookup(std::string_view key, size_t limit) const;
    Choices decode(const Text& code) const;
public:
    Dictionary(const uint8_t* d,size_t n,const uint8_t* s,size_t size);
    bool available() const { return count>0; }
    Choices candidates(const Text& raw) const;
};

struct Request { uint64_t id=0; Text draft; std::vector<Text> previous; };
enum class Command { Select, Space, Enter, Back, Escape, Language, Translate,
                     Previous, Next, Rewrite, Submit, Clear, Literal, Letter, Move, Insert };
struct Result {
    bool handled=false;
    Text output; // host insertion, always explicit
    Request request;
};
class Session {
    Dictionary dict;
    uint64_t epoch=0;
    size_t caret=0;
    bool committing=false;
    void changed();
    void refresh();
    Result emit(const Text& s);
    Result choose(size_t i);
    Result start(bool rewrite);
public:
    explicit Session(const Dictionary& dictionary):dict(dictionary){}
    std::function<Choices(const Text&)> primary;
    Text raw, draft, notice;
    Choices choices;
    std::vector<Text> versions;
    size_t version=0, spellingCaret=0;
    bool latin=false, translate=false, waiting=false;
    void reset();
    void confirmInsertion(bool success);
    bool busy() const { return waiting; }
    bool composing() const { return !raw.empty(); }
    bool hasPreview() const {return !versions.empty();}
    size_t draftCaret() const {return caret;}
    Text preview() const {return versions.empty()?Text():versions[version];}
    Result act(Command op,int index=0,const Text& text={});
    // A result only updates the preview of the matching draft, never the host.
    bool receive(uint64_t id,Text text,const Text& error);
};

// Chinese marks for the keys of a US keyboard. Keeps only punctuation state,
// never the text around the caret.
class Punctuation {
    unsigned digits=0; // typed in a row right before the caret
    bool single=false, twofold=false; // quotes that are still open
public:
    // Empty when the key's own character stays, like the marks in 3.5 and 12:30.
    Text mark(char key) const;
    void typed(std::string_view text);
    void erased() { if(digits)--digits; }
    void moved() { digits=0; }
    // A new field. The digit still counts, because typing it may have opened the field.
    void entered() { single=twofold=false; }
};
enum class Service { DeepSeek, Helium };
Text body(Service service, const Request& request);
Text decodeReply(Service service, const Text& response);
bool preservesDetails(const Text& source,const Text& translation);
}
