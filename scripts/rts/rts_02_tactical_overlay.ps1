#Requires -Version 5.1
<#
.SYNOPSIS
  Phase 1B — Terrain-Hugging 3D Tactical Overlay (src/render/tactical.h/.c, engine.tactical.*, Step 29 Self-Test).
.DESCRIPTION
  Idempotent patch script for the rts-engine branch of ski_engine.
  Safe to re-run; validates every anchor before writing UTF-8 (no BOM).
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if (-not (Test-Path (Join-Path $RepoRoot "CMakeLists.txt"))) {
    throw "Expected ski_engine repo root at '$RepoRoot' (CMakeLists.txt not found)."
}

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Patch-TextFile {
    param(
        [Parameter(Mandatory)] [string] $RelPath,
        [Parameter(Mandatory)] [string] $Tag,
        [Parameter(Mandatory)] [string] $AlreadyMarker,
        [Parameter(Mandatory)] [string] $Find,
        [Parameter(Mandatory)] [string] $Replace
    )

    $fullPath = Join-Path $RepoRoot $RelPath
    if (-not (Test-Path $fullPath)) {
        throw "Missing file: $RelPath"
    }

    $raw  = [System.IO.File]::ReadAllText($fullPath)
    $norm = $raw -replace "`r`n", "`n"

    if ($norm.Contains($AlreadyMarker)) {
        Write-Host "  [SKIP] $RelPath ($Tag)" -ForegroundColor DarkGray
        return
    }

    $findNorm = $Find -replace "`r`n", "`n"
    $replNorm = $Replace -replace "`r`n", "`n"

    $idx = $norm.IndexOf($findNorm, [System.StringComparison]::Ordinal)
    if ($idx -lt 0) {
        throw "Anchor not found in '$RelPath' for patch '$Tag'. Aborting to prevent partial edits."
    }

    $updated = $norm.Substring(0, $idx) + $replNorm + $norm.Substring($idx + $findNorm.Length)
    [System.IO.File]::WriteAllText($fullPath, $updated, $Utf8NoBom)
    Write-Host "  [OK]   $RelPath ($Tag)" -ForegroundColor Green
}

function Patch-RegexFile {
    param(
        [Parameter(Mandatory)] [string] $RelPath,
        [Parameter(Mandatory)] [string] $Tag,
        [Parameter(Mandatory)] [string] $AlreadyMarker,
        [Parameter(Mandatory)] [string] $Pattern,
        [Parameter(Mandatory)] [string] $Replacement
    )

    $fullPath = Join-Path $RepoRoot $RelPath
    if (-not (Test-Path $fullPath)) {
        throw "Missing file: $RelPath"
    }

    $raw  = [System.IO.File]::ReadAllText($fullPath)
    $norm = $raw -replace "`r`n", "`n"

    if ($norm.Contains($AlreadyMarker)) {
        Write-Host "  [SKIP] $RelPath ($Tag)" -ForegroundColor DarkGray
        return
    }

    $rx = [regex]::new($Pattern, [System.Text.RegularExpressions.RegexOptions]::Multiline)
    if (-not $rx.IsMatch($norm)) {
        throw "Regex anchor not found in '$RelPath' for patch '$Tag'. Aborting."
    }

    $updated = $rx.Replace($norm, ($Replacement -replace "`r`n", "`n"), 1)
    [System.IO.File]::WriteAllText($fullPath, $updated, $Utf8NoBom)
    Write-Host "  [OK]   $RelPath ($Tag)" -ForegroundColor Green
}

function Write-TextFile {
    param(
        [Parameter(Mandatory)] [string] $RelPath,
        [Parameter(Mandatory)] [string] $Content
    )

    $fullPath = Join-Path $RepoRoot $RelPath
    $dir = Split-Path -Parent $fullPath
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $norm = ($Content -replace "`r`n", "`n").TrimStart("`n")
    [System.IO.File]::WriteAllText($fullPath, $norm, $Utf8NoBom)
    Write-Host "  [WRITE] $RelPath" -ForegroundColor Cyan
}

Write-Host "=== Phase 1B: 3D Terrain-Hugging Tactical Overlay (Step 29) ===" -ForegroundColor Yellow

# =============================================================================
# 1. Create src/render/tactical.h
# =============================================================================
Write-TextFile -RelPath "src/render/tactical.h" -Content @'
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
'@

# =============================================================================
# 2. Create src/render/tactical.c
# =============================================================================
Write-TextFile -RelPath "src/render/tactical.c" -Content @'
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
'@

# =============================================================================
# 3. CMakeLists.txt
# =============================================================================
Patch-TextFile -RelPath "CMakeLists.txt" -Tag "Add src/render/tactical.c" `
    -AlreadyMarker "src/render/tactical.c" `
    -Find @'
        src/render/assets.c
        src/render/terrain.c
        src/render/camera_ctrl.c
