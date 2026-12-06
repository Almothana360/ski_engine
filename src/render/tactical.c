#include "render/tactical.h"
#include "raymath.h"
#include "rlgl.h"
#include <math.h>
#include <string.h>

static inline float SampleTerrainY(const SkiTerrain *terrain, float x, float z, float y_offset) {
    float y = 0.0f;
    if (terrain && terrain->loaded) {
        y = SkiTerrainIsInside(terrain, x, z)
            ? SkiTerrainGetHeight(terrain, x, z)
            : terrain->base_y;
    }
    return y + y_offset;
}

static inline Vector3 SamplePoint(const SkiTerrain *terrain, float x, float z, float y_offset) {
    return (Vector3){ x, SampleTerrainY(terrain, x, z, y_offset), z };
}

static inline void DrawColoredTri(Vector3 a, Vector3 b, Vector3 c, Color col) {
    if (col.a == 0) return;
    rlCheckRenderBatchLimit(3);
    rlBegin(RL_TRIANGLES);
        rlColor4ub(col.r, col.g, col.b, col.a);
        rlVertex3f(a.x, a.y, a.z);
        rlVertex3f(b.x, b.y, b.z);
        rlVertex3f(c.x, c.y, c.z);
    rlEnd();
}

static inline void DrawColoredQuad(Vector3 a, Vector3 b, Vector3 c, Vector3 d, Color col) {
    if (col.a == 0) return;
    rlCheckRenderBatchLimit(6);
    rlBegin(RL_TRIANGLES);
        rlColor4ub(col.r, col.g, col.b, col.a);
        rlVertex3f(a.x, a.y, a.z);
        rlVertex3f(b.x, b.y, b.z);
        rlVertex3f(c.x, c.y, c.z);

        rlVertex3f(a.x, a.y, a.z);
        rlVertex3f(c.x, c.y, c.z);
        rlVertex3f(d.x, d.y, d.z);
    rlEnd();
}

static void DrawRibbonSubdivided(const SkiTerrain *terrain,
                                 float x1, float z1, float x2, float z2,
                                 float width, float y_offset, Color col) {
    if (col.a == 0) return;
    float dx = x2 - x1;
    float dz = z2 - z1;
    float len = sqrtf(dx * dx + dz * dz);
    if (len < 1e-4f) return;

    float invLen = 1.0f / len;
    float fx = dx * invLen;
    float fz = dz * invLen;
    float rx = -fz;
    float rz =  fx;
    float hw = fmaxf(0.02f, width * 0.5f);

    int steps = (int)ceilf(len / 1.25f);
    if (steps < 1) steps = 1;
    if (steps > 128) steps = 128;

    for (int i = 0; i < steps; i++) {
        float t0 = (float)i / (float)steps;
        float t1 = (float)(i + 1) / (float)steps;
        float px0 = x1 + dx * t0;
        float pz0 = z1 + dz * t0;
        float px1 = x1 + dx * t1;
        float pz1 = z1 + dz * t1;

        Vector3 a = SamplePoint(terrain, px0 - rx * hw, pz0 - rz * hw, y_offset);
        Vector3 b = SamplePoint(terrain, px0 + rx * hw, pz0 + rz * hw, y_offset);
        Vector3 c = SamplePoint(terrain, px1 + rx * hw, pz1 + rz * hw, y_offset);
        Vector3 d = SamplePoint(terrain, px1 - rx * hw, pz1 - rz * hw, y_offset);
        DrawColoredQuad(a, b, c, d, col);
    }
}

