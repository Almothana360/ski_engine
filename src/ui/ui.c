#include "ui/ui.h"
#include "raymath.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

static inline Rectangle ToScreenRect(const SkiUI *ui, Rectangle r) {
    return (Rectangle){
        r.x * ui->scale,
        r.y * ui->scale,
        r.width * ui->scale,
        r.height * ui->scale
    };
}

static Font ResolveFont(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id, bool *out_custom) {
    if (out_custom) *out_custom = false;
    if (assets) {
        SkiAssetId pick = SKI_HANDLE_VALID(font_id) ? font_id : ui->theme.default_font;
        if (SKI_HANDLE_VALID(pick)) {
            Font *f = SkiAssetsGetFont(assets, pick);
            if (f && f->texture.id != 0) {
                if (out_custom) *out_custom = true;
                return *f;
            }
        }
    }
    return GetFontDefault();
}

static float ComputeFontSpacing(float scaled_size, bool custom_font) {
    return custom_font ? 1.0f : fmaxf(1.0f, scaled_size * 0.10f);
}

static void DrawTextInternal(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                             const char *text, float vx, float vy, float vfont_size,
                             Color color, SkiUITextAlign align) {
    if (!ui || ui->headless || !text || text[0] == '\0') return;

    bool custom_font = false;
    Font font = ResolveFont(ui, assets, font_id, &custom_font);
    float scaled_size = fmaxf(8.0f, vfont_size * ui->scale);
    float spacing = ComputeFontSpacing(scaled_size, custom_font);

    Vector2 sz = MeasureTextEx(font, text, scaled_size, spacing);
    float sx = vx * ui->scale;
    float sy = vy * ui->scale;

    if (align == SKI_TEXT_ALIGN_CENTER) {
        sx -= sz.x * 0.5f;
    } else if (align == SKI_TEXT_ALIGN_RIGHT) {
        sx -= sz.x;
    }

    if (ui->theme.text_drop_shadow && ui->theme.text_shadow.a > 0) {
        float off = fmaxf(1.0f, 1.5f * ui->scale);
        DrawTextEx(font, text, (Vector2){ floorf(sx + off), floorf(sy + off) },
                   scaled_size, spacing, ui->theme.text_shadow);
    }

    DrawTextEx(font, text, (Vector2){ floorf(sx), floorf(sy) }, scaled_size, spacing, color);
}

// Lightweight word-wrapper for card descriptions (respects explicit '\n')
static void DrawWrappedText(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                            const char *text, Rectangle vbounds, float vfont_size, Color color) {
    if (!ui || ui->headless || !text || text[0] == '\0') return;
    if (vbounds.width <= 8.0f || vbounds.height <= 8.0f) return;

    bool custom_font = false;
    Font font = ResolveFont(ui, assets, font_id, &custom_font);
    float scaled_size = fmaxf(8.0f, vfont_size * ui->scale);
    float spacing = ComputeFontSpacing(scaled_size, custom_font);
    float max_px = vbounds.width * ui->scale;
    float line_h_v = vfont_size * 1.28f;

    char line[256] = { 0 };
    char word[128] = { 0 };
    float cur_y = vbounds.y;
    const char *p = text;

    while (*p != '\0' && (cur_y + vfont_size) <= (vbounds.y + vbounds.height)) {
        if (*p == '\n') {
            if (line[0] != '\0') {
                DrawTextInternal(ui, assets, font_id, line, vbounds.x, cur_y, vfont_size, color, SKI_TEXT_ALIGN_LEFT);
                line[0] = '\0';
            }
            cur_y += line_h_v;
            p++;
            continue;
        }

        while (*p == ' ' || *p == '\t') p++;
        if (*p == '\0') break;
        if (*p == '\n') continue;

        int wlen = 0;
        while (*p != '\0' && *p != ' ' && *p != '\t' && *p != '\n' && wlen < (int)sizeof(word) - 1) {
            word[wlen++] = *p++;
        }
        word[wlen] = '\0';

        char candidate[256];
        if (line[0] == '\0') {
            snprintf(candidate, sizeof(candidate), "%s", word);
        } else {
            snprintf(candidate, sizeof(candidate), "%s %s", line, word);
        }

        Vector2 measured = MeasureTextEx(font, candidate, scaled_size, spacing);
        if (measured.x > max_px && line[0] != '\0') {
            DrawTextInternal(ui, assets, font_id, line, vbounds.x, cur_y, vfont_size, color, SKI_TEXT_ALIGN_LEFT);
            cur_y += line_h_v;
            snprintf(line, sizeof(line), "%s", word);
        } else {
            snprintf(line, sizeof(line), "%s", candidate);
        }
    }

    if (line[0] != '\0' && (cur_y + vfont_size) <= (vbounds.y + vbounds.height + 2.0f)) {
        DrawTextInternal(ui, assets, font_id, line, vbounds.x, cur_y, vfont_size, color, SKI_TEXT_ALIGN_LEFT);
    }
}

