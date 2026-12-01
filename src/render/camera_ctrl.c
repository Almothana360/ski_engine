#include "render/camera_ctrl.h"
#include "raymath.h"
#include <math.h>
#include <string.h>

static float ExpLerpFactor(float rate, float dt) {
    if (rate <= 0.0f) return 1.0f;
    return 1.0f - expf(-rate * dt);
}

static Vector3 SafeNormalize3(Vector3 v, Vector3 fallback) {
    if (Vector3LengthSqr(v) < 1e-8f) return fallback;
    return Vector3Normalize(v);
}

static void SyncAnglesFromCurrentCamera(SkiCameraCtrl *cam) {
    Vector3 toCam = Vector3Subtract(cam->base_cam.position, cam->base_cam.target);
    float dist = Vector3Length(toCam);
    if (dist > 0.01f) {
        cam->orbit_distance  = Clamp(dist, 2.0f, 120.0f);
        cam->orbit_yaw_deg   = atan2f(toCam.x, toCam.z) * RAD2DEG;
        cam->orbit_pitch_deg = asinf(Clamp(toCam.y / dist, -0.98f, 0.98f)) * RAD2DEG;
    }

    Vector3 fwd = SafeNormalize3(Vector3Subtract(cam->base_cam.target, cam->base_cam.position),
                                 (Vector3){ 0.0f, 0.0f, -1.0f });
    cam->free_yaw_deg   = atan2f(fwd.x, -fwd.z) * RAD2DEG;
    cam->free_pitch_deg = asinf(Clamp(fwd.y, -0.98f, 0.98f)) * RAD2DEG;
}

static Vector3 ComputeOffsetFromOrbitAngles(float yawDeg, float pitchDeg, float distance) {
    float yaw   = yawDeg * DEG2RAD;
    float pitch = Clamp(pitchDeg, -85.0f, 88.0f) * DEG2RAD;
    float cosP  = cosf(pitch);

    return (Vector3){
        sinf(yaw) * cosP * distance,
        sinf(pitch) * distance,
        cosf(yaw) * cosP * distance
    };
}

static Vector3 ResolveFollowAnchor(const SkiCameraCtrl *cam, const SkiEntityPool *entities) {
    if (entities && SKI_HANDLE_VALID(cam->follow_entity)) {
        if (SkiEntitiesIsValid(entities, cam->follow_entity)) {
            return SkiEntitiesGetRenderPosition(entities, cam->follow_entity);
        }
    }
    return cam->anchor_pos;
}

static void ClampAboveTerrain(Camera3D *c, const SkiTerrain *terrain, float clearance) {
    if (!terrain || !terrain->loaded || clearance <= 0.0f) return;
    if (!SkiTerrainIsInside(terrain, c->position.x, c->position.z)) return;

    float minY = SkiTerrainGetHeight(terrain, c->position.x, c->position.z) + clearance;
    if (c->position.y < minY) {
        c->position.y = minY;
    }
}

SkiTopDownParams SkiCameraDefaultTopDownParams(void) {
    return (SkiTopDownParams){
        .distance           = 18.0f,
        .pitch_deg          = 52.0f,
        .yaw_deg            = 0.0f,
        .follow_damping     = 8.0f,
        .look_ahead_dist    = 2.4f,
        .look_ahead_damping = 6.0f,
        .target_y_offset    = 0.8f,
        .zoom_min           = 8.0f,
        .zoom_max           = 36.0f,
        .zoom_speed         = 1.5f,
        .allow_wheel_zoom   = true
    };
}

SkiCameraCtrl SkiCameraInit(bool headless) {
    SkiCameraCtrl cam = { 0 };
    cam.headless = headless;
    SkiCameraReset(&cam);
    return cam;
}