static void DrawRibbon(const SkiTerrain *terrain,
                       float x1, float z1, float x2, float z2,
                       float width, float y_offset, Color col,
                       bool dashed, float dash_length) {
    if (col.a == 0) return;
    if (!dashed) {
        DrawRibbonSubdivided(terrain, x1, z1, x2, z2, width, y_offset, col);
        return;
    }

    float dx = x2 - x1;
    float dz = z2 - z1;
    float len = sqrtf(dx * dx + dz * dz);
    if (len < 1e-4f) return;

    float invLen = 1.0f / len;
    float fx = dx * invLen;
    float fz = dz * invLen;
    float dLen = fmaxf(0.25f, dash_length);
    float period = dLen * 1.65f;

    for (float dist = 0.0f; dist < len; dist += period) {
        float dEnd = fminf(dist + dLen, len);
        if (dEnd - dist < 0.02f) break;
        DrawRibbonSubdivided(terrain,
                             x1 + fx * dist, z1 + fz * dist,
                             x1 + fx * dEnd, z1 + fz * dEnd,
                             width, y_offset, col);
    }
}

static void DrawRingCmd(const SkiTacticalCmd *cmd, const SkiTerrain *terrain) {
    float r = fmaxf(0.05f, cmd->radius);
    float thick = Clamp(cmd->thickness, 0.02f, r * 1.9f);
    float rIn  = fmaxf(0.0f, r - thick * 0.5f);
    float rOut = r + thick * 0.5f;

    int segs = cmd->segments;
    if (segs <= 0) {
        segs = (int)Clamp(r * 8.0f, 20.0f, 72.0f);
    } else {
        segs = (int)Clamp((float)segs, 12.0f, 96.0f);
    }

    float cx = cmd->x1;
    float cz = cmd->z1;

    // Optional translucent interior disc (radially subdivided for rolling hills)
    if (cmd->fill_color.a > 0 && rIn > 0.02f) {
        int rSteps = (int)Clamp(ceilf(rIn / 4.0f), 1.0f, 8.0f);
        float fillY = cmd->y_offset - 0.004f;
        Vector3 center = SamplePoint(terrain, cx, cz, fillY);

        for (int rs = 0; rs < rSteps; rs++) {
            float rad0 = rIn * ((float)rs / (float)rSteps);
            float rad1 = rIn * ((float)(rs + 1) / (float)rSteps);

            for (int i = 0; i < segs; i++) {
                float a0 = (2.0f * PI * (float)i) / (float)segs;
                float a1 = (2.0f * PI * (float)(i + 1)) / (float)segs;
                float s0 = sinf(a0), c0 = cosf(a0);
                float s1 = sinf(a1), c1 = cosf(a1);

                Vector3 p1 = SamplePoint(terrain, cx + s0 * rad1, cz + c0 * rad1, fillY);
                Vector3 p2 = SamplePoint(terrain, cx + s1 * rad1, cz + c1 * rad1, fillY);
                if (rs == 0) {
                    DrawColoredTri(center, p1, p2, cmd->fill_color);
                } else {
                    Vector3 p0 = SamplePoint(terrain, cx + s0 * rad0, cz + c0 * rad0, fillY);
                    Vector3 p3 = SamplePoint(terrain, cx + s1 * rad0, cz + c1 * rad0, fillY);
                    DrawColoredQuad(p0, p1, p2, p3, cmd->fill_color);
                }
            }
        }
    }

    // Perimeter ring band
    if (cmd->color.a > 0) {
        int dashGroup = (segs >= 36) ? 2 : 1;
        for (int i = 0; i < segs; i++) {
            if (cmd->dashed && (((i / dashGroup) % 2) == 1)) continue;

            float a0 = (2.0f * PI * (float)i) / (float)segs;
            float a1 = (2.0f * PI * (float)(i + 1)) / (float)segs;
            float s0 = sinf(a0), c0 = cosf(a0);
            float s1 = sinf(a1), c1 = cosf(a1);

            Vector3 in0  = SamplePoint(terrain, cx + s0 * rIn,  cz + c0 * rIn,  cmd->y_offset);
            Vector3 out0 = SamplePoint(terrain, cx + s0 * rOut, cz + c0 * rOut, cmd->y_offset);
            Vector3 out1 = SamplePoint(terrain, cx + s1 * rOut, cz + c1 * rOut, cmd->y_offset);
            Vector3 in1  = SamplePoint(terrain, cx + s1 * rIn,  cz + c1 * rIn,  cmd->y_offset);
            DrawColoredQuad(in0, out0, out1, in1, cmd->color);
        }
    }
}