static bool RegisterFocusable(SkiUI *ui, Rectangle vrect, bool enabled,
                              bool *out_hovered, bool *out_focused) {
    *out_hovered = false;
    *out_focused = false;
    if (!ui || !enabled) return false;

    int slot = ui->focusable_count++;
    bool hovered = !ui->headless && CheckCollisionPointRec(ui->mouse_vpos, vrect);
    *out_hovered = hovered;

    // Moving the mouse over a widget smoothly transfers focus to it
    if (hovered && ui->mouse_moved_this_frame) {
        ui->focused_index = slot;
    }

    // Ensure at least slot 0 is focused when controller is active
    if (ui->focused_index < 0 && ui->input &&
        SkiInputGetActiveDevice(ui->input) == SKI_INPUT_DEVICE_GAMEPAD) {
        ui->focused_index = 0;
    }

    bool focused = (ui->focused_index == slot);
    *out_focused = focused;

    bool clicked_mouse = hovered && ui->click_pressed;
    bool confirmed_pad = focused && ui->confirm_pressed;
    if (clicked_mouse) {
        ui->focused_index = slot;
    }
    return clicked_mouse || confirmed_pad;
}

SkiUITheme SkiUIDefaultTheme(void) {
    return (SkiUITheme){
        .default_font       = SKI_INVALID_ASSET,
        .panel_bg           = (Color){ 20, 26, 42, 232 },
        .panel_border       = (Color){ 96, 152, 214, 210 },
        .button_bg          = (Color){ 34, 44, 68, 238 },
        .button_hover_bg    = (Color){ 52, 74, 114, 248 },
        .button_disabled_bg = (Color){ 32, 36, 46, 165 },
        .focus_border       = (Color){ 255, 214, 72, 255 },
        .text_primary       = (Color){ 242, 246, 252, 255 },
        .text_muted         = (Color){ 168, 182, 204, 255 },
        .text_shadow        = (Color){ 8, 10, 18, 190 },
        .bar_bg             = (Color){ 14, 18, 28, 220 },
        .corner_roundness   = 0.16f,
        .border_thickness   = 2.0f,
        .text_drop_shadow   = true
    };
}

static inline bool IsZeroColor(Color c) {
    return (c.r == 0 && c.g == 0 && c.b == 0 && c.a == 0);
}

static inline bool HasValidTexture(SkiAssetCache *assets, SkiAssetId tex_id) {
    if (!assets || !SKI_HANDLE_VALID(tex_id)) return false;
    Texture2D *t = SkiAssetsGetTexture(assets, tex_id);
    return (t != NULL && t->id != 0);
}

SkiUISkin SkiUIDefaultSkin(void) {
    return (SkiUISkin){
        .enabled          = false,
        .panel_tex        = SKI_INVALID_ASSET,
        .panel_slice      = { 12, 12, 12, 12 },
        .panel_tint       = WHITE,
        .btn_normal_tex   = SKI_INVALID_ASSET,
        .btn_hover_tex    = SKI_INVALID_ASSET,
        .btn_pressed_tex  = SKI_INVALID_ASSET,
        .btn_disabled_tex = SKI_INVALID_ASSET,
        .btn_slice        = { 10, 10, 10, 10 },
        .bar_bg_tex       = SKI_INVALID_ASSET,
        .bar_fill_tex     = SKI_INVALID_ASSET,
        .bar_slice        = { 6, 6, 6, 6 },
        .bar_pad_x        = 3.0f,
        .bar_pad_y        = 3.0f,
        .card_tex         = SKI_INVALID_ASSET,
        .card_hover_tex   = SKI_INVALID_ASSET,
        .card_selected_tex = SKI_INVALID_ASSET,
        .card_slice       = { 12, 12, 12, 12 },
        .marquee_tex      = SKI_INVALID_ASSET,
        .marquee_slice    = { 6, 6, 6, 6 },
        .marquee_tint     = WHITE,
        .marquee_fill     = (Color){ 88, 224, 134, 42 },
        .marquee_border   = (Color){ 126, 248, 162, 224 }
    };
}

SkiUIUnitCardDesc SkiUIDefaultUnitCardDesc(void) {
    return (SkiUIUnitCardDesc){
        .portrait_id  = SKI_INVALID_ASSET,
        .banner_id    = SKI_INVALID_ASSET,
        .label        = NULL,
        .count_text   = NULL,
        .hp_01        = 1.0f,
        .morale_01    = 1.0f,
        .hp_color     = (Color){ 82, 212, 104, 255 },
        .morale_color = (Color){ 242, 206, 76, 255 },
        .accent_color = (Color){ 78, 152, 232, 255 },
        .selected     = false,
        .routing      = false,
        .enabled      = true
    };
}

SkiUI SkiUIInit(float ref_height, bool headless) {
    SkiUI ui = { 0 };
    ui.headless      = headless;
    ui.ref_height    = (ref_height >= 240.0f) ? ref_height : 720.0f;
    ui.screen_w      = 1280;
    ui.screen_h      = (int)ui.ref_height;
    ui.scale         = 1.0f;
    ui.virtual_w     = 1280.0f;
    ui.virtual_h     = ui.ref_height;
    ui.focused_index = 0;
    ui.theme         = SkiUIDefaultTheme();
    ui.skin          = SkiUIDefaultSkin();
    return ui;
}

void SkiUISetTheme(SkiUI *ui, SkiUITheme theme) {
    if (!ui) return;
    ui->theme = theme;
}

void SkiUISetDefaultFont(SkiUI *ui, SkiAssetId font_id) {
    if (!ui) return;
    ui->theme.default_font = font_id;
}

