#ifndef SKI_UI_H
#define SKI_UI_H

#include "raylib.h"
#include "core/handles.h"
#include "core/input.h"
#include "render/assets.h"
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum SkiUIAnchor {
    SKI_ANCHOR_TOP_LEFT = 0,
    SKI_ANCHOR_TOP_CENTER,
    SKI_ANCHOR_TOP_RIGHT,
    SKI_ANCHOR_CENTER_LEFT,
    SKI_ANCHOR_CENTER,
    SKI_ANCHOR_CENTER_RIGHT,
    SKI_ANCHOR_BOTTOM_LEFT,
    SKI_ANCHOR_BOTTOM_CENTER,
    SKI_ANCHOR_BOTTOM_RIGHT
} SkiUIAnchor;

typedef enum SkiUITextAlign {
    SKI_TEXT_ALIGN_LEFT = 0,
    SKI_TEXT_ALIGN_CENTER,
    SKI_TEXT_ALIGN_RIGHT
} SkiUITextAlign;

typedef struct SkiUITheme {
    SkiAssetId default_font;     // SKI_INVALID_ASSET falls back to raylib's built-in font
    Color panel_bg;
    Color panel_border;
    Color button_bg;
    Color button_hover_bg;
    Color button_disabled_bg;
    Color focus_border;
    Color text_primary;
    Color text_muted;
    Color text_shadow;
    Color bar_bg;
    float corner_roundness;      // 0.0 - 0.5
    float border_thickness;      // Virtual pixels
    bool text_drop_shadow;
} SkiUITheme;

typedef struct SkiUI {
    bool headless;
    float ref_height;            // Reference virtual height (default 720.0)
    float scale;                 // screen_h / ref_height
    float virtual_w;             // Dynamic virtual width (expands cleanly on ultrawide)
    float virtual_h;             // Always equals ref_height
    int screen_w;
    int screen_h;

    // Input & controller/mouse focus state
    const SkiInput *input;
    Vector2 mouse_vpos;          // Mouse position in virtual UI coordinates
    bool mouse_moved_this_frame;
    bool confirm_pressed;
    bool click_pressed;

    int focused_index;           // Active focus slot (-1 if none)
    int focusable_count;         // Count accumulated during current frame
    int prev_focusable_count;    // Count from previous frame for wrap-around navigation
    float focus_pulse_time;      // Drives subtle focus border pulse

    SkiUITheme theme;
} SkiUI;

// Lifecycle & theme
SkiUITheme SkiUIDefaultTheme(void);
SkiUI SkiUIInit(float ref_height, bool headless);
void SkiUISetTheme(SkiUI *ui, SkiUITheme theme);
void SkiUISetDefaultFont(SkiUI *ui, SkiAssetId font_id);

// Frame boundaries (call inside 2D draw phase around UI rendering)
void SkiUIBeginFrame(SkiUI *ui, const SkiInput *input, float dt);
void SkiUIEndFrame(SkiUI *ui);

// Focus helpers (call ResetFocus when opening a Pause or Level-Up overlay)
void SkiUISetFocus(SkiUI *ui, int index);
void SkiUIResetFocus(SkiUI *ui);
int SkiUIGetFocus(const SkiUI *ui);

// Virtual coordinate & layout helpers
float SkiUIGetVirtualWidth(const SkiUI *ui);
float SkiUIGetVirtualHeight(const SkiUI *ui);
float SkiUIGetScale(const SkiUI *ui);
Rectangle SkiUIAnchorRect(const SkiUI *ui, SkiUIAnchor anchor,
                          float offset_x, float offset_y,
                          float width, float height);
Vector2 SkiUIMeasureText(const SkiUI *ui, SkiAssetCache *assets,
                         SkiAssetId font_id, const char *text, float font_size);

// Backdrop & primitive drawing (all coordinates in virtual pixels)
void SkiUIDrawDimBackdrop(const SkiUI *ui, float alpha);
void SkiUIPanel(const SkiUI *ui, Rectangle rect, Color bg, Color border,
                float border_thick, float roundness);
void SkiUINineSlice(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId tex_id,
                    Rectangle rect, int border_left, int border_top,
                    int border_right, int border_bottom, Color tint);
void SkiUIImage(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId tex_id,
                Rectangle rect, Color tint);
void SkiUILabel(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                const char *text, float x, float y, float font_size,
                Color color, SkiUITextAlign align);
void SkiUIProgressBar(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                      Rectangle rect, float value_01, Color fill_color,
                      Color bg_color, const char *overlay_text);

// Interactive controller + mouse widgets (return true when clicked or confirmed)
bool SkiUIButton(SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                 Rectangle rect, const char *label, bool enabled);
bool SkiUICard(SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
               Rectangle rect, const char *title, const char *subtitle,
               const char *body, Color accent, SkiAssetId icon_id);

#ifdef __cplusplus
}
#endif

#endif