'@ `
    -Replace @'
        src/render/assets.c
        src/render/terrain.c
        src/render/tactical.c
        src/render/camera_ctrl.c
'@

# =============================================================================
# 4. src/script/lua_vm.h (add #include "render/tactical.h" & SkiTacticalOverlay *tactical)
# =============================================================================
Patch-RegexFile -RelPath "src/script/lua_vm.h" -Tag "Include render/tactical.h" `
    -AlreadyMarker '#include "render/tactical.h"' `
    -Pattern '^(#include\s+"render/terrain\.h"[ \t]*)$' `
    -Replacement "`$1`n#include `"render/tactical.h`""

Patch-RegexFile -RelPath "src/script/lua_vm.h" -Tag "Add tactical pointer to SkiEngineContext" `
    -AlreadyMarker "SkiTacticalOverlay *tactical;" `
    -Pattern '^([ \t]*SkiTerrain\s*\*\s*terrain\s*;[^\n]*)$' `
    -Replacement "`$1`n    SkiTacticalOverlay *tactical;"

# =============================================================================
# 5. src/script/game_runner.c (clear tactical overlay on hot-reload)
# =============================================================================
Patch-TextFile -RelPath "src/script/game_runner.c" -Tag "Clear tactical on reload" `
    -AlreadyMarker "SkiTacticalClear(ctx->tactical);" `
    -Find @'
    if (ctx->terrain) {
        SkiTerrainUnload(ctx->terrain);
    }
'@ `
    -Replace @'
    if (ctx->terrain) {
        SkiTerrainUnload(ctx->terrain);
    }

    if (ctx->tactical) {
        SkiTacticalClear(ctx->tactical);
    }
'@

# =============================================================================
# 6. src/script/lua_gameplay.c (engine.tactical.* bindings)
# =============================================================================
Patch-TextFile -RelPath "src/script/lua_gameplay.c" -Tag "Add engine.tactical.* Lua bindings" `
    -AlreadyMarker "LuaTacticalRing" `
    -Find @'
// =============================================================================
// Public Registration
// =============================================================================
bool SkiLuaBindGameplay(SkiLuaVM *vm) {
'@ `
    -Replace @'
// =============================================================================
// 5. engine.tactical.*
// =============================================================================
static int ReadOptFieldInt(lua_State *L, int tbl_idx, const char *field, int def_val) {
    int out = def_val;
    lua_getfield(L, tbl_idx, field);
    if (lua_isnumber(L, -1)) out = (int)lua_tointeger(L, -1);
    lua_pop(L, 1);
    return out;
}

static int LuaTacticalClear(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->tactical) SkiTacticalClear(ctx->tactical);
    return 0;
}

static int LuaTacticalCount(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushinteger(L, (ctx && ctx->tactical) ? SkiTacticalCount(ctx->tactical) : 0);
    return 1;
}

static int LuaTacticalSetHeightOffset(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");
    SkiTacticalSetHeightOffset(ctx->tactical, (float)luaL_checknumber(L, 1));
    return 0;
}

static int LuaTacticalGetHeightOffset(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushnumber(L, (lua_Number)SkiTacticalGetHeightOffset(ctx ? ctx->tactical : NULL));
    return 1;
}

// engine.tactical.ring(x, z, radius [, opts]) -> bool
static int LuaTacticalRing(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");

    float x = (float)luaL_checknumber(L, 1);
    float z = (float)luaL_checknumber(L, 2);
    float r = (float)luaL_checknumber(L, 3);

    float thickness = 0.18f;
    Color col       = (Color){ 90, 235, 130, 215 };
    Color fill_col  = BLANK;
    int segments    = 0;
    bool dashed     = false;
    float y_offset  = -1.0f;

    if (lua_gettop(L) >= 4 && lua_istable(L, 4)) {
        thickness = ReadOptFieldFloat(L, 4, "thickness", thickness);
        segments  = ReadOptFieldInt(L,   4, "segments",  segments);
        dashed    = ReadOptFieldBool(L,  4, "dashed",    dashed);
        y_offset  = ReadOptFieldFloat(L, 4, "y_offset",  y_offset);
        lua_getfield(L, 4, "color");      col      = ReadColorValue(L, -1, col);      lua_pop(L, 1);
        lua_getfield(L, 4, "fill_color"); fill_col = ReadColorValue(L, -1, fill_col); lua_pop(L, 1);
    } else if (lua_gettop(L) >= 4 && !lua_isnil(L, 4)) {
        col = ReadColorValue(L, 4, col);
    }

    lua_pushboolean(L, SkiTacticalAddRing(ctx->tactical, x, z, r, thickness, col, fill_col,
                                          segments, dashed, y_offset) ? 1 : 0);
    return 1;
}