void SkiUISetSkin(SkiUI *ui, SkiUISkin skin) {
    if (!ui) return;
    if (IsZeroColor(skin.panel_tint))     skin.panel_tint     = WHITE;
    if (IsZeroColor(skin.marquee_tint))   skin.marquee_tint   = WHITE;
    if (IsZeroColor(skin.marquee_fill))   skin.marquee_fill   = (Color){ 88, 224, 134, 42 };
    if (IsZeroColor(skin.marquee_border)) skin.marquee_border = (Color){ 126, 248, 162, 224 };
    skin.bar_pad_x = fmaxf(0.0f, skin.bar_pad_x);
    skin.bar_pad_y = fmaxf(0.0f, skin.bar_pad_y);
    ui->skin = skin;
}

void SkiUIClearSkin(SkiUI *ui) {
    if (!ui) return;
    ui->skin = SkiUIDefaultSkin();
}

bool SkiUIHasSkin(const SkiUI *ui) {
    return (ui != NULL && ui->skin.enabled);
}

void SkiUISetCursor(SkiUI *ui, SkiAssetId tex_id,
                    float hotspot_x, float hotspot_y,
                    float width, float height, Color tint) {
    if (!ui) return;
    if (!SKI_HANDLE_VALID(tex_id)) {
        SkiUIClearCursor(ui);
        return;
    }

    ui->cursor.tex_id    = tex_id;
    ui->cursor.hotspot_x = hotspot_x;
    ui->cursor.hotspot_y = hotspot_y;
    ui->cursor.width     = width;
    ui->cursor.height    = height;
    ui->cursor.tint      = IsZeroColor(tint) ? WHITE : tint;
    ui->cursor.active    = true;

    if (!ui->headless && !ui->os_cursor_hidden) {
        HideCursor();
        ui->os_cursor_hidden = true;
    }
}

void SkiUIClearCursor(SkiUI *ui) {
    if (!ui) return;
    ui->cursor = (SkiUICursor){ 0 };
    if (!ui->headless && ui->os_cursor_hidden) {
        ShowCursor();
        ui->os_cursor_hidden = false;
    }
}

void SkiUIDrawCursor(SkiUI *ui, SkiAssetCache *assets) {
    if (!ui || ui->headless || !ui->cursor.active) return;

    Texture2D *tex = (assets && SKI_HANDLE_VALID(ui->cursor.tex_id))
        ? SkiAssetsGetTexture(assets, ui->cursor.tex_id)
        : NULL;
    if (!tex || tex->id == 0) {
        // Never trap the user without a visible cursor if texture was unloaded
        if (ui->os_cursor_hidden) {
            ShowCursor();
            ui->os_cursor_hidden = false;
        }
        return;
    }

    if (!ui->os_cursor_hidden) {
        HideCursor();
        ui->os_cursor_hidden = true;
    }

    if (!IsCursorOnScreen()) return;

    float vw = (ui->cursor.width  > 0.5f) ? ui->cursor.width  : (float)tex->width;
    float vh = (ui->cursor.height > 0.5f) ? ui->cursor.height : (float)tex->height;
    Rectangle vrect = {
        ui->mouse_vpos.x - ui->cursor.hotspot_x,
        ui->mouse_vpos.y - ui->cursor.hotspot_y,
        vw,
        vh
    };
    Rectangle src = { 0.0f, 0.0f, (float)tex->width, (float)tex->height };
    Rectangle dst = ToScreenRect(ui, vrect);
    DrawTexturePro(*tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, ui->cursor.tint);
}

void SkiUIBeginFrame(SkiUI *ui, const SkiInput *input, float dt) {
    if (!ui) return;

    if (ui->headless) {
        ui->screen_w = 1280;
        ui->screen_h = (int)ui->ref_height;
    } else {
        ui->screen_w = GetScreenWidth();
        ui->screen_h = GetScreenHeight();
        if (ui->screen_w < 1) ui->screen_w = 1;
        if (ui->screen_h < 1) ui->screen_h = 1;
    }

    ui->scale     = (float)ui->screen_h / ui->ref_height;
    ui->virtual_h = ui->ref_height;
    ui->virtual_w = (float)ui->screen_w / ui->scale;
    ui->input     = input;
    ui->focus_pulse_time += (dt > 0.0f) ? dt : 0.0f;

    ui->focusable_count        = 0;
    ui->mouse_moved_this_frame = false;
    ui->confirm_pressed        = false;
    ui->click_pressed          = false;
    ui->mouse_left_down        = false;

    if (input) {
        ui->mouse_vpos = (Vector2){
            input->mouse_pos.x / ui->scale,
            input->mouse_pos.y / ui->scale
        };
        ui->mouse_moved_this_frame = (Vector2LengthSqr(input->mouse_delta) > 1.0f);
        ui->confirm_pressed        = SkiInputIsActionPressed(input, "confirm");

        // Handle wrap-around D-pad / Left-stick / Arrow navigation across last frame's focusable items
        if (ui->prev_focusable_count > 0) {
            int delta = 0;
            if (SkiInputNavDown(input) || SkiInputNavRight(input)) delta += 1;
            if (SkiInputNavUp(input)   || SkiInputNavLeft(input))  delta -= 1;

            if (delta != 0) {
                if (ui->focused_index < 0) {
                    ui->focused_index = 0;
                } else {
                    ui->focused_index = (ui->focused_index + delta + ui->prev_focusable_count)
                                      % ui->prev_focusable_count;
                }
            }
        }
    } else {
        ui->mouse_vpos = (Vector2){ -1000.0f, -1000.0f };
    }

    if (!ui->headless) {
        ui->click_pressed   = IsMouseButtonPressed(MOUSE_BUTTON_LEFT);
        ui->mouse_left_down = IsMouseButtonDown(MOUSE_BUTTON_LEFT);
    }
}

