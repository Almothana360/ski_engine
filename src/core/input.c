#include "core/input.h"
#include "raymath.h"
#include <ctype.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static bool StrEqIgnoreCase(const char *a, const char *b) {
    if (!a || !b) return false;
    while (*a && *b) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b)) return false;
        a++;
        b++;
    }
    return (*a == '\0' && *b == '\0');
}

// Radial deadzone with smooth linear rescaling from [deadzone, 1] -> [0, 1]
static Vector2 ApplyRadialDeadzone(float x, float y, float deadzone) {
    float len = sqrtf(x * x + y * y);
    if (len <= deadzone || deadzone >= 0.99f) {
        return (Vector2){ 0.0f, 0.0f };
    }
    float scaled = Clamp((len - deadzone) / (1.0f - deadzone), 0.0f, 1.0f);
    return (Vector2){ (x / len) * scaled, (y / len) * scaled };
}

// Normalizes raylib/GLFW triggers (-1..+1) while ignoring untouched 0.0 startup values
static float ReadNormalizedTrigger(int pad, int axis, int digitalBtn, bool *calibrated) {
    if (IsGamepadButtonDown(pad, digitalBtn)) {
        *calibrated = true;
        return 1.0f;
    }

    float raw = GetGamepadAxisMovement(pad, axis);
    if (!(*calibrated)) {
        if (fabsf(raw) > 0.001f) {
            *calibrated = true;
        } else {
            return 0.0f;
        }
    }
    return Clamp((raw + 1.0f) * 0.5f, 0.0f, 1.0f);
}

static SkiInputAction *FindAction(SkiInput *in, const char *name) {
    if (!in || !name || name[0] == '\0') return NULL;
    for (int i = 0; i < in->action_count; i++) {
        if (in->actions[i].used && strcmp(in->actions[i].name, name) == 0) {
            return &in->actions[i];
        }
    }
    return NULL;
}

static const SkiInputAction *FindActionConst(const SkiInput *in, const char *name) {
    if (!in || !name || name[0] == '\0') return NULL;
    for (int i = 0; i < in->action_count; i++) {
        if (in->actions[i].used && strcmp(in->actions[i].name, name) == 0) {
            return &in->actions[i];
        }
    }
    return NULL;
}

static SkiInputAction *FindOrCreateAction(SkiInput *in, const char *name) {
    SkiInputAction *existing = FindAction(in, name);
    if (existing) return existing;

    if (in->action_count >= SKI_MAX_ACTIONS) {
        TraceLog(LOG_WARNING, "SKI INPUT: Max action count reached (%d)", SKI_MAX_ACTIONS);
        return NULL;
    }

    SkiInputAction *act = &in->actions[in->action_count++];
    memset(act, 0, sizeof(*act));
    act->used = true;
    snprintf(act->name, sizeof(act->name), "%s", name);
    return act;
}

static bool EvalBindingDown(const SkiInput *in, SkiInputBinding b) {
    switch (b.source) {
        case SKI_BIND_KEY:
            return IsKeyDown(b.code);
        case SKI_BIND_MOUSE_BUTTON:
            return IsMouseButtonDown(b.code);
        case SKI_BIND_GAMEPAD_BUTTON:
            return in->gamepad_connected && IsGamepadButtonDown(in->gamepad_index, b.code);
        case SKI_BIND_GAMEPAD_LT:
            return in->gamepad_connected && (in->left_trigger >= in->trigger_threshold);
        case SKI_BIND_GAMEPAD_RT:
            return in->gamepad_connected && (in->right_trigger >= in->trigger_threshold);
        default:
            return false;
    }
}

static bool DetectGamepadActivity(const SkiInput *in) {
    if (!in->gamepad_connected) return false;
    if (GetGamepadButtonPressed() != GAMEPAD_BUTTON_UNKNOWN) return true;
    if (Vector2LengthSqr(in->raw_left_stick) > 0.04f) return true;
    if (Vector2LengthSqr(in->raw_right_stick) > 0.04f) return true;
    if (in->left_trigger > 0.25f || in->right_trigger > 0.25f) return true;
    return false;
}