// engine.tactical.dot(x, z, radius [, opts]) -> bool
static int LuaTacticalDot(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");

    float x = (float)luaL_checknumber(L, 1);
    float z = (float)luaL_checknumber(L, 2);
    float r = (float)luaL_checknumber(L, 3);

    Color col        = (Color){ 120, 240, 150, 205 };
    Color border_col = BLANK;
    int segments     = 12;
    float y_offset   = -1.0f;

    if (lua_gettop(L) >= 4 && lua_istable(L, 4)) {
        segments = ReadOptFieldInt(L,   4, "segments", segments);
        y_offset = ReadOptFieldFloat(L, 4, "y_offset", y_offset);
        lua_getfield(L, 4, "color");        col        = ReadColorValue(L, -1, col);        lua_pop(L, 1);
        lua_getfield(L, 4, "border_color"); border_col = ReadColorValue(L, -1, border_col); lua_pop(L, 1);
    } else if (lua_gettop(L) >= 4 && !lua_isnil(L, 4)) {
        col = ReadColorValue(L, 4, col);
    }

    lua_pushboolean(L, SkiTacticalAddDot(ctx->tactical, x, z, r, col, border_col,
                                         segments, y_offset) ? 1 : 0);
    return 1;
}

// engine.tactical.line(x1, z1, x2, z2 [, opts]) -> bool
static int LuaTacticalLine(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");

    float x1 = (float)luaL_checknumber(L, 1);
    float z1 = (float)luaL_checknumber(L, 2);
    float x2 = (float)luaL_checknumber(L, 3);
    float z2 = (float)luaL_checknumber(L, 4);

    float width     = 0.16f;
    Color col       = (Color){ 235, 240, 250, 210 };
    bool dashed     = false;
    float dash_len  = 1.2f;
    float y_offset  = -1.0f;

    if (lua_gettop(L) >= 5 && lua_istable(L, 5)) {
        width    = ReadOptFieldFloat(L, 5, "width",       width);
        dashed   = ReadOptFieldBool(L,  5, "dashed",      dashed);
        dash_len = ReadOptFieldFloat(L, 5, "dash_length", dash_len);
        y_offset = ReadOptFieldFloat(L, 5, "y_offset",    y_offset);
        lua_getfield(L, 5, "color"); col = ReadColorValue(L, -1, col); lua_pop(L, 1);
    } else if (lua_gettop(L) >= 5 && !lua_isnil(L, 5)) {
        col = ReadColorValue(L, 5, col);
    }

    lua_pushboolean(L, SkiTacticalAddLine(ctx->tactical, x1, z1, x2, z2, width, col,
                                          dashed, dash_len, y_offset) ? 1 : 0);
    return 1;
}

// engine.tactical.arrow(x1, z1, x2, z2 [, opts]) -> bool
static int LuaTacticalArrow(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");

    float x1 = (float)luaL_checknumber(L, 1);
    float z1 = (float)luaL_checknumber(L, 2);
    float x2 = (float)luaL_checknumber(L, 3);
    float z2 = (float)luaL_checknumber(L, 4);

    float width      = 0.28f;
    float head_width = 0.0f;
    float head_len   = 0.0f;
    Color col        = (Color){ 95, 230, 130, 220 };
    bool dashed      = false;
    float dash_len   = 1.2f;
    float y_offset   = -1.0f;

    if (lua_gettop(L) >= 5 && lua_istable(L, 5)) {
        width      = ReadOptFieldFloat(L, 5, "width",       width);
        head_width = ReadOptFieldFloat(L, 5, "head_width",  head_width);
        head_len   = ReadOptFieldFloat(L, 5, "head_length", head_len);
        dashed     = ReadOptFieldBool(L,  5, "dashed",      dashed);
        dash_len   = ReadOptFieldFloat(L, 5, "dash_length", dash_len);
        y_offset   = ReadOptFieldFloat(L, 5, "y_offset",    y_offset);
        lua_getfield(L, 5, "color"); col = ReadColorValue(L, -1, col); lua_pop(L, 1);
    } else if (lua_gettop(L) >= 5 && !lua_isnil(L, 5)) {
        col = ReadColorValue(L, 5, col);
    }

    lua_pushboolean(L, SkiTacticalAddArrow(ctx->tactical, x1, z1, x2, z2,
                                           width, head_width, head_len,
                                           col, dashed, dash_len, y_offset) ? 1 : 0);
    return 1;
}