void SkiUIEndFrame(SkiUI *ui) {
    if (!ui) return;
    ui->prev_focusable_count = ui->focusable_count;
    if (ui->prev_focusable_count <= 0) {
        ui->focused_index = -1;
    } else if (ui->focused_index >= ui->prev_focusable_count) {
        ui->focused_index = ui->prev_focusable_count - 1;
    }
}

void SkiUISetFocus(SkiUI *ui, int index) {
    if (!ui) return;
    ui->focused_index = index;
}

void SkiUIResetFocus(SkiUI *ui) {
    if (!ui) return;
    ui->focused_index = 0;
}

int SkiUIGetFocus(const SkiUI *ui) {
    return ui ? ui->focused_index : -1;
}

float SkiUIGetVirtualWidth(const SkiUI *ui) {
    return ui ? ui->virtual_w : 1280.0f;
}

float SkiUIGetVirtualHeight(const SkiUI *ui) {
    return ui ? ui->virtual_h : 720.0f;
}

float SkiUIGetScale(const SkiUI *ui) {
    return ui ? ui->scale : 1.0f;
}

Rectangle SkiUIAnchorRect(const SkiUI *ui, SkiUIAnchor anchor,
                          float offset_x, float offset_y,
                          float width, float height) {
    float vw = ui ? ui->virtual_w : 1280.0f;
    float vh = ui ? ui->virtual_h : 720.0f;

    float x = 0.0f;
    float y = 0.0f;

    switch (anchor) {
        case SKI_ANCHOR_TOP_LEFT:
            x = offset_x;
            y = offset_y;
            break;
        case SKI_ANCHOR_TOP_CENTER:
            x = (vw - width) * 0.5f + offset_x;
            y = offset_y;
            break;
        case SKI_ANCHOR_TOP_RIGHT:
            x = vw - width - offset_x;
            y = offset_y;
            break;
        case SKI_ANCHOR_CENTER_LEFT:
            x = offset_x;
            y = (vh - height) * 0.5f + offset_y;
            break;
        case SKI_ANCHOR_CENTER:
            x = (vw - width) * 0.5f + offset_x;
            y = (vh - height) * 0.5f + offset_y;
            break;
        case SKI_ANCHOR_CENTER_RIGHT:
            x = vw - width - offset_x;
            y = (vh - height) * 0.5f + offset_y;
            break;
        case SKI_ANCHOR_BOTTOM_LEFT:
            x = offset_x;
            y = vh - height - offset_y;
            break;
        case SKI_ANCHOR_BOTTOM_CENTER:
            x = (vw - width) * 0.5f + offset_x;
            y = vh - height - offset_y;
            break;
        case SKI_ANCHOR_BOTTOM_RIGHT:
            x = vw - width - offset_x;
            y = vh - height - offset_y;
            break;
        default:
            break;
    }

    return (Rectangle){ x, y, width, height };
}

Vector2 SkiUIMeasureText(const SkiUI *ui, SkiAssetCache *assets,
                         SkiAssetId font_id, const char *text, float font_size) {
    if (!ui || !text || text[0] == '\0') return (Vector2){ 0.0f, 0.0f };
    if (ui->headless) {
        return (Vector2){ (float)strlen(text) * font_size * 0.55f, font_size };
    }

    bool custom_font = false;
    Font font = ResolveFont(ui, assets, font_id, &custom_font);
    float scaled_size = fmaxf(8.0f, font_size * ui->scale);
    float spacing = ComputeFontSpacing(scaled_size, custom_font);
    Vector2 px = MeasureTextEx(font, text, scaled_size, spacing);
    return (Vector2){ px.x / ui->scale, px.y / ui->scale };
}

bool SkiUIIsRectHovered(const SkiUI *ui, Rectangle rect) {
    if (!ui || ui->headless) return false;
    if (rect.width < 0.0f)  { rect.x += rect.width;  rect.width  = -rect.width;  }
    if (rect.height < 0.0f) { rect.y += rect.height; rect.height = -rect.height; }
    return CheckCollisionPointRec(ui->mouse_vpos, rect);
}

void SkiUIDrawDimBackdrop(const SkiUI *ui, float alpha) {
    if (!ui || ui->headless) return;
    DrawRectangle(0, 0, ui->screen_w, ui->screen_h, Fade(BLACK, Clamp(alpha, 0.0f, 1.0f)));
}

void SkiUIPanel(const SkiUI *ui, Rectangle rect, Color bg, Color border,
                float border_thick, float roundness) {
    if (!ui || ui->headless) return;
    Rectangle sr = ToScreenRect(ui, rect);
    float r = Clamp(roundness, 0.0f, 0.5f);

    if (bg.a > 0) {
        DrawRectangleRounded(sr, r, 8, bg);
    }
    if (border.a > 0 && border_thick > 0.0f) {
        DrawRectangleRoundedLinesEx(sr, r, 8, fmaxf(1.0f, border_thick * ui->scale), border);
    }
}

