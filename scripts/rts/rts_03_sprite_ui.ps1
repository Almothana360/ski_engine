#Requires -Version 5.1
<#
.SYNOPSIS
  Phase 1C — 100% Asset-Driven Sprite UI (SkiUISkin, 4-state buttons, sprite bars, unit cards, marquee, custom cursors + Step 30 Self-Test).
.DESCRIPTION
  Idempotent patch script for the rts-engine branch of ski_engine.
  Safe to re-run; every patch uses a unique AlreadyMarker and writes UTF-8 (no BOM).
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

Write-Host "=== Phase 1C: Asset-Driven Sprite UI, Unit Cards, Marquee & Cursors (Step 30) ===" -ForegroundColor Yellow

# =============================================================================
# 1. src/ui/ui.h
# =============================================================================
Patch-TextFile -RelPath "src/ui/ui.h" -Tag "SkiUISlice, SkiUISkin, SkiUICursor & SkiUIUnitCardDesc" `
    -AlreadyMarker "typedef struct SkiUISkin" `
    -Find @'
    bool text_drop_shadow;
} SkiUITheme;

typedef struct SkiUI {
'@ `
    -Replace @'
    bool text_drop_shadow;
} SkiUITheme;

typedef struct SkiUISlice {
    int left;
    int top;
    int right;
    int bottom;
} SkiUISlice;

typedef struct SkiUISkin {
    bool enabled;

    // 9-slice panel frame
    SkiAssetId panel_tex;
    SkiUISlice panel_slice;
    Color panel_tint;

    // 4-state 9-slice button (normal / hover / pressed / disabled)
    SkiAssetId btn_normal_tex;
    SkiAssetId btn_hover_tex;
    SkiAssetId btn_pressed_tex;
    SkiAssetId btn_disabled_tex;
    SkiUISlice btn_slice;

    // Sprite-framed progress bar
    SkiAssetId bar_bg_tex;
    SkiAssetId bar_fill_tex;
    SkiUISlice bar_slice;
    float bar_pad_x;
    float bar_pad_y;

    // Sprite card / unit-card frame
    SkiAssetId card_tex;
    SkiAssetId card_hover_tex;
    SkiAssetId card_selected_tex;
    SkiUISlice card_slice;

    // 9-slice selection marquee box
    SkiAssetId marquee_tex;
    SkiUISlice marquee_slice;
    Color marquee_tint;
    Color marquee_fill;
    Color marquee_border;
} SkiUISkin;

typedef struct SkiUICursor {
    SkiAssetId tex_id;
    float hotspot_x;  // Virtual pixels from sprite top-left
    float hotspot_y;
    float width;      // Virtual width (<=0 uses texture width)
    float height;     // Virtual height (<=0 uses texture height)
    Color tint;
    bool active;
} SkiUICursor;

typedef struct SkiUIUnitCardDesc {
    SkiAssetId portrait_id;
    SkiAssetId banner_id;
    const char *label;      // Optional short badge (e.g. control group "1")
    const char *count_text; // Headcount text (e.g. "24" or "18/24")
    float hp_01;            // 0.0 - 1.0 health ratio
    float morale_01;        // 0.0 - 1.0 morale ratio (<0 hides morale bar)
    Color hp_color;
    Color morale_color;
    Color accent_color;
    bool selected;          // Elevates card + uses card_selected_tex
    bool routing;           // Subtle pulsing warning tint when wavering/routing
    bool enabled;           // Interactive click enabled
} SkiUIUnitCardDesc;

typedef struct SkiUI {
'@

Patch-TextFile -RelPath "src/ui/ui.h" -Tag "Skin, cursor & mouse_left_down on SkiUI" `
    -AlreadyMarker "SkiUISkin skin;" `
    -Find @'
    bool confirm_pressed;
    bool click_pressed;

    int focused_index;           // Active focus slot (-1 if none)
    int focusable_count;         // Count accumulated during current frame
    int prev_focusable_count;    // Count from previous frame for wrap-around navigation
    float focus_pulse_time;      // Drives subtle focus border pulse

    SkiUITheme theme;
} SkiUI;
'@ `
    -Replace @'
    bool confirm_pressed;
    bool click_pressed;
    bool mouse_left_down;        // Held LMB for 4-state button pressed visuals

    int focused_index;           // Active focus slot (-1 if none)
    int focusable_count;         // Count accumulated during current frame
    int prev_focusable_count;    // Count from previous frame for wrap-around navigation
    float focus_pulse_time;      // Drives subtle focus border pulse

    SkiUITheme theme;
    SkiUISkin skin;
    SkiUICursor cursor;
    bool os_cursor_hidden;
} SkiUI;
'@