static bool DetectKeyboardMouseActivity(const SkiInput *in) {
    if (GetKeyPressed() != 0) return true;
    if (IsMouseButtonPressed(MOUSE_BUTTON_LEFT) ||
        IsMouseButtonPressed(MOUSE_BUTTON_RIGHT) ||
        IsMouseButtonPressed(MOUSE_BUTTON_MIDDLE)) {
        return true;
    }
    if (Vector2LengthSqr(in->mouse_delta) > 9.0f) return true; // >3px intentional mouse move
    if (fabsf(in->mouse_wheel) > 0.01f) return true;
    return false;
}

SkiInput SkiInputInit(bool headless) {
    SkiInput in = { 0 };
    in.headless          = headless;
    in.gamepad_index     = 0;
    in.active_device     = SKI_INPUT_DEVICE_KEYBOARD_MOUSE;
    in.stick_deadzone    = 0.18f;
    in.trigger_threshold = 0.35f;

    SkiInputRegisterDefaultActions(&in);
    return in;
}

void SkiInputRegisterDefaultActions(SkiInput *in) {
    if (!in) return;

    // UI & menu defaults (Xbox/PlayStation standard face buttons + keyboard)
    SkiInputBindByName(in, "confirm",  "pad_a");
    SkiInputBindByName(in, "confirm",  "key_enter");
    SkiInputBindByName(in, "confirm",  "key_space");

    SkiInputBindByName(in, "cancel",   "pad_b");
    SkiInputBindByName(in, "cancel",   "key_escape");
    SkiInputBindByName(in, "cancel",   "key_backspace");

    SkiInputBindByName(in, "pause",    "pad_start");
    SkiInputBindByName(in, "pause",    "key_escape");
    SkiInputBindByName(in, "pause",    "key_p");

    // Top-down shooter & general gameplay defaults
    SkiInputBindByName(in, "fire",     "pad_rt");
    SkiInputBindByName(in, "fire",     "pad_rb");
    SkiInputBindByName(in, "fire",     "mouse_left");

    SkiInputBindByName(in, "alt_fire", "pad_lt");
    SkiInputBindByName(in, "alt_fire", "pad_lb");
    SkiInputBindByName(in, "alt_fire", "mouse_right");

    SkiInputBindByName(in, "dash",     "pad_a");
    SkiInputBindByName(in, "dash",     "key_space");
    SkiInputBindByName(in, "dash",     "key_left_shift");

    SkiInputBindByName(in, "interact", "pad_x");
    SkiInputBindByName(in, "interact", "key_e");

    SkiInputBindByName(in, "special",  "pad_y");
    SkiInputBindByName(in, "special",  "key_q");
}