void SkiUIPanelSkinned(const SkiUI *ui, SkiAssetCache *assets, Rectangle rect,
                       Color bg, Color border, float border_thick, float roundness,
                       Color sprite_tint) {
    if (!ui || ui->headless) return;
    if (ui->skin.enabled && HasValidTexture(assets, ui->skin.panel_tex)) {
        Color tint = IsZeroColor(sprite_tint) ? ui->skin.panel_tint : sprite_tint;
        SkiUINineSlice(ui, assets, ui->skin.panel_tex, rect,
                       ui->skin.panel_slice.left, ui->skin.panel_slice.top,
                       ui->skin.panel_slice.right, ui->skin.panel_slice.bottom,
                       tint);
        return;
    }
    SkiUIPanel(ui, rect, bg, border, border_thick, roundness);
}

void SkiUIMarquee(const SkiUI *ui, SkiAssetCache *assets, Rectangle rect,
                  SkiAssetId override_tex, Color tint, Color fill_color, Color border_color) {
    if (!ui || ui->headless) return;
    if (rect.width < 0.0f)  { rect.x += rect.width;  rect.width  = -rect.width;  }
    if (rect.height < 0.0f) { rect.y += rect.height; rect.height = -rect.height; }
    if (rect.width < 1.0f || rect.height < 1.0f) return;

    SkiAssetId tex_id = SKI_HANDLE_VALID(override_tex) ? override_tex : ui->skin.marquee_tex;
    if ((ui->skin.enabled || SKI_HANDLE_VALID(override_tex)) && HasValidTexture(assets, tex_id)) {
        Color t = IsZeroColor(tint) ? ui->skin.marquee_tint : tint;
        SkiUINineSlice(ui, assets, tex_id, rect,
                       ui->skin.marquee_slice.left, ui->skin.marquee_slice.top,
                       ui->skin.marquee_slice.right, ui->skin.marquee_slice.bottom,
                       t);
        return;
    }

    Color fill   = IsZeroColor(fill_color)   ? ui->skin.marquee_fill   : fill_color;
    Color border = IsZeroColor(border_color) ? ui->skin.marquee_border : border_color;
    Rectangle sr = ToScreenRect(ui, rect);
    if (fill.a > 0) DrawRectangleRec(sr, fill);
    if (border.a > 0) DrawRectangleLinesEx(sr, fmaxf(1.5f, 1.8f * ui->scale), border);
}

void SkiUINineSlice(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId tex_id,
                    Rectangle rect, int border_left, int border_top,
                    int border_right, int border_bottom, Color tint) {
    if (!ui || ui->headless) return;

    Texture2D *tex = (assets && SKI_HANDLE_VALID(tex_id)) ? SkiAssetsGetTexture(assets, tex_id) : NULL;
    if (!tex || tex->id == 0) {
        // Clean fallback to themed rounded panel if texture isn't loaded
        SkiUIPanel(ui, rect, ui->theme.panel_bg, ui->theme.panel_border,
                   ui->theme.border_thickness, ui->theme.corner_roundness);
        return;
    }

    NPatchInfo np = {
        .source = { 0.0f, 0.0f, (float)tex->width, (float)tex->height },
        .left   = border_left,
        .top    = border_top,
        .right  = border_right,
        .bottom = border_bottom,
        .layout = NPATCH_NINE_PATCH
    };

    Rectangle dst = ToScreenRect(ui, rect);
    Color c = (tint.a == 0 && tint.r == 0 && tint.g == 0 && tint.b == 0) ? WHITE : tint;
    DrawTextureNPatch(*tex, np, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, c);
}

void SkiUIImage(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId tex_id,
                Rectangle rect, Color tint) {
    if (!ui || ui->headless || !assets || !SKI_HANDLE_VALID(tex_id)) return;
    Texture2D *tex = SkiAssetsGetTexture(assets, tex_id);
    if (!tex || tex->id == 0) return;

    Rectangle src = { 0.0f, 0.0f, (float)tex->width, (float)tex->height };
    Rectangle dst = ToScreenRect(ui, rect);
    Color c = (tint.a == 0 && tint.r == 0 && tint.g == 0 && tint.b == 0) ? WHITE : tint;
    DrawTexturePro(*tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, c);
}

void SkiUILabel(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                const char *text, float x, float y, float font_size,
                Color color, SkiUITextAlign align) {
    DrawTextInternal(ui, assets, font_id, text, x, y, font_size, color, align);
}