Patch-TextFile -RelPath "src/ui/ui.h" -Tag "Skin, cursor, marquee & unit_card declarations" `
    -AlreadyMarker "SkiUIDefaultSkin" `
    -Find @'
// Lifecycle & theme
SkiUITheme SkiUIDefaultTheme(void);
SkiUI SkiUIInit(float ref_height, bool headless);
void SkiUISetTheme(SkiUI *ui, SkiUITheme theme);
void SkiUISetDefaultFont(SkiUI *ui, SkiAssetId font_id);
'@ `
    -Replace @'
// Lifecycle, theme, sprite skin & custom cursor
SkiUITheme SkiUIDefaultTheme(void);
SkiUISkin SkiUIDefaultSkin(void);
SkiUIUnitCardDesc SkiUIDefaultUnitCardDesc(void);
SkiUI SkiUIInit(float ref_height, bool headless);
void SkiUISetTheme(SkiUI *ui, SkiUITheme theme);
void SkiUISetDefaultFont(SkiUI *ui, SkiAssetId font_id);
void SkiUISetSkin(SkiUI *ui, SkiUISkin skin);
void SkiUIClearSkin(SkiUI *ui);
bool SkiUIHasSkin(const SkiUI *ui);
void SkiUISetCursor(SkiUI *ui, SkiAssetId tex_id,
                    float hotspot_x, float hotspot_y,
                    float width, float height, Color tint);
void SkiUIClearCursor(SkiUI *ui);
void SkiUIDrawCursor(SkiUI *ui, SkiAssetCache *assets);
'@

Patch-TextFile -RelPath "src/ui/ui.h" -Tag "Skinned panel, hover query, marquee & unit card declarations" `
    -AlreadyMarker "SkiUIUnitCard(" `
    -Find @'
// Backdrop & primitive drawing (all coordinates in virtual pixels)
void SkiUIDrawDimBackdrop(const SkiUI *ui, float alpha);
void SkiUIPanel(const SkiUI *ui, Rectangle rect, Color bg, Color border,
                float border_thick, float roundness);
'@ `
    -Replace @'
// Backdrop & primitive drawing (all coordinates in virtual pixels)
bool SkiUIIsRectHovered(const SkiUI *ui, Rectangle rect);
void SkiUIDrawDimBackdrop(const SkiUI *ui, float alpha);
void SkiUIPanel(const SkiUI *ui, Rectangle rect, Color bg, Color border,
                float border_thick, float roundness);
void SkiUIPanelSkinned(const SkiUI *ui, SkiAssetCache *assets, Rectangle rect,
                       Color bg, Color border, float border_thick, float roundness,
                       Color sprite_tint);
void SkiUIMarquee(const SkiUI *ui, SkiAssetCache *assets, Rectangle rect,
                  SkiAssetId override_tex, Color tint, Color fill_color, Color border_color);
'@

Patch-TextFile -RelPath "src/ui/ui.h" -Tag "SkiUIUnitCard prototype" `
    -AlreadyMarker "bool SkiUIUnitCard(" `
    -Find @'
bool SkiUICard(SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
               Rectangle rect, const char *title, const char *subtitle,
               const char *body, Color accent, SkiAssetId icon_id);
'@ `
    -Replace @'
bool SkiUICard(SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
               Rectangle rect, const char *title, const char *subtitle,
               const char *body, Color accent, SkiAssetId icon_id);
bool SkiUIUnitCard(SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                   Rectangle rect, SkiUIUnitCardDesc desc, bool *out_hovered);
'@

# =============================================================================
# 2. src/ui/ui.c
# =============================================================================
Patch-TextFile -RelPath "src/ui/ui.c" -Tag "Default skin, unit card desc, skin/cursor lifecycle" `
    -AlreadyMarker "SkiUISkin SkiUIDefaultSkin(void)" `
    -Find @'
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
'@ `
    -Replace @'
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
'@

Patch-TextFile -RelPath "src/ui/ui.c" -Tag "Track mouse_left_down in BeginFrame" `
    -AlreadyMarker "ui->mouse_left_down        = false;" `
    -Find @'
    ui->confirm_pressed        = false;
    ui->click_pressed          = false;
'@ `
    -Replace @'
    ui->confirm_pressed        = false;
    ui->click_pressed          = false;
    ui->mouse_left_down        = false;
'@

Patch-TextFile -RelPath "src/ui/ui.c" -Tag "Sample MOUSE_BUTTON_LEFT held state" `
    -AlreadyMarker "ui->mouse_left_down = IsMouseButtonDown(MOUSE_BUTTON_LEFT);" `
    -Find @'
    if (!ui->headless) {
        ui->click_pressed = IsMouseButtonPressed(MOUSE_BUTTON_LEFT);
    }
