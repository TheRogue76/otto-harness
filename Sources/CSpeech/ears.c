#define _GNU_SOURCE
#include "ears.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/** How a recognizer is set up, laid out as in c-api.h of sherpa-onnx 2.0.4. */
typedef struct {
  struct {
    int32_t sample_rate;
    int32_t feature_dim;
  } features;
  struct {
    struct {
      const char *encoder;
      const char *decoder;
      const char *joiner;
    } transducer;
    const char *paraformer[2];
    const char *zipformer2_ctc;
    const char *tokens;
    int32_t num_threads;
    const char *provider;
    int32_t debug;
    const char *model_type;
    const char *modeling_unit;
    const char *bpe_vocab;
    const char *tokens_buf;
    int32_t tokens_buf_size;
    const char *nemo_ctc;
    const char *t_one_ctc;
    const char *kaldi;
  } model;
  const char *decoding_method;
  int32_t max_active_paths;
  int32_t enable_endpoint;
  float endpoint_rules[3];
  const char *hotwords_file;
  float hotwords_score;
  struct {
    const char *graph;
    int32_t max_active;
  } ctc_fst;
  const char *rule_fsts;
  const char *rule_fars;
  float blank_penalty;
  const char *hotwords_buf;
  int32_t hotwords_buf_size;
  const char *homophones[3];
} recognizer_config;

/** The words heard so far, laid out as in c-api.h of sherpa-onnx 2.0.4. */
typedef struct {
  const char *text;
  const char *tokens;
  const char *const *tokens_arr;
  float *timestamps;
  int32_t count;
  const char *json;
} recognizer_result;

struct otto_ears {
  void *runtime;
  void *library;
  const void *recognizer;
  const void *stream;
  const void *(*create_recognizer)(const recognizer_config *);
  void (*destroy_recognizer)(const void *);
  const void *(*create_stream)(const void *);
  const void *(*create_stream_with_names)(const void *, const char *);
  void (*destroy_stream)(const void *);
  void (*accept)(const void *, int32_t, const float *, int32_t);
  int32_t (*is_ready)(const void *, const void *);
  void (*decode)(const void *, const void *);
  void (*input_finished)(const void *);
  const recognizer_result *(*result)(const void *, const void *);
  void (*destroy_result)(const recognizer_result *);
};

static char *text(const char *format, const char *first, const char *second) {
  char *made = NULL;
  return asprintf(&made, format, first, second) < 0 ? NULL : made;
}

static char *load(otto_ears *ears, const char *folder) {
  char *runtime = text("%s/%s", folder, "libonnxruntime.so");
  char *library = text("%s/%s", folder, "libsherpa-onnx-c-api.so");
  if (runtime) ears->runtime = dlopen(runtime, RTLD_NOW | RTLD_GLOBAL);
  if (ears->runtime && library) ears->library = dlopen(library, RTLD_NOW | RTLD_LOCAL);
  free(runtime);
  free(library);
  if (!ears->library) {
    const char *why = dlerror();
    return text("%s%s", why ? why : "the engine can't be loaded", "");
  }
  const char *(*version)(void) = (const char *(*)(void))dlsym(ears->library, "SherpaOnnxGetVersionStr");
  const char *found = version ? version() : "";
  if (strcmp(found, OTTO_EARS_VERSION) != 0) return text("the engine is version %s and not %s", found, OTTO_EARS_VERSION);
  const struct {
    const char *name;
    void **place;
  } functions[] = {
      {"SherpaOnnxCreateOnlineRecognizer", (void **)&ears->create_recognizer},
      {"SherpaOnnxDestroyOnlineRecognizer", (void **)&ears->destroy_recognizer},
      {"SherpaOnnxCreateOnlineStream", (void **)&ears->create_stream},
      {"SherpaOnnxCreateOnlineStreamWithHotwords", (void **)&ears->create_stream_with_names},
      {"SherpaOnnxDestroyOnlineStream", (void **)&ears->destroy_stream},
      {"SherpaOnnxOnlineStreamAcceptWaveform", (void **)&ears->accept},
      {"SherpaOnnxIsOnlineStreamReady", (void **)&ears->is_ready},
      {"SherpaOnnxDecodeOnlineStream", (void **)&ears->decode},
      {"SherpaOnnxOnlineStreamInputFinished", (void **)&ears->input_finished},
      {"SherpaOnnxGetOnlineStreamResult", (void **)&ears->result},
      {"SherpaOnnxDestroyOnlineRecognizerResult", (void **)&ears->destroy_result},
  };
  for (size_t i = 0; i < sizeof functions / sizeof *functions; i++) {
    *functions[i].place = dlsym(ears->library, functions[i].name);
    if (!*functions[i].place) return text("the engine has no %s%s", functions[i].name, "");
  }
  return NULL;
}

