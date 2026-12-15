// See chirp_ai.h. One chat model, one embedding model and one Cactus model
// at a time; the Dart AI worker isolate is the only caller (except
// chirp_llm_stop, which may come from any thread).
#include "chirp_ai.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "cactus.h"
#include "llama.h"

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

namespace {

std::string g_error;  // not thread_local: Dart may hop threads between calls
std::atomic<bool> g_stop{false};
bool g_backend = false;

llama_model* g_llm = nullptr;
llama_context* g_llm_ctx = nullptr;
// The tokens g_llm_ctx holds, so a chat only reads what changed since the
// last one (the instructions stay the same for every message).
std::vector<llama_token> g_llm_seen;

llama_model* g_emb = nullptr;
llama_context* g_emb_ctx = nullptr;

unsigned char* g_cactus_buf = nullptr;

int fail(const std::string& message) {
  g_error = message;
  return -1;
}

void quiet_log(enum ggml_log_level, const char*, void*) {}

void backend() {
  if (g_backend) return;
  // The user turned Cactus telemetry off. The engine has no networking
  // code (checked with llvm-nm), but set its switches anyway.
  setenv("CACTUS_TELEMETRY", "0", 1);
  setenv("DO_NOT_TRACK", "1", 1);
  llama_log_set(quiet_log, nullptr);
  llama_backend_init();
  g_backend = true;
}

// Minimal JSON reader for [{"role":"…","content":"…"}]: enough for what
// Dart's jsonEncode writes.
bool read_string(const char*& p, std::string& out) {
  if (*p != '"') return false;
  ++p;
  out.clear();
  while (*p && *p != '"') {
    if (*p == '\\') {
      ++p;
      switch (*p) {
        case 'n': out += '\n'; break;
        case 't': out += '\t'; break;
        case 'r': out += '\r'; break;
        case 'b': out += '\b'; break;
        case 'f': out += '\f'; break;
        case 'u': {
          unsigned code = 0;
          for (int i = 1; i <= 4; ++i) {
            char c = p[i];
            code <<= 4;
            if (c >= '0' && c <= '9') code |= c - '0';
            else if (c >= 'a' && c <= 'f') code |= c - 'a' + 10;
            else if (c >= 'A' && c <= 'F') code |= c - 'A' + 10;
            else return false;
          }
          p += 4;
          // Surrogate pair.
          if (code >= 0xD800 && code <= 0xDBFF && p[1] == '\\' && p[2] == 'u') {
            unsigned low = 0;
            for (int i = 3; i <= 6; ++i) {
              char c = p[i];
              low <<= 4;
              if (c >= '0' && c <= '9') low |= c - '0';
              else if (c >= 'a' && c <= 'f') low |= c - 'a' + 10;
              else if (c >= 'A' && c <= 'F') low |= c - 'A' + 10;
            }
            code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
            p += 6;
          }
          if (code < 0x80) out += char(code);
          else if (code < 0x800) {
            out += char(0xC0 | (code >> 6));
            out += char(0x80 | (code & 0x3F));
          } else if (code < 0x10000) {
            out += char(0xE0 | (code >> 12));
            out += char(0x80 | ((code >> 6) & 0x3F));
            out += char(0x80 | (code & 0x3F));
          } else {
            out += char(0xF0 | (code >> 18));
            out += char(0x80 | ((code >> 12) & 0x3F));
            out += char(0x80 | ((code >> 6) & 0x3F));
            out += char(0x80 | (code & 0x3F));
          }
          break;
        }
        default: out += *p;
      }
      ++p;
    } else {
      out += *p++;
    }
  }
  if (*p != '"') return false;
  ++p;
  return true;
}

void skip_ws(const char*& p) {
  while (*p == ' ' || *p == '\n' || *p == '\t' || *p == '\r') ++p;
}

bool parse_messages(const char* json,
                    std::vector<std::pair<std::string, std::string>>& out) {
  const char* p = json;
  skip_ws(p);
  if (*p++ != '[') return false;
  for (;;) {
    skip_ws(p);
    if (*p == ']') return true;
    if (*p++ != '{') return false;
    std::string role, content, key, value;
    for (;;) {
      skip_ws(p);
      if (*p == '}') { ++p; break; }
      if (!read_string(p, key)) return false;
      skip_ws(p);
      if (*p++ != ':') return false;
      skip_ws(p);
      if (!read_string(p, value)) return false;
      if (key == "role") role = value;
      if (key == "content") content = value;
      skip_ws(p);
      if (*p == ',') ++p;
    }
    out.emplace_back(role, content);
    skip_ws(p);
    if (*p == ',') ++p;
  }
}

int cactus_fail(const char* what) {
  const char* e = cactus_last_error();
  return fail(std::string(what) + ": " + (e ? e : "unknown error"));
}

}  // namespace