'@ `
    -Replace @'
    if (!ui->headless) {
        ui->click_pressed   = IsMouseButtonPressed(MOUSE_BUTTON_LEFT);
        ui->mouse_left_down = IsMouseButtonDown(MOUSE_BUTTON_LEFT);
    }
'@

Patch-TextFile -RelPath "src/ui/ui.c" -Tag "SkiUIIsRectHovered, SkiUIPanelSkinned & SkiUIMarquee" `
    -AlreadyMarker "void SkiUIPanelSkinned(" `
    -Find @'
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
'@ `
    -Replace @'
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
'@

Patch-TextFile -RelPath "src/ui/ui.c" -Tag "Sprite-framed ProgressBar, 4-state Button, skinned Card & UnitCard" `
    -AlreadyMarker "bool SkiUIUnitCard(" `
    -Find @'
void SkiUIProgressBar(const SkiUI *ui, SkiAssetCache *assets, SkiAssetId font_id,
                      Rectangle rect, float value_01, Color fill_color,
                      Color bg_color, const char *overlay_text) {
    if (!ui || ui->headless) return;

    float v = Clamp(value_01, 0.0f, 1.0f);
    Rectangle sr = ToScreenRect(ui, rect);
    Color bg = (bg_color.a == 0) ? ui->theme.bar_bg : bg_color;

    DrawRectangleRounded(sr, 0.25f, 6, bg);

    float pad = fmaxf(2.0f, 2.0f * ui->scale);
    float inner_w = (sr.width - pad * 2.0f) * v;
    if (inner_w > 1.0f) {
        Rectangle fill = { sr.x + pad, sr.y + pad, inner_w, fmaxf(1.0f, sr.height - pad * 2.0f) };
        DrawRectangleRounded(fill, 0.22f, 6, fill_color);
    }

    DrawRectangleRoundedLinesEx(sr, 0.25f, 6, fmaxf(1.0f, 1.8f * ui->scale), ui->theme.panel_border);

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

    Color bg = ui->theme.button_bg;
    Color border = ui->theme.panel_border;
    Color text_col = ui->theme.text_primary;
    float border_thick = ui->theme.border_thickness;

    if (!enabled) {
        bg = ui->theme.button_disabled_bg;
        border = Fade(ui->theme.panel_border, 0.4f);
        text_col = ui->theme.text_muted;
    } else if (focused || hovered) {
        bg = ui->theme.button_hover_bg;
        if (focused) {
            float pulse = 0.78f + 0.22f * sinf(ui->focus_pulse_time * 7.5f);
            border = Fade(ui->theme.focus_border, pulse);
            border_thick = ui->theme.border_thickness * 1.65f;
        }
    }

    SkiUIPanel(ui, rect, bg, border, border_thick, ui->theme.corner_roundness);

    if (label && label[0] != '\0') {
        float font_sz = Clamp(rect.height * 0.44f, 14.0f, 28.0f);
        float text_y = rect.y + (rect.height - font_sz) * 0.5f;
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

    Color bg = (focused || hovered) ? ui->theme.button_hover_bg : ui->theme.panel_bg;
    Color border = accent;
    float border_thick = ui->theme.border_thickness;

    if (focused) {
        float pulse = 0.80f + 0.20f * sinf(ui->focus_pulse_time * 7.5f);
        border = Fade(ui->theme.focus_border, pulse);
        border_thick = ui->theme.border_thickness * 1.9f;
    }

    SkiUIPanel(ui, draw_rect, bg, border, border_thick, 0.09f);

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
'@ `
    -Replace @'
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
'@

# =============================================================================
# 3. src/script/lua_gameplay.c (skin, cursor, marquee, unit_card, is_hovered)
# =============================================================================
Patch-TextFile -RelPath "src/script/lua_gameplay.c" -Tag "Use SkiUIPanelSkinned in LuaUIPanel" `
    -AlreadyMarker "SkiUIPanelSkinned(" `
    -Find @'
    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        lua_getfield(L, 2, "bg");     bg     = ReadColorValue(L, -1, bg);     lua_pop(L, 1);
        lua_getfield(L, 2, "border"); border = ReadColorValue(L, -1, border); lua_pop(L, 1);
        thick = ReadOptFieldFloat(L, 2, "border_thickness", thick);
        round = ReadOptFieldFloat(L, 2, "roundness",        round);
    }

    SkiUIPanel(ctx->ui, r, bg, border, thick, round);
    return 0;
'@ `
    -Replace @'
    Color tint = (Color){ 0, 0, 0, 0 };

    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        lua_getfield(L, 2, "bg");     bg     = ReadColorValue(L, -1, bg);     lua_pop(L, 1);
        lua_getfield(L, 2, "border"); border = ReadColorValue(L, -1, border); lua_pop(L, 1);
        lua_getfield(L, 2, "tint");   tint   = ReadColorValue(L, -1, tint);   lua_pop(L, 1);
        thick = ReadOptFieldFloat(L, 2, "border_thickness", thick);
        round = ReadOptFieldFloat(L, 2, "roundness",        round);
    }

    SkiUIPanelSkinned(ctx->ui, ctx->assets, r, bg, border, thick, round, tint);
    return 0;
