#ifndef SKI_INPUT_H
#define SKI_INPUT_H

#include "raylib.h"
#include "render/terrain.h"
#include <stdbool.h>
#include <stdint.h>

#define SKI_MAX_ACTIONS          48
#define SKI_MAX_BINDINGS_PER_ACT 6
#define SKI_ACTION_NAME_MAX      32

typedef enum SkiInputDevice {
    SKI_INPUT_DEVICE_KEYBOARD_MOUSE = 0,
    SKI_INPUT_DEVICE_GAMEPAD
} SkiInputDevice;

typedef enum SkiBindingSource {
    SKI_BIND_NONE = 0,
    SKI_BIND_KEY,
    SKI_BIND_MOUSE_BUTTON,
    SKI_BIND_GAMEPAD_BUTTON,
    SKI_BIND_GAMEPAD_LT, // Analog/digital Left Trigger
    SKI_BIND_GAMEPAD_RT  // Analog/digital Right Trigger
} SkiBindingSource;

typedef struct SkiInputBinding {
    SkiBindingSource source;
    int code; // KeyboardKey, MouseButton, or GamepadButton
} SkiInputBinding;

typedef struct SkiInputAction {
    bool used;
    char name[SKI_ACTION_NAME_MAX];
    SkiInputBinding bindings[SKI_MAX_BINDINGS_PER_ACT];
    int binding_count;

    bool down;
    bool prev_down;
    bool pressed;
    bool released;
} SkiInputAction;

typedef struct SkiInput {
    bool headless;
    int gamepad_index;
    bool gamepad_connected;
    char gamepad_name[128];

    SkiInputDevice active_device;
    float stick_deadzone;
    float trigger_threshold;

    // Trigger calibration guard (prevents GLFW's untouched 0.0 axis from reading half-pressed)
    bool lt_calibrated;
    bool rt_calibrated;
    float left_trigger;
    float right_trigger;

    // Normalized [-1..1] sticks (move includes WASD/Arrows fallback; aim uses right stick)
    Vector2 move_stick;
    Vector2 aim_stick;
    Vector2 raw_left_stick;
    Vector2 raw_right_stick;

    // Mouse & picking ray state
    Vector2 mouse_pos;
    Vector2 mouse_delta;
    float mouse_wheel;
    bool cursor_locked;
    Ray mouse_ray;
    bool has_world_hit;
    Vector3 mouse_world_pos;

    // Auto-repeating directional navigation state (for controller menus & level-up cards)
    int nav_dir_x;
    int nav_dir_y;
    int nav_prev_x;
    int nav_prev_y;
    float nav_repeat_timer;
    bool nav_up_triggered;
    bool nav_down_triggered;
    bool nav_left_triggered;
    bool nav_right_triggered;

    SkiInputAction actions[SKI_MAX_ACTIONS];
    int action_count;
} SkiInput;

// Initialization & per-frame updates
SkiInput SkiInputInit(bool headless);
void SkiInputRegisterDefaultActions(SkiInput *in);
void SkiInputUpdate(SkiInput *in, float dt);
void SkiInputUpdateWorldRay(SkiInput *in, Camera3D camera, const SkiTerrain *terrain, float fallbackPlaneY);

// Action binding (code-based and Lua-friendly string-based, e.g. "pad_a", "pad_rt", "key_space", "mouse_left")
bool SkiInputParseBindingName(const char *token, SkiInputBinding *out_binding);
bool SkiInputBind(SkiInput *in, const char *action_name, SkiInputBinding binding);
bool SkiInputBindByName(SkiInput *in, const char *action_name, const char *binding_token);
void SkiInputClearAction(SkiInput *in, const char *action_name);

// Action queries
bool SkiInputIsActionDown(const SkiInput *in, const char *action_name);
bool SkiInputIsActionPressed(const SkiInput *in, const char *action_name);
bool SkiInputIsActionReleased(const SkiInput *in, const char *action_name);

// Analog & device queries
Vector2 SkiInputGetMoveStick(const SkiInput *in);
Vector2 SkiInputGetAimStick(const SkiInput *in);
float SkiInputGetLeftTrigger(const SkiInput *in);
float SkiInputGetRightTrigger(const SkiInput *in);
SkiInputDevice SkiInputGetActiveDevice(const SkiInput *in);
const char *SkiInputGetActiveDeviceName(const SkiInput *in);
bool SkiInputIsGamepadConnected(const SkiInput *in);
void SkiInputSetCursorLocked(SkiInput *in, bool locked);
void SkiInputSetDeadzone(SkiInput *in, float deadzone);

// Repeating UI navigation pulses (D-pad + Left Stick + Arrow/WASD keys)
bool SkiInputNavUp(const SkiInput *in);
bool SkiInputNavDown(const SkiInput *in);
bool SkiInputNavLeft(const SkiInput *in);
bool SkiInputNavRight(const SkiInput *in);

#endif