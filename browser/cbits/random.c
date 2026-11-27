#include <wasi/api.h>
#include <stdint.h>
/* Browser WASI host supplies cryptographic random bytes, not a recycled pool. */
int exfol_random(uint8_t *bytes) { return __wasi_random_get(bytes, 16); }