void SkiInputUpdate(SkiInput *in, float dt) {
    if (!in || in->headless) return;

    // 1. Pick first connected gamepad (prefers current slot if still plugged in)
    if (!IsGamepadAvailable(in->gamepad_index)) {
        in->gamepad_connected = false;
        in->lt_calibrated = false;
        in->rt_calibrated = false;
        for (int g = 0; g < 4; g++) {
            if (IsGamepadAvailable(g)) {
                in->gamepad_index = g;
                in->gamepad_connected = true;
                break;
            }
        }
    } else {
        in->gamepad_connected = true;
    }

    if (in->gamepad_connected) {
        const char *name = GetGamepadName(in->gamepad_index);
        snprintf(in->gamepad_name, sizeof(in->gamepad_name), "%s", name ? name : "Gamepad");

        float lx = GetGamepadAxisMovement(in->gamepad_index, GAMEPAD_AXIS_LEFT_X);
        float ly = GetGamepadAxisMovement(in->gamepad_index, GAMEPAD_AXIS_LEFT_Y);
        float rx = GetGamepadAxisMovement(in->gamepad_index, GAMEPAD_AXIS_RIGHT_X);
        float ry = GetGamepadAxisMovement(in->gamepad_index, GAMEPAD_AXIS_RIGHT_Y);

        in->raw_left_stick  = ApplyRadialDeadzone(lx, ly, in->stick_deadzone);
        in->raw_right_stick = ApplyRadialDeadzone(rx, ry, in->stick_deadzone);
        in->left_trigger    = ReadNormalizedTrigger(in->gamepad_index, GAMEPAD_AXIS_LEFT_TRIGGER,
                                                    GAMEPAD_BUTTON_LEFT_TRIGGER_2, &in->lt_calibrated);
        in->right_trigger   = ReadNormalizedTrigger(in->gamepad_index, GAMEPAD_AXIS_RIGHT_TRIGGER,
                                                    GAMEPAD_BUTTON_RIGHT_TRIGGER_2, &in->rt_calibrated);
    } else {
        in->gamepad_name[0] = '\0';
        in->raw_left_stick  = (Vector2){ 0.0f, 0.0f };
        in->raw_right_stick = (Vector2){ 0.0f, 0.0f };
        in->left_trigger    = 0.0f;
        in->right_trigger   = 0.0f;
    }

    // 2. Mouse state
    in->mouse_pos   = GetMousePosition();
    in->mouse_delta = GetMouseDelta();
    in->mouse_wheel = GetMouseWheelMove();

    // 3. Automatic active-device tracking
    if (DetectGamepadActivity(in)) {
        in->active_device = SKI_INPUT_DEVICE_GAMEPAD;
    } else if (DetectKeyboardMouseActivity(in)) {
        in->active_device = SKI_INPUT_DEVICE_KEYBOARD_MOUSE;
    }

    // 4. Unified move stick (Left Stick + D-pad + WASD/Arrows)
    Vector2 kbMove = { 0.0f, 0.0f };
    if (IsKeyDown(KEY_D) || IsKeyDown(KEY_RIGHT)) kbMove.x += 1.0f;
    if (IsKeyDown(KEY_A) || IsKeyDown(KEY_LEFT))  kbMove.x -= 1.0f;
    if (IsKeyDown(KEY_S) || IsKeyDown(KEY_DOWN))  kbMove.y += 1.0f;
    if (IsKeyDown(KEY_W) || IsKeyDown(KEY_UP))    kbMove.y -= 1.0f;

    Vector2 dpadMove = { 0.0f, 0.0f };
    if (in->gamepad_connected) {
        if (IsGamepadButtonDown(in->gamepad_index, GAMEPAD_BUTTON_LEFT_FACE_RIGHT)) dpadMove.x += 1.0f;
        if (IsGamepadButtonDown(in->gamepad_index, GAMEPAD_BUTTON_LEFT_FACE_LEFT))  dpadMove.x -= 1.0f;
        if (IsGamepadButtonDown(in->gamepad_index, GAMEPAD_BUTTON_LEFT_FACE_DOWN))  dpadMove.y += 1.0f;
        if (IsGamepadButtonDown(in->gamepad_index, GAMEPAD_BUTTON_LEFT_FACE_UP))    dpadMove.y -= 1.0f;
    }

    if (Vector2LengthSqr(in->raw_left_stick) > 0.001f) {
        in->move_stick = in->raw_left_stick;
    } else if (Vector2LengthSqr(dpadMove) > 0.001f) {
        in->move_stick = Vector2Normalize(dpadMove);
    } else if (Vector2LengthSqr(kbMove) > 0.001f) {
        in->move_stick = Vector2Normalize(kbMove);
    } else {
        in->move_stick = (Vector2){ 0.0f, 0.0f };
    }

    in->aim_stick = in->raw_right_stick;

    // 5. Update semantic actions
    for (int i = 0; i < in->action_count; i++) {
        SkiInputAction *act = &in->actions[i];
        if (!act->used) continue;

        act->prev_down = act->down;
        bool now_down = false;
        for (int b = 0; b < act->binding_count; b++) {
            if (EvalBindingDown(in, act->bindings[b])) {
                now_down = true;
                break;
            }
        }
        act->down     = now_down;
        act->pressed  = (act->down && !act->prev_down);
        act->released = (!act->down && act->prev_down);
    }

    // 6. Auto-repeating UI menu navigation (initial delay 0.32s, repeat every 0.11s)
    int dirX = 0;
    int dirY = 0;
    if (in->move_stick.x > 0.50f)      dirX =  1;
    else if (in->move_stick.x < -0.50f) dirX = -1;
    if (in->move_stick.y > 0.50f)      dirY =  1;
    else if (in->move_stick.y < -0.50f) dirY = -1;

    in->nav_up_triggered    = false;
    in->nav_down_triggered  = false;
    in->nav_left_triggered  = false;
    in->nav_right_triggered = false;

    bool changed = (dirX != in->nav_prev_x) || (dirY != in->nav_prev_y);
    if (dirX == 0 && dirY == 0) {
        in->nav_repeat_timer = 0.0f;
    } else if (changed) {
        in->nav_repeat_timer = 0.32f;
        if (dirY < 0) in->nav_up_triggered    = true;
        if (dirY > 0) in->nav_down_triggered  = true;
        if (dirX < 0) in->nav_left_triggered  = true;
        if (dirX > 0) in->nav_right_triggered = true;
    } else {
        in->nav_repeat_timer -= dt;
        if (in->nav_repeat_timer <= 0.0f) {
            in->nav_repeat_timer = 0.11f;
            if (dirY < 0) in->nav_up_triggered    = true;
            if (dirY > 0) in->nav_down_triggered  = true;
            if (dirX < 0) in->nav_left_triggered  = true;
            if (dirX > 0) in->nav_right_triggered = true;
        }
    }

    in->nav_dir_x  = dirX;
    in->nav_dir_y  = dirY;
    in->nav_prev_x = dirX;
    in->nav_prev_y = dirY;
}

