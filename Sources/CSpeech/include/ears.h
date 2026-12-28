#ifndef OTTO_EARS_H
#define OTTO_EARS_H

#include <stdint.h>

/** The version of sherpa-onnx whose structures ears.c declares. No other one is used. */
#define OTTO_EARS_VERSION "2.0.4"

/** A loaded speech engine with its model. */
typedef struct otto_ears otto_ears;

/**
 * Loads the engine and the model in a folder with as many threads, and puts it at `ears`. Returns NULL, or
 * why that didn't work, to be freed by the caller.
 */
char *otto_ears_open(const char *folder, int32_t threads, float names_score, otto_ears **ears);

/**
 * The words in samples from -1 to 1, 16,000 a second, to be freed by the caller; NULL when the engine takes
 * none. The names in `names`, with a slash between them, are likelier.
 */
char *otto_ears_words(otto_ears *ears, const char *names, const float *samples, int32_t count);

/** Unloads the engine. */
void otto_ears_close(otto_ears *ears);

#endif
