#ifndef OTTO_EARS_H
#define OTTO_EARS_H

#include <stdint.h>

/** The version of sherpa-onnx whose structures ears.c declares. No other one is used. */
#define OTTO_EARS_VERSION "2.0.4"

/** A loaded speech engine with the request it listens to. */
typedef struct otto_ears otto_ears;

/**
 * Loads the engine and the model in a folder with as many threads, and puts it at `ears`. Returns NULL, or
 * why that didn't work, to be freed by the caller.
 */
char *otto_ears_open(const char *folder, int32_t threads, float names_score, otto_ears **ears);

/** Begins a request in which the names on the lines of `names` are likelier; returns 0 when it can't. */
int32_t otto_ears_begin(otto_ears *ears, const char *names);

/** Listens to samples from -1 to 1, 16,000 a second. */
void otto_ears_hear(otto_ears *ears, const float *samples, int32_t count);

/** Listens to what is left, now that no more sound comes. */
void otto_ears_finish(otto_ears *ears);

/** All the words of the request so far, to be freed by the caller. */
char *otto_ears_words(otto_ears *ears);

/** Forgets the request. */
void otto_ears_drop(otto_ears *ears);

/** Unloads the engine. */
void otto_ears_close(otto_ears *ears);

#endif