static void DrawDotCmd(const SkiTacticalCmd *cmd, const SkiTerrain *terrain) {
    float r = fmaxf(0.04f, cmd->radius);
    int segs = (cmd->segments >= 6) ? (int)Clamp((float)cmd->segments, 6.0f, 32.0f) : 12;
    float cx = cmd->x1;
    float cz = cmd->z1;

    Vector3 center = SamplePoint(terrain, cx, cz, cmd->y_offset);
    if (cmd->color.a > 0) {
        for (int i = 0; i < segs; i++) {
            float a0 = (2.0f * PI * (float)i) / (float)segs;
            float a1 = (2.0f * PI * (float)(i + 1)) / (float)segs;
            Vector3 p0 = SamplePoint(terrain, cx + sinf(a0) * r, cz + cosf(a0) * r, cmd->y_offset);
            Vector3 p1 = SamplePoint(terrain, cx + sinf(a1) * r, cz + cosf(a1) * r, cmd->y_offset);
            DrawColoredTri(center, p0, p1, cmd->color);
        }
    }

    // Optional crisp rim around dot (stored in fill_color)
    if (cmd->fill_color.a > 0) {
        float rOut = r + fmaxf(0.05f, r * 0.28f);
        float rimY = cmd->y_offset + 0.004f;
        for (int i = 0; i < segs; i++) {
            float a0 = (2.0f * PI * (float)i) / (float)segs;
            float a1 = (2.0f * PI * (float)(i + 1)) / (float)segs;
            float s0 = sinf(a0), c0 = cosf(a0);
            float s1 = sinf(a1), c1 = cosf(a1);
            Vector3 in0  = SamplePoint(terrain, cx + s0 * r,    cz + c0 * r,    rimY);
            Vector3 out0 = SamplePoint(terrain, cx + s0 * rOut, cz + c0 * rOut, rimY);
            Vector3 out1 = SamplePoint(terrain, cx + s1 * rOut, cz + c1 * rOut, rimY);
            Vector3 in1  = SamplePoint(terrain, cx + s1 * r,    cz + c1 * r,    rimY);
            DrawColoredQuad(in0, out0, out1, in1, cmd->fill_color);
        }
    }
}

static void DrawLineCmd(const SkiTacticalCmd *cmd, const SkiTerrain *terrain) {
    DrawRibbon(terrain, cmd->x1, cmd->z1, cmd->x2, cmd->z2,
               cmd->thickness, cmd->y_offset, cmd->color,
               cmd->dashed, cmd->dash_length);
}

static void DrawArrowCmd(const SkiTacticalCmd *cmd, const SkiTerrain *terrain) {
    if (cmd->color.a == 0) return;

    float dx = cmd->x2 - cmd->x1;
    float dz = cmd->z2 - cmd->z1;
    float len = sqrtf(dx * dx + dz * dz);
    if (len < 0.05f) return;

    float invLen = 1.0f / len;
    float fx = dx * invLen;
    float fz = dz * invLen;
    float rx = -fz;
    float rz =  fx;

    float shaftW  = fmaxf(0.04f, cmd->thickness);
    float headLen = (cmd->head_length > 0.01f) ? cmd->head_length : (shaftW * 3.2f);
    float headW   = (cmd->head_width  > 0.01f) ? cmd->head_width  : (shaftW * 2.6f);
    if (headLen > len * 0.65f) headLen = len * 0.65f;

    float sx = cmd->x2 - fx * headLen;
    float sz = cmd->z2 - fz * headLen;

    if (len > headLen + 0.02f) {
        DrawRibbon(terrain, cmd->x1, cmd->z1, sx, sz,
                   shaftW, cmd->y_offset, cmd->color,
                   cmd->dashed, cmd->dash_length);
    }

    float headY = cmd->y_offset + 0.005f;
    Vector3 tip   = SamplePoint(terrain, cmd->x2, cmd->z2, headY);
    Vector3 left  = SamplePoint(terrain, sx - rx * (headW * 0.5f), sz - rz * (headW * 0.5f), headY);
    Vector3 right = SamplePoint(terrain, sx + rx * (headW * 0.5f), sz + rz * (headW * 0.5f), headY);
    DrawColoredTri(tip, left, right, cmd->color);
}

