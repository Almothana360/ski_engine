#ifndef SKI_TACTICAL_H
#define SKI_TACTICAL_H

#include "raylib.h"
#include "render/terrain.h"
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SKI_MAX_TACTICAL_CMDS 2048

typedef enum SkiTacticalCmdType {
    SKI_TAC_RING = 0,
    SKI_TAC_DOT,
    SKI_TAC_LINE,
    SKI_TAC_ARROW,
    SKI_TAC_ARC
} SkiTacticalCmdType;

typedef struct SkiTacticalCmd {
    SkiTacticalCmdType type;
    float x1;
    float z1;
    float x2;
    float z2;
    float radius;
    float inner_radius;
    float thickness;
    float head_width;
    float head_length;
    float yaw_deg;       // 0 = +Z, 90 = +X (matches atan2(dx, dz) and entity Y yaw)
    float sweep_deg;
    float dash_length;
    float y_offset;
    int segments;
    bool dashed;
    Color color;
    Color fill_color;
} SkiTacticalCmd;

typedef struct SkiTacticalOverlay {
    bool headless;
    float default_y_offset;
    SkiTacticalCmd *cmds;
    int count;
    int capacity;
} SkiTacticalOverlay;

// Lifecycle
SkiTacticalOverlay SkiTacticalInit(bool headless);
void SkiTacticalShutdown(SkiTacticalOverlay *tac);
void SkiTacticalClear(SkiTacticalOverlay *tac);
int SkiTacticalCount(const SkiTacticalOverlay *tac);
void SkiTacticalSetHeightOffset(SkiTacticalOverlay *tac, float y_offset);
float SkiTacticalGetHeightOffset(const SkiTacticalOverlay *tac);

// Immediate-mode terrain-hugging primitives (retained until SkiTacticalClear)
bool SkiTacticalAddRing(SkiTacticalOverlay *tac, float x, float z, float radius,
                        float thickness, Color color, Color fill_color,
                        int segments, bool dashed, float y_offset);

bool SkiTacticalAddDot(SkiTacticalOverlay *tac, float x, float z, float radius,
                       Color color, Color border_color, int segments, float y_offset);

bool SkiTacticalAddLine(SkiTacticalOverlay *tac, float x1, float z1, float x2, float z2,
                        float width, Color color, bool dashed, float dash_length, float y_offset);

bool SkiTacticalAddArrow(SkiTacticalOverlay *tac, float x1, float z1, float x2, float z2,
                         float width, float head_width, float head_length,
                         Color color, bool dashed, float dash_length, float y_offset);

bool SkiTacticalAddArc(SkiTacticalOverlay *tac, float x, float z,
                       float inner_radius, float outer_radius,
                       float yaw_deg, float sweep_deg,
                       float thickness, Color color, Color fill_color,
                       int segments, float y_offset);

// Renders all queued overlays right after SkiTerrainDraw() (no-op in headless mode)
void SkiTacticalDraw(const SkiTacticalOverlay *tac, const SkiTerrain *terrain);

#ifdef __cplusplus
}
#endif

#endif