void SkiCameraReset(SkiCameraCtrl *cam) {
    if (!cam) return;
    bool headless = cam->headless;
    memset(cam, 0, sizeof(*cam));

    cam->headless = headless;
    cam->mode     = SKI_CAM_TOPDOWN;
    cam->topdown  = SkiCameraDefaultTopDownParams();

    cam->follow_entity = SKI_INVALID_ENTITY;
    cam->anchor_pos    = (Vector3){ 0.0f, 0.0f, 0.0f };
    cam->smooth_focus  = (Vector3){ 0.0f, cam->topdown.target_y_offset, 0.0f };
    cam->snap_next_update = true;

    cam->orbit_yaw_deg    = 35.0f;
    cam->orbit_pitch_deg  = 28.0f;
    cam->orbit_distance   = 14.0f;
    cam->orbit_auto_speed = 0.0f;

    cam->free_yaw_deg     = 0.0f;
    cam->free_pitch_deg   = -20.0f;
    cam->free_speed       = 10.0f;
    cam->free_sprint_mult = 2.4f;

    cam->min_terrain_clearance = 0.85f;
    cam->shake                 = 0.0f;
    cam->shake_decay           = 2.2f;
    cam->shake_max_offset      = 0.45f;

    Vector3 initOffset = ComputeOffsetFromOrbitAngles(cam->topdown.yaw_deg,
                                                      cam->topdown.pitch_deg,
                                                      cam->topdown.distance);
    cam->base_cam = (Camera3D){
        .position   = Vector3Add(cam->smooth_focus, initOffset),
        .target     = cam->smooth_focus,
        .up         = { 0.0f, 1.0f, 0.0f },
        .fovy       = 45.0f,
        .projection = CAMERA_PERSPECTIVE
    };
    cam->prev_pos = cam->base_cam.position;
}

void SkiCameraSetMode(SkiCameraCtrl *cam, SkiCameraMode mode) {
    if (!cam) return;
    if (cam->mode == mode) return;

    cam->mode = mode;
    if (mode == SKI_CAM_ORBITAL || mode == SKI_CAM_FREE) {
        SyncAnglesFromCurrentCamera(cam);
    } else if (mode == SKI_CAM_TOPDOWN) {
        cam->look_ahead_curr = (Vector3){ 0.0f, 0.0f, 0.0f };
    }
}

const char *SkiCameraGetModeName(SkiCameraMode mode) {
    switch (mode) {
        case SKI_CAM_TOPDOWN: return "topdown";
        case SKI_CAM_ORBITAL: return "orbital";
        case SKI_CAM_FREE:    return "free";
        case SKI_CAM_FIXED:   return "fixed";
        default:              return "unknown";
    }
}

void SkiCameraFollowEntity(SkiCameraCtrl *cam, SkiEntityId entity_id, bool snap_immediately) {
    if (!cam) return;
    cam->follow_entity    = entity_id;
    cam->snap_next_update = snap_immediately;
}

void SkiCameraClearFollow(SkiCameraCtrl *cam) {
    if (!cam) return;
    cam->follow_entity = SKI_INVALID_ENTITY;
}

void SkiCameraSetTopDownParams(SkiCameraCtrl *cam, SkiTopDownParams params) {
    if (!cam) return;
    params.pitch_deg          = Clamp(params.pitch_deg, 15.0f, 88.0f);
    params.zoom_min           = fmaxf(2.0f, params.zoom_min);
    params.zoom_max           = fmaxf(params.zoom_min, params.zoom_max);
    params.distance           = Clamp(params.distance, params.zoom_min, params.zoom_max);
    params.follow_damping     = fmaxf(0.0f, params.follow_damping);
    params.look_ahead_dist    = fmaxf(0.0f, params.look_ahead_dist);
    params.look_ahead_damping = fmaxf(0.0f, params.look_ahead_damping);
    cam->topdown = params;
}

void SkiCameraSetPosition(SkiCameraCtrl *cam, Vector3 pos) {
    if (!cam) return;
    cam->base_cam.position = pos;
    cam->prev_pos = pos;
    SyncAnglesFromCurrentCamera(cam);
}

void SkiCameraSetTarget(SkiCameraCtrl *cam, Vector3 target) {
    if (!cam) return;
    cam->anchor_pos      = target;
    cam->smooth_focus    = target;
    cam->base_cam.target = target;
    SyncAnglesFromCurrentCamera(cam);
}

void SkiCameraSetFov(SkiCameraCtrl *cam, float fovy_deg) {
    if (!cam) return;
    cam->base_cam.fovy = Clamp(fovy_deg, 20.0f, 110.0f);
}

void SkiCameraSnap(SkiCameraCtrl *cam) {
    if (!cam) return;
    cam->snap_next_update = true;
}

void SkiCameraAddShake(SkiCameraCtrl *cam, float amount) {
    if (!cam || amount <= 0.0f) return;
    cam->shake = Clamp(fmaxf(cam->shake, amount), 0.0f, 1.0f);
}