static void DrawArcCmd(const SkiTacticalCmd *cmd, const SkiTerrain *terrain) {
    float rIn  = fmaxf(0.0f, cmd->inner_radius);
    float rOut = fmaxf(rIn + 0.05f, cmd->radius);
    float sweepDeg = Clamp(cmd->sweep_deg, 2.0f, 360.0f);

    float yawRad    = cmd->yaw_deg * DEG2RAD;
    float halfSweep = (sweepDeg * 0.5f) * DEG2RAD;
    float aStart    = yawRad - halfSweep;
    float aSpan     = sweepDeg * DEG2RAD;

    int segs = cmd->segments;
    if (segs <= 0) {
        segs = (int)Clamp(sweepDeg / 4.5f, 12.0f, 64.0f);
    } else {
        segs = (int)Clamp((float)segs, 4.0f, 96.0f);
    }

    float cx = cmd->x1;
    float cz = cmd->z1;

    // 1. Translucent sector fill (radially subdivided so large firing arcs conform to hills)
    if (cmd->fill_color.a > 0) {
        int rSteps = (int)Clamp(ceilf((rOut - rIn) / 4.0f), 1.0f, 10.0f);
        float fillY = cmd->y_offset - 0.004f;
        Vector3 center = SamplePoint(terrain, cx, cz, fillY);

        for (int rs = 0; rs < rSteps; rs++) {
            float rad0 = rIn + (rOut - rIn) * ((float)rs / (float)rSteps);
            float rad1 = rIn + (rOut - rIn) * ((float)(rs + 1) / (float)rSteps);

            for (int i = 0; i < segs; i++) {
                float a0 = aStart + aSpan * ((float)i / (float)segs);
                float a1 = aStart + aSpan * ((float)(i + 1) / (float)segs);
                float s0 = sinf(a0), c0 = cosf(a0);
                float s1 = sinf(a1), c1 = cosf(a1);

                Vector3 p1 = SamplePoint(terrain, cx + s0 * rad1, cz + c0 * rad1, fillY);
                Vector3 p2 = SamplePoint(terrain, cx + s1 * rad1, cz + c1 * rad1, fillY);
                if (rad0 < 0.005f) {
                    DrawColoredTri(center, p1, p2, cmd->fill_color);
                } else {
                    Vector3 p0 = SamplePoint(terrain, cx + s0 * rad0, cz + c0 * rad0, fillY);
                    Vector3 p3 = SamplePoint(terrain, cx + s1 * rad0, cz + c1 * rad0, fillY);
                    DrawColoredQuad(p0, p1, p2, p3, cmd->fill_color);
                }
            }
        }
    }

    // 2. Crisp perimeter border (outer arc, optional inner arc, and side rays)
    if (cmd->color.a > 0 && cmd->thickness > 0.005f) {
        float halfT = cmd->thickness * 0.5f;
        float out0R = fmaxf(0.0f, rOut - halfT);
        float out1R = rOut + halfT;

        for (int i = 0; i < segs; i++) {
            float a0 = aStart + aSpan * ((float)i / (float)segs);
            float a1 = aStart + aSpan * ((float)(i + 1) / (float)segs);
            float s0 = sinf(a0), c0 = cosf(a0);
            float s1 = sinf(a1), c1 = cosf(a1);

            Vector3 q0 = SamplePoint(terrain, cx + s0 * out0R, cz + c0 * out0R, cmd->y_offset);
            Vector3 q1 = SamplePoint(terrain, cx + s0 * out1R, cz + c0 * out1R, cmd->y_offset);
            Vector3 q2 = SamplePoint(terrain, cx + s1 * out1R, cz + c1 * out1R, cmd->y_offset);
            Vector3 q3 = SamplePoint(terrain, cx + s1 * out0R, cz + c1 * out0R, cmd->y_offset);
            DrawColoredQuad(q0, q1, q2, q3, cmd->color);

            if (rIn > 0.05f) {
                float in0R = fmaxf(0.0f, rIn - halfT);
                float in1R = rIn + halfT;
                Vector3 i0 = SamplePoint(terrain, cx + s0 * in0R, cz + c0 * in0R, cmd->y_offset);
                Vector3 i1 = SamplePoint(terrain, cx + s0 * in1R, cz + c0 * in1R, cmd->y_offset);
                Vector3 i2 = SamplePoint(terrain, cx + s1 * in1R, cz + c1 * in1R, cmd->y_offset);
                Vector3 i3 = SamplePoint(terrain, cx + s1 * in0R, cz + c1 * in0R, cmd->y_offset);
                DrawColoredQuad(i0, i1, i2, i3, cmd->color);
            }
        }

        if (sweepDeg < 359.0f) {
            float sA = sinf(aStart), cA = cosf(aStart);
            float aEnd = aStart + aSpan;
            float sB = sinf(aEnd),   cB = cosf(aEnd);

            DrawRibbonSubdivided(terrain,
                                 cx + sA * rIn,  cz + cA * rIn,
                                 cx + sA * rOut, cz + cA * rOut,
                                 cmd->thickness, cmd->y_offset, cmd->color);
            DrawRibbonSubdivided(terrain,
                                 cx + sB * rIn,  cz + cB * rIn,
                                 cx + sB * rOut, cz + cB * rOut,
                                 cmd->thickness, cmd->y_offset, cmd->color);
        }
    }
}