static char *set_up(otto_ears *ears, const char *folder, int32_t threads, float names_score) {
  enum { encoder, decoder, joiner, tokens, vocabulary, all };
  static const char *const names[all] = {"encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt", "bpe.vocab"};
  char *paths[all];
  char *problem = NULL;
  for (int i = 0; i < all; i++) {
    paths[i] = text("%s/%s", folder, names[i]);
    FILE *file = paths[i] ? fopen(paths[i], "rb") : NULL;
    if (file) fclose(file);
    else if (!problem) problem = text("%s is missing in %s", names[i], folder);
  }
  if (!problem) {
    recognizer_config config;
    memset(&config, 0, sizeof config);
    config.features.sample_rate = 16000;
    config.features.feature_dim = 80;
    config.model.transducer.encoder = paths[encoder];
    config.model.transducer.decoder = paths[decoder];
    config.model.transducer.joiner = paths[joiner];
    config.model.tokens = paths[tokens];
    config.model.num_threads = threads;
    config.model.provider = "cpu";
    config.model.modeling_unit = "bpe";
    config.model.bpe_vocab = paths[vocabulary];
    config.decoding_method = "modified_beam_search";
    config.max_active_paths = 4;
    config.hotwords_score = names_score;
    ears->recognizer = ears->create_recognizer(&config);
    if (!ears->recognizer) problem = text("the engine doesn't take the model in %s%s", folder, "");
  }
  for (int i = 0; i < all; i++) free(paths[i]);
  return problem;
}

char *otto_ears_open(const char *folder, int32_t threads, float names_score, otto_ears **ears) {
  otto_ears *made = calloc(1, sizeof *made);
  if (!made) abort();
  char *problem = load(made, folder);
  if (!problem) problem = set_up(made, folder, threads, names_score);
  if (problem) otto_ears_close(made);
  else *ears = made;
  return problem;
}

int32_t otto_ears_begin(otto_ears *ears, const char *names) {
  otto_ears_drop(ears);
  if (names && *names) ears->stream = ears->create_stream_with_names(ears->recognizer, names);
  if (!ears->stream) ears->stream = ears->create_stream(ears->recognizer);
  return ears->stream != NULL;
}

static void listen(otto_ears *ears) {
  while (ears->is_ready(ears->recognizer, ears->stream)) ears->decode(ears->recognizer, ears->stream);
}

void otto_ears_hear(otto_ears *ears, const float *samples, int32_t count) {
  if (!ears->stream || count <= 0) return;
  ears->accept(ears->stream, 16000, samples, count);
  listen(ears);
}

void otto_ears_finish(otto_ears *ears) {
  if (!ears->stream) return;
  ears->input_finished(ears->stream);
  listen(ears);
}

char *otto_ears_words(otto_ears *ears) {
  const recognizer_result *result = ears->stream ? ears->result(ears->recognizer, ears->stream) : NULL;
  char *words = strdup(result && result->text ? result->text : "");
  if (result) ears->destroy_result(result);
  if (!words) abort();
  return words;
}

void otto_ears_drop(otto_ears *ears) {
  if (ears->stream) ears->destroy_stream(ears->stream);
  ears->stream = NULL;
}

void otto_ears_close(otto_ears *ears) {
  otto_ears_drop(ears);
  if (ears->recognizer) ears->destroy_recognizer(ears->recognizer);
  if (ears->library) dlclose(ears->library);
  if (ears->runtime) dlclose(ears->runtime);
  free(ears);
}
