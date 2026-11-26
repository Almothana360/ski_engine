#ifndef SKI_HANDLES_H
#define SKI_HANDLES_H

#include <stdbool.h>
#include <stdint.h>

#define SKI_HANDLE_INVALID_RAW 0u

// Packed 32-bit generational handle:
//   bits [31..16] = generation (1..65535; never 0 for valid handles)
//   bits [15..0]  = pool slot index (0..65535)
static inline uint32_t SkiHandlePack(uint16_t index, uint16_t generation) {
    return ((uint32_t)generation << 16) | (uint32_t)index;
}

static inline uint16_t SkiHandleIndex(uint32_t raw) {
    return (uint16_t)(raw & 0xFFFFu);
}

static inline uint16_t SkiHandleGen(uint32_t raw) {
    return (uint16_t)((raw >> 16) & 0xFFFFu);
}

static inline uint16_t SkiHandleNextGen(uint16_t gen) {
    uint16_t next = (uint16_t)(gen + 1u);
    return (next == 0u) ? 1u : next;
}

// Strongly typed wrappers prevent accidentally mixing Asset, Entity, Body, and Sound IDs in C
typedef struct SkiAssetId  { uint32_t raw; } SkiAssetId;
typedef struct SkiEntityId { uint32_t raw; } SkiEntityId;
typedef struct SkiBodyId   { uint32_t raw; } SkiBodyId;
typedef struct SkiSoundId  { uint32_t raw; } SkiSoundId;
typedef struct SkiLoopId   { uint32_t raw; } SkiLoopId;

#define SKI_INVALID_ASSET  ((SkiAssetId)  { SKI_HANDLE_INVALID_RAW })
#define SKI_INVALID_ENTITY ((SkiEntityId) { SKI_HANDLE_INVALID_RAW })
#define SKI_INVALID_BODY   ((SkiBodyId)   { SKI_HANDLE_INVALID_RAW })
#define SKI_INVALID_SOUND  ((SkiSoundId)  { SKI_HANDLE_INVALID_RAW })
#define SKI_INVALID_LOOP   ((SkiLoopId)   { SKI_HANDLE_INVALID_RAW })

#define SKI_HANDLE_VALID(h)     ((h).raw != SKI_HANDLE_INVALID_RAW)
#define SKI_HANDLE_EQ(a, b)     ((a).raw == (b).raw)

#endif