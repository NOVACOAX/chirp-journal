// Chirp's thin C layer over llama.cpp (chat, embeddings) and the Cactus
// engine (Whistle, Mirage). Dart calls these through dart:ffi
// (lib/services/ai/ai_native.dart). Every function returns a negative
// number on failure; chirp_last_error() says why.
#ifndef CHIRP_AI_H
#define CHIRP_AI_H

#ifdef __cplusplus
extern "C" {
#endif

#define CHIRP_API __attribute__((visibility("default"))) __attribute__((used))

typedef void (*chirp_token_cb)(const char* piece, void* user);

// Chat model. One at a time; returns handle 0.
CHIRP_API int chirp_llm_load(const char* path, int n_ctx, int n_threads);
// messages_json: [{"role":"system|user|assistant","content":"..."}].
// Applies the model's chat template, generates up to max_tokens, calls
// on_token for each piece. Returns the number of tokens generated. Only
// reads what differs from the last call, so max_tokens 0 gets the shared
// start of a chat ready ahead of time.
CHIRP_API int chirp_llm_chat(int h, const char* messages_json, int max_tokens,
                             chirp_token_cb on_token, void* user);
// Safe from any thread: the running chirp_llm_chat stops after its token.
CHIRP_API void chirp_llm_stop(int h);
CHIRP_API void chirp_llm_free(int h);

// Embedding model. One at a time; returns handle 0.
CHIRP_API int chirp_embed_load(const char* path);
// Writes the normalized vector into out; returns its length.
CHIRP_API int chirp_embed(int h, const char* text, float* out, int cap);
CHIRP_API void chirp_embed_free(int h);

// Cactus engine: one model at a time (Whistle or Mirage).
CHIRP_API int chirp_cactus_load(const char* path);
CHIRP_API int chirp_transcribe(const float* pcm, int n, const char* lang,
                               char* out, int cap);
CHIRP_API int chirp_stream_transcribe(const float* pcm, int n, const char* lang,
                                      char* out, int cap);
CHIRP_API int chirp_stream_stop(char* out, int cap);
CHIRP_API int chirp_describe(const unsigned char* rgb, int w, int h,
                             char* out, int cap);

CHIRP_API const char* chirp_last_error(void);

#ifdef __cplusplus
}
#endif

#endif
