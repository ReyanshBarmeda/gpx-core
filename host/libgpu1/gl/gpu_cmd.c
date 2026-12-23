// Packet stream sink and serialization helpers. Batches state entries
// into STATE packets and emits matrix, VTEX, TEXDEF, VBO, draw, clear,
// present, and fence packets.

#include "../gpu_regs.h"
#include "gpu_gl.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned char *sink_mem;
static unsigned sink_len;
static unsigned sink_cap;
static FILE *sink_file;
static unsigned packet_count;
static unsigned word_count;

static uint32_t pending_state[128];
static unsigned pending_len;

static uint32_t next_vaddr = GPU_VRAM_BASE;

static void sink_raw(const void *data, unsigned len)
{
  if (sink_file != NULL) {
    fwrite(data, 1, len, sink_file);
    return;
  }
  if (sink_len + len > sink_cap) {
    unsigned cap = sink_cap ? sink_cap : 4096u;
    while (cap < sink_len + len) {
      cap *= 2u;
    }
    sink_mem = (unsigned char *)realloc(sink_mem, cap);
    sink_cap = cap;
  }
  memcpy(sink_mem + sink_len, data, len);
  sink_len += len;
}

static void sink_word(uint32_t word)
{
  unsigned char bytes[4];
  bytes[0] = (unsigned char)(word & 0xFFu);
  bytes[1] = (unsigned char)((word >> 8) & 0xFFu);
  bytes[2] = (unsigned char)((word >> 16) & 0xFFu);
  bytes[3] = (unsigned char)((word >> 24) & 0xFFu);
  sink_raw(bytes, 4);
}

static void flush_state(void)
{
  uint32_t header;
  unsigned i;
  if (pending_len == 0) {
    return;
  }
  // Header carries the opcode in byte 0 and body word count in byte 1.
  header = (uint32_t)GPU_PKT_STATE | ((uint32_t)pending_len << 8);
  sink_word(header);
  for (i = 0; i < pending_len; i++) {
    sink_word(pending_state[i]);
  }
  word_count += pending_len + 1u;
  packet_count++;
  pending_len = 0;
}

void gpu_cmd_init(void)
{
  gpu_cmd_reset();
}

void gpu_cmd_reset(void)
{
  sink_len = 0;
  packet_count = 0;
  word_count = 0;
  pending_len = 0;
  next_vaddr = GPU_VRAM_BASE;
}

int gpu_cmd_open_file(const char *path)
{
  if (sink_file != NULL) {
    fclose(sink_file);
  }
  sink_file = fopen(path, "wb");
  if (sink_file == NULL) {
    return -1;
  }
  sink_len = 0;
  sink_cap = 0;
  free(sink_mem);
  sink_mem = NULL;
  return 0;
}

void gpu_cmd_use_memory(void)
{
  if (sink_file != NULL) {
    fclose(sink_file);
    sink_file = NULL;
  }
}

void gpu_cmd_close(void)
{
  flush_state();
  if (sink_file != NULL) {
    fclose(sink_file);
    sink_file = NULL;
  }
}

const unsigned char *gpu_cmd_data(unsigned *len)
{
  flush_state();
  if (len != NULL) {
    *len = sink_len;
  }
  return sink_mem;
}

unsigned gpu_cmd_packets(void)
{
  return packet_count;
}

unsigned gpu_cmd_words(void)
{
  return word_count;
}

void gpu_cmd_emit(unsigned char op, const uint32_t *body, unsigned words)
{
  uint32_t header;
  unsigned i;
  if (words > 255u) {
    words = 255u;
  }
  if (op != (unsigned char)GPU_PKT_STATE) {
    flush_state();
  }
  header = (uint32_t)op | (words << 8);
  sink_word(header);
  for (i = 0; i < words; i++) {
    sink_word(body[i]);
  }
  word_count += words + 1u;
  packet_count++;
}

void gpu_cmd_state(uint16_t field, uint32_t value)
{
  gpu_cmd_state_n(field, &value, 1u);
}

void gpu_cmd_state_n(uint16_t field, const uint32_t *values, unsigned count)
{
  unsigned i;
  if (count > 64u) {
    count = 64u;
  }
  if (pending_len + count + 2u > 128u) {
    flush_state();
  }
  pending_state[pending_len++] = (uint32_t)field;
  pending_state[pending_len++] = count;
  for (i = 0; i < count; i++) {
    pending_state[pending_len++] = values[i];
  }
}

void gpu_cmd_state_flush(void)
{
  flush_state();
}

void gpu_cmd_matrix(unsigned char slot, const float *m)
{
  uint32_t body[17];
  unsigned i;
  body[0] = slot;
  for (i = 0; i < 16u; i++) {
    uint32_t bits;
    memcpy(&bits, &m[i], 4);
    body[1 + i] = bits;
  }
  gpu_cmd_emit((unsigned char)GPU_PKT_MATRIX, body, 17u);
}

