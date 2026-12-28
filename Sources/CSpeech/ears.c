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
    const char *paraformer;
    const char *nemo_ctc;
    struct {
      const char *paths[4];
      int32_t numbers[3];
    } whisper;
    const char *tdnn;
    const char *tokens;
    int32_t num_threads;
    int32_t debug;
    const char *provider;
    const char *model_type;
    const char *modeling_unit;
    const char *bpe_vocab;
    const char *telespeech_ctc;
    struct {
      const char *paths[2];
      int32_t number;
    } sense_voice;
    const char *moonshine[5];
    const char *fire_red_asr[2];
    const char *dolphin;
    const char *zipformer_ctc;
    struct {
      const char *paths[4];
      int32_t number;
    } canary;
    const char *wenet_ctc;
    const char *omnilingual;
    const char *medasr;
    struct {
      const char *paths[6];
      int32_t numbers[4];
      const char *language;
      int32_t itn;
      const char *hotwords;
    } funasr_nano;
    const char *fire_red_asr_ctc;
    struct {
      const char *paths[4];
      int32_t numbers[5];
      const char *hotwords;
    } qwen3_asr;
    struct {
      const char *paths[3];
      int32_t numbers[2];
    } cohere_transcribe;
    const char *w2v_bert_ctc;
    const char *kaldi;
  } model;
  struct {
    const char *model;
    float scale;
  } language_model;
  const char *decoding_method;
  int32_t max_active_paths;
  const char *hotwords_file;
  float hotwords_score;
  const char *rule_fsts;
  const char *rule_fars;
  float blank_penalty;
  const char *homophones[3];
  struct {
    const char *graph;
    int32_t max_active;
  } ctc_fst;
} recognizer_config;

/** The beginning of what was heard, laid out as in c-api.h of sherpa-onnx 2.0.4. */
typedef struct {
  const char *text;
} recognizer_result;

struct otto_ears {
  void *runtime;
  void *library;
  const void *recognizer;
  const void *(*create_recognizer)(const recognizer_config *);
  void (*destroy_recognizer)(const void *);
  const void *(*create_stream)(const void *);
  const void *(*create_stream_with_names)(const void *, const char *);
  void (*destroy_stream)(const void *);
  void (*accept)(const void *, int32_t, const float *, int32_t);
  void (*decode)(const void *, const void *);
  const recognizer_result *(*result)(const void *);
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
      {"SherpaOnnxCreateOfflineRecognizer", (void **)&ears->create_recognizer},
      {"SherpaOnnxDestroyOfflineRecognizer", (void **)&ears->destroy_recognizer},
      {"SherpaOnnxCreateOfflineStream", (void **)&ears->create_stream},
      {"SherpaOnnxCreateOfflineStreamWithHotwords", (void **)&ears->create_stream_with_names},
      {"SherpaOnnxDestroyOfflineStream", (void **)&ears->destroy_stream},
      {"SherpaOnnxAcceptWaveformOffline", (void **)&ears->accept},
      {"SherpaOnnxDecodeOfflineStream", (void **)&ears->decode},
      {"SherpaOnnxGetOfflineStreamResult", (void **)&ears->result},
      {"SherpaOnnxDestroyOfflineRecognizerResult", (void **)&ears->destroy_result},
  };
  for (size_t i = 0; i < sizeof functions / sizeof *functions; i++) {
    *functions[i].place = dlsym(ears->library, functions[i].name);
    if (!*functions[i].place) return text("the engine has no %s%s", functions[i].name, "");
  }
  return NULL;
}

static char *set_up(otto_ears *ears, const char *folder, int32_t threads, float names_score) {
  enum { encoder, weights, decoder, joiner, tokens, vocabulary, all };
  static const char *const names[all] = {"encoder.int8.onnx", "encoder.int8.weights", "decoder.int8.onnx",
                                         "joiner.int8.onnx",  "tokens.txt",           "bpe.vocab"};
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
    config.model.model_type = "nemo_transducer";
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

char *otto_ears_words(otto_ears *ears, const char *names, const float *samples, int32_t count) {
  const void *stream = names && *names ? ears->create_stream_with_names(ears->recognizer, names) : NULL;
  if (!stream) stream = ears->create_stream(ears->recognizer);
  if (!stream) return NULL;
  ears->accept(stream, 16000, samples, count);
  ears->decode(ears->recognizer, stream);
  const recognizer_result *result = ears->result(stream);
  char *words = strdup(result && result->text ? result->text : "");
  if (result) ears->destroy_result(result);
  ears->destroy_stream(stream);
  if (!words) abort();
  return words;
}

void otto_ears_close(otto_ears *ears) {
  if (ears->recognizer) ears->destroy_recognizer(ears->recognizer);
  if (ears->library) dlclose(ears->library);
  if (ears->runtime) dlclose(ears->runtime);
  free(ears);
}
