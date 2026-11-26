#include "core/debug_ui.h"
#include "raymath.h"
#include "rlgl.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static Color PickColliderColor(const SkiPhysicsDebugBody *b) {
    if (b->is_trigger) {
        return (Color){ 235, 86, 245, 255 }; // Magenta: trigger sensor
    }
    switch (b->motion) {
        case SKI_BODY_STATIC:
            return (Color){ 76, 218, 122, 255 };  // Green: static geometry
        case SKI_BODY_KINEMATIC:
            return (Color){ 64, 214, 255, 255 };  // Cyan: kinematic player/enemies
        case SKI_BODY_DYNAMIC:
            return b->is_active
                ? (Color){ 255, 212, 64, 255 }    // Gold: active dynamic rigid body
                : (Color){ 152, 162, 178, 255 };  // Slate: sleeping dynamic body
        default:
            return WHITE;
    }
}

static void DrawStickGauge(Vector2 center, float radius, float deadzone, Vector2 value, const char *label) {
    DrawCircleV(center, radius, Fade(BLACK, 0.38f));
    DrawCircleLines((int)center.x, (int)center.y, radius, Fade(LIGHTGRAY, 0.65f));
    DrawCircleLines((int)center.x, (int)center.y, radius * deadzone, Fade(GOLD, 0.45f));

    DrawLine((int)(center.x - radius), (int)center.y, (int)(center.x + radius), (int)center.y, Fade(GRAY, 0.35f));
    DrawLine((int)center.x, (int)(center.y - radius), (int)center.x, (int)(center.y + radius), Fade(GRAY, 0.35f));

    Vector2 dot = {
        center.x + value.x * (radius - 4.0f),
        center.y + value.y * (radius - 4.0f)
    };
    bool active = (fabsf(value.x) > 0.01f || fabsf(value.y) > 0.01f);
    DrawLineEx(center, dot, 2.0f, active ? SKYBLUE : DARKGRAY);
    DrawCircleV(dot, 4.5f, active ? LIME : LIGHTGRAY);

    DrawText(label, (int)(center.x - radius), (int)(center.y + radius + 5), 11, LIGHTGRAY);
    DrawText(TextFormat("%.2f, %.2f", value.x, value.y),
             (int)(center.x - radius), (int)(center.y + radius + 18), 11, active ? RAYWHITE : GRAY);
}

static void DrawTriggerBar(int x, int y, int w, int h, float value, float threshold, const char *label) {
    DrawText(label, x, y + 1, 12, LIGHTGRAY);
    int barX = x + 26;
    int barW = w - 68;

    DrawRectangle(barX, y, barW, h, Fade(BLACK, 0.45f));
    DrawRectangle(barX, y, (int)(barW * Clamp(value, 0.0f, 1.0f)), h, (value >= threshold) ? LIME : SKYBLUE);

    int tickX = barX + (int)(barW * Clamp(threshold, 0.0f, 1.0f));
    DrawLine(tickX, y - 1, tickX, y + h + 1, GOLD);
    DrawRectangleLines(barX, y, barW, h, Fade(LIGHTGRAY, 0.5f));

    DrawText(TextFormat("%.2f", value), barX + barW + 6, y + 1, 12, RAYWHITE);
}

static void DrawInputPanel(const SkiInput *in, int x, int y) {
    const int w = 290;
    const int h = 230;

    DrawRectangleRounded((Rectangle){ (float)x, (float)y, (float)w, (float)h },
                         0.06f, 6, Fade((Color){ 14, 18, 30, 255 }, 0.86f));
    DrawRectangleRoundedLinesEx((Rectangle){ (float)x, (float)y, (float)w, (float)h },
                                0.06f, 6, 1.5f, Fade(SKYBLUE, 0.55f));

    DrawText(in->gamepad_connected ? "PAD: CONNECTED" : "PAD: NONE",
             x + 12, y + 10, 13, in->gamepad_connected ? LIME : ORANGE);

    DrawText(TextFormat("ACTIVE: %s", SkiInputGetActiveDeviceName(in)),
             x + 144, y + 10, 12,
             (in->active_device == SKI_INPUT_DEVICE_GAMEPAD) ? SKYBLUE : GOLD);

    if (in->gamepad_connected) {
        DrawText(TextFormat("%.36s", in->gamepad_name), x + 12, y + 27, 11, GRAY);
    } else {
        DrawText("Gamepad idle - WASD / Mouse active", x + 12, y + 27, 11, GRAY);
    }

    DrawStickGauge((Vector2){ (float)(x + 74),  (float)(y + 82) }, 32.0f, in->stick_deadzone, in->move_stick, "MOVE (L/WASD)");
    DrawStickGauge((Vector2){ (float)(x + 214), (float)(y + 82) }, 32.0f, in->stick_deadzone, in->aim_stick,  "AIM (R-STICK)");

    DrawTriggerBar(x + 12, y + 154, w - 24, 13, in->left_trigger,  in->trigger_threshold, "LT");
    DrawTriggerBar(x + 12, y + 173, w - 24, 13, in->right_trigger, in->trigger_threshold, "RT");

    const char *acts[5] = { "fire", "alt_fire", "dash", "confirm", "pause" };
    const char *tags[5] = { "FIRE", "ALT",      "DASH", "OK",      "PAUSE" };
    int px = x + 12;
    int py = y + 196;
    for (int i = 0; i < 5; i++) {
        bool down = SkiInputIsActionDown(in, acts[i]);
        int pw = 50;
        DrawRectangleRounded((Rectangle){ (float)px, (float)py, (float)pw, 22.0f },
                             0.25f, 4, down ? LIME : Fade(DARKGRAY, 0.65f));
        DrawText(tags[i], px + 6, py + 5, 11, down ? BLACK : LIGHTGRAY);
        px += pw + 4;
    }
}