void SkiUIProgressBar(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                      Rectangle rect, float value_01, Color fill_color,
                      Color bg_color, const char *overlay_text) {
    if (!ui || ui->headless) return;

    float v = Clamp(value_01, 0.0f, 1.0f);
    Rectangle sr = ToScreenRect(ui, rect);

    if (ui->skin.enabled && HasValidTexture(assets, ui->skin.bar_bg_tex)) {
        SkiUINineSlice(ui, assets, ui->skin.bar_bg_tex, rect,
                       ui->skin.bar_slice.left, ui->skin.bar_slice.top,
                       ui->skin.bar_slice.right, ui->skin.bar_slice.bottom,
                       WHITE);

        float pad_x = ui->skin.bar_pad_x * ui->scale;
        float pad_y = ui->skin.bar_pad_y * ui->scale;
        float inner_w = fmaxf(0.0f, (sr.width - pad_x * 2.0f) * v);
        float inner_h = fmaxf(1.0f, sr.height - pad_y * 2.0f);

        if (inner_w > 1.0f) {
            Rectangle fill_dst = { sr.x + pad_x, sr.y + pad_y, inner_w, inner_h };
            if (HasValidTexture(assets, ui->skin.bar_fill_tex)) {
                Texture2D *ftex = SkiAssetsGetTexture(assets, ui->skin.bar_fill_tex);
                Rectangle src = { 0.0f, 0.0f, (float)ftex->width * v, (float)ftex->height };
                DrawTexturePro(*ftex, src, fill_dst, (Vector2){ 0.0f, 0.0f }, 0.0f, fill_color);
            } else {
                DrawRectangleRounded(fill_dst, 0.22f, 6, fill_color);
            }
        }
    } else {
        Color bg = (bg_color.a == 0) ? ui->theme.bar_bg : bg_color;
        DrawRectangleRounded(sr, 0.25f, 6, bg);

        float pad = fmaxf(2.0f, 2.0f * ui->scale);
        float inner_w = (sr.width - pad * 2.0f) * v;
        if (inner_w > 1.0f) {
            Rectangle fill = { sr.x + pad, sr.y + pad, inner_w, fmaxf(1.0f, sr.height - pad * 2.0f) };
            DrawRectangleRounded(fill, 0.22f, 6, fill_color);
        }

        DrawRectangleRoundedLinesEx(sr, 0.25f, 6, fmaxf(1.0f, 1.8f * ui->scale), ui->theme.panel_border);
    }

    if (overlay_text && overlay_text[0] != '\0') {
        float text_sz = Clamp(rect.height * 0.62f, 12.0f, 24.0f);
        float text_y = rect.y + (rect.height - text_sz) * 0.5f;
        DrawTextInternal(ui, assets, font_id, overlay_text,
                         rect.x + rect.width * 0.5f, text_y, text_sz,
                         ui->theme.text_primary, SKI_TEXT_ALIGN_CENTER);
    }
}

bool SkiUIButton(SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                 Rectangle rect, const char *label, bool enabled) {
    if (!ui) return false;

    bool hovered = false;
    bool focused = false;
    bool triggered = RegisterFocusable(ui, rect, enabled, &hovered, &focused);

    if (ui->headless) return triggered;

    bool pressed = enabled && hovered && ui->mouse_left_down;
    Color text_col = enabled ? ui->theme.text_primary : ui->theme.text_muted;

    if (ui->skin.enabled && HasValidTexture(assets, ui->skin.btn_normal_tex)) {
        SkiAssetId tex_id = ui->skin.btn_normal_tex;
        Color tint = WHITE;

        if (!enabled) {
            if (HasValidTexture(assets, ui->skin.btn_disabled_tex)) {
                tex_id = ui->skin.btn_disabled_tex;
            } else {
                tint = (Color){ 150, 150, 160, 195 };
            }
        } else if (pressed) {
            if (HasValidTexture(assets, ui->skin.btn_pressed_tex)) {
                tex_id = ui->skin.btn_pressed_tex;
            } else if (HasValidTexture(assets, ui->skin.btn_hover_tex)) {
                tex_id = ui->skin.btn_hover_tex;
                tint = (Color){ 210, 210, 220, 255 };
            } else {
                tint = (Color){ 200, 200, 212, 255 };
            }
        } else if (hovered || focused) {
            if (HasValidTexture(assets, ui->skin.btn_hover_tex)) {
                tex_id = ui->skin.btn_hover_tex;
            } else {
                tint = (Color){ 255, 246, 216, 255 };
            }
        }

        SkiUINineSlice(ui, assets, tex_id, rect,
                       ui->skin.btn_slice.left, ui->skin.btn_slice.top,
                       ui->skin.btn_slice.right, ui->skin.btn_slice.bottom,
                       tint);
    } else {
        Color bg = ui->theme.button_bg;
        Color border = ui->theme.panel_border;
        float border_thick = ui->theme.border_thickness;

        if (!enabled) {
            bg = ui->theme.button_disabled_bg;
            border = Fade(ui->theme.panel_border, 0.4f);
        } else if (pressed) {
            bg = (Color){
                (unsigned char)(ui->theme.button_bg.r * 0.78f),
                (unsigned char)(ui->theme.button_bg.g * 0.78f),
                (unsigned char)(ui->theme.button_bg.b * 0.78f),
                ui->theme.button_bg.a
            };
            border = ui->theme.focus_border;
            border_thick = ui->theme.border_thickness * 1.4f;
        } else if (focused || hovered) {
            bg = ui->theme.button_hover_bg;
            if (focused) {
                float pulse = 0.78f + 0.22f * sinf(ui->focus_pulse_time * 7.5f);
                border = Fade(ui->theme.focus_border, pulse);
                border_thick = ui->theme.border_thickness * 1.65f;
            }
        }

        SkiUIPanel(ui, rect, bg, border, border_thick, ui->theme.corner_roundness);
    }

    if (label && label[0] != '\0') {
        float font_sz = Clamp(rect.height * 0.44f, 14.0f, 28.0f);
        float text_y = rect.y + (rect.height - font_sz) * 0.5f + (pressed ? 1.5f : 0.0f);
        DrawTextInternal(ui, assets, font_id, label,
                         rect.x + rect.width * 0.5f, text_y, font_sz,
                         text_col, SKI_TEXT_ALIGN_CENTER);
    }

    return triggered;
}