// =============================================================================
// Public API
// =============================================================================
SkiTacticalOverlay SkiTacticalInit(bool headless) {
    SkiTacticalOverlay tac = { 0 };
    tac.headless         = headless;
    tac.default_y_offset = 0.09f;
    tac.capacity         = SKI_MAX_TACTICAL_CMDS;
    tac.cmds             = (SkiTacticalCmd *)MemAlloc((unsigned int)tac.capacity * sizeof(SkiTacticalCmd));
    tac.count            = 0;
    return tac;
}

void SkiTacticalShutdown(SkiTacticalOverlay *tac) {
    if (!tac) return;
    if (tac->cmds) MemFree(tac->cmds);
    memset(tac, 0, sizeof(*tac));
}

void SkiTacticalClear(SkiTacticalOverlay *tac) {
    if (!tac) return;
    tac->count = 0;
}

int SkiTacticalCount(const SkiTacticalOverlay *tac) {
    return tac ? tac->count : 0;
}

void SkiTacticalSetHeightOffset(SkiTacticalOverlay *tac, float y_offset) {
    if (!tac) return;
    tac->default_y_offset = Clamp(y_offset, 0.01f, 2.0f);
}

float SkiTacticalGetHeightOffset(const SkiTacticalOverlay *tac) {
    return tac ? tac->default_y_offset : 0.09f;
}

static SkiTacticalCmd *AllocCmd(SkiTacticalOverlay *tac, SkiTacticalCmdType type, float y_offset) {
    if (!tac || !tac->cmds || tac->count >= tac->capacity) return NULL;
    SkiTacticalCmd *c = &tac->cmds[tac->count++];
    memset(c, 0, sizeof(*c));
    c->type     = type;
    c->y_offset = (y_offset >= 0.0f) ? y_offset : tac->default_y_offset;
    return c;
}

bool SkiTacticalAddRing(SkiTacticalOverlay *tac, float x, float z, float radius,
                        float thickness, Color color, Color fill_color,
                        int segments, bool dashed, float y_offset) {
    SkiTacticalCmd *c = AllocCmd(tac, SKI_TAC_RING, y_offset);
    if (!c) return false;
    c->x1         = x;
    c->z1         = z;
    c->radius     = fmaxf(0.05f, radius);
    c->thickness  = (thickness > 0.0f) ? thickness : 0.18f;
    c->color      = color;
    c->fill_color = fill_color;
    c->segments   = segments;
    c->dashed     = dashed;
    return true;
}