SkiDebugUI SkiDebugInit(bool headless) {
    SkiDebugUI dbg = { 0 };
    dbg.headless            = headless;
    dbg.visible             = false;
    dbg.show_colliders      = false;
    dbg.show_input_panel    = true;
    dbg.show_shadow_preview = true;
    dbg.show_ray_marker     = true;
    dbg.smooth_frame_ms     = 16.67f;

    if (!headless) {
        dbg.body_buf_cap = SKI_PHYSICS_MAX_BODIES;
        dbg.body_buf     = (SkiPhysicsDebugBody *)MemAlloc(
            (unsigned int)dbg.body_buf_cap * sizeof(SkiPhysicsDebugBody));
    }

    return dbg;
}

void SkiDebugShutdown(SkiDebugUI *dbg) {
    if (!dbg) return;
    if (dbg->body_buf) {
        MemFree(dbg->body_buf);
        dbg->body_buf = NULL;
    }
    dbg->body_buf_cap = 0;
}

void SkiDebugUpdate(SkiDebugUI *dbg, float dt) {
    if (!dbg) return;

    float frame_ms = dt * 1000.0f;
    if (frame_ms > 0.0f && frame_ms < 500.0f) {
        dbg->smooth_frame_ms += (frame_ms - dbg->smooth_frame_ms) * 0.12f;
    }

    if (dbg->headless) return;

    if (IsKeyPressed(KEY_F3)) {
        dbg->visible = !dbg->visible;
    }
    if (IsKeyPressed(KEY_F4)) {
        dbg->show_colliders = !dbg->show_colliders;
    }
    if (dbg->visible) {
        if (IsKeyPressed(KEY_F6)) dbg->show_input_panel    = !dbg->show_input_panel;
        if (IsKeyPressed(KEY_F7)) dbg->show_shadow_preview = !dbg->show_shadow_preview;
    }
}

