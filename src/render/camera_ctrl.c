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

static void ClampRtsFocusToBounds(const SkiCameraCtrl *cam, const SkiTerrain *terrain,
                                  float *x, float *z) {
    if (!cam || !x || !z) return;
    float minX = -1e6f, maxX = 1e6f;
    float minZ = -1e6f, maxZ = 1e6f;

    if (cam->rts.clamp_to_bounds) {
        if (cam->rts.min_x > minX) minX = cam->rts.min_x;
        if (cam->rts.max_x < maxX) maxX = cam->rts.max_x;
        if (cam->rts.min_z > minZ) minZ = cam->rts.min_z;
        if (cam->rts.max_z < maxZ) maxZ = cam->rts.max_z;
    }

    if (cam->rts.clamp_to_terrain && terrain && terrain->loaded) {
        float halfX = fmaxf(0.0f, terrain->size.x * 0.5f - 2.0f);
        float halfZ = fmaxf(0.0f, terrain->size.z * 0.5f - 2.0f);
        if (-halfX > minX) minX = -halfX;
        if ( halfX < maxX) maxX =  halfX;
        if (-halfZ > minZ) minZ = -halfZ;
        if ( halfZ < maxZ) maxZ =  halfZ;
    }

    if (minX > maxX) { float mid = 0.5f * (minX + maxX); minX = maxX = mid; }
    if (minZ > maxZ) { float mid = 0.5f * (minZ + maxZ); minZ = maxZ = mid; }

    *x = Clamp(*x, minX, maxX);
    *z = Clamp(*z, minZ, maxZ);
}

static float ComputeRtsPitchForAltitude(const SkiRtsCamParams *rts, float altitude) {
    float span  = fmaxf(0.01f, rts->max_altitude - rts->min_altitude);
    float t     = Clamp((altitude - rts->min_altitude) / span, 0.0f, 1.0f);
    float curve = powf(t, 0.72f);
    float base  = Lerp(rts->pitch_low_deg, rts->pitch_high_deg, curve);
    return Clamp(base + rts->pitch_offset_deg, 12.0f, 82.0f);
}

SkiRtsCamParams SkiCameraDefaultRtsParams(void) {
    return (SkiRtsCamParams){
        .altitude           = 28.0f,
        .min_altitude       = 6.0f,
        .max_altitude       = 72.0f,
        .pitch_low_deg      = 22.0f,
        .pitch_high_deg     = 68.0f,
        .pitch_offset_deg   = 0.0f,
        .yaw_deg            = 0.0f,
        .pan_speed_min      = 14.0f,
        .pan_speed_max      = 68.0f,
        .fast_pan_mult      = 2.0f,
        .zoom_speed         = 0.14f,
        .rotate_speed_deg   = 75.0f,
        .mmb_yaw_sens       = 0.28f,
        .mmb_pitch_sens     = 0.20f,
        .edge_scroll_margin = 14.0f,
        .damping            = 10.0f,
        .target_y_offset    = 1.0f,
        .min_x              = -120.0f,
        .max_x              = 120.0f,
        .min_z              = -120.0f,
        .max_z              = 120.0f,
        .clamp_to_bounds    = true,
        .clamp_to_terrain   = true,
        .allow_wasd         = true,
        .allow_qe_rotate    = true,
        .allow_edge_scroll  = true,
        .allow_mmb_orbit    = true,
        .allow_wheel_zoom   = true
    };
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
    cam->rts      = SkiCameraDefaultRtsParams();
    cam->rts_target_focus     = (Vector3){ 0.0f, 0.0f, 0.0f };
    cam->rts_smooth_altitude  = cam->rts.altitude;
    cam->rts_smooth_yaw_deg   = cam->rts.yaw_deg;
    cam->rts_smooth_pitch_deg = ComputeRtsPitchForAltitude(&cam->rts, cam->rts.altitude);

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
    } else if (mode == SKI_CAM_RTS) {
        cam->rts_target_focus     = cam->anchor_pos;
        cam->rts_smooth_altitude  = cam->rts.altitude;
        cam->rts_smooth_yaw_deg   = cam->rts.yaw_deg;
        cam->rts_smooth_pitch_deg = ComputeRtsPitchForAltitude(&cam->rts, cam->rts.altitude);
        cam->snap_next_update     = true;
    }
}