extern "C" {

int chirp_llm_load(const char* path, int n_ctx, int n_threads) {
  backend();
  chirp_llm_free(0);
  llama_model_params mp = llama_model_default_params();
  mp.n_gpu_layers = 0;
  g_llm = llama_model_load_from_file(path, mp);
  if (!g_llm) return fail(std::string("can't load chat model ") + path);
  llama_context_params cp = llama_context_default_params();
  cp.n_ctx = n_ctx;
  cp.n_batch = 512;
  cp.n_threads = n_threads;
  cp.n_threads_batch = n_threads;
  cp.no_perf = true;
  g_llm_ctx = llama_init_from_model(g_llm, cp);
  if (!g_llm_ctx) {
    chirp_llm_free(0);
    return fail("can't make a chat context");
  }
  return 0;
}

int chirp_llm_chat(int h, const char* messages_json, int max_tokens,
                   chirp_token_cb on_token, void* user) {
  if (h != 0 || !g_llm_ctx) return fail("no chat model loaded");
  g_stop = false;

  std::vector<std::pair<std::string, std::string>> msgs;
  if (!parse_messages(messages_json, msgs)) return fail("bad messages JSON");
  std::vector<llama_chat_message> chat;
  for (auto& m : msgs) chat.push_back({m.first.c_str(), m.second.c_str()});

  const char* tmpl = llama_model_chat_template(g_llm, nullptr);
  std::vector<char> buf(16 * 1024);
  int len = llama_chat_apply_template(tmpl, chat.data(), chat.size(), true,
                                      buf.data(), (int)buf.size());
  if (len < 0) return fail("the model's chat template isn't supported");
  if (len > (int)buf.size()) {
    buf.resize(len + 1);
    len = llama_chat_apply_template(tmpl, chat.data(), chat.size(), true,
                                    buf.data(), (int)buf.size());
  }
  std::string prompt(buf.data(), len);
  // Thinking off, the way Qwen3's own template does it (llama.cpp's built-in
  // templates don't): "/no_think" alone sometimes left a <think> that never
  // closed, and the whole reply was dropped with it.
  if (tmpl && strstr(tmpl, "enable_thinking")) {
    prompt += "<think>\n\n</think>\n\n";
  }

  const llama_vocab* vocab = llama_model_get_vocab(g_llm);
  int n = -llama_tokenize(vocab, prompt.c_str(), (int)prompt.size(), nullptr,
                          0, true, true);
  std::vector<llama_token> tokens(n);
  if (llama_tokenize(vocab, prompt.c_str(), (int)prompt.size(), tokens.data(),
                     n, true, true) < 0) {
    return fail("can't tokenize the prompt");
  }
  if ((int)tokens.size() + max_tokens > (int)llama_n_ctx(g_llm_ctx)) {
    return fail("the conversation is too long for the context");
  }

  // Keep the part both prompts share; the last token is always read again,
  // since the first reply token is sampled from it.
  size_t keep = 0;
  while (keep < g_llm_seen.size() && keep + 1 < tokens.size() &&
         g_llm_seen[keep] == tokens[keep]) {
    ++keep;
  }
  llama_memory_t memory = llama_get_memory(g_llm_ctx);
  if (!llama_memory_seq_rm(memory, 0, (llama_pos)keep, -1)) {
    llama_memory_clear(memory, true);
    keep = 0;
  }
  g_llm_seen.resize(keep);
  const size_t batch = llama_n_batch(g_llm_ctx);
  while (g_llm_seen.size() < tokens.size()) {
    if (g_stop) return 0;
    const size_t at = g_llm_seen.size();
    const int count = (int)std::min(batch, tokens.size() - at);
    if (llama_decode(g_llm_ctx,
                     llama_batch_get_one(tokens.data() + at, count)) != 0) {
      llama_memory_clear(memory, true);
      g_llm_seen.clear();
      return fail("decode failed");
    }
    g_llm_seen.insert(g_llm_seen.end(), tokens.begin() + at,
                      tokens.begin() + at + count);
  }

  // Qwen3's recommended non-thinking settings.
  llama_sampler* smpl =
      llama_sampler_chain_init(llama_sampler_chain_default_params());
  llama_sampler_chain_add(smpl, llama_sampler_init_top_p(0.8f, 1));
  llama_sampler_chain_add(smpl, llama_sampler_init_min_p(0.05f, 1));
  llama_sampler_chain_add(smpl,
      llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), 64, 1.1f, 0, 0));
  llama_sampler_chain_add(smpl, llama_sampler_init_temp(0.7f));
  llama_sampler_chain_add(smpl, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));

  int generated = 0;
  char piece[256];
  while (generated < max_tokens && !g_stop) {
    llama_token tok = llama_sampler_sample(smpl, g_llm_ctx, -1);
    if (llama_vocab_is_eog(vocab, tok)) break;
    int pn = llama_token_to_piece(vocab, tok, piece, sizeof(piece) - 1, 0, false);
    if (pn > 0) {
      piece[pn] = 0;
      on_token(piece, user);
    }
    ++generated;
    if (llama_decode(g_llm_ctx, llama_batch_get_one(&tok, 1)) != 0) {
      llama_sampler_free(smpl);
      llama_memory_clear(memory, true);
      g_llm_seen.clear();
      return fail("decode failed while generating");
    }
    g_llm_seen.push_back(tok);
  }
  llama_sampler_free(smpl);
  return generated;
}

