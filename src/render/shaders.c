#include "render/shaders.h"
#include "raymath.h"
#include "rlgl.h"
#include <math.h>
#include <string.h>

static float SmoothStepf(float edge0, float edge1, float x) {
    float t = Clamp((x - edge0) / (edge1 - edge0), 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

static unsigned char FloatToByte(float v) {
    return (unsigned char)Clamp(v * 255.0f + 0.5f, 0.0f, 255.0f);
}

static bool IsCustomShaderCompiled(Shader s, Shader defaultShader) {
    return (s.id != 0 && s.id != defaultShader.id);
}

static void BindSkinningLocations(Shader *sh, int *outUseSkinLoc) {
    int idLoc = GetShaderLocationAttrib(*sh, "vertexBoneIds");
    if (idLoc >= 0) sh->locs[SHADER_LOC_VERTEX_BONEIDS] = idLoc;
    int wtLoc = GetShaderLocationAttrib(*sh, "vertexBoneWeights");
    if (wtLoc >= 0) sh->locs[SHADER_LOC_VERTEX_BONEWEIGHTS] = wtLoc;
    int bmLoc = GetShaderLocation(*sh, "boneMatrices");
    if (bmLoc < 0) bmLoc = GetShaderLocation(*sh, "boneMatrices[0]");
    if (bmLoc >= 0) sh->locs[SHADER_LOC_BONE_MATRICES] = bmLoc;
    if (outUseSkinLoc) *outUseSkinLoc = GetShaderLocation(*sh, "useSkinning");
}

static void FillToonRampPixels(Color pixels[256], const Vector4 bands[4]) {
    for (int i = 0; i < 256; i++) {
        float u = (float)i / 255.0f;
        float t1 = SmoothStepf(0.092f, 0.108f, u);
        float t2 = SmoothStepf(0.372f, 0.388f, u);
        float t3 = SmoothStepf(0.692f, 0.708f, u);

        Vector4 c = Vector4Lerp(bands[0], bands[1], t1);
        c = Vector4Lerp(c, bands[2], t2);
        c = Vector4Lerp(c, bands[3], t3);

        pixels[i] = (Color){
            FloatToByte(c.x),
            FloatToByte(c.y),
            FloatToByte(c.z),
            FloatToByte(c.w)
        };
    }
}

Texture2D SkiShadersCreateToonRamp(const Vector4 bands[4]) {
    Color pixels[256];
    FillToonRampPixels(pixels, bands);

    Image img = {
        .data    = pixels,
        .width   = 256,
        .height  = 1,
        .mipmaps = 1,
        .format  = PIXELFORMAT_UNCOMPRESSED_R8G8B8A8
    };

    Texture2D tex = LoadTextureFromImage(img);
    SetTextureWrap(tex, TEXTURE_WRAP_CLAMP);
    SetTextureFilter(tex, TEXTURE_FILTER_BILINEAR);
    return tex;
}

Texture2D SkiShadersCreateDefaultToonRamp(void) {
    const Vector4 defaultBands[4] = {
        { 0.36f, 0.46f, 0.72f, 0.00f }, // Cool sky-indigo shadow
        { 0.65f, 0.60f, 0.72f, 0.36f }, // Hue-shifted terminator bridge
        { 0.85f, 0.82f, 0.76f, 0.72f }, // Warm daylight midtone
        { 1.00f, 0.96f, 0.86f, 1.00f }  // Sunlit highlight peak
    };
    return SkiShadersCreateToonRamp(defaultBands);
}

void SkiShadersUpdateToonRamp(Texture2D ramp, const Vector4 bands[4]) {
    if (ramp.id == 0) return;
    Color pixels[256];
    FillToonRampPixels(pixels, bands);
    UpdateTexture(ramp, pixels);
}

RenderTexture2D SkiShadersLoadShadowmap(int width, int height) {
    RenderTexture2D target = { 0 };

    target.id = rlLoadFramebuffer();
    target.texture.width = width;
    target.texture.height = height;

    if (target.id > 0) {
        rlEnableFramebuffer(target.id);

        target.depth.id = rlLoadTextureDepth(width, height, false);
        target.depth.width = width;
        target.depth.height = height;
        target.depth.format = 19; // DEPTH_COMPONENT_24BIT
        target.depth.mipmaps = 1;

        rlFramebufferAttach(target.id, target.depth.id, RL_ATTACHMENT_DEPTH, RL_ATTACHMENT_TEXTURE2D, 0);

        if (rlFramebufferComplete(target.id)) {
            TraceLog(LOG_INFO, "SKI: Shadowmap FBO [ID %i] created (%dx%d)", target.id, width, height);
        }

        rlDisableFramebuffer();

        SetTextureWrap(target.depth, TEXTURE_WRAP_CLAMP);
        SetTextureFilter(target.depth, TEXTURE_FILTER_POINT);
    } else {
        TraceLog(LOG_WARNING, "SKI: Shadowmap framebuffer could not be created");
    }

    return target;
}

void SkiShadersUnloadShadowmap(RenderTexture2D target) {
    if (target.id > 0) {
        rlUnloadFramebuffer(target.id);
    }
}

Mesh SkiShadersCreateSmoothOutlineMesh(Mesh src) {
    Mesh out = { 0 };
    if (src.vertexCount <= 0 || src.vertices == NULL || src.normals == NULL) {
        return out;
    }

    out.vertexCount = src.vertexCount;
    out.triangleCount = src.triangleCount;

    out.vertices = (float *)MemAlloc((unsigned int)(out.vertexCount * 3) * sizeof(float));
    out.normals  = (float *)MemAlloc((unsigned int)(out.vertexCount * 3) * sizeof(float));
    memcpy(out.vertices, src.vertices, (size_t)(out.vertexCount * 3) * sizeof(float));

    if (src.indices != NULL) {
        out.indices = (unsigned short *)MemAlloc((unsigned int)(out.triangleCount * 3) * sizeof(unsigned short));
        memcpy(out.indices, src.indices, (size_t)(out.triangleCount * 3) * sizeof(unsigned short));
    }

    for (int i = 0; i < out.vertexCount; i++) {
        Vector3 pi = { src.vertices[i*3], src.vertices[i*3 + 1], src.vertices[i*3 + 2] };
        Vector3 uniqueNormals[64];
        int uniqueCount = 0;

        for (int j = 0; j < out.vertexCount; j++) {
            Vector3 pj = { src.vertices[j*3], src.vertices[j*3 + 1], src.vertices[j*3 + 2] };
            if (Vector3DistanceSqr(pi, pj) < 1e-6f) {
                Vector3 rawN = { src.normals[j*3], src.normals[j*3 + 1], src.normals[j*3 + 2] };
                if (Vector3LengthSqr(rawN) < 1e-8f) continue;

                Vector3 nj = Vector3Normalize(rawN);
                bool duplicate = false;
                for (int k = 0; k < uniqueCount; k++) {
                    if (Vector3DotProduct(uniqueNormals[k], nj) > 0.999f) {
                        duplicate = true;
                        break;
                    }
                }
                if (!duplicate && uniqueCount < 64) {
                    uniqueNormals[uniqueCount++] = nj;
                }
            }
        }

        Vector3 avg = { 0.0f, 0.0f, 0.0f };
        for (int k = 0; k < uniqueCount; k++) {
            avg = Vector3Add(avg, uniqueNormals[k]);
        }

        if (Vector3LengthSqr(avg) > 1e-8f) {
            avg = Vector3Normalize(avg);
        } else {
            avg = Vector3Normalize((Vector3){
                src.normals[i*3], src.normals[i*3 + 1], src.normals[i*3 + 2]
            });
        }

        out.normals[i*3]     = avg.x;
        out.normals[i*3 + 1] = avg.y;
        out.normals[i*3 + 2] = avg.z;
    }

    UploadMesh(&out, false);
    return out;
}

Model SkiShadersCreateSmoothOutlineModel(Mesh src) {
    Mesh smooth = SkiShadersCreateSmoothOutlineMesh(src);
    return LoadModelFromMesh(smooth);
}

bool SkiShadersReload(SkiShaderBundle *b, const SkiPaths *paths, Shader defaultShader) {
    char shadowVS[SKI_PATH_MAX], shadowFS[SKI_PATH_MAX];
    char skyVS[SKI_PATH_MAX],    skyFS[SKI_PATH_MAX];
    char toonVS[SKI_PATH_MAX],   toonFS[SKI_PATH_MAX];
    char outVS[SKI_PATH_MAX],    outFS[SKI_PATH_MAX];

    bool resolved = SkiPathsResolveShader(paths, "shadow_depth.vs", shadowVS, sizeof(shadowVS))
                 && SkiPathsResolveShader(paths, "shadow_depth.fs", shadowFS, sizeof(shadowFS))
                 && SkiPathsResolveShader(paths, "sky.vs",          skyVS,    sizeof(skyVS))
                 && SkiPathsResolveShader(paths, "sky.fs",          skyFS,    sizeof(skyFS))
                 && SkiPathsResolveShader(paths, "toon.vs",         toonVS,   sizeof(toonVS))
                 && SkiPathsResolveShader(paths, "toon.fs",         toonFS,   sizeof(toonFS))
                 && SkiPathsResolveShader(paths, "outline.vs",      outVS,    sizeof(outVS))
                 && SkiPathsResolveShader(paths, "outline.fs",      outFS,    sizeof(outFS));

    if (!resolved) {
        TraceLog(LOG_ERROR, "SKI: Missing one or more shader files in shaders/");
        return false;
    }

    Shader nextShadow  = LoadShader(shadowVS, shadowFS);
    Shader nextSky     = LoadShader(skyVS,    skyFS);
    Shader nextToon    = LoadShader(toonVS,   toonFS);
    Shader nextOutline = LoadShader(outVS,    outFS);

    bool ok = IsCustomShaderCompiled(nextShadow, defaultShader)
           && IsCustomShaderCompiled(nextSky, defaultShader)
           && IsCustomShaderCompiled(nextToon, defaultShader)
           && IsCustomShaderCompiled(nextOutline, defaultShader);

    if (!ok) {
        if (IsCustomShaderCompiled(nextShadow, defaultShader))  UnloadShader(nextShadow);
        if (IsCustomShaderCompiled(nextSky, defaultShader))     UnloadShader(nextSky);
        if (IsCustomShaderCompiled(nextToon, defaultShader))    UnloadShader(nextToon);
        if (IsCustomShaderCompiled(nextOutline, defaultShader)) UnloadShader(nextOutline);
        return false;
    }

    if (b->loaded) {
        SkiShadersUnload(b);
    }

    b->shadowDepth = nextShadow;
    b->sky         = nextSky;
    b->toon        = nextToon;
    b->outline     = nextOutline;
    b->loaded      = true;

    b->toon.locs[SHADER_LOC_MATRIX_NORMAL] = GetShaderLocation(b->toon, "matNormal");
    b->toon.locs[SHADER_LOC_MAP_DIFFUSE]   = GetShaderLocation(b->toon, "texture0");

    BindSkinningLocations(&b->shadowDepth, &b->shadowUseSkinLoc);
    BindSkinningLocations(&b->toon,        &b->toonUseSkinLoc);
    BindSkinningLocations(&b->outline,     &b->outUseSkinLoc);

    int plPosLoc = GetShaderLocation(b->toon, "pointLightPosRadius");
    if (plPosLoc < 0) plPosLoc = GetShaderLocation(b->toon, "pointLightPosRadius[0]");
    int plColLoc = GetShaderLocation(b->toon, "pointLightColorInt");
    if (plColLoc < 0) plColLoc = GetShaderLocation(b->toon, "pointLightColorInt[0]");

    b->toonLoc = (SkiToonUniforms){
        .lightDir            = GetShaderLocation(b->toon, "lightDir"),
        .sunColor            = GetShaderLocation(b->toon, "sunColor"),
        .horizonColor        = GetShaderLocation(b->toon, "horizonColor"),
        .groundBounceColor   = GetShaderLocation(b->toon, "groundBounceColor"),
        .viewPos             = GetShaderLocation(b->toon, "viewPos"),
        .time                = GetShaderLocation(b->toon, "time"),
        .fogStart            = GetShaderLocation(b->toon, "fogStart"),
        .fogDensity          = GetShaderLocation(b->toon, "fogDensity"),
        .fogEnabled          = GetShaderLocation(b->toon, "fogEnabled"),
        .specStrength        = GetShaderLocation(b->toon, "specStrength"),
        .specShininess       = GetShaderLocation(b->toon, "specShininess"),
        .rimStrength         = GetShaderLocation(b->toon, "rimStrength"),
        .styleMode           = GetShaderLocation(b->toon, "styleMode"),
        .isGround            = GetShaderLocation(b->toon, "isGround"),
        .cloudsEnabled       = GetShaderLocation(b->toon, "cloudsEnabled"),
        .emissiveStrength    = GetShaderLocation(b->toon, "emissiveStrength"),
        .hitFlash            = GetShaderLocation(b->toon, "hitFlash"),
        .hitFlashColor       = GetShaderLocation(b->toon, "hitFlashColor"),
        .windSway            = GetShaderLocation(b->toon, "windSway"),
        .pointLightCount     = GetShaderLocation(b->toon, "pointLightCount"),
        .pointLightPosRadius = plPosLoc,
        .pointLightColorInt  = plColLoc,
        .lightVP             = GetShaderLocation(b->toon, "lightVP"),
        .shadowMap           = GetShaderLocation(b->toon, "shadowMap"),
        .toonRamp            = GetShaderLocation(b->toon, "toonRamp")
    };

    b->skyLoc = (SkiSkyUniforms){
        .lightDir      = GetShaderLocation(b->sky, "lightDir"),
        .horizonColor  = GetShaderLocation(b->sky, "horizonColor"),
        .midSkyColor   = GetShaderLocation(b->sky, "midSkyColor"),
        .zenithColor   = GetShaderLocation(b->sky, "zenithColor"),
        .time          = GetShaderLocation(b->sky, "time"),
        .cloudsEnabled = GetShaderLocation(b->sky, "cloudsEnabled")
    };

    b->outLoc = (SkiOutlineUniforms){
        .viewPos      = GetShaderLocation(b->outline, "viewPos"),
        .lightDir     = GetShaderLocation(b->outline, "lightDir"),
        .horizonColor = GetShaderLocation(b->outline, "horizonColor"),
        .fogStart     = GetShaderLocation(b->outline, "fogStart"),
        .fogDensity   = GetShaderLocation(b->outline, "fogDensity"),
        .fogEnabled   = GetShaderLocation(b->outline, "fogEnabled"),
        .outlineWidth = GetShaderLocation(b->outline, "outlineWidth"),
        .outlineColor = GetShaderLocation(b->outline, "outlineColor"),
        .time         = GetShaderLocation(b->outline, "time"),
        .windSway     = GetShaderLocation(b->outline, "windSway")
    };

    // Upload daytime default uniforms (overridden dynamically by EnvState in Step 4)
    float sunColor[3]          = { 1.06f, 1.02f, 0.92f };
    float horizonColor[3]      = { 0.76f, 0.90f, 0.98f };
    float midSkyColor[3]       = { 0.44f, 0.76f, 0.96f };
    float zenithColor[3]       = { 0.19f, 0.50f, 0.87f };
    float groundBounceColor[3] = { 0.32f, 0.58f, 0.28f };
    float outlineColor[3]      = { 0.08f, 0.09f, 0.15f };
    float outlineWidth         = 0.0038f;
    float fogStart             = 20.0f;
    float fogDensity           = 0.036f;
    int fogEnabled             = 1;
    int shadowSlot             = SKI_SHADOW_MAP_SLOT;
    int rampSlot               = SKI_TOON_RAMP_SLOT;

    SetShaderValue(b->toon, b->toonLoc.sunColor, sunColor, SHADER_UNIFORM_VEC3);
    SetShaderValue(b->toon, b->toonLoc.horizonColor, horizonColor, SHADER_UNIFORM_VEC3);
    SetShaderValue(b->toon, b->toonLoc.groundBounceColor, groundBounceColor, SHADER_UNIFORM_VEC3);
    SetShaderValue(b->toon, b->toonLoc.fogStart, &fogStart, SHADER_UNIFORM_FLOAT);
    SetShaderValue(b->toon, b->toonLoc.fogDensity, &fogDensity, SHADER_UNIFORM_FLOAT);
    SetShaderValue(b->toon, b->toonLoc.fogEnabled, &fogEnabled, SHADER_UNIFORM_INT);
    SetShaderValue(b->toon, b->toonLoc.shadowMap, &shadowSlot, SHADER_UNIFORM_INT);
    SetShaderValue(b->toon, b->toonLoc.toonRamp, &rampSlot, SHADER_UNIFORM_INT);
    int zeroLights = 0;
    if (b->toonLoc.pointLightCount >= 0) {
        SetShaderValue(b->toon, b->toonLoc.pointLightCount, &zeroLights, SHADER_UNIFORM_INT);
    }
    SkiShadersSetEntityFx(b, 0.0f, 0.0f, (Vector3){ 1.0f, 1.0f, 1.0f });
    SkiShadersSetWindSway(b, 0.0f);
    SkiShadersSetUseSkinning(b, 0);

    SetShaderValue(b->sky, b->skyLoc.horizonColor, horizonColor, SHADER_UNIFORM_VEC3);
    SetShaderValue(b->sky, b->skyLoc.midSkyColor, midSkyColor, SHADER_UNIFORM_VEC3);
    SetShaderValue(b->sky, b->skyLoc.zenithColor, zenithColor, SHADER_UNIFORM_VEC3);

    SetShaderValue(b->outline, b->outLoc.horizonColor, horizonColor, SHADER_UNIFORM_VEC3);
    SetShaderValue(b->outline, b->outLoc.fogStart, &fogStart, SHADER_UNIFORM_FLOAT);
    SetShaderValue(b->outline, b->outLoc.fogDensity, &fogDensity, SHADER_UNIFORM_FLOAT);
    SetShaderValue(b->outline, b->outLoc.fogEnabled, &fogEnabled, SHADER_UNIFORM_INT);
    SetShaderValue(b->outline, b->outLoc.outlineWidth, &outlineWidth, SHADER_UNIFORM_FLOAT);
    SetShaderValue(b->outline, b->outLoc.outlineColor, outlineColor, SHADER_UNIFORM_VEC3);

    TraceLog(LOG_INFO, "SKI: Shaders loaded cleanly (toon: %s)", toonFS);
    return true;
}

void SkiShadersUnload(SkiShaderBundle *b) {
    if (!b->loaded) return;
    UnloadShader(b->shadowDepth);
    UnloadShader(b->sky);
    UnloadShader(b->toon);
    UnloadShader(b->outline);
    b->loaded = false;
}

void SkiShadersSetMaterialFinish(const SkiShaderBundle *b,
                                 float specStrength, float specShininess,
                                 float rimStrength, int isGround) {
    SetShaderValue(b->toon, b->toonLoc.specStrength, &specStrength, SHADER_UNIFORM_FLOAT);
    SetShaderValue(b->toon, b->toonLoc.specShininess, &specShininess, SHADER_UNIFORM_FLOAT);
    SetShaderValue(b->toon, b->toonLoc.rimStrength, &rimStrength, SHADER_UNIFORM_FLOAT);
    SetShaderValue(b->toon, b->toonLoc.isGround, &isGround, SHADER_UNIFORM_INT);
}

void SkiShadersSetEntityFx(const SkiShaderBundle *b,
                           float emissiveStrength, float hitFlash, Vector3 hitFlashColor) {
    if (!b || !b->loaded) return;
    if (b->toonLoc.emissiveStrength >= 0) {
        SetShaderValue(b->toon, b->toonLoc.emissiveStrength, &emissiveStrength, SHADER_UNIFORM_FLOAT);
    }
    if (b->toonLoc.hitFlash >= 0) {
        SetShaderValue(b->toon, b->toonLoc.hitFlash, &hitFlash, SHADER_UNIFORM_FLOAT);
    }
    if (b->toonLoc.hitFlashColor >= 0) {
        SetShaderValue(b->toon, b->toonLoc.hitFlashColor, &hitFlashColor, SHADER_UNIFORM_VEC3);
    }
}

void SkiShadersSetWindSway(const SkiShaderBundle *b, float windSway) {
    if (!b || !b->loaded) return;
    if (b->toonLoc.windSway >= 0) {
        SetShaderValue(b->toon, b->toonLoc.windSway, &windSway, SHADER_UNIFORM_FLOAT);
    }
    if (b->outLoc.windSway >= 0) {
        SetShaderValue(b->outline, b->outLoc.windSway, &windSway, SHADER_UNIFORM_FLOAT);
    }
}

void SkiShadersSetUseSkinning(const SkiShaderBundle *b, int useSkinning) {
    if (!b || !b->loaded) return;
    if (b->shadowUseSkinLoc >= 0) {
        SetShaderValue(b->shadowDepth, b->shadowUseSkinLoc, &useSkinning, SHADER_UNIFORM_INT);
    }
    if (b->toonUseSkinLoc >= 0) {
        SetShaderValue(b->toon, b->toonUseSkinLoc, &useSkinning, SHADER_UNIFORM_INT);
    }
    if (b->outUseSkinLoc >= 0) {
        SetShaderValue(b->outline, b->outUseSkinLoc, &useSkinning, SHADER_UNIFORM_INT);
    }
}

void SkiShadersBindExtraTextures(RenderTexture2D shadowMap, Texture2D toonRamp) {
    rlActiveTextureSlot(SKI_SHADOW_MAP_SLOT);
    rlEnableTexture(shadowMap.depth.id);
    rlActiveTextureSlot(SKI_TOON_RAMP_SLOT);
    rlEnableTexture(toonRamp.id);
    rlActiveTextureSlot(0);
}

void SkiShadersUnbindExtraTextures(void) {
    rlActiveTextureSlot(SKI_SHADOW_MAP_SLOT);
    rlDisableTexture();
    rlActiveTextureSlot(SKI_TOON_RAMP_SLOT);
    rlDisableTexture();
    rlActiveTextureSlot(0);
}