'@

Patch-TextFile -RelPath "src/script/lua_gameplay.c" -Tag "Add LuaUISetSkin, ClearSkin, HasSkin, SetCursor, ClearCursor, Marquee, UnitCard, IsHovered" `
    -AlreadyMarker "LuaUISetSkin" `
    -Find @'
// =============================================================================
// 5. engine.tactical.*
// =============================================================================
'@ `
    -Replace @'
static SkiUISlice ReadSliceValue(lua_State *L, int idx, SkiUISlice def_val) {
    if (lua_isnoneornil(L, idx)) return def_val;
    int abs_idx = lua_absindex(L, idx);
    if (lua_isnumber(L, abs_idx)) {
        int s = (int)lua_tointeger(L, abs_idx);
        return (SkiUISlice){ s, s, s, s };
    }
    if (!lua_istable(L, abs_idx)) return def_val;

    SkiUISlice out = def_val;
    lua_getfield(L, abs_idx, "left");
    if (lua_isnumber(L, -1)) out.left = (int)lua_tointeger(L, -1);
    else { lua_rawgeti(L, abs_idx, 1); if (lua_isnumber(L, -1)) out.left = (int)lua_tointeger(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "top");
    if (lua_isnumber(L, -1)) out.top = (int)lua_tointeger(L, -1);
    else { lua_rawgeti(L, abs_idx, 2); if (lua_isnumber(L, -1)) out.top = (int)lua_tointeger(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "right");
    if (lua_isnumber(L, -1)) out.right = (int)lua_tointeger(L, -1);
    else { lua_rawgeti(L, abs_idx, 3); if (lua_isnumber(L, -1)) out.right = (int)lua_tointeger(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    lua_getfield(L, abs_idx, "bottom");
    if (lua_isnumber(L, -1)) out.bottom = (int)lua_tointeger(L, -1);
    else { lua_rawgeti(L, abs_idx, 4); if (lua_isnumber(L, -1)) out.bottom = (int)lua_tointeger(L, -1); lua_pop(L, 1); }
    lua_pop(L, 1);

    return out;
}

// engine.ui.set_skin(skin_tbl | nil)
static int LuaUISetSkin(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    if (lua_gettop(L) < 1 || lua_isnil(L, 1)) {
        SkiUIClearSkin(ctx->ui);
        return 0;
    }
    luaL_checktype(L, 1, LUA_TTABLE);

    SkiUISkin s = SkiUIDefaultSkin();
    s.enabled = ReadOptFieldBool(L, 1, "enabled", true);

    lua_getfield(L, 1, "panel_tex");         if (!lua_isnil(L, -1)) s.panel_tex         = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "panel_slice");       s.panel_slice = ReadSliceValue(L, -1, s.panel_slice);             lua_pop(L, 1);
    lua_getfield(L, 1, "panel_tint");        s.panel_tint  = ReadColorValue(L, -1, s.panel_tint);              lua_pop(L, 1);

    lua_getfield(L, 1, "btn_normal_tex");    if (!lua_isnil(L, -1)) s.btn_normal_tex    = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "btn_hover_tex");     if (!lua_isnil(L, -1)) s.btn_hover_tex     = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "btn_pressed_tex");   if (!lua_isnil(L, -1)) s.btn_pressed_tex   = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "btn_disabled_tex");  if (!lua_isnil(L, -1)) s.btn_disabled_tex  = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "btn_slice");         s.btn_slice = ReadSliceValue(L, -1, s.btn_slice);                 lua_pop(L, 1);

    lua_getfield(L, 1, "bar_bg_tex");        if (!lua_isnil(L, -1)) s.bar_bg_tex        = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "bar_fill_tex");      if (!lua_isnil(L, -1)) s.bar_fill_tex      = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "bar_slice");         s.bar_slice = ReadSliceValue(L, -1, s.bar_slice);                 lua_pop(L, 1);
    s.bar_pad_x = ReadOptFieldFloat(L, 1, "bar_pad_x", s.bar_pad_x);
    s.bar_pad_y = ReadOptFieldFloat(L, 1, "bar_pad_y", s.bar_pad_y);

    lua_getfield(L, 1, "card_tex");          if (!lua_isnil(L, -1)) s.card_tex          = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "card_hover_tex");    if (!lua_isnil(L, -1)) s.card_hover_tex    = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "card_selected_tex"); if (!lua_isnil(L, -1)) s.card_selected_tex = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "card_slice");        s.card_slice = ReadSliceValue(L, -1, s.card_slice);               lua_pop(L, 1);

    lua_getfield(L, 1, "marquee_tex");       if (!lua_isnil(L, -1)) s.marquee_tex       = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 1, "marquee_slice");     s.marquee_slice  = ReadSliceValue(L, -1, s.marquee_slice);        lua_pop(L, 1);
    lua_getfield(L, 1, "marquee_tint");      s.marquee_tint   = ReadColorValue(L, -1, s.marquee_tint);         lua_pop(L, 1);
    lua_getfield(L, 1, "marquee_fill");      s.marquee_fill   = ReadColorValue(L, -1, s.marquee_fill);         lua_pop(L, 1);
    lua_getfield(L, 1, "marquee_border");    s.marquee_border = ReadColorValue(L, -1, s.marquee_border);       lua_pop(L, 1);

    SkiUISetSkin(ctx->ui, s);
    return 0;
}