// engine.tactical.arc(x, z, inner_radius, outer_radius, yaw_deg, sweep_deg [, opts]) -> bool
static int LuaTacticalArc(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");

    float x        = (float)luaL_checknumber(L, 1);
    float z        = (float)luaL_checknumber(L, 2);
    float r_in     = (float)luaL_checknumber(L, 3);
    float r_out    = (float)luaL_checknumber(L, 4);
    float yaw_deg  = (float)luaL_checknumber(L, 5);
    float sweep    = (float)luaL_checknumber(L, 6);

    float thickness = 0.16f;
    Color col       = (Color){ 255, 215, 90, 210 };
    Color fill_col  = (Color){ 255, 215, 90, 55 };
    int segments    = 0;
    float y_offset  = -1.0f;

    if (lua_gettop(L) >= 7 && lua_istable(L, 7)) {
        thickness = ReadOptFieldFloat(L, 7, "thickness", thickness);
        segments  = ReadOptFieldInt(L,   7, "segments",  segments);
        y_offset  = ReadOptFieldFloat(L, 7, "y_offset",  y_offset);
        lua_getfield(L, 7, "color");      col      = ReadColorValue(L, -1, col);      lua_pop(L, 1);
        lua_getfield(L, 7, "fill_color"); fill_col = ReadColorValue(L, -1, fill_col); lua_pop(L, 1);
    } else if (lua_gettop(L) >= 7 && !lua_isnil(L, 7)) {
        col = ReadColorValue(L, 7, col);
    }

    lua_pushboolean(L, SkiTacticalAddArc(ctx->tactical, x, z, r_in, r_out,
                                         yaw_deg, sweep, thickness,
                                         col, fill_col, segments, y_offset) ? 1 : 0);
    return 1;
}

static bool ReadXZPoint(lua_State *L, int idx, float *out_x, float *out_z) {
    int abs_idx = lua_absindex(L, idx);
    if (!lua_istable(L, abs_idx)) return false;

    bool got_x = false, got_z = false;
    lua_getfield(L, abs_idx, "x");
    if (lua_isnumber(L, -1)) { *out_x = (float)lua_tonumber(L, -1); got_x = true; }
    else {
        lua_rawgeti(L, abs_idx, 1);
        if (lua_isnumber(L, -1)) { *out_x = (float)lua_tonumber(L, -1); got_x = true; }
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "z");
    if (lua_isnumber(L, -1)) { *out_z = (float)lua_tonumber(L, -1); got_z = true; }
    else {
        lua_rawgeti(L, abs_idx, 2);
        if (lua_isnumber(L, -1)) { *out_z = (float)lua_tonumber(L, -1); got_z = true; }
        lua_pop(L, 1);
    }
    lua_pop(L, 1);

    return got_x && got_z;
}

// engine.tactical.polyline(points [, opts]) -> bool
static int LuaTacticalPolyline(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->tactical) return luaL_error(L, "engine.tactical unavailable");
    luaL_checktype(L, 1, LUA_TTABLE);

    lua_Integer n = (lua_Integer)lua_rawlen(L, 1);
    if (n < 2) {
        lua_pushboolean(L, 0);
        return 1;
    }

    float width      = 0.20f;
    float head_width = 0.0f;
    float head_len   = 0.0f;
    Color col        = (Color){ 95, 230, 130, 215 };
    bool dashed      = false;
    bool arrow_end   = false;
    float dash_len   = 1.2f;
    float y_offset   = -1.0f;

    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        width      = ReadOptFieldFloat(L, 2, "width",       width);
        head_width = ReadOptFieldFloat(L, 2, "head_width",  head_width);
        head_len   = ReadOptFieldFloat(L, 2, "head_length", head_len);
        dashed     = ReadOptFieldBool(L,  2, "dashed",      dashed);
        arrow_end  = ReadOptFieldBool(L,  2, "arrow_end",   arrow_end);
        dash_len   = ReadOptFieldFloat(L, 2, "dash_length", dash_len);
        y_offset   = ReadOptFieldFloat(L, 2, "y_offset",    y_offset);
        lua_getfield(L, 2, "color"); col = ReadColorValue(L, -1, col); lua_pop(L, 1);
    }

    bool all_added = true;
    float px = 0.0f, pz = 0.0f;
    lua_rawgeti(L, 1, 1);
    bool prev_ok = ReadXZPoint(L, -1, &px, &pz);
    lua_pop(L, 1);
    if (!prev_ok) {
        lua_pushboolean(L, 0);
        return 1;
    }

    for (lua_Integer i = 2; i <= n; i++) {
        float nx = 0.0f, nz = 0.0f;
        lua_rawgeti(L, 1, i);
        bool cur_ok = ReadXZPoint(L, -1, &nx, &nz);
        lua_pop(L, 1);
        if (!cur_ok) { all_added = false; break; }

        bool ok = (arrow_end && i == n)
            ? SkiTacticalAddArrow(ctx->tactical, px, pz, nx, nz, width, head_width, head_len,
                                  col, dashed, dash_len, y_offset)
            : SkiTacticalAddLine(ctx->tactical, px, pz, nx, nz, width, col,
                                 dashed, dash_len, y_offset);
        if (!ok) { all_added = false; break; }
        px = nx;
        pz = nz;
    }

    lua_pushboolean(L, all_added ? 1 : 0);
    return 1;
}