const char *SkiCameraGetModeName(SkiCameraMode mode) {
    switch (mode) {
        case SKI_CAM_TOPDOWN: return "topdown";
        case SKI_CAM_ORBITAL: return "orbital";
        case SKI_CAM_FREE:    return "free";
        case SKI_CAM_FIXED:   return "fixed";
        case SKI_CAM_RTS:     return "rts";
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

void SkiCameraSetRtsParams(SkiCameraCtrl *cam, SkiRtsCamParams params) {
    if (!cam) return;
    params.min_altitude     = fmaxf(2.0f, params.min_altitude);
    params.max_altitude     = fmaxf(params.min_altitude, params.max_altitude);
    params.altitude         = Clamp(params.altitude, params.min_altitude, params.max_altitude);
    params.pitch_low_deg    = Clamp(params.pitch_low_deg, 12.0f, 82.0f);
    params.pitch_high_deg   = Clamp(params.pitch_high_deg, 12.0f, 82.0f);
    params.pitch_offset_deg = Clamp(params.pitch_offset_deg, -18.0f, 18.0f);
    params.pan_speed_min    = fmaxf(1.0f, params.pan_speed_min);
    params.pan_speed_max    = fmaxf(params.pan_speed_min, params.pan_speed_max);
    params.fast_pan_mult    = fmaxf(1.0f, params.fast_pan_mult);
    params.zoom_speed       = Clamp(params.zoom_speed, 0.01f, 0.50f);
    params.rotate_speed_deg = fmaxf(0.0f, params.rotate_speed_deg);
    params.damping          = fmaxf(0.0f, params.damping);
    cam->rts = params;
}

void SkiCameraJumpTo(SkiCameraCtrl *cam, const SkiTerrain *terrain, float x, float z, bool snap) {
    if (!cam) return;
    ClampRtsFocusToBounds(cam, terrain, &x, &z);
    float y = 0.0f;
    if (terrain && terrain->loaded) {
        y = SkiTerrainIsInside(terrain, x, z) ? SkiTerrainGetHeight(terrain, x, z) : terrain->base_y;
    }
    float dx = x - cam->smooth_focus.x;
    float dz = z - cam->smooth_focus.z;
    bool farJump = (dx * dx + dz * dz) > 36.0f;

    cam->rts_target_focus = (Vector3){ x, y, z };
    cam->anchor_pos       = cam->rts_target_focus;
    if (snap) {
        cam->snap_next_update = true;
        if (cam->time > 0.25f && farJump) {
            cam->rts_snap_fx_timer = 0.22f;
        }
    }
}

float SkiCameraGetRtsPitchDeg(const SkiCameraCtrl *cam) {
    return cam ? cam->rts_smooth_pitch_deg : 45.0f;
}

void SkiCameraSetPosition(SkiCameraCtrl *cam, Vector3 pos) {
    if (!cam) return;
    cam->base_cam.position = pos;
    cam->prev_pos = pos;
    SyncAnglesFromCurrentCamera(cam);
}

void SkiCameraSetTarget(SkiCameraCtrl *cam, Vector3 target) {
    if (!cam) return;
    cam->anchor_pos       = target;
    cam->rts_target_focus = target;
    cam->smooth_focus     = target;
    cam->base_cam.target  = target;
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
        } else if (cam->mode == SKI_CAM_RTS) {
            float yaw = cam->rts_smooth_yaw_deg * DEG2RAD;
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

static void UpdateRts(SkiCameraCtrl *cam, float dt,
                      const SkiInput *input,
                      const SkiTerrain *terrain) {
    // 1. Proportional scroll-wheel altitude zoom (gently relaxes manual pitch tilt)
    if (input && cam->rts.allow_wheel_zoom && fabsf(input->mouse_wheel) > 0.001f) {
        float zoomMult = Clamp(1.0f - input->mouse_wheel * cam->rts.zoom_speed, 0.65f, 1.45f);
        cam->rts.altitude = Clamp(cam->rts.altitude * zoomMult,
                                  cam->rts.min_altitude, cam->rts.max_altitude);
        cam->rts.pitch_offset_deg *= 0.88f;
    }

    // 2. Smooth MMB orbit/tilt & Q/E yaw rotation
    bool mmbDown = false;
    if (input && !cam->headless) {
        mmbDown = IsMouseButtonDown(MOUSE_BUTTON_MIDDLE);
        if (cam->rts.allow_mmb_orbit && mmbDown) {
            cam->rts.yaw_deg -= input->mouse_delta.x * cam->rts.mmb_yaw_sens;
            cam->rts.pitch_offset_deg = Clamp(
                cam->rts.pitch_offset_deg + input->mouse_delta.y * cam->rts.mmb_pitch_sens,
                -18.0f, 18.0f);
        }
        if (cam->rts.allow_qe_rotate) {
            if (IsKeyDown(KEY_Q)) cam->rts.yaw_deg -= cam->rts.rotate_speed_deg * dt;
            if (IsKeyDown(KEY_E)) cam->rts.yaw_deg += cam->rts.rotate_speed_deg * dt;
        }
    }

    // 3. Altitude-scaled WASD / Arrow / Screen-Edge panning
    float panX   = 0.0f;
    float panFwd = 0.0f;
    bool fastPan = false;

    if (input && !cam->headless) {
        if (cam->rts.allow_wasd) {
            if (IsKeyDown(KEY_W) || IsKeyDown(KEY_UP))    panFwd += 1.0f;
            if (IsKeyDown(KEY_S) || IsKeyDown(KEY_DOWN))  panFwd -= 1.0f;
            if (IsKeyDown(KEY_D) || IsKeyDown(KEY_RIGHT)) panX   += 1.0f;
            if (IsKeyDown(KEY_A) || IsKeyDown(KEY_LEFT))  panX   -= 1.0f;
        }
        if (cam->rts.allow_edge_scroll && !mmbDown && cam->rts.edge_scroll_margin > 0.5f &&
            IsWindowFocused() && IsCursorOnScreen()) {
            float sw = (float)GetScreenWidth();
            float sh = (float)GetScreenHeight();
            float m  = cam->rts.edge_scroll_margin;
            float mx = input->mouse_pos.x;
            float my = input->mouse_pos.y;
            if (mx >= 0.0f && mx < sw && my >= 0.0f && my < sh) {
                if (mx < m)           panX   -= 1.0f;
                else if (mx > sw - m) panX   += 1.0f;
                if (my < m)           panFwd += 1.0f;
                else if (my > sh - m) panFwd -= 1.0f;
            }
        }
        fastPan = IsKeyDown(KEY_LEFT_SHIFT) || IsKeyDown(KEY_RIGHT_SHIFT);
    }

    float panLenSq = panX * panX + panFwd * panFwd;
    if (panLenSq > 0.0001f) {
        if (panLenSq > 1.0f) {
            float invLen = 1.0f / sqrtf(panLenSq);
            panX   *= invLen;
            panFwd *= invLen;
        }
        float span     = fmaxf(0.01f, cam->rts.max_altitude - cam->rts.min_altitude);
        float altT     = Clamp((cam->rts_smooth_altitude - cam->rts.min_altitude) / span, 0.0f, 1.0f);
        float panSpeed = Lerp(cam->rts.pan_speed_min, cam->rts.pan_speed_max, altT);
        if (fastPan) panSpeed *= cam->rts.fast_pan_mult;

        Vector3 right, forward;
        SkiCameraGetPlanarBasis(cam, &right, &forward);
        Vector3 moveDelta = Vector3Add(
            Vector3Scale(right,   panX * panSpeed * dt),
            Vector3Scale(forward, panFwd * panSpeed * dt)
        );
        cam->rts_target_focus.x += moveDelta.x;
        cam->rts_target_focus.z += moveDelta.z;
    }

    // 4. Map boundary clamp & smooth terrain height following
    ClampRtsFocusToBounds(cam, terrain, &cam->rts_target_focus.x, &cam->rts_target_focus.z);

    float groundY = 0.0f;
    if (terrain && terrain->loaded) {
        groundY = SkiTerrainIsInside(terrain, cam->rts_target_focus.x, cam->rts_target_focus.z)
            ? SkiTerrainGetHeight(terrain, cam->rts_target_focus.x, cam->rts_target_focus.z)
            : terrain->base_y;
    }
    cam->rts_target_focus.y = groundY;
    cam->anchor_pos         = cam->rts_target_focus;

    Vector3 desiredFocus = {
        cam->rts_target_focus.x,
        groundY + cam->rts.target_y_offset,
        cam->rts_target_focus.z
    };
    float desiredPitch = ComputeRtsPitchForAltitude(&cam->rts, cam->rts.altitude);

    float lagX     = desiredFocus.x - cam->smooth_focus.x;
    float lagZ     = desiredFocus.z - cam->smooth_focus.z;
    float focusLag = sqrtf(lagX * lagX + lagZ * lagZ);
    bool wasSnap   = cam->snap_next_update;

    if (cam->snap_next_update) {
        cam->smooth_focus         = desiredFocus;
        cam->rts_smooth_altitude  = cam->rts.altitude;
        cam->rts_smooth_yaw_deg   = cam->rts.yaw_deg;
        cam->rts_smooth_pitch_deg = desiredPitch;
        cam->snap_next_update     = false;
    } else {
        float alpha = ExpLerpFactor(cam->rts.damping, dt);
        cam->smooth_focus         = Vector3Lerp(cam->smooth_focus, desiredFocus, alpha);
        cam->rts_smooth_altitude  = Lerp(cam->rts_smooth_altitude, cam->rts.altitude, alpha);
        cam->rts_smooth_yaw_deg   = Lerp(cam->rts_smooth_yaw_deg, cam->rts.yaw_deg, alpha);
        float coupledPitch        = ComputeRtsPitchForAltitude(&cam->rts, cam->rts_smooth_altitude);
        cam->rts_smooth_pitch_deg = Lerp(cam->rts_smooth_pitch_deg, coupledPitch, alpha);
    }

    if (cam->rts_snap_fx_timer > 0.0f) {
        cam->rts_snap_fx_timer = fmaxf(0.0f, cam->rts_snap_fx_timer - dt);
    }
    bool fastPanActive = (panLenSq > 0.0001f && fastPan);
    bool fastJump      = (!wasSnap && focusLag > 7.5f);
    cam->rts_speed_fx_active = fastPanActive || fastJump || (cam->rts_snap_fx_timer > 0.0f);

    // 5. Coupled altitude-to-pitch orbit placement
    float sinP     = fmaxf(sinf(cam->rts_smooth_pitch_deg * DEG2RAD), 0.18f);
    float distance = cam->rts_smooth_altitude / sinP;
    Vector3 offset = ComputeOffsetFromOrbitAngles(cam->rts_smooth_yaw_deg,
                                                  cam->rts_smooth_pitch_deg,
                                                  distance);

    cam->base_cam.target   = cam->smooth_focus;
    cam->base_cam.position = Vector3Add(cam->smooth_focus, offset);
    cam->base_cam.up       = (Vector3){ 0.0f, 1.0f, 0.0f };

    ClampAboveTerrain(&cam->base_cam, terrain, fmaxf(cam->min_terrain_clearance, 2.0f));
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
        case SKI_CAM_RTS:
            UpdateRts(cam, dt, input, terrain);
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

    if (cam->mode == SKI_CAM_RTS) {
        if (!cam->rts_speed_fx_active) {
            cam->move_speed = 0.0f;
        } else if (cam->rts_snap_fx_timer > 0.0f && cam->move_speed < 36.0f) {
            cam->move_speed = 36.0f;
        }
    }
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