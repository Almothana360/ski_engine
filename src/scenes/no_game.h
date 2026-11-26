#ifndef SKI_NO_GAME_H
#define SKI_NO_GAME_H

#include "raylib.h"
#include "core/paths.h"
#include "render/shaders.h"
#include "render/env.h"
#include "render/particles.h"
#include <stdbool.h>

#define SKI_NOGAME_MODEL_COUNT 7

typedef struct SkiNoGameScene {
    bool headless;
    bool loaded;

    Camera3D camera;
    bool free_camera;
    bool spin_objects;
    bool show_hud;
    float spin_time;
    int active_preset;

    Model models[SKI_NOGAME_MODEL_COUNT];         // [0] Ground, [1..6] Showcase shapes
    Model outline_models[SKI_NOGAME_MODEL_COUNT]; // [1..6] Welded smooth-normal outline hulls
    Texture2D checker_tex;
    Shader default_shader;
} SkiNoGameScene;

SkiNoGameScene SkiNoGameInit(const SkiShaderBundle *shaders, Shader defaultShader,
                             SkiEnv *env, SkiParticleSystem *particles, bool headless);
void SkiNoGameBindShaders(SkiNoGameScene *scene, const SkiShaderBundle *shaders);
void SkiNoGameUpdate(SkiNoGameScene *scene, SkiEnv *env, SkiParticleSystem *particles, float dt);

Camera3D SkiNoGameGetRenderCamera(const SkiNoGameScene *scene, const SkiParticleSystem *particles);
Vector3 SkiNoGameGetShadowFocus(const SkiNoGameScene *scene);

void SkiNoGameDrawShadowPass(SkiNoGameScene *scene, const SkiShaderBundle *shaders);
void SkiNoGameDrawMainPass(SkiNoGameScene *scene, const SkiShaderBundle *shaders, const SkiEnv *env);
void SkiNoGameDrawHUD(const SkiNoGameScene *scene, const SkiPaths *paths,
                      const SkiEnv *env, const SkiParticleSystem *particles);

void SkiNoGameUnload(SkiNoGameScene *scene);

#endif