void SkiDebugDraw3D(SkiDebugUI *dbg, const SkiDebugContext *ctx) {
    if (!dbg || dbg->headless || !ctx) return;

    dbg->last_drawn_bodies = 0;

    // 1. Jolt Physics collider wireframes (F4 or when overlay + colliders enabled)
    if (dbg->show_colliders && ctx->physics && dbg->body_buf && dbg->body_buf_cap > 0) {
        int count = SkiPhysicsGetDebugBodies(ctx->physics, dbg->body_buf, dbg->body_buf_cap);
        dbg->last_drawn_bodies = count;

        for (int i = 0; i < count; i++) {
            const SkiPhysicsDebugBody *b = &dbg->body_buf[i];
            Color col = PickColliderColor(b);

            Vector3 axis = { 0.0f, 1.0f, 0.0f };
            float angleRad = 0.0f;
            QuaternionToAxisAngle(b->rotation, &axis, &angleRad);

            rlPushMatrix();
                rlTranslatef(b->position.x, b->position.y, b->position.z);
                if (fabsf(angleRad) > 1e-4f && Vector3LengthSqr(axis) > 1e-6f) {
                    rlRotatef(angleRad * RAD2DEG, axis.x, axis.y, axis.z);
                }

                if (b->shape == SKI_SHAPE_BOX) {
                    DrawCubeWires((Vector3){ 0.0f, 0.0f, 0.0f },
                                  b->half_extents.x * 2.0f,
                                  b->half_extents.y * 2.0f,
                                  b->half_extents.z * 2.0f,
                                  col);
                } else if (b->shape == SKI_SHAPE_SPHERE) {
                    DrawSphereWires((Vector3){ 0.0f, 0.0f, 0.0f }, b->radius, 8, 12, col);
                } else if (b->shape == SKI_SHAPE_CAPSULE) {
                    float half_cyl = fmaxf((b->height * 0.5f) - b->radius, 0.01f);
                    DrawCylinderWiresEx((Vector3){ 0.0f, -half_cyl, 0.0f },
                                        (Vector3){ 0.0f,  half_cyl, 0.0f },
                                        b->radius, b->radius, 10, col);
                    DrawSphereWires((Vector3){ 0.0f,  half_cyl, 0.0f }, b->radius, 6, 10, col);
                    DrawSphereWires((Vector3){ 0.0f, -half_cyl, 0.0f }, b->radius, 6, 10, col);
                } else if (b->shape == SKI_SHAPE_STATIC_MESH) {
                    // Draw a compact axis triad for static triangle meshes
                    DrawLine3D((Vector3){ -0.5f, 0.0f, 0.0f }, (Vector3){ 0.5f, 0.0f, 0.0f }, col);
                    DrawLine3D((Vector3){ 0.0f, -0.5f, 0.0f }, (Vector3){ 0.0f, 0.5f, 0.0f }, col);
                    DrawLine3D((Vector3){ 0.0f, 0.0f, -0.5f }, (Vector3){ 0.0f, 0.0f, 0.5f }, col);
                }
            rlPopMatrix();
        }
    }

    // 2. Mouse world-ray ground reticle (shown when F3 overlay is active)
    if (dbg->visible && dbg->show_ray_marker && ctx->input && ctx->input->has_world_hit) {
        Vector3 p = ctx->input->mouse_world_pos;
        float r = 0.35f;
        DrawCircle3D((Vector3){ p.x, p.y + 0.03f, p.z }, r, (Vector3){ 1.0f, 0.0f, 0.0f }, 90.0f, GOLD);
        DrawLine3D((Vector3){ p.x - r, p.y + 0.03f, p.z }, (Vector3){ p.x + r, p.y + 0.03f, p.z }, GOLD);
        DrawLine3D((Vector3){ p.x, p.y + 0.03f, p.z - r }, (Vector3){ p.x, p.y + 0.03f, p.z + r }, GOLD);
    }

    rlDrawRenderBatchActive();
}