void SkiInputUpdateWorldRay(SkiInput *in, Camera3D camera, const SkiTerrain *terrain, float fallbackPlaneY) {
    if (!in || in->headless) return;

    in->mouse_ray = GetScreenToWorldRay(in->mouse_pos, camera);
    in->has_world_hit = false;

    Vector3 hit = { 0 };
    if (terrain && terrain->loaded &&
        SkiTerrainRaycast(terrain, in->mouse_ray, 500.0f, &hit, NULL)) {
        in->has_world_hit   = true;
        in->mouse_world_pos = hit;
        return;
    }

    // Fallback analytical intersection against horizontal ground plane
    if (fabsf(in->mouse_ray.direction.y) > 1e-6f) {
        float t = (fallbackPlaneY - in->mouse_ray.position.y) / in->mouse_ray.direction.y;
        if (t > 0.0f && t < 1000.0f) {
            in->has_world_hit   = true;
            in->mouse_world_pos = Vector3Add(in->mouse_ray.position, Vector3Scale(in->mouse_ray.direction, t));
        }
    }
}

bool SkiInputParseBindingName(const char *token, SkiInputBinding *out) {
    if (!token || !out) return false;
    memset(out, 0, sizeof(*out));

    // Gamepad buttons & triggers
    if (StrEqIgnoreCase(token, "pad_a") || StrEqIgnoreCase(token, "pad_cross")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_RIGHT_FACE_DOWN }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_b") || StrEqIgnoreCase(token, "pad_circle")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_RIGHT_FACE_RIGHT }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_x") || StrEqIgnoreCase(token, "pad_square")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_RIGHT_FACE_LEFT }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_y") || StrEqIgnoreCase(token, "pad_triangle")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_RIGHT_FACE_UP }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_lb") || StrEqIgnoreCase(token, "pad_l1")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_LEFT_TRIGGER_1 }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_rb") || StrEqIgnoreCase(token, "pad_r1")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_RIGHT_TRIGGER_1 }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_lt") || StrEqIgnoreCase(token, "pad_l2")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_LT, 0 }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_rt") || StrEqIgnoreCase(token, "pad_r2")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_RT, 0 }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_start") || StrEqIgnoreCase(token, "pad_menu")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_MIDDLE_RIGHT }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_select") || StrEqIgnoreCase(token, "pad_back")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_MIDDLE_LEFT }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_l3")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_LEFT_THUMB }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_r3")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_RIGHT_THUMB }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_dpad_up")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_LEFT_FACE_UP }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_dpad_down")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_LEFT_FACE_DOWN }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_dpad_left")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_LEFT_FACE_LEFT }; return true;
    }
    if (StrEqIgnoreCase(token, "pad_dpad_right")) {
        *out = (SkiInputBinding){ SKI_BIND_GAMEPAD_BUTTON, GAMEPAD_BUTTON_LEFT_FACE_RIGHT }; return true;
    }

    // Mouse buttons
    if (StrEqIgnoreCase(token, "mouse_left"))   { *out = (SkiInputBinding){ SKI_BIND_MOUSE_BUTTON, MOUSE_BUTTON_LEFT };   return true; }
    if (StrEqIgnoreCase(token, "mouse_right"))  { *out = (SkiInputBinding){ SKI_BIND_MOUSE_BUTTON, MOUSE_BUTTON_RIGHT };  return true; }
    if (StrEqIgnoreCase(token, "mouse_middle")) { *out = (SkiInputBinding){ SKI_BIND_MOUSE_BUTTON, MOUSE_BUTTON_MIDDLE }; return true; }

    // Keyboard keys: "key_<name>"
    if (strncmp(token, "key_", 4) == 0 || strncmp(token, "KEY_", 4) == 0) {
        const char *k = token + 4;
        if (strlen(k) == 1) {
            int ch = toupper((unsigned char)k[0]);
            if (ch >= 'A' && ch <= 'Z') { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_A + (ch - 'A') }; return true; }
            if (ch >= '0' && ch <= '9') { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_ZERO + (ch - '0') }; return true; }
        }
        if (StrEqIgnoreCase(k, "space"))       { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_SPACE };       return true; }
        if (StrEqIgnoreCase(k, "enter"))       { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_ENTER };       return true; }
        if (StrEqIgnoreCase(k, "escape"))      { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_ESCAPE };      return true; }
        if (StrEqIgnoreCase(k, "tab"))         { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_TAB };         return true; }
        if (StrEqIgnoreCase(k, "backspace"))   { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_BACKSPACE };   return true; }
        if (StrEqIgnoreCase(k, "left_shift"))  { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_LEFT_SHIFT };  return true; }
        if (StrEqIgnoreCase(k, "right_shift")) { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_RIGHT_SHIFT }; return true; }
        if (StrEqIgnoreCase(k, "left_ctrl"))   { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_LEFT_CONTROL };return true; }
        if (StrEqIgnoreCase(k, "up"))          { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_UP };          return true; }
        if (StrEqIgnoreCase(k, "down"))        { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_DOWN };        return true; }
        if (StrEqIgnoreCase(k, "left"))        { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_LEFT };        return true; }
        if (StrEqIgnoreCase(k, "right"))       { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_RIGHT };       return true; }
        if (StrEqIgnoreCase(k, "f1"))          { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_F1 };          return true; }
        if (StrEqIgnoreCase(k, "f2"))          { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_F2 };          return true; }
        if (StrEqIgnoreCase(k, "f3"))          { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_F3 };          return true; }
        if (StrEqIgnoreCase(k, "f4"))          { *out = (SkiInputBinding){ SKI_BIND_KEY, KEY_F4 };          return true; }
    }

    return false;
}