void SkiCameraGetPlanarBasis(const SkiCameraCtrl *cam, Vector3 *out_right, Vector3 *out_forward) {
    Vector3 fwd = { 0.0f, 0.0f, -1.0f };
    if (cam) {
        if (cam->mode == SKI_CAM_TOPDOWN) {
            float yaw = cam->topdown.yaw_deg * DEG2RAD;
            fwd = (Vector3){ -sinf(yaw), 0.0f, -cosf(yaw) };
        } else {
            Vector3 look = Vector3Subtract(cam->base_cam.target, cam->base_cam.position);
            look.y = 0.0f;
            fwd = SafeNormalize3(look, (Vector3){ 0.0f, 0.0f, -1.0f });
        }
    }

    Vector3 right = SafeNormalize3(Vector3CrossProduct(fwd, (Vector3){ 0.0f, 1.0f, 0.0f }),
                                   (Vector3){ 1.0f, 0.0f, 0.0f });
    if (out_right)   *out_right   = right;
    if (out_forward) *out_forward = fwd;
}

static void UpdateTopDown(SkiCameraCtrl *cam, float dt,
                          const SkiEntityPool *entities,
                          const SkiInput *input,
                          const SkiTerrain *terrain) {
    // Optional scroll-wheel zoom
    if (input && cam->topdown.allow_wheel_zoom && fabsf(input->mouse_wheel) > 0.001f) {
        cam->topdown.distance = Clamp(cam->topdown.distance - input->mouse_wheel * cam->topdown.zoom_speed,
                                      cam->topdown.zoom_min, cam->topdown.zoom_max);
    }

    Vector3 desiredAnchor = ResolveFollowAnchor(cam, entities);
    desiredAnchor.y += cam->topdown.target_y_offset;

    // Look-ahead along right stick (primary) or subtle bias along movement stick
    Vector3 desiredLookAhead = { 0.0f, 0.0f, 0.0f };
    if (input && cam->topdown.look_ahead_dist > 0.001f) {
        Vector2 aim  = SkiInputGetAimStick(input);
        Vector2 move = SkiInputGetMoveStick(input);

        Vector2 stick = { 0.0f, 0.0f };
        if (Vector2LengthSqr(aim) > 0.0025f) {
            stick = aim;
        } else if (Vector2LengthSqr(move) > 0.0025f) {
            stick = Vector2Scale(move, 0.45f);
        }

        if (Vector2LengthSqr(stick) > 0.0001f) {
            Vector3 right, forward;
            SkiCameraGetPlanarBasis(cam, &right, &forward);
            // Stick +X = screen right, Stick -Y = screen up (+forward)
            desiredLookAhead = Vector3Add(
                Vector3Scale(right,   stick.x * cam->topdown.look_ahead_dist),
                Vector3Scale(forward, -stick.y * cam->topdown.look_ahead_dist)
            );
        }
    }

    if (cam->snap_next_update) {
        cam->smooth_focus     = desiredAnchor;
        cam->look_ahead_curr  = desiredLookAhead;
        cam->snap_next_update = false;
    } else {
        float focusAlpha = ExpLerpFactor(cam->topdown.follow_damping, dt);
        float lookAlpha  = ExpLerpFactor(cam->topdown.look_ahead_damping, dt);
        cam->smooth_focus    = Vector3Lerp(cam->smooth_focus, desiredAnchor, focusAlpha);
        cam->look_ahead_curr = Vector3Lerp(cam->look_ahead_curr, desiredLookAhead, lookAlpha);
    }

    Vector3 target = Vector3Add(cam->smooth_focus, cam->look_ahead_curr);
    Vector3 offset = ComputeOffsetFromOrbitAngles(cam->topdown.yaw_deg,
                                                  cam->topdown.pitch_deg,
                                                  cam->topdown.distance);

    cam->base_cam.target   = target;
    cam->base_cam.position = Vector3Add(target, offset);
    cam->base_cam.up       = (Vector3){ 0.0f, 1.0f, 0.0f };

    ClampAboveTerrain(&cam->base_cam, terrain, cam->min_terrain_clearance);
}