bool SkiTacticalAddDot(SkiTacticalOverlay *tac, float x, float z, float radius,
                       Color color, Color border_color, int segments, float y_offset) {
    SkiTacticalCmd *c = AllocCmd(tac, SKI_TAC_DOT, y_offset);
    if (!c) return false;
    c->x1         = x;
    c->z1         = z;
    c->radius     = fmaxf(0.04f, radius);
    c->color      = color;
    c->fill_color = border_color;
    c->segments   = segments;
    return true;
}

bool SkiTacticalAddLine(SkiTacticalOverlay *tac, float x1, float z1, float x2, float z2,
                        float width, Color color, bool dashed, float dash_length, float y_offset) {
    SkiTacticalCmd *c = AllocCmd(tac, SKI_TAC_LINE, y_offset);
    if (!c) return false;
    c->x1          = x1;
    c->z1          = z1;
    c->x2          = x2;
    c->z2          = z2;
    c->thickness   = (width > 0.0f) ? width : 0.16f;
    c->color       = color;
    c->dashed      = dashed;
    c->dash_length = (dash_length > 0.0f) ? dash_length : 1.2f;
    return true;
}

bool SkiTacticalAddArrow(SkiTacticalOverlay *tac, float x1, float z1, float x2, float z2,
                         float width, float head_width, float head_length,
                         Color color, bool dashed, float dash_length, float y_offset) {
    SkiTacticalCmd *c = AllocCmd(tac, SKI_TAC_ARROW, y_offset);
    if (!c) return false;
    c->x1          = x1;
    c->z1          = z1;
    c->x2          = x2;
    c->z2          = z2;
    c->thickness   = (width > 0.0f) ? width : 0.28f;
    c->head_width  = head_width;
    c->head_length = head_length;
    c->color       = color;
    c->dashed      = dashed;
    c->dash_length = (dash_length > 0.0f) ? dash_length : 1.2f;
    return true;
}

bool SkiTacticalAddArc(SkiTacticalOverlay *tac, float x, float z,
                       float inner_radius, float outer_radius,
                       float yaw_deg, float sweep_deg,
                       float thickness, Color color, Color fill_color,
                       int segments, float y_offset) {
    SkiTacticalCmd *c = AllocCmd(tac, SKI_TAC_ARC, y_offset);
    if (!c) return false;
    c->x1           = x;
    c->z1           = z;
    c->inner_radius = fmaxf(0.0f, inner_radius);
    c->radius       = fmaxf(c->inner_radius + 0.05f, outer_radius);
    c->yaw_deg      = yaw_deg;
    c->sweep_deg    = Clamp(sweep_deg, 2.0f, 360.0f);
    c->thickness    = fmaxf(0.0f, thickness);
    c->color        = color;
    c->fill_color   = fill_color;
    c->segments     = segments;
    return true;
}

void SkiTacticalDraw(const SkiTacticalOverlay *tac, const SkiTerrain *terrain) {
    if (!tac || tac->headless || !tac->cmds || tac->count <= 0) return;

    rlDrawRenderBatchActive();
    rlDisableBackfaceCulling();
    rlDisableDepthMask();
    rlSetTexture(0);

    for (int i = 0; i < tac->count; i++) {
        const SkiTacticalCmd *cmd = &tac->cmds[i];
        switch (cmd->type) {
            case SKI_TAC_RING:  DrawRingCmd(cmd, terrain);  break;
            case SKI_TAC_DOT:   DrawDotCmd(cmd, terrain);   break;
            case SKI_TAC_LINE:  DrawLineCmd(cmd, terrain);  break;
            case SKI_TAC_ARROW: DrawArrowCmd(cmd, terrain); break;
            case SKI_TAC_ARC:   DrawArcCmd(cmd, terrain);   break;
            default: break;
        }
    }

    rlDrawRenderBatchActive();
    rlEnableDepthMask();
    rlEnableBackfaceCulling();
}