static int LuaUIClearSkin(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->ui) SkiUIClearSkin(ctx->ui);
    return 0;
}

static int LuaUIHasSkin(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    lua_pushboolean(L, (ctx && ctx->ui && SkiUIHasSkin(ctx->ui)) ? 1 : 0);
    return 1;
}

// engine.ui.set_cursor(tex_id | nil [, opts])
static int LuaUISetCursor(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    if (lua_gettop(L) < 1 || lua_isnil(L, 1)) {
        SkiUIClearCursor(ctx->ui);
        return 0;
    }

    SkiAssetId tex = ReadAssetId(L, 1);
    float hx = 0.0f, hy = 0.0f, w = 0.0f, h = 0.0f;
    Color tint = WHITE;

    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        hx = ReadOptFieldFloat(L, 2, "hotspot_x", 0.0f);
        hy = ReadOptFieldFloat(L, 2, "hotspot_y", 0.0f);
        w  = ReadOptFieldFloat(L, 2, "width",     0.0f);
        h  = ReadOptFieldFloat(L, 2, "height",    0.0f);
        lua_getfield(L, 2, "tint"); tint = ReadColorValue(L, -1, tint); lua_pop(L, 1);
    }

    SkiUISetCursor(ctx->ui, tex, hx, hy, w, h, tint);
    return 0;
}

static int LuaUIClearCursor(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (ctx && ctx->ui) SkiUIClearCursor(ctx->ui);
    return 0;
}

// engine.ui.is_hovered(rect) -> bool
static int LuaUIIsHovered(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");
    Rectangle r = ReadRectValue(L, 1);
    lua_pushboolean(L, SkiUIIsRectHovered(ctx->ui, r) ? 1 : 0);
    return 1;
}

// engine.ui.marquee(rect [, opts])
static int LuaUIMarquee(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    Rectangle r = ReadRectValue(L, 1);
    SkiAssetId tex = SKI_INVALID_ASSET;
    Color tint   = (Color){ 0, 0, 0, 0 };
    Color fill   = (Color){ 0, 0, 0, 0 };
    Color border = (Color){ 0, 0, 0, 0 };

    if (lua_gettop(L) >= 2 && lua_istable(L, 2)) {
        lua_getfield(L, 2, "tex");    tex    = ReadAssetId(L, -1);          lua_pop(L, 1);
        lua_getfield(L, 2, "tint");   tint   = ReadColorValue(L, -1, tint); lua_pop(L, 1);
        lua_getfield(L, 2, "fill");   fill   = ReadColorValue(L, -1, fill); lua_pop(L, 1);
        lua_getfield(L, 2, "border"); border = ReadColorValue(L, -1, border); lua_pop(L, 1);
    }

    SkiUIMarquee(ctx->ui, ctx->assets, r, tex, tint, fill, border);
    return 0;
}