bool SkiInputBind(SkiInput *in, const char *action_name, SkiInputBinding binding) {
    if (!in || !action_name || binding.source == SKI_BIND_NONE) return false;
    SkiInputAction *act = FindOrCreateAction(in, action_name);
    if (!act) return false;

    // Avoid duplicate bindings on the same action
    for (int i = 0; i < act->binding_count; i++) {
        if (act->bindings[i].source == binding.source && act->bindings[i].code == binding.code) {
            return true;
        }
    }

    if (act->binding_count >= SKI_MAX_BINDINGS_PER_ACT) {
        TraceLog(LOG_WARNING, "SKI INPUT: Action '%s' already has %d bindings",
                 action_name, SKI_MAX_BINDINGS_PER_ACT);
        return false;
    }

    act->bindings[act->binding_count++] = binding;
    return true;
}

bool SkiInputBindByName(SkiInput *in, const char *action_name, const char *binding_token) {
    SkiInputBinding binding;
    if (!SkiInputParseBindingName(binding_token, &binding)) {
        TraceLog(LOG_WARNING, "SKI INPUT: Unknown binding token '%s'", binding_token ? binding_token : "<null>");
        return false;
    }
    return SkiInputBind(in, action_name, binding);
}

void SkiInputClearAction(SkiInput *in, const char *action_name) {
    SkiInputAction *act = FindAction(in, action_name);
    if (!act) return;
    act->binding_count = 0;
    act->down = act->prev_down = act->pressed = act->released = false;
}