bool SkiUICard(SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
               Rectangle rect, const char *title, const char *subtitle,
               const char *body, Color accent, SkiAssetId icon_id) {
    if (!ui) return false;

    bool hovered = false;
    bool focused = false;
    bool triggered = RegisterFocusable(ui, rect, true, &hovered, &focused);

    if (ui->headless) return triggered;

    // Subtle lift animation when focused or hovered (great feel for Level-Up cards)
    Rectangle draw_rect = rect;
    if (focused || hovered) {
        draw_rect.y -= 6.0f;
    }

    if (ui->skin.enabled && HasValidTexture(assets, ui->skin.card_tex)) {
        SkiAssetId frame_tex = ((focused || hovered) && HasValidTexture(assets, ui->skin.card_hover_tex))
            ? ui->skin.card_hover_tex
            : ui->skin.card_tex;
        Color tint = (focused || hovered) ? (Color){ 255, 250, 232, 255 } : WHITE;
        SkiUINineSlice(ui, assets, frame_tex, draw_rect,
                       ui->skin.card_slice.left, ui->skin.card_slice.top,
                       ui->skin.card_slice.right, ui->skin.card_slice.bottom,
                       tint);
    } else {
        Color bg = (focused || hovered) ? ui->theme.button_hover_bg : ui->theme.panel_bg;
        Color border = accent;
        float border_thick = ui->theme.border_thickness;

        if (focused) {
            float pulse = 0.80f + 0.20f * sinf(ui->focus_pulse_time * 7.5f);
            border = Fade(ui->theme.focus_border, pulse);
            border_thick = ui->theme.border_thickness * 1.9f;
        }

        SkiUIPanel(ui, draw_rect, bg, border, border_thick, 0.09f);
    }

    // Top accent strip
    Rectangle strip = { draw_rect.x + 12.0f, draw_rect.y + 10.0f, draw_rect.width - 24.0f, 6.0f };
    SkiUIPanel(ui, strip, accent, BLANK, 0.0f, 0.5f);

    float cur_y = draw_rect.y + 28.0f;

    // Optional icon centered near top
    if (assets && SKI_HANDLE_VALID(icon_id)) {
        float icon_sz = 64.0f;
        Rectangle icon_rect = {
            draw_rect.x + (draw_rect.width - icon_sz) * 0.5f,
            cur_y,
            icon_sz,
            icon_sz
        };
        SkiUIImage(ui, assets, icon_id, icon_rect, WHITE);
        cur_y += icon_sz + 14.0f;
    }

    if (title && title[0] != '\0') {
        DrawTextInternal(ui, assets, font_id, title,
                         draw_rect.x + draw_rect.width * 0.5f, cur_y, 22.0f,
                         ui->theme.text_primary, SKI_TEXT_ALIGN_CENTER);
        cur_y += 28.0f;
    }

    if (subtitle && subtitle[0] != '\0') {
        DrawTextInternal(ui, assets, font_id, subtitle,
                         draw_rect.x + draw_rect.width * 0.5f, cur_y, 15.0f,
                         accent, SKI_TEXT_ALIGN_CENTER);
        cur_y += 26.0f;
    }

    if (body && body[0] != '\0') {
        Rectangle body_box = {
            draw_rect.x + 18.0f,
            cur_y,
            draw_rect.width - 36.0f,
            (draw_rect.y + draw_rect.height - 34.0f) - cur_y
        };
        DrawWrappedText(ui, assets, font_id, body, body_box, 15.0f, ui->theme.text_muted);
    }

    if (focused) {
        const char *prompt = (ui->input && SkiInputGetActiveDevice(ui->input) == SKI_INPUT_DEVICE_GAMEPAD)
            ? "[A] SELECT"
            : "[ENTER / CLICK] SELECT";
        DrawTextInternal(ui, assets, font_id, prompt,
                         draw_rect.x + draw_rect.width * 0.5f,
                         draw_rect.y + draw_rect.height - 26.0f,
                         13.0f, ui->theme.focus_border, SKI_TEXT_ALIGN_CENTER);
    }

    return triggered;
}