void SkiDebugDraw2D(const SkiDebugUI *dbg, const SkiDebugContext *ctx) {
    if (!dbg || dbg->headless || !ctx) return;

    // Small passive badge if only F4 wireframes are on while F3 HUD is hidden
    if (!dbg->visible) {
        if (dbg->show_colliders) {
            DrawRectangleRounded((Rectangle){ 14.0f, 14.0f, 225.0f, 26.0f },
                                 0.25f, 4, Fade((Color){ 14, 18, 30, 255 }, 0.80f));
            DrawText(TextFormat("F4 COLLIDERS: ON (%d bodies)", dbg->last_drawn_bodies),
                     24, 20, 13, LIME);
        }
        return;
    }

    int sw = GetScreenWidth();

    // -------------------------------------------------------------------------
    // 1. Top-Left: Engine Telemetry & Pool Counters
    // -------------------------------------------------------------------------
    const int panelX = 14;
    const int panelY = 14;
    const int panelW = 290;
    const int panelH = 228;

    DrawRectangleRounded((Rectangle){ (float)panelX, (float)panelY, (float)panelW, (float)panelH },
                         0.06f, 6, Fade((Color){ 14, 18, 30, 255 }, 0.88f));
    DrawRectangleRoundedLinesEx((Rectangle){ (float)panelX, (float)panelY, (float)panelW, (float)panelH },
                                0.06f, 6, 1.5f, Fade(SKYBLUE, 0.65f));

    int lx = panelX + 12;
    int ly = panelY + 10;
    const int step = 18;

    DrawText("SKI DEBUG OVERLAY [F3]", lx, ly, 14, SKYBLUE);
    ly += step + 2;

    DrawText(TextFormat("FPS: %d  (%.2f ms)", GetFPS(), dbg->smooth_frame_ms),
             lx, ly, 13, RAYWHITE);
    ly += step;

    if (ctx->physics) {
        SkiPhysicsStats ps = SkiPhysicsGetStats(ctx->physics);
        DrawText(TextFormat("Jolt: %d bodies (%d act) %.2f ms",
                            ps.total_bodies, ps.active_bodies, ps.last_step_ms),
                 lx, ly, 13, GOLD);
        ly += step;
    }

    if (ctx->entities) {
        DrawText(TextFormat("Entities: %d / %d", ctx->entities->active_count, SKI_MAX_ENTITIES),
                 lx, ly, 13, LIGHTGRAY);
        ly += step;
    }

    if (ctx->particles) {
        DrawText(TextFormat("Particles: %d / %d", ctx->particles->active_count, SKI_MAX_PARTICLES),
                 lx, ly, 13, LIGHTGRAY);
        ly += step;
    }

    if (ctx->assets) {
        DrawText(TextFormat("Assets: %d (M:%d T:%d F:%d)",
                            ctx->assets->active_count,
                            ctx->assets->model_count,
                            ctx->assets->texture_count,
                            ctx->assets->font_count),
                 lx, ly, 13, LIGHTGRAY);
        ly += step;
    }

    if (ctx->audio) {
        DrawText(TextFormat("Audio: %s | Snd:%d Loop:%d",
                            ctx->audio->device_ready ? "ON" : "MUTED",
                            ctx->audio->active_sound_count,
                            ctx->audio->active_loop_count),
                 lx, ly, 13, LIGHTGRAY);
        ly += step;
    }

    if (ctx->scenes) {
        const char *sname = SkiSceneGetActiveName(ctx->scenes);
        DrawText(TextFormat("Scene: %s | Ovl:%d %s",
                            (sname && sname[0]) ? sname : "<no_game>",
                            SkiSceneGetOverlayCount(ctx->scenes),
                            SkiSceneIsWorldPaused(ctx->scenes) ? "[PAUSED]" : ""),
                 lx, ly, 13, (Color){ 165, 224, 175, 255 });
        ly += step;
    }

    if (ctx->camera) {
        Vector3 p = ctx->camera->base_cam.position;
        DrawText(TextFormat("Cam[%s]: %.1f, %.1f, %.1f",
                            SkiCameraGetModeName(ctx->camera->mode), p.x, p.y, p.z),
                 lx, ly, 12, LIGHTGRAY);
        ly += step;
    }

    if (ctx->input && ctx->input->has_world_hit) {
        Vector3 m = ctx->input->mouse_world_pos;
        DrawText(TextFormat("RayHit: %.1f, %.1f, %.1f", m.x, m.y, m.z),
                 lx, ly, 12, GOLD);
        ly += step;
    }

    DrawText(TextFormat("F4:Wire[%s] F6:Pad[%s] F7:Shd[%s]",
                        dbg->show_colliders ? "ON" : "OFF",
                        dbg->show_input_panel ? "ON" : "OFF",
                        dbg->show_shadow_preview ? "ON" : "OFF"),
             lx, panelY + panelH - 20, 11, SKYBLUE);

    // -------------------------------------------------------------------------
    // 2. Left Column Below Telemetry: Controller Stick & Trigger Panel
    // -------------------------------------------------------------------------
    if (dbg->show_input_panel && ctx->input) {
        DrawInputPanel(ctx->input, panelX, panelY + panelH + 10);
    }

    // -------------------------------------------------------------------------
    // 3. Top-Right: Shadow Map Preview Thumbnail
    // -------------------------------------------------------------------------
    if (dbg->show_shadow_preview) {
        Texture2D tex = (ctx->shadow_map.texture.id != 0)
            ? ctx->shadow_map.texture
            : ctx->shadow_map.depth;

        if (tex.id != 0) {
            const int boxSize = 168;
            const int pad = 14;
            int bx = sw - boxSize - pad;
            int by = 44; // Leaves room for top-right FPS counter

            DrawRectangleRounded((Rectangle){ (float)(bx - 6), (float)(by - 22),
                                              (float)(boxSize + 12), (float)(boxSize + 28) },
                                 0.05f, 4, Fade((Color){ 14, 18, 30, 255 }, 0.86f));
            DrawText(TextFormat("SHADOW MAP (%dx%d)", tex.width, tex.height),
                     bx, by - 17, 11, LIGHTGRAY);

            Rectangle src = { 0.0f, 0.0f, (float)tex.width, -(float)tex.height };
            Rectangle dst = { (float)bx, (float)by, (float)boxSize, (float)boxSize };
            DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, WHITE);
            DrawRectangleLines(bx, by, boxSize, boxSize, Fade(SKYBLUE, 0.6f));
        }
    }
}