void gpu_cmd_vtex(const gpu_vtex *t)
{
  uint32_t body[GPU_PKT_VTEX_WORDS];
  unsigned i;
  memset(body, 0, sizeof(body));
  body[0] = t->mask;
  for (i = 0; i < GPU_ATTR_COUNT; i++) {
    body[1u + i] = t->vaddr[i];
    body[6u + i] = t->info[i];
  }
  gpu_cmd_emit((unsigned char)GPU_PKT_VTEX, body, GPU_PKT_VTEX_WORDS);
}

void gpu_cmd_clear(uint32_t mask, const float *color, float depth, uint32_t stencil)
{
  uint32_t body[GPU_PKT_CLEAR_WORDS];
  unsigned i;
  memset(body, 0, sizeof(body));
  body[0] = mask;
  memcpy(&body[1], &depth, 4);
  body[2] = stencil;
  for (i = 0; i < 4u; i++) {
    memcpy(&body[3 + i], &color[i], 4);
  }
  gpu_cmd_emit((unsigned char)GPU_PKT_CLEAR, body, GPU_PKT_CLEAR_WORDS);
}

uint32_t gpu_cmd_vbo_alloc(uint32_t size, uint32_t flags)
{
  uint32_t body[GPU_PKT_VBO_ALLOC_WORDS];
  uint32_t base;
  size = (size + 63u) & ~63u;
  if (size == 0u) {
    size = 64u;
  }
  base = next_vaddr;
  next_vaddr += size;
  body[0] = base;
  body[1] = size;
  body[2] = flags;
  body[3] = 0;
  gpu_cmd_emit((unsigned char)GPU_PKT_VBO_ALLOC, body, GPU_PKT_VBO_ALLOC_WORDS);
  return base;
}

void gpu_cmd_vbo_write(uint32_t handle, uint32_t offset, const void *data, uint32_t bytes)
{
  const unsigned char *src = (const unsigned char *)data;
  uint32_t remaining = bytes;
  uint32_t cursor = offset;
  while (remaining > 0u) {
    uint32_t chunk = remaining > 1008u ? 1008u : remaining;
    uint32_t body[3];
    unsigned words = (chunk + 3u) / 4u;
    unsigned pad_bytes = words * 4u;
    body[0] = handle;
    body[1] = cursor;
    body[2] = chunk;
    flush_state();
    sink_word((uint32_t)GPU_PKT_VBO_WRITE | ((3u + words) << 8));
    sink_word(body[0]);
    sink_word(body[1]);
    sink_word(body[2]);
    if (pad_bytes != chunk) {
      unsigned char tmp[1012];
      memcpy(tmp, src, chunk);
      memset(tmp + chunk, 0, pad_bytes - chunk);
      sink_raw(tmp, pad_bytes);
    } else {
      sink_raw(src, pad_bytes);
    }
    word_count += 4u + words;
    packet_count++;
    src += chunk;
    cursor += chunk;
    remaining -= chunk;
  }
}

void gpu_cmd_draw(uint32_t first, uint32_t count, uint32_t prim, uint16_t tag)
{
  uint32_t body[GPU_PKT_DRAW_WORDS];
  body[0] = first;
  body[1] = count;
  body[2] = prim;
  body[3] = tag;
  gpu_cmd_emit((unsigned char)GPU_PKT_DRAW, body, GPU_PKT_DRAW_WORDS);
}

void gpu_cmd_texdef(uint32_t handle, uint32_t vaddr, uint32_t w, uint32_t h,
                    uint32_t levels, uint32_t format, uint32_t sampler)
{
  uint32_t body[GPU_PKT_TEXDEF_WORDS];
  memset(body, 0, sizeof(body));
  body[0] = handle;
  body[1] = vaddr;
  body[2] = (w & 0xFFFFu) | (h << 16);
  body[3] = (levels & 0xFFu) | (format << 8);
  body[4] = sampler;
  gpu_cmd_emit((unsigned char)GPU_PKT_TEXDEF, body, GPU_PKT_TEXDEF_WORDS);
}

void gpu_cmd_fence(uint32_t seq)
{
  uint32_t body[1];
  body[0] = seq;
  gpu_cmd_emit((unsigned char)GPU_PKT_FENCE, body, GPU_PKT_FENCE_WORDS);
}

void gpu_cmd_present(uint32_t buffer, uint32_t flags)
{
  uint32_t body[2];
  body[0] = buffer;
  body[1] = flags;
  gpu_cmd_emit((unsigned char)GPU_PKT_PRESENT, body, GPU_PKT_PRESENT_WORDS);
}