bool SkiInputIsActionDown(const SkiInput *in, const char *action_name) {
    const SkiInputAction *act = FindActionConst(in, action_name);
    return act ? act->down : false;
}

bool SkiInputIsActionPressed(const SkiInput *in, const char *action_name) {
    const SkiInputAction *act = FindActionConst(in, action_name);
    return act ? act->pressed : false;
}

bool SkiInputIsActionReleased(const SkiInput *in, const char *action_name) {
    const SkiInputAction *act = FindActionConst(in, action_name);
    return act ? act->released : false;
}

Vector2 SkiInputGetMoveStick(const SkiInput *in) {
    return in ? in->move_stick : (Vector2){ 0.0f, 0.0f };
}

Vector2 SkiInputGetAimStick(const SkiInput *in) {
    return in ? in->aim_stick : (Vector2){ 0.0f, 0.0f };
}

float SkiInputGetLeftTrigger(const SkiInput *in) {
    return in ? in->left_trigger : 0.0f;
}

float SkiInputGetRightTrigger(const SkiInput *in) {
    return in ? in->right_trigger : 0.0f;
}

SkiInputDevice SkiInputGetActiveDevice(const SkiInput *in) {
    return in ? in->active_device : SKI_INPUT_DEVICE_KEYBOARD_MOUSE;
}

const char *SkiInputGetActiveDeviceName(const SkiInput *in) {
    if (!in) return "keyboard_mouse";
    return (in->active_device == SKI_INPUT_DEVICE_GAMEPAD) ? "gamepad" : "keyboard_mouse";
}

bool SkiInputIsGamepadConnected(const SkiInput *in) {
    return in ? in->gamepad_connected : false;
}

void SkiInputSetCursorLocked(SkiInput *in, bool locked) {
    if (!in || in->headless) return;
    in->cursor_locked = locked;
    if (locked) DisableCursor();
    else        EnableCursor();
}

void SkiInputSetDeadzone(SkiInput *in, float deadzone) {
    if (!in) return;
    in->stick_deadzone = Clamp(deadzone, 0.02f, 0.85f);
}

bool SkiInputNavUp(const SkiInput *in)    { return in ? in->nav_up_triggered    : false; }
bool SkiInputNavDown(const SkiInput *in)  { return in ? in->nav_down_triggered  : false; }
bool SkiInputNavLeft(const SkiInput *in)  { return in ? in->nav_left_triggered  : false; }
bool SkiInputNavRight(const SkiInput *in) { return in ? in->nav_right_triggered : false; }