static void UpdateOrbital(SkiCameraCtrl *cam, float dt,
                          const SkiEntityPool *entities,
                          const SkiInput *input,
                          const SkiTerrain *terrain) {
    Vector3 anchor = ResolveFollowAnchor(cam, entities);

    if (cam->snap_next_update) {
        cam->smooth_focus     = anchor;
        cam->snap_next_update = false;
    } else {
        cam->smooth_focus = Vector3Lerp(cam->smooth_focus, anchor, ExpLerpFactor(10.0f, dt));
    }

    cam->orbit_yaw_deg += cam->orbit_auto_speed * dt;

    if (input && !cam->headless) {
        if (IsMouseButtonDown(MOUSE_BUTTON_RIGHT)) {
            cam->orbit_yaw_deg   -= input->mouse_delta.x * 0.30f;
            cam->orbit_pitch_deg += input->mouse_delta.y * 0.25f;
        }

        Vector2 aim = SkiInputGetAimStick(input);
        if (Vector2LengthSqr(aim) > 0.0025f) {
            cam->orbit_yaw_deg   -= aim.x * 115.0f * dt;
            cam->orbit_pitch_deg += aim.y * 85.0f * dt;
        }

        if (fabsf(input->mouse_wheel) > 0.001f) {
            cam->orbit_distance = Clamp(cam->orbit_distance - input->mouse_wheel * 1.4f, 2.5f, 90.0f);
        }
    }

    cam->orbit_pitch_deg = Clamp(cam->orbit_pitch_deg, 6.0f, 84.0f);
    Vector3 offset = ComputeOffsetFromOrbitAngles(cam->orbit_yaw_deg, cam->orbit_pitch_deg, cam->orbit_distance);

    cam->base_cam.target   = cam->smooth_focus;
    cam->base_cam.position = Vector3Add(cam->smooth_focus, offset);
    cam->base_cam.up       = (Vector3){ 0.0f, 1.0f, 0.0f };

    ClampAboveTerrain(&cam->base_cam, terrain, cam->min_terrain_clearance);
}

static void UpdateFree(SkiCameraCtrl *cam, float dt,
                       const SkiInput *input,
                       const SkiTerrain *terrain) {
    if (input && !cam->headless) {
        bool mouseLook = input->cursor_locked || IsMouseButtonDown(MOUSE_BUTTON_RIGHT);
        if (mouseLook) {
            cam->free_yaw_deg   += input->mouse_delta.x * 0.16f;
            cam->free_pitch_deg -= input->mouse_delta.y * 0.16f;
        }

        Vector2 aim = SkiInputGetAimStick(input);
        if (Vector2LengthSqr(aim) > 0.0025f) {
            cam->free_yaw_deg   += aim.x * 130.0f * dt;
            cam->free_pitch_deg -= aim.y * 95.0f * dt;
        }
    }

    cam->free_pitch_deg = Clamp(cam->free_pitch_deg, -85.0f, 85.0f);

    float yaw   = cam->free_yaw_deg * DEG2RAD;
    float pitch = cam->free_pitch_deg * DEG2RAD;
    float cosP  = cosf(pitch);

    Vector3 forward = {
        sinf(yaw) * cosP,
        sinf(pitch),
        -cosf(yaw) * cosP
    };
    Vector3 right = SafeNormalize3(Vector3CrossProduct(forward, (Vector3){ 0.0f, 1.0f, 0.0f }),
                                   (Vector3){ 1.0f, 0.0f, 0.0f });

    if (input) {
        Vector2 move = SkiInputGetMoveStick(input);
        float speed  = cam->free_speed;
        if (!cam->headless && (IsKeyDown(KEY_LEFT_SHIFT) || SkiInputIsActionDown(input, "dash"))) {
            speed *= cam->free_sprint_mult;
        }

        Vector3 vel = Vector3Add(
            Vector3Scale(right,   move.x),
            Vector3Scale(forward, -move.y)
        );

        if (!cam->headless) {
            if (IsKeyDown(KEY_E) || IsKeyDown(KEY_SPACE))  vel.y += 1.0f;
            if (IsKeyDown(KEY_Q) || IsKeyDown(KEY_LEFT_CONTROL)) vel.y -= 1.0f;
        }

        if (Vector3LengthSqr(vel) > 1.0f) {
            vel = Vector3Normalize(vel);
        }
        cam->base_cam.position = Vector3Add(cam->base_cam.position, Vector3Scale(vel, speed * dt));
    }

    ClampAboveTerrain(&cam->base_cam, terrain, cam->min_terrain_clearance);
    cam->base_cam.target = Vector3Add(cam->base_cam.position, forward);
    cam->base_cam.up     = (Vector3){ 0.0f, 1.0f, 0.0f };
}