// engine.ui.unit_card(rect, opts) -> clicked, hovered
static int LuaUIUnitCard(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->ui) return luaL_error(L, "engine.ui unavailable");

    Rectangle r = ReadRectValue(L, 1);
    luaL_checktype(L, 2, LUA_TTABLE);

    SkiUIUnitCardDesc desc = SkiUIDefaultUnitCardDesc();
    SkiAssetId font = SKI_INVALID_ASSET;

    lua_getfield(L, 2, "portrait");     if (!lua_isnil(L, -1)) desc.portrait_id  = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 2, "banner");       if (!lua_isnil(L, -1)) desc.banner_id    = ReadAssetId(L, -1); lua_pop(L, 1);
    lua_getfield(L, 2, "font");         if (!lua_isnil(L, -1)) font              = ReadAssetId(L, -1); lua_pop(L, 1);
    desc.label      = ReadOptFieldString(L, 2, "label",      NULL);
    desc.count_text = ReadOptFieldString(L, 2, "count_text", NULL);
    desc.hp_01      = ReadOptFieldFloat(L,  2, "hp",         desc.hp_01);
    desc.morale_01  = ReadOptFieldFloat(L,  2, "morale",     desc.morale_01);
    desc.selected   = ReadOptFieldBool(L,   2, "selected",   desc.selected);
    desc.routing    = ReadOptFieldBool(L,   2, "routing",    desc.routing);
    desc.enabled    = ReadOptFieldBool(L,   2, "enabled",    desc.enabled);

    lua_getfield(L, 2, "hp_color");     desc.hp_color     = ReadColorValue(L, -1, desc.hp_color);     lua_pop(L, 1);
    lua_getfield(L, 2, "morale_color"); desc.morale_color = ReadColorValue(L, -1, desc.morale_color); lua_pop(L, 1);
    lua_getfield(L, 2, "accent");       desc.accent_color = ReadColorValue(L, -1, desc.accent_color); lua_pop(L, 1);

    bool hovered = false;
    bool clicked = SkiUIUnitCard(ctx->ui, ctx->assets, font, r, desc, &hovered);
    lua_pushboolean(L, clicked ? 1 : 0);
    lua_pushboolean(L, hovered ? 1 : 0);
    return 2;
}

// =============================================================================
// 5. engine.tactical.*
// =============================================================================
'@

Patch-TextFile -RelPath "src/script/lua_gameplay.c" -Tag "Register new UI functions in kUIFuncs" `
    -AlreadyMarker '"set_skin"' `
    -Find @'
        { "button",           LuaUIButton },
        { "card",             LuaUICard },
        { NULL, NULL }
    };
'@ `
    -Replace @'
        { "button",           LuaUIButton },
        { "card",             LuaUICard },
        { "unit_card",        LuaUIUnitCard },
        { "marquee",          LuaUIMarquee },
        { "is_hovered",       LuaUIIsHovered },
        { "set_skin",         LuaUISetSkin },
        { "clear_skin",       LuaUIClearSkin },
        { "has_skin",         LuaUIHasSkin },
        { "set_cursor",       LuaUISetCursor },
        { "clear_cursor",     LuaUIClearCursor },
        { NULL, NULL }
    };
'@

# =============================================================================
# 4. src/script/game_runner.c (clear skin & cursor on hot-reload)
# =============================================================================
Patch-TextFile -RelPath "src/script/game_runner.c" -Tag "Reset UI skin & cursor on reload" `
    -AlreadyMarker "SkiUIClearSkin(ctx->ui);" `
    -Find @'
    if (ctx->ui) {
        SkiUISetDefaultFont(ctx->ui, SKI_INVALID_ASSET);
        SkiUIResetFocus(ctx->ui);
    }
'@ `
    -Replace @'
    if (ctx->ui) {
        SkiUISetDefaultFont(ctx->ui, SKI_INVALID_ASSET);
        SkiUIClearSkin(ctx->ui);
        SkiUIClearCursor(ctx->ui);
        SkiUIResetFocus(ctx->ui);
    }
'@