bool SkiUIUnitCard(SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                   Rectangle rect, SkiUIUnitCardDesc desc, bool *out_hovered) {
    if (out_hovered) *out_hovered = false;
    if (!ui) return false;

    float lift = desc.selected ? 10.0f : 0.0f;
    Rectangle hit_rect = { rect.x, rect.y - lift, rect.width, rect.height + lift };
    bool hovered = !ui->headless && desc.enabled && CheckCollisionPointRec(ui->mouse_vpos, hit_rect);
    if (out_hovered) *out_hovered = hovered;

    bool clicked = desc.enabled && hovered && ui->click_pressed;
    if (ui->headless) return clicked;

    Rectangle draw_rect = rect;
    if (desc.selected) {
        draw_rect.y -= 10.0f;
    } else if (hovered) {
        draw_rect.y -= 5.0f;
    }

    Color frame_tint = WHITE;
    if (!desc.enabled) {
        frame_tint = (Color){ 145, 145, 155, 190 };
    } else if (desc.routing) {
        float p = 0.55f + 0.45f * sinf(ui->focus_pulse_time * 9.0f);
        frame_tint = (Color){ 255, (unsigned char)(140 + 70 * p), (unsigned char)(120 + 60 * p), 255 };
    }

    // 1. Card frame (9-slice sprite when skin active, vector fallback otherwise)
    if (ui->skin.enabled && HasValidTexture(assets, ui->skin.card_tex)) {
        SkiAssetId frame_tex = ui->skin.card_tex;
        if (desc.selected && HasValidTexture(assets, ui->skin.card_selected_tex)) {
            frame_tex = ui->skin.card_selected_tex;
        } else if (hovered && HasValidTexture(assets, ui->skin.card_hover_tex)) {
            frame_tex = ui->skin.card_hover_tex;
        }
        SkiUINineSlice(ui, assets, frame_tex, draw_rect,
                       ui->skin.card_slice.left, ui->skin.card_slice.top,
                       ui->skin.card_slice.right, ui->skin.card_slice.bottom,
                       frame_tint);
    } else {
        Color bg = desc.selected ? ui->theme.button_hover_bg
                 : (hovered ? (Color){ 42, 56, 86, 240 } : ui->theme.panel_bg);
        Color border = desc.selected ? ui->theme.focus_border
                     : (IsZeroColor(desc.accent_color) ? ui->theme.panel_border : desc.accent_color);
        float thick = desc.selected ? (ui->theme.border_thickness * 1.6f) : ui->theme.border_thickness;
        SkiUIPanel(ui, draw_rect, bg, border, thick, 0.10f);
    }

    // 2. Portrait area (reserves bottom area for HP & Morale bars)
    bool has_morale = (desc.morale_01 >= 0.0f);
    float bars_h = has_morale ? 18.0f : 10.0f;
    float pad = 6.0f;
    Rectangle portrait_rect = {
        draw_rect.x + pad,
        draw_rect.y + pad,
        fmaxf(8.0f, draw_rect.width - pad * 2.0f),
        fmaxf(8.0f, draw_rect.height - pad * 2.0f - bars_h - 4.0f)
    };

    if (HasValidTexture(assets, desc.portrait_id)) {
        SkiUIImage(ui, assets, desc.portrait_id, portrait_rect, frame_tint);
    } else if (!IsZeroColor(desc.accent_color)) {
        Rectangle strip = { portrait_rect.x + 2.0f, portrait_rect.y + 2.0f, portrait_rect.width - 4.0f, 5.0f };
        SkiUIPanel(ui, strip, desc.accent_color, BLANK, 0.0f, 0.4f);
    }

    // 3. Optional top-left faction/archetype banner icon
    if (HasValidTexture(assets, desc.banner_id)) {
        float bsz = Clamp(draw_rect.width * 0.28f, 16.0f, 28.0f);
        Rectangle banner_rect = { draw_rect.x + pad + 2.0f, draw_rect.y + pad + 2.0f, bsz, bsz };
        SkiUIImage(ui, assets, desc.banner_id, banner_rect, WHITE);
    }

    // 4. Optional top-right label / control group hotkey
    if (desc.label && desc.label[0] != '\0') {
        DrawTextInternal(ui, assets, font_id, desc.label,
                         draw_rect.x + draw_rect.width - pad - 3.0f,
                         draw_rect.y + pad + 1.0f,
                         13.0f, ui->theme.focus_border, SKI_TEXT_ALIGN_RIGHT);
    }

    // 5. Headcount badge centered at bottom of portrait
    if (desc.count_text && desc.count_text[0] != '\0') {
        float csz = Clamp(draw_rect.width * 0.20f, 13.0f, 18.0f);
        DrawTextInternal(ui, assets, font_id, desc.count_text,
                         draw_rect.x + draw_rect.width * 0.5f,
                         portrait_rect.y + portrait_rect.height - csz - 1.0f,
                         csz, ui->theme.text_primary, SKI_TEXT_ALIGN_CENTER);
    }

    // 6. Compact HP + Morale bars at bottom of card
    float bar_x = draw_rect.x + pad;
    float bar_w = fmaxf(8.0f, draw_rect.width - pad * 2.0f);
    float bar_y = draw_rect.y + draw_rect.height - pad - bars_h;

    Color hp_col = IsZeroColor(desc.hp_color) ? (Color){ 82, 212, 104, 255 } : desc.hp_color;
    Rectangle hp_rect = { bar_x, bar_y, bar_w, 7.0f };
    SkiUIProgressBar(ui, assets, font_id, hp_rect, Clamp(desc.hp_01, 0.0f, 1.0f), hp_col, ui->theme.bar_bg, NULL);

    if (has_morale) {
        Color mor_col = IsZeroColor(desc.morale_color) ? (Color){ 242, 206, 76, 255 } : desc.morale_color;
        Rectangle mor_rect = { bar_x, bar_y + 9.0f, bar_w, 7.0f };
        SkiUIProgressBar(ui, assets, font_id, mor_rect, Clamp(desc.morale_01, 0.0f, 1.0f), mor_col, ui->theme.bar_bg, NULL);
    }

    return clicked;
}