/* The narrow piece of BUI that the prototype needs, expressed in bytes.
 *
 * MoonBit owns the UI tree and the agent; C owns only the conversion problems:
 * BUI speaks NUL-terminated UTF-8, MoonBit FFI speaks owned byte arrays, and
 * BUI's retained-mode callback has a fixed signature. Events are copied into a
 * small queue here so no MoonBit object is ever called from a C callback.
 */

#include <moonbit.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "BUI_kit.h"
#include "BLI_threads.h"

#ifdef _WIN32
#include <windows.h>
#else
#include <time.h>
#endif

static void bridge_sleep_ms(int32_t ms) {
#ifdef _WIN32
  Sleep((DWORD)ms);
#else
  struct timespec ts;
  ts.tv_sec = ms / 1000;
  ts.tv_nsec = (long)(ms % 1000) * 1000000L;
  nanosleep(&ts, NULL);
#endif
}

static char *copy_cstr(const uint8_t *bytes, int32_t len) {
  char *out = (char *)malloc((size_t)len + 1);
  if (!out) return NULL;
  memcpy(out, bytes, (size_t)len);
  out[len] = '\0';
  return out;
}

MOONBIT_FFI_EXPORT
BKNode *bui_node_new(const uint8_t *type, int32_t type_len) {
  char *name = copy_cstr(type, type_len);
  if (!name) return NULL;
  BKNode *node = BK_node_new(name);
  free(name);
  return node;
}

MOONBIT_FFI_EXPORT
void bui_node_add(BKNode *parent, BKNode *child) {
  BK_node_add(parent, child, -1);
}

MOONBIT_FFI_EXPORT
void bui_set_str(BKNode *node, const uint8_t *key, int32_t key_len,
                 const uint8_t *value, int32_t value_len) {
  char *k = copy_cstr(key, key_len);
  char *v = copy_cstr(value, value_len);
  if (k && v) BK_set_str(node, k, v);
  free(k);
  free(v);
}

MOONBIT_FFI_EXPORT
void bui_set_num(BKNode *node, const uint8_t *key, int32_t key_len, double value) {
  char *k = copy_cstr(key, key_len);
  if (k) BK_set_num(node, k, value);
  free(k);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t bui_get_bytes(BKNode *node, const uint8_t *key, int32_t key_len) {
  char *k = copy_cstr(key, key_len);
  if (!k) return moonbit_make_bytes_raw(0);
  const char *value = BK_get_str(node, k);
  free(k);
  if (!value) return moonbit_make_bytes_raw(0);
  int32_t len = (int32_t)strlen(value);
  moonbit_bytes_t out = moonbit_make_bytes_raw(len);
  memcpy(out, value, (size_t)len);
  return out;
}

MOONBIT_FFI_EXPORT
void bui_pack(BKNode *node, int32_t side, int32_t fill, int32_t expand) {
  BK_geom_set_manager(node, BK_GEOM_PACK);
  BK_geom_set(node, "side", side);
  BK_geom_set(node, "fill", fill);
  BK_geom_set(node, "expand", expand);
}

MOONBIT_FFI_EXPORT
BKContext *bui_context_new(BKNode *root) {
  return BK_context_new(root);
}

/* A small main-thread queue of interesting widget events. The lock is cheap
 * insurance; in this prototype writer and reader are both the main thread. */
typedef struct Event {
  BKNode *node;
  int32_t kind;
  struct Event *next;
} Event;

static Event *event_head;
static Event *event_tail;
static ThreadMutex event_lock;
static int event_lock_ready;

static void bridge_emit(void *data, BKNode *node, int kind, void *ref, double a, double b) {
  (void)data; (void)ref; (void)a; (void)b;
  if (kind != BK_EV_CLICK && kind != BK_EV_SUBMIT) return;
  Event *event = (Event *)malloc(sizeof(Event));
  if (!event) return;
  event->node = node;
  event->kind = kind;
  event->next = NULL;
  BLI_mutex_lock(&event_lock);
  if (event_tail) event_tail->next = event; else event_head = event;
  event_tail = event;
  BLI_mutex_unlock(&event_lock);
}

MOONBIT_FFI_EXPORT
void bui_install_events(BKContext *ctx) {
  if (!event_lock_ready) {
    BLI_mutex_init(&event_lock);
    event_lock_ready = 1;
  }
  BKHost host = {0};
  host.emit = bridge_emit;
  BK_context_set_host(ctx, &host);
}

static BKNode *current_event_node;
static int32_t current_event_kind;

MOONBIT_FFI_EXPORT
int32_t bui_next_event(void) {
  BLI_mutex_lock(&event_lock);
  Event *event = event_head;
  if (event) {
    event_head = event->next;
    if (!event_head) event_tail = NULL;
  }
  BLI_mutex_unlock(&event_lock);
  if (!event) return 0;
  current_event_node = event->node;
  current_event_kind = event->kind;
  free(event);
  return current_event_kind;
}

MOONBIT_FFI_EXPORT
BKNode *bui_event_node(void) {
  return current_event_node;
}

MOONBIT_FFI_EXPORT
void bui_emit_click(BKNode *node) {
  bridge_emit(NULL, node, BK_EV_CLICK, NULL, 0.0, 0.0);
}

MOONBIT_FFI_EXPORT
int32_t bui_same_node(BKNode *a, BKNode *b) {
  return a == b;
}


MOONBIT_FFI_EXPORT
void bui_focus_node(BKContext *ctx, BKNode *node) {
  BK_focus_node(ctx, node);
}

MOONBIT_FFI_EXPORT
void bui_key(BKContext *ctx, const uint8_t *text, int32_t text_len,
             const uint8_t *keysym, int32_t keysym_len) {
  char *t = copy_cstr(text, text_len);
  char *k = copy_cstr(keysym, keysym_len);
  if (t && k) BK_key(ctx, t, k, 0);
  free(t);
  free(k);
}

MOONBIT_FFI_EXPORT
BKWindow *bui_window_new(BKContext *ctx, const uint8_t *title, int32_t title_len,
                         int32_t width, int32_t height) {
  char *name = copy_cstr(title, title_len);
  if (!name) return NULL;
  BKWindow *window = BK_window_new(ctx, name, width, height);
  free(name);
  return window;
}

MOONBIT_FFI_EXPORT
void bui_window_show(BKWindow *window) { BK_window_show(window); }

MOONBIT_FFI_EXPORT
void bui_window_wake(void) { BK_window_wake(); }

/* BUI's public pump is nonblocking. The external event-loop contract wants a
 * poll call that can wait, so the prototype waits a fixed slice and then gives
 * Cocoa a turn. Eight milliseconds is deliberately small: keyboard input stays
 * immediate, and async timers cannot be delayed by more than one slice. */
MOONBIT_FFI_EXPORT
int32_t bui_poll_turn(int32_t timeout_ms) {
  (void)timeout_ms;
  bridge_sleep_ms(8);
  return BK_window_pump();
}