# =============================================================================
# 5. src/main.c (Step 30 self-test + draw sprite cursor in windowed loop + restore OS cursor on exit)
# =============================================================================
Patch-TextFile -RelPath "src/main.c" -Tag "Step 30 headless self-test" `
    -AlreadyMarker "Step 30 headless sprite UI" `
    -Find @'
    printf("[Ski] Step 29 headless tactical:      lua=%s, primitives=%s, clear=%s\n",
           step29_lua_ok ? "OK" : "FAIL",
           step29_types_ok ? "OK" : "FAIL",
           step29_clear_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Clean Reverse-Order Teardown
'@ `
    -Replace @'
    printf("[Ski] Step 29 headless tactical:      lua=%s, primitives=%s, clear=%s\n",
           step29_lua_ok ? "OK" : "FAIL",
           step29_types_ok ? "OK" : "FAIL",
           step29_clear_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Step 30: Sprite UI Skin, 4-State Buttons, Unit Cards, Marquee & Cursors
    // -------------------------------------------------------------------------
    SkiUIBeginFrame(&ui, &input, 1.0f / 60.0f);
    bool step30_lua_ok = SkiLuaDoString(&luaVM,
        "assert(engine.ui.has_skin() == false)\n"
        "engine.ui.set_skin({\n"
        "    panel_slice = { 10, 12, 10, 12 },\n"
        "    btn_slice = 8,\n"
        "    bar_slice = { left = 6, top = 4, right = 6, bottom = 4 },\n"
        "    bar_pad_x = 4, bar_pad_y = 3,\n"
        "    card_slice = 14,\n"
        "    marquee_slice = 5,\n"
        "    marquee_fill = { 70, 220, 120, 45 },\n"
        "    marquee_border = 'lime'\n"
        "})\n"
        "assert(engine.ui.has_skin() == true)\n"
        "local rc = engine.ui.anchor_rect('center', 0, 0, 180, 46)\n"
        "engine.ui.panel(rc, { tint = 'white' })\n"
        "assert(engine.ui.button(rc, 'Charge', true) == false)\n"
        "engine.ui.progress_bar(rc, 0.65, { fill_color = 'gold', text = '65%' })\n"
        "local uclicked, uhovered = engine.ui.unit_card({ x = 420, y = 570, w = 88, h = 128 }, {\n"
        "    label = '1', count_text = '24/24', hp = 0.85, morale = 0.92,\n"
        "    selected = true, routing = false, accent = 'skyblue'\n"
        "})\n"
        "assert(uclicked == false and uhovered == false)\n"
        "engine.ui.marquee({ x = 320, y = 260, w = -110, h = -75 })\n"
        "assert(engine.ui.is_hovered({ x = 0, y = 0, w = 120, h = 80 }) == false)\n"
        "engine.ui.set_cursor(nil)\n",
        "step30_sprite_ui_test");
    SkiUIEndFrame(&ui);

    bool step30_skin_ok = ui.skin.enabled
                       && (ui.skin.panel_slice.left == 10 && ui.skin.panel_slice.top == 12)
                       && (ui.skin.btn_slice.left == 8 && ui.skin.btn_slice.bottom == 8)
                       && (ui.skin.bar_slice.left == 6 && ui.skin.bar_slice.top == 4)
                       && (fabsf(ui.skin.bar_pad_x - 4.0f) < 0.01f)
                       && (ui.skin.card_slice.left == 14 && ui.skin.marquee_slice.left == 5);

    SkiAssetId s30_fake_cur = { SkiHandlePack(0, 1) };
    SkiUISetCursor(&ui, s30_fake_cur, 6.0f, 4.0f, 32.0f, 32.0f, WHITE);
    SkiUIDrawCursor(&ui, &assets);
    bool step30_cursor_ok = ui.cursor.active
                         && !ui.os_cursor_hidden
                         && (fabsf(ui.cursor.hotspot_x - 6.0f) < 0.01f)
                         && (fabsf(ui.cursor.width - 32.0f) < 0.01f);
    SkiUIClearCursor(&ui);
    step30_cursor_ok = step30_cursor_ok && !ui.cursor.active;

    bool step30_clear_ok = SkiLuaDoString(&luaVM,
        "engine.ui.clear_skin()\n"
        "engine.ui.clear_cursor()\n"
        "assert(engine.ui.has_skin() == false)\n",
        "step30_clear");

    bool step30_ok = step30_lua_ok && step30_skin_ok && step30_cursor_ok && step30_clear_ok && !SkiLuaHasError(&luaVM);
    all_ok &= step30_ok;
    printf("[Ski] Step 30 headless sprite UI:     lua=%s, skin=%s, cursor=%s, clear=%s\n",
           step30_lua_ok ? "OK" : "FAIL",
           step30_skin_ok ? "OK" : "FAIL",
           step30_cursor_ok ? "OK" : "FAIL",
           step30_clear_ok ? "OK" : "FAIL");

    // -------------------------------------------------------------------------
    // Clean Reverse-Order Teardown
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Draw custom sprite cursor in windowed main loop" `
    -AlreadyMarker "SkiUIEndFrame(&ui);`n                SkiUIDrawCursor(&ui, &assets);" `
    -Find @'
            if (!luaErr) {
                SkiUIBeginFrame(&ui, &input, dt);
                SkiSceneDrawUI(&scenes);
                SkiUIEndFrame(&ui);
            }
'@ `
    -Replace @'
            if (!luaErr) {
                SkiUIBeginFrame(&ui, &input, dt);
                SkiSceneDrawUI(&scenes);
                SkiUIEndFrame(&ui);
                SkiUIDrawCursor(&ui, &assets);
            }
'@

Patch-TextFile -RelPath "src/main.c" -Tag "Restore OS cursor before CloseWindow" `
    -AlreadyMarker "SkiUIClearCursor(&ui);`n    CloseWindow();" `
    -Find @'
    SkiShadersUnload(&shaders);
    CloseWindow();
'@ `
    -Replace @'
    SkiShadersUnload(&shaders);
    SkiUIClearCursor(&ui);
    CloseWindow();
'@

# =============================================================================
# 6. types/ski_api.lua
# =============================================================================
Patch-TextFile -RelPath "types/ski_api.lua" -Tag "Sprite UI option classes" `
    -AlreadyMarker "---@class SkiUISkinOpts" `
    -Find @'
---@class SkiUICardOpts
---@field title? string
---@field subtitle? string
---@field body? string
---@field accent? SkiColor
---@field icon? SkiAssetId
---@field font? SkiAssetId
'@ `
    -Replace @'
---@class SkiUICardOpts
---@field title? string
---@field subtitle? string
---@field body? string
---@field accent? SkiColor
---@field icon? SkiAssetId
---@field font? SkiAssetId

---@alias SkiUISliceInput integer | { [1]: integer, [2]: integer, [3]: integer, [4]: integer } | { left?: integer, top?: integer, right?: integer, bottom?: integer }

---@class SkiUISkinOpts
---@field enabled? boolean
---@field panel_tex? SkiAssetId
---@field panel_slice? SkiUISliceInput
---@field panel_tint? SkiColor
---@field btn_normal_tex? SkiAssetId
---@field btn_hover_tex? SkiAssetId
---@field btn_pressed_tex? SkiAssetId
---@field btn_disabled_tex? SkiAssetId
---@field btn_slice? SkiUISliceInput
---@field bar_bg_tex? SkiAssetId
---@field bar_fill_tex? SkiAssetId
---@field bar_slice? SkiUISliceInput
---@field bar_pad_x? number
---@field bar_pad_y? number
---@field card_tex? SkiAssetId
---@field card_hover_tex? SkiAssetId
---@field card_selected_tex? SkiAssetId
---@field card_slice? SkiUISliceInput
---@field marquee_tex? SkiAssetId
---@field marquee_slice? SkiUISliceInput
---@field marquee_tint? SkiColor
---@field marquee_fill? SkiColor
---@field marquee_border? SkiColor

---@class SkiUICursorOpts
---@field hotspot_x? number Virtual X hotspot offset (default 0)
---@field hotspot_y? number Virtual Y hotspot offset (default 0)
---@field width? number     Virtual cursor width (0 = native texture width)
---@field height? number    Virtual cursor height (0 = native texture height)
---@field tint? SkiColor

---@class SkiUIMarqueeOpts
---@field tex? SkiAssetId
---@field tint? SkiColor
---@field fill? SkiColor
---@field border? SkiColor

---@class SkiUIUnitCardOpts
---@field portrait? SkiAssetId
---@field banner? SkiAssetId
---@field label? string       Short top-right badge (e.g. hotkey "1")
---@field count_text? string  Headcount label (e.g. "24/24")
---@field hp? number          0.0 - 1.0 health bar ratio
---@field morale? number      0.0 - 1.0 morale bar ratio (<0 hides morale bar)
---@field hp_color? SkiColor
---@field morale_color? SkiColor
---@field accent? SkiColor
---@field selected? boolean   Elevates card & uses selected frame
---@field routing? boolean    Pulsing warning tint when wavering/routing
---@field enabled? boolean    Default true
---@field font? SkiAssetId
'@

Patch-TextFile -RelPath "types/ski_api.lua" -Tag "New engine.ui.* function signatures" `
    -AlreadyMarker "engine.ui.set_skin" `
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

---Renders an elevating Total War-style sprite unit card with HP/morale bars.
---@param rect SkiRectInput
---@param opts SkiUIUnitCardOpts
---@return boolean clicked, boolean hovered
function engine.ui.unit_card(rect, opts) end

---Renders a 9-slice sprite (or fallback vector) drag-selection marquee box.
---@param rect SkiRectInput
---@param opts? SkiUIMarqueeOpts
function engine.ui.marquee(rect, opts) end

---Returns true if the mouse cursor is currently inside `rect` (virtual UI coords).
---@param rect SkiRectInput
---@return boolean
function engine.ui.is_hovered(rect) end

---Configures the active 9-slice sprite skin (pass nil to revert to vector fallback).
---@param skin SkiUISkinOpts | nil
function engine.ui.set_skin(skin) end

---Clears the active sprite skin and reverts to vector fallback.
function engine.ui.clear_skin() end

---@return boolean
function engine.ui.has_skin() end

---Sets a custom sprite cursor and hides the OS cursor (pass nil to restore OS cursor).
---@param tex_id SkiAssetId | nil
---@param opts? SkiUICursorOpts
function engine.ui.set_cursor(tex_id, opts) end

---Clears the custom sprite cursor and restores the OS cursor.
function engine.ui.clear_cursor() end
'@

Write-Host "`nPhase 1C patch complete! Next: run .\scripts\rts\rts_verify.ps1" -ForegroundColor Green