// =============================================================================
// Public Registration
// =============================================================================
bool SkiLuaBindGameplay(SkiLuaVM *vm) {
'@

Patch-TextFile -RelPath "src/script/lua_gameplay.c" -Tag "Register tactical module" `
    -AlreadyMarker "kTacticalFuncs" `
    -Find @'
    return SkiLuaRegisterModule(vm, "physics",   kPhysicsFuncs)
        && SkiLuaRegisterModule(vm, "env",       kEnvFuncs)
        && SkiLuaRegisterModule(vm, "particles", kParticlesFuncs)
        && SkiLuaRegisterModule(vm, "ui",        kUIFuncs);
'@ `
    -Replace @'
    static const luaL_Reg kTacticalFuncs[] = {
        { "clear",             LuaTacticalClear },
        { "count",             LuaTacticalCount },
        { "set_height_offset", LuaTacticalSetHeightOffset },
        { "get_height_offset", LuaTacticalGetHeightOffset },
        { "ring",              LuaTacticalRing },
        { "dot",               LuaTacticalDot },
        { "line",              LuaTacticalLine },
        { "arrow",             LuaTacticalArrow },
        { "arc",               LuaTacticalArc },
        { "polyline",          LuaTacticalPolyline },
        { NULL, NULL }
    };

    return SkiLuaRegisterModule(vm, "physics",   kPhysicsFuncs)
        && SkiLuaRegisterModule(vm, "env",       kEnvFuncs)
        && SkiLuaRegisterModule(vm, "particles", kParticlesFuncs)
        && SkiLuaRegisterModule(vm, "ui",        kUIFuncs)
        && SkiLuaRegisterModule(vm, "tactical",  kTacticalFuncs);
'@

# =============================================================================
# 7. src/main.c (init, wire into ctx, draw after SkiTerrainDraw, Step 29 test)
# =============================================================================
Patch-TextFile -RelPath "src/main.c" -Tag "Include render/tactical.h" `
    -AlreadyMarker '#include "render/tactical.h"' `
    -Find @'
#include "render/terrain.h"
#include "render/camera_ctrl.h"
'@ `
    -Replace @'
#include "render/terrain.h"
#include "render/tactical.h"
#include "render/camera_ctrl.h"
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Init tactical in RunHeadlessGame" `
    -AlreadyMarker "SkiTacticalOverlay tactical = SkiTacticalInit(true);" `
    -Find @'
    SkiTerrain terrain         = SkiTerrainInit(paths, NULL, (Shader){ 0 }, true);
    SkiEntityPool entities     = SkiEntitiesInit(true);
'@ `
    -Replace @'
    SkiTerrain terrain         = SkiTerrainInit(paths, NULL, (Shader){ 0 }, true);
    SkiTacticalOverlay tactical = SkiTacticalInit(true);
    SkiEntityPool entities     = SkiEntitiesInit(true);
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Wire tactical into RunHeadlessGame ctx" `
    -AlreadyMarker "        .terrain   = &terrain,`n        .tactical  = &tactical,`n        .camera    = &camera," `
    -Find @'
    SkiEngineContext ctx = {
        .headless  = true,
        .paths     = paths,
        .config    = cfg,
        .input     = &input,
        .storage   = &storage,
        .audio     = &audio,
        .env       = &env,
        .particles = &particles,
        .assets    = &assets,
        .terrain   = &terrain,
        .camera    = &camera,
'@ `
    -Replace @'
    SkiEngineContext ctx = {
        .headless  = true,
        .paths     = paths,
        .config    = cfg,
        .input     = &input,
        .storage   = &storage,
        .audio     = &audio,
        .env       = &env,
        .particles = &particles,
        .assets    = &assets,
        .terrain   = &terrain,
        .tactical  = &tactical,
        .camera    = &camera,
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Shutdown tactical in RunHeadlessGame" `
    -AlreadyMarker "    SkiTacticalShutdown(&tactical);`n    SkiTerrainUnload(&terrain);`n    SkiAssetsUnloadAll(&assets);`n`n    return ok ? 0 : 1;" `
    -Find @'
    SkiAudioShutdown(&audio);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);

    return ok ? 0 : 1;
'@ `
    -Replace @'
    SkiAudioShutdown(&audio);
    SkiTacticalShutdown(&tactical);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);

    return ok ? 0 : 1;
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Init & wire tactical in RunHeadlessSelfTests" `
    -AlreadyMarker "SkiTacticalOverlay tactical = SkiTacticalInit(true);`n`n    SkiEngineContext headlessCtx" `
    -Find @'
    SkiEnv env = SkiEnvInit(NULL, (Shader){ 0 }, true);
    SkiParticleSystem particles = SkiParticlesInit(NULL, (Shader){ 0 }, true);

    SkiEngineContext headlessCtx = {
        .headless  = true,
        .paths     = paths,
        .config    = cfg,
        .input     = &input,
        .storage   = &storage,
        .audio     = &audio,
        .env       = &env,
        .particles = &particles,
        .assets    = &assets,
        .terrain   = &terrain,
        .camera    = &camCtrl,
'@ `
    -Replace @'
    SkiEnv env = SkiEnvInit(NULL, (Shader){ 0 }, true);
    SkiParticleSystem particles = SkiParticlesInit(NULL, (Shader){ 0 }, true);
    SkiTacticalOverlay tactical = SkiTacticalInit(true);

    SkiEngineContext headlessCtx = {
        .headless  = true,
        .paths     = paths,
        .config    = cfg,
        .input     = &input,
        .storage   = &storage,
        .audio     = &audio,
        .env       = &env,
        .particles = &particles,
        .assets    = &assets,
        .terrain   = &terrain,
        .tactical  = &tactical,
        .camera    = &camCtrl,
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Step 29 headless self-test" `
    -AlreadyMarker "Step 29 headless tactical" `
    -Find @'
    printf("[Ski] Step 28 headless RTS cam/anim:  rts_cam=%s, pitch_curve=%s, clamp=%s, sway_anim=%s\n",
           (step28_setup_ok && step28_jump_ok && step28_verify_ok) ? "OK" : "FAIL",
           step28_pitch_ok ? "OK" : "FAIL",
           step28_clamp_ok ? "OK" : "FAIL",
           step28_sway_anim_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Clean Reverse-Order Teardown
'@ `
    -Replace @'
    printf("[Ski] Step 28 headless RTS cam/anim:  rts_cam=%s, pitch_curve=%s, clamp=%s, sway_anim=%s\n",
           (step28_setup_ok && step28_jump_ok && step28_verify_ok) ? "OK" : "FAIL",
           step28_pitch_ok ? "OK" : "FAIL",
           step28_clamp_ok ? "OK" : "FAIL",
           step28_sway_anim_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 29: 3D Terrain-Hugging Tactical Overlay (engine.tactical.*)
    // -------------------------------------------------------------------------
    bool step29_lua_ok = SkiLuaDoString(&luaVM,
        "assert(type(engine.tactical) == 'table')\n"
        "engine.tactical.clear()\n"
        "assert(engine.tactical.count() == 0)\n"
        "engine.tactical.set_height_offset(0.12)\n"
        "assert(math.abs(engine.tactical.get_height_offset() - 0.12) < 0.001)\n"
        "assert(engine.tactical.ring(0, 0, 4.5, { thickness = 0.25, color = 'lime', fill_color = { 80, 220, 110, 45 }, dashed = true }))\n"
        "assert(engine.tactical.dot(2.0, -3.0, 0.35, { color = 'gold', border_color = 'white' }))\n"
        "assert(engine.tactical.line(-5, -5, 5, 5, { width = 0.2, color = 'skyblue', dashed = true }))\n"
        "assert(engine.tactical.arrow(0, 0, 12, -8, { width = 0.32, color = 'red' }))\n"
        "assert(engine.tactical.arc(0, 0, 4.0, 28.0, 45.0, 70.0, { color = 'yellow', fill_color = { 255, 220, 90, 50 } }))\n"
        "assert(engine.tactical.polyline({ {0, 0}, {4, 3}, {9, 6} }, { width = 0.22, arrow_end = true }))\n"
        "assert(engine.tactical.count() == 7)\n",
        "step29_tactical_test");

    bool step29_types_ok = (tactical.count == 7)
                        && (tactical.cmds[0].type == SKI_TAC_RING)
                        && (tactical.cmds[1].type == SKI_TAC_DOT)
                        && (tactical.cmds[2].type == SKI_TAC_LINE)
                        && (tactical.cmds[3].type == SKI_TAC_ARROW)
                        && (tactical.cmds[4].type == SKI_TAC_ARC)
                        && (tactical.cmds[5].type == SKI_TAC_LINE)
                        && (tactical.cmds[6].type == SKI_TAC_ARROW);

    // Headless draw must be a clean no-op and preserve commands until clear()
    SkiTacticalDraw(&tactical, &terrain);
    bool step29_clear_ok = (tactical.count == 7)
                        && SkiLuaDoString(&luaVM,
                                          "engine.tactical.clear()\nassert(engine.tactical.count() == 0)\n",
                                          "step29_clear");

    bool step29_ok = step29_lua_ok && step29_types_ok && step29_clear_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step29_ok;
    printf("[Ski] Step 29 headless tactical:      lua=%s, primitives=%s, clear=%s\n",
           step29_lua_ok ? "OK" : "FAIL",
           step29_types_ok ? "OK" : "FAIL",
           step29_clear_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Clean Reverse-Order Teardown
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Shutdown tactical in RunHeadlessSelfTests" `
    -AlreadyMarker "    SkiTacticalShutdown(&tactical);`n    SkiTerrainUnload(&terrain);`n    SkiAssetsUnloadAll(&assets);`n`n    printf(`"[Ski] Headless self-test suite" `
    -Find @'
    SkiAudioShutdown(&audio);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);

    printf("[Ski] Headless self-test suite: %s\n", all_ok ? "ALL PASSED" : "FAILED");
'@ `
    -Replace @'
    SkiAudioShutdown(&audio);
    SkiTacticalShutdown(&tactical);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);

    printf("[Ski] Headless self-test suite: %s\n", all_ok ? "ALL PASSED" : "FAILED");
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Init tactical in windowed main()" `
    -AlreadyMarker "SkiTacticalOverlay tactical = SkiTacticalInit(false);" `
    -Find @'
    SkiTerrain terrain         = SkiTerrainInit(&paths, &shaders, defaultShader, false);
    SkiEntityPool entities     = SkiEntitiesInit(false);
'@ `
    -Replace @'
    SkiTerrain terrain         = SkiTerrainInit(&paths, &shaders, defaultShader, false);
    SkiTacticalOverlay tactical = SkiTacticalInit(false);
    SkiEntityPool entities     = SkiEntitiesInit(false);
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Wire tactical into windowed engineCtx" `
    -AlreadyMarker ".shaders   = &shaders,`n        .env       = &env,`n        .particles = &particles,`n        .assets    = &assets,`n        .terrain   = &terrain,`n        .tactical  = &tactical," `
    -Find @'
    SkiEngineContext engineCtx = {
        .headless  = false,
        .paths     = &paths,
        .config    = &cfg,
        .input     = &input,
        .storage   = &storage,
        .audio     = &audio,
        .shaders   = &shaders,
        .env       = &env,
        .particles = &particles,
        .assets    = &assets,
        .terrain   = &terrain,
        .camera    = &camera,
        .ui        = &ui,
'@ `
    -Replace @'
    SkiEngineContext engineCtx = {
        .headless  = false,
        .paths     = &paths,
        .config    = &cfg,
        .input     = &input,
        .storage   = &storage,
        .audio     = &audio,
        .shaders   = &shaders,
        .env       = &env,
        .particles = &particles,
        .assets    = &assets,
        .terrain   = &terrain,
        .tactical  = &tactical,
        .camera    = &camera,
        .ui        = &ui,
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Draw tactical overlay right after SkiTerrainDraw" `
    -AlreadyMarker "SkiTerrainDraw(&terrain, &shaders);`n                    SkiTacticalDraw(&tactical, &terrain);" `
    -Find @'
                if (gameMode) {
                    SkiTerrainDraw(&terrain, &shaders);
                    SkiEntitiesDrawToonPass(&entities, &assets, &shaders);
'@ `
    -Replace @'
                if (gameMode) {
                    SkiTerrainDraw(&terrain, &shaders);
                    SkiTacticalDraw(&tactical, &terrain);
                    SkiEntitiesDrawToonPass(&entities, &assets, &shaders);
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Shutdown tactical in windowed main()" `
    -AlreadyMarker "    SkiTacticalShutdown(&tactical);`n    SkiTerrainUnload(&terrain);`n    SkiAssetsUnloadAll(&assets);`n    SkiShadersUnload(&shaders);" `
    -Find @'
    SkiPhysicsDestroy(physics);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);
    SkiShadersUnload(&shaders);
'@ `
    -Replace @'
    SkiPhysicsDestroy(physics);
    SkiTacticalShutdown(&tactical);
    SkiTerrainUnload(&terrain);
    SkiAssetsUnloadAll(&assets);
    SkiShadersUnload(&shaders);
'@

# =============================================================================
# 8. types/ski_api.lua
# =============================================================================
Patch-TextFile -RelPath "types/ski_api.lua" -Tag "Tactical option classes" `
    -AlreadyMarker "---@class SkiTacticalRingOpts" `
    -Find @'
-- =============================================================================
-- Root `engine` Table
-- =============================================================================
'@ `
    -Replace @'
---@class SkiTacticalRingOpts
---@field thickness? number   Ring band width in world units (default 0.18)
---@field color? SkiColor     Perimeter stroke color
---@field fill_color? SkiColor Optional translucent interior fill color
---@field segments? integer   Circle subdivision count (0 = auto)
---@field dashed? boolean     Dashed perimeter ring (default false)
---@field y_offset? number    Height lift above terrain (default global offset)

---@class SkiTacticalDotOpts
---@field color? SkiColor        Filled pip color
---@field border_color? SkiColor Optional crisp outer rim color
---@field segments? integer      Default 12
---@field y_offset? number       Height lift above terrain

---@class SkiTacticalLineOpts
---@field width? number       Ribbon width in world units (default 0.16)
---@field color? SkiColor
---@field dashed? boolean     Default false
---@field dash_length? number World units per dash (default 1.2)
---@field y_offset? number

---@class SkiTacticalArrowOpts
---@field width? number       Shaft width in world units (default 0.28)
---@field head_width? number  Arrowhead base width (default width * 2.6)
---@field head_length? number Arrowhead length (default width * 3.2)
---@field color? SkiColor
---@field dashed? boolean     Default false
---@field dash_length? number World units per dash (default 1.2)
---@field y_offset? number

---@class SkiTacticalArcOpts
---@field thickness? number    Perimeter border width (default 0.16; 0 = fill only)
---@field color? SkiColor      Border color
---@field fill_color? SkiColor Translucent sector fill color
---@field segments? integer    Arc subdivisions (0 = auto)
---@field y_offset? number

---@class SkiTacticalPolylineOpts : SkiTacticalArrowOpts
---@field arrow_end? boolean Draw an arrowhead on the final segment (default false)

---@alias SkiXZPoint { [1]: number, [2]: number } | { x: number, z: number }

-- =============================================================================
-- Root `engine` Table
-- =============================================================================
'@

Patch-TextFile -RelPath "types/ski_api.lua" -Tag "engine.tactical module annotations" `
    -AlreadyMarker "engine.tactical = {}" `
    -Find @'
---@param rect SkiRectInput
---@param opts SkiUICardOpts
---@return boolean picked
function engine.ui.card(rect, opts) end
'@ `
    -Replace @'
---@param rect SkiRectInput
---@param opts SkiUICardOpts
---@return boolean picked
function engine.ui.card(rect, opts) end

-- =============================================================================
-- engine.tactical
-- =============================================================================

---@class SkiEngineTactical
engine.tactical = {}

---Clears all queued 3D terrain-hugging tactical overlays.
function engine.tactical.clear() end

---Returns the number of queued tactical overlay primitives.
---@return integer
function engine.tactical.count() end

---Sets the default vertical lift above terrain height (default 0.09).
---@param y_offset number
function engine.tactical.set_height_offset(y_offset) end

---@return number
function engine.tactical.get_height_offset() end

---Draws a terrain-hugging selection/perimeter ring (with optional translucent fill).
---@param x number
---@param z number
---@param radius number
---@param opts? SkiTacticalRingOpts | SkiColor
---@return boolean
function engine.tactical.ring(x, z, radius, opts) end

---Draws a terrain-hugging filled dot (e.g. RMB formation soldier ghost pip).
---@param x number
---@param z number
---@param radius number
---@param opts? SkiTacticalDotOpts | SkiColor
---@return boolean
function engine.tactical.dot(x, z, radius, opts) end

---Draws a terrain-hugging line ribbon subdivided across hills.
---@param x1 number
---@param z1 number
---@param x2 number
---@param z2 number
---@param opts? SkiTacticalLineOpts | SkiColor
---@return boolean
function engine.tactical.line(x1, z1, x2, z2, opts) end

---Draws a terrain-hugging move/attack order arrow.
---@param x1 number
---@param z1 number
---@param x2 number
---@param z2 number
---@param opts? SkiTacticalArrowOpts | SkiColor
---@return boolean
function engine.tactical.arrow(x1, z1, x2, z2, opts) end

---Draws a terrain-hugging firing/facing arc (`yaw_deg`: 0 = +Z, 90 = +X).
---@param x number
---@param z number
---@param inner_radius number
---@param outer_radius number
---@param yaw_deg number
---@param sweep_deg number
---@param opts? SkiTacticalArcOpts | SkiColor
---@return boolean
function engine.tactical.arc(x, z, inner_radius, outer_radius, yaw_deg, sweep_deg, opts) end

---Draws a multi-segment terrain-hugging path (with optional arrowhead on final segment).
---@param points SkiXZPoint[]
---@param opts? SkiTacticalPolylineOpts
---@return boolean
function engine.tactical.polyline(points, opts) end
'@

Write-Host "`nPhase 1B patch complete! Next: run .\scripts\rts\rts_verify.ps1" -ForegroundColor Green