void SkiCameraUpdate(SkiCameraCtrl *cam, float dt,
                     const SkiEntityPool *entities,
                     const SkiInput *input,
                     const SkiTerrain *terrain) {
    if (!cam) return;
    if (dt < 0.0f) dt = 0.0f;

    cam->time += dt;
    cam->prev_pos = cam->base_cam.position;

    switch (cam->mode) {
        case SKI_CAM_TOPDOWN:
            UpdateTopDown(cam, dt, entities, input, terrain);
            break;
        case SKI_CAM_ORBITAL:
            UpdateOrbital(cam, dt, entities, input, terrain);
            break;
        case SKI_CAM_FREE:
            UpdateFree(cam, dt, input, terrain);
            break;
        case SKI_CAM_FIXED:
        default:
            break;
    }

    if (cam->shake > 0.0f) {
        cam->shake = fmaxf(0.0f, cam->shake - dt * cam->shake_decay);
    }

    cam->move_speed = (dt > 0.0001f)
        ? (Vector3Distance(cam->base_cam.position, cam->prev_pos) / dt)
        : 0.0f;
}

Camera3D SkiCameraGetBase(const SkiCameraCtrl *cam) {
    if (!cam) return (Camera3D){ 0 };
    return cam->base_cam;
}

Camera3D SkiCameraGetRender(const SkiCameraCtrl *cam, const SkiParticleSystem *particles) {
    if (!cam) return (Camera3D){ 0 };
    Camera3D render = cam->base_cam;

    float psShake  = particles ? particles->camera_shake : 0.0f;
    float combined = Clamp(cam->shake + psShake, 0.0f, 1.0f);
    if (combined <= 0.001f) {
        return render;
    }

    // Apply jitter along camera-local right/up/forward axes so top-down shake stays crisp
    Vector3 fwd   = SafeNormalize3(Vector3Subtract(render.target, render.position), (Vector3){ 0.0f, -1.0f, 0.0f });
    Vector3 right = SafeNormalize3(Vector3CrossProduct(fwd, render.up), (Vector3){ 1.0f, 0.0f, 0.0f });
    Vector3 up    = Vector3CrossProduct(right, fwd);

    float mag = combined * combined * cam->shake_max_offset;
    float jx  = sinf(cam->time * 63.0f) * mag;
    float jy  = cosf(cam->time * 79.0f + 0.7f) * mag;
    float jz  = sinf(cam->time * 51.0f + 1.9f) * mag * 0.35f;

    Vector3 offset = Vector3Add(
        Vector3Add(Vector3Scale(right, jx), Vector3Scale(up, jy)),
        Vector3Scale(fwd, jz)
    );

    render.position = Vector3Add(render.position, offset);
    render.target   = Vector3Add(render.target, Vector3Scale(offset, 0.65f));
    return render;
}

Vector3 SkiCameraGetShadowFocus(const SkiCameraCtrl *cam) {
    if (!cam) return (Vector3){ 0.0f, 0.0f, 0.0f };
    return (Vector3){ cam->base_cam.target.x, 0.0f, cam->base_cam.target.z };
}

float SkiCameraGetMoveSpeed(const SkiCameraCtrl *cam) {
    return cam ? cam->move_speed : 0.0f;
}

bool SkiCameraWorldToScreen(const SkiCameraCtrl *cam, const SkiParticleSystem *particles,
                            Vector3 world_pos, Vector2 *out_screen) {
    if (!cam || cam->headless || !out_screen) return false;

    Camera3D render = SkiCameraGetRender(cam, particles);
    Vector3 fwd = SafeNormalize3(Vector3Subtract(render.target, render.position), (Vector3){ 0.0f, 0.0f, -1.0f });
    Vector3 toPoint = Vector3Subtract(world_pos, render.position);

    // Reject points behind the camera plane so floating HUD elements don't mirror onto screen
    if (Vector3DotProduct(toPoint, fwd) <= 0.05f) {
        return false;
    }

    *out_screen = GetWorldToScreen(world_pos, render);
    return true;
}

Ray SkiCameraScreenToWorldRay(const SkiCameraCtrl *cam, Vector2 screen_pos) {
    if (!cam || cam->headless) {
        return (Ray){ .position = { 0.0f, 10.0f, 0.0f }, .direction = { 0.0f, -1.0f, 0.0f } };
    }
    return GetScreenToWorldRay(screen_pos, cam->base_cam);
}