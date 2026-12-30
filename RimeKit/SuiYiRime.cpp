#include "SuiYiRime.h"
#include "rime_api.h"
#include <algorithm>
#include <cstring>
#include <string>
#include <vector>

// Link the official grammar plug-in even when link-time dead stripping is enabled.
extern void rime_require_module_octagram();
static RimeApi *api = nullptr;
struct SYRimeSession {
    RimeSessionId id;
    std::string raw, preedit, commit, preview;
    std::vector<std::string> options;
    bool more = false;
    explicit SYRimeSession(RimeSessionId id) : id(id) {}
};

int SYRimeStart(const char *sharedPath, const char *userPath, int diagnostic) {
    if (api) return 1;
    if (!sharedPath || !userPath) return 0;
    rime_require_module_octagram();
    auto *a = rime_get_api();
    if (!a || !RIME_API_AVAILABLE(a, select_candidate)) return 0;
#ifndef SUIYI_RIME_MOBILE
    if (!RIME_API_AVAILABLE(a, set_input)) return 0;
#endif
    static const std::string shared(sharedPath), user(userPath), build = shared + "/build";
    static const char *modules[] = {"default", "octagram", nullptr};
    RIME_STRUCT(RimeTraits, traits);
    traits.shared_data_dir = shared.c_str();
    traits.user_data_dir = user.c_str();
    traits.prebuilt_data_dir = build.c_str();
    traits.staging_dir = build.c_str();
    traits.distribution_name = "随译";
    traits.distribution_code_name = "SuiYi";
    traits.distribution_version = "1";
    traits.app_name = "rime.suiyi";
    traits.min_log_level = diagnostic ? 0 : 3;
    traits.log_dir = "";
    traits.modules = modules;
    a->setup(&traits);
    a->initialize(&traits);
    if (!a->find_module("octagram") || !a->find_module("grammar")) {
        a->finalize();
        return 0;
    }
    api = a;
    return 1;
}
const char *SYRimeVersion() { return api ? api->get_version() : ""; }

SYRimeSession *SYRimeOpen() {
    if (!api) return nullptr;
    const auto id = api->create_session();
    if (!id) return nullptr;
    char schema[128] = {};
    if (!api->get_current_schema(id, schema, sizeof schema) ||
        std::string(schema) != "suiyi") {
        if (!api->select_schema(id, "suiyi")) {
            api->destroy_session(id);
            return nullptr;
        }
    }
    api->set_option(id, "ascii_mode", 0);
    return new SYRimeSession(id);
}
void SYRimeClose(SYRimeSession *s) {
    if (!s) return;
    api->destroy_session(s->id);
    delete s;
}
static void drain(SYRimeSession *s) {
    RIME_STRUCT(RimeCommit, commit);
    s->commit.clear();
    if (api->get_commit(s->id, &commit)) {
        if (commit.text) s->commit.assign(commit.text);
        api->free_commit(&commit);
    }
}
void SYRimeReset(SYRimeSession *s) {
    api->clear_composition(s->id);
    drain(s);
    s->raw.clear(); s->preview.clear(); s->preedit.clear(); s->commit.clear(); s->options.clear(); s->more = false;
}
int SYRimeType(SYRimeSession *s, int ascii) {
    if (ascii != '\'' && !(ascii >= 'a' && ascii <= 'z')) return 0;
    auto accepted = api->process_key(s->id, ascii, 0);
    drain(s);
    return accepted;
}
int SYRimeBackspace(SYRimeSession *s) {
    auto accepted = api->process_key(s->id, 0xff08, 0);
    drain(s);
    return accepted;
}
int SYRimeSet(SYRimeSession *s, const char *input) {
    SYRimeReset(s);
    if (!input || !input[0]) return 1;
#ifdef SUIYI_RIME_MOBILE
    // This build has replace_input instead of set_input. Edit once rather
    // than recomputing a partial composition for every preceding letter.
    if (RIME_API_AVAILABLE(api, replace_input) &&
        api->replace_input(s->id, 0, 0, input)) {
        drain(s);
        const char *actual = api->get_input(s->id);
        if (actual && std::strcmp(input, actual) == 0) return 1;
    }
    SYRimeReset(s);
    // Older mobile packages can still rebuild our own spelling.
    for (const unsigned char *p = reinterpret_cast<const unsigned char *>(input); *p; ++p) {
        if (!SYRimeType(s, *p)) { SYRimeReset(s); return 0; }
    }
    return 1;
#else
    const auto accepted = api->set_input(s->id, input);
    drain(s);
    return accepted;
#endif
}
int SYRimeChoose(SYRimeSession *s, int index) {
    if (index < 0 || (size_t)index >= s->options.size()) return 0;
    const auto selected = api->select_candidate(s->id, (size_t)index);
    drain(s);
    return selected;
}
void SYRimeRead(SYRimeSession *s, int limit) {
    s->preedit.clear();
    s->preview.clear();
    s->options.clear();
    s->more = false;
    const char *input = api->get_input(s->id);
    s->raw = input ? input : "";
    if (s->raw.empty()) return;
    RIME_STRUCT(RimeContext, ctx);
    if (api->get_context(s->id, &ctx)) {
        if (ctx.composition.preedit) s->preedit = ctx.composition.preedit;
        if (ctx.commit_text_preview) s->preview = ctx.commit_text_preview;
        api->free_context(&ctx);
    }
    if (limit == 0) return;
    RimeCandidateListIterator it = {};
    if (!api->candidate_list_begin(s->id, &it)) return;
    const size_t wanted = (size_t)std::max(1, std::min(limit, 512));
    while (api->candidate_list_next(&it)) {
        if (s->options.size() >= wanted) { s->more = true; break; }
        s->options.emplace_back(it.candidate.text ? it.candidate.text : "");
    }
    api->candidate_list_end(&it);
}
const char *SYRimeRaw(SYRimeSession *s) { return s->raw.c_str(); }
const char *SYRimePreedit(SYRimeSession *s) { return s->preedit.c_str(); }
const char *SYRimePreview(SYRimeSession *s) { return s->preview.c_str(); }
const char *SYRimeCommit(SYRimeSession *s) { return s->commit.c_str(); }
const char *SYRimeItem(SYRimeSession *s, int index) {
    return (index >= 0 && (size_t)index < s->options.size()) ? s->options[index].c_str() : "";
}
int SYRimeCount(SYRimeSession *s) { return (int)s->options.size(); }
int SYRimeHasMore(SYRimeSession *s) { return s->more; }