void chirp_llm_stop(int) { g_stop = true; }

void chirp_llm_free(int) {
  g_llm_seen.clear();
  if (g_llm_ctx) llama_free(g_llm_ctx);
  if (g_llm) llama_model_free(g_llm);
  g_llm_ctx = nullptr;
  g_llm = nullptr;
}

int chirp_embed_load(const char* path) {
  backend();
  chirp_embed_free(0);
  llama_model_params mp = llama_model_default_params();
  mp.n_gpu_layers = 0;
  g_emb = llama_model_load_from_file(path, mp);
  if (!g_emb) return fail(std::string("can't load embedding model ") + path);
  llama_context_params cp = llama_context_default_params();
  cp.n_ctx = 512;
  cp.n_batch = 512;
  cp.n_ubatch = 512;
  cp.embeddings = true;
  cp.n_threads = 2;
  cp.n_threads_batch = 2;
  cp.no_perf = true;
  g_emb_ctx = llama_init_from_model(g_emb, cp);
  if (!g_emb_ctx) {
    chirp_embed_free(0);
    return fail("can't make an embedding context");
  }
  return 0;
}

int chirp_embed(int h, const char* text, float* out, int cap) {
  if (h != 0 || !g_emb_ctx) return fail("no embedding model loaded");
  const llama_vocab* vocab = llama_model_get_vocab(g_emb);
  int len = (int)strlen(text);
  int n = -llama_tokenize(vocab, text, len, nullptr, 0, true, false);
  std::vector<llama_token> tokens(std::max(n, 1));
  llama_tokenize(vocab, text, len, tokens.data(), n, true, false);
  // One ubatch, and no more than the model was trained on (511 for e5):
  // llama.cpp aborts the whole app past its last position.
  const size_t most =
      std::min(512, (int)llama_model_n_ctx_train(g_emb));
  if (tokens.size() > most) tokens.resize(most);
  llama_memory_clear(llama_get_memory(g_emb_ctx), true);
  if (llama_decode(g_emb_ctx,
                   llama_batch_get_one(tokens.data(), (int)tokens.size())) < 0) {
    return fail("embedding decode failed");
  }
  const float* v = llama_get_embeddings_seq(g_emb_ctx, 0);
  if (!v) return fail("the embedding model gave no pooled vector");
  int dims = llama_model_n_embd(g_emb);
  if (dims > cap) return fail("embedding buffer too small");
  double norm = 0;
  for (int i = 0; i < dims; ++i) norm += (double)v[i] * v[i];
  norm = norm > 0 ? std::sqrt(norm) : 1;
  for (int i = 0; i < dims; ++i) out[i] = (float)(v[i] / norm);
  return dims;
}

void chirp_embed_free(int) {
  if (g_emb_ctx) llama_free(g_emb_ctx);
  if (g_emb) llama_model_free(g_emb);
  g_emb_ctx = nullptr;
  g_emb = nullptr;
}

int chirp_cactus_load(const char* path) {
  backend();
  FILE* f = fopen(path, "rb");
  if (!f) return fail(std::string("can't open ") + path);
  fseek(f, 0, SEEK_END);
  long size = ftell(f);
  fseek(f, 0, SEEK_SET);
  unsigned char* buf = (unsigned char*)malloc(size);
  if (!buf || fread(buf, 1, size, f) != (size_t)size) {
    fclose(f);
    free(buf);
    return fail(std::string("can't read ") + path);
  }
  fclose(f);
  if (cactus_load(buf, (unsigned long long)size) < 0) {
    free(buf);
    return cactus_fail("cactus_load");
  }
  // The engine may keep pointers into the buffer: free the old one only
  // once the new model is in.
  free(g_cactus_buf);
  g_cactus_buf = buf;
  return 0;
}

int chirp_transcribe(const float* pcm, int n, const char* lang, char* out,
                     int cap) {
  int r = cactus_transcribe(pcm, n, lang, "", 0, out, cap);
  return r < 0 ? cactus_fail("cactus_transcribe") : r;
}

int chirp_stream_transcribe(const float* pcm, int n, const char* lang,
                            char* out, int cap) {
  int r = cactus_stream_transcribe_process(pcm, n, lang, "", out, cap);
  return r < 0 ? cactus_fail("cactus_stream_transcribe_process") : r;
}

int chirp_stream_stop(char* out, int cap) {
  int r = cactus_stream_transcribe_stop(out, cap);
  return r < 0 ? cactus_fail("cactus_stream_transcribe_stop") : r;
}

int chirp_describe(const unsigned char* rgb, int w, int h, char* out,
                   int cap) {
  int r = cactus_describe(rgb, w, h, "", "en", "", out, cap);
  return r < 0 ? cactus_fail("cactus_describe") : r;
}

const char* chirp_last_error(void) { return g_error.c_str(); }

}  // extern "C"
