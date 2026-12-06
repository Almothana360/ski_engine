#ifndef SKI_SHADERS_H
#define SKI_SHADERS_H

#include "raylib.h"
#include "core/paths.h"
#include <stdbool.h>

#define SKI_SHADOW_MAP_SLOT 10
#define SKI_TOON_RAMP_SLOT  11

typedef struct SkiToonUniforms {
    int lightDir;
    int sunColor;
    int horizonColor;
    int groundBounceColor;
    int viewPos;
    int time;
    int fogStart;
    int fogDensity;
    int fogEnabled;
    int specStrength;
    int specShininess;
    int rimStrength;
    int styleMode;
    int isGround;
    int cloudsEnabled;
    int emissiveStrength;
    int hitFlash;
    int hitFlashColor;
    int windSway;
    int pointLightCount;
    int pointLightPosRadius;
    int pointLightColorInt;
    int lightVP;
    int shadowMap;
    int toonRamp;
} SkiToonUniforms;

typedef struct SkiSkyUniforms {
    int lightDir;
    int horizonColor;
    int midSkyColor;
    int zenithColor;
    int time;
    int cloudsEnabled;
} SkiSkyUniforms;

typedef struct SkiOutlineUniforms {
    int viewPos;
    int lightDir;
    int horizonColor;
    int fogStart;
    int fogDensity;
    int fogEnabled;
    int outlineWidth;
    int outlineColor;
    int time;
    int windSway;
} SkiOutlineUniforms;

typedef struct SkiShaderBundle {
    Shader shadowDepth;
    Shader sky;
    Shader toon;
    Shader outline;
    SkiToonUniforms toonLoc;
    SkiSkyUniforms skyLoc;
    SkiOutlineUniforms outLoc;
    int shadowUseSkinLoc;
    int toonUseSkinLoc;
    int outUseSkinLoc;
    bool loaded;
} SkiShaderBundle;

// Toon 1D LUT creation & live runtime updates
Texture2D SkiShadersCreateDefaultToonRamp(void);
Texture2D SkiShadersCreateToonRamp(const Vector4 bands[4]);
void SkiShadersUpdateToonRamp(Texture2D ramp, const Vector4 bands[4]);

// Depth-only shadow framebuffer
RenderTexture2D SkiShadersLoadShadowmap(int width, int height);
void SkiShadersUnloadShadowmap(RenderTexture2D target);

// Position-welded smooth normals for crack-free inverted-hull outlines
Mesh SkiShadersCreateSmoothOutlineMesh(Mesh src);
Model SkiShadersCreateSmoothOutlineModel(Mesh src);

// Loads or hot-reloads all 4 shaders via SkiPaths (game override -> engine default -> CWD)
bool SkiShadersReload(SkiShaderBundle *b, const SkiPaths *paths, Shader defaultShader);
void SkiShadersUnload(SkiShaderBundle *b);

// Per-draw material finish & extra texture slot management
void SkiShadersSetMaterialFinish(const SkiShaderBundle *b,
                                 float specStrength, float specShininess,
                                 float rimStrength, int isGround);
void SkiShadersSetEntityFx(const SkiShaderBundle *b,
                           float emissiveStrength, float hitFlash, Vector3 hitFlashColor);
void SkiShadersSetWindSway(const SkiShaderBundle *b, float windSway);
void SkiShadersSetUseSkinning(const SkiShaderBundle *b, int useSkinning);
void SkiShadersBindExtraTextures(RenderTexture2D shadowMap, Texture2D toonRamp);
void SkiShadersUnbindExtraTextures(void);

#endif