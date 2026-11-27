#include "audio/audio.h"
#include "raymath.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static bool ResolveAudioPath(const SkiPaths *paths, const char *rel_path, char *out_buf, size_t out_size) {
    if (!paths || !rel_path || rel_path[0] == '\0') return false;

    if (SkiPathsResolveGame(paths, rel_path, out_buf, out_size) && FileExists(out_buf)) {
        return true;
    }
    if (SkiPathsResolveEngine(paths, rel_path, out_buf, out_size) && FileExists(out_buf)) {
        return true;
    }
    if (FileExists(rel_path)) {
        snprintf(out_buf, out_size, "%s", rel_path);
        return true;
    }

    out_buf[0] = '\0';
    return false;
}

static float RandRangef(float lo, float hi) {
    return lo + ((float)rand() / (float)RAND_MAX) * (hi - lo);
}

static SkiSoundSlot *LookupSound(SkiAudio *audio, SkiSoundId id) {
    if (!audio || !SKI_HANDLE_VALID(id)) return NULL;
    uint16_t idx = SkiHandleIndex(id.raw);
    uint16_t gen = SkiHandleGen(id.raw);
    if (idx >= SKI_MAX_SOUNDS) return NULL;

    SkiSoundSlot *s = &audio->sounds[idx];
    if (!s->occupied || s->generation != gen) return NULL;
    return s;
}

static const SkiSoundSlot *LookupSoundConst(const SkiAudio *audio, SkiSoundId id) {
    if (!audio || !SKI_HANDLE_VALID(id)) return NULL;
    uint16_t idx = SkiHandleIndex(id.raw);
    uint16_t gen = SkiHandleGen(id.raw);
    if (idx >= SKI_MAX_SOUNDS) return NULL;

    const SkiSoundSlot *s = &audio->sounds[idx];
    if (!s->occupied || s->generation != gen) return NULL;
    return s;
}

static SkiLoopSlot *LookupLoop(SkiAudio *audio, SkiLoopId id) {
    if (!audio || !SKI_HANDLE_VALID(id)) return NULL;
    uint16_t idx = SkiHandleIndex(id.raw);
    uint16_t gen = SkiHandleGen(id.raw);
    if (idx >= SKI_MAX_LOOPS) return NULL;

    SkiLoopSlot *l = &audio->loops[idx];
    if (!l->occupied || l->generation != gen) return NULL;
    return l;
}

static void Compute3DSpatial(const SkiAudio *audio, Vector3 pos, float min_dist, float max_dist,
                             float *out_gain, float *out_pan) {
    if (min_dist <= 0.0f) min_dist = 4.0f;
    if (max_dist <= min_dist) max_dist = min_dist + 38.0f;

    Vector3 delta = Vector3Subtract(pos, audio->listener_pos);
    float dist = Vector3Length(delta);

    if (dist <= min_dist) {
        *out_gain = 1.0f;
    } else if (dist >= max_dist) {
        *out_gain = 0.0f;
    } else {
        float t = 1.0f - (dist - min_dist) / (max_dist - min_dist);
        *out_gain = t * t; // Smooth quadratic distance rolloff
    }

    if (dist > 0.001f) {
        Vector3 dir = Vector3Scale(delta, 1.0f / dist);
        float side = Vector3DotProduct(dir, audio->listener_right);
        // raylib SetSoundPan: 0.5 = center, 0.0 = full right, 1.0 = full left
        *out_pan = Clamp(0.5f - side * 0.42f, 0.08f, 0.92f);
    } else {
        *out_pan = 0.5f;
    }
}

static void ReleaseLoopSlot(SkiAudio *audio, SkiLoopSlot *loop) {
    if (!loop || !loop->occupied) return;

    if (audio->device_ready && loop->has_voice) {
        StopSound(loop->voice);
        UnloadSoundAlias(loop->voice);
        loop->has_voice = false;
    }

    audio->active_loop_count--;
    uint16_t next_gen = SkiHandleNextGen(loop->generation);
    memset(loop, 0, sizeof(*loop));
    loop->generation = next_gen;
}

static void ReleaseSoundSlot(SkiAudio *audio, uint16_t idx) {
    SkiSoundSlot *s = &audio->sounds[idx];
    if (!s->occupied) return;

    // Must stop & release any loop aliases referencing this sound before unloading source buffer
    for (int i = 0; i < SKI_MAX_LOOPS; i++) {
        if (audio->loops[i].occupied && audio->loops[i].sound_index == idx) {
            ReleaseLoopSlot(audio, &audio->loops[i]);
        }
    }

    if (audio->device_ready) {
        for (int v = 0; v < s->alias_count; v++) {
            StopSound(s->aliases[v]);
            UnloadSoundAlias(s->aliases[v]);
        }
        StopSound(s->source);
        UnloadSound(s->source);
    }

    audio->active_sound_count--;
    uint16_t next_gen = SkiHandleNextGen(s->generation);
    memset(s, 0, sizeof(*s));
    s->generation = next_gen;
}

static Sound *PickVoice(SkiSoundSlot *s) {
    int total = 1 + s->alias_count;
    int pick = s->next_voice % total;
    s->next_voice = (s->next_voice + 1) % total;
    return (pick == 0) ? &s->source : &s->aliases[pick - 1];
}

static void RefreshLoopMixing(const SkiAudio *audio, SkiLoopSlot *loop) {
    if (!audio->device_ready || !loop->has_voice) return;

    float gain = 1.0f;
    float pan  = 0.5f;
    if (loop->is_3d) {
        Compute3DSpatial(audio, loop->pos, loop->min_dist, loop->max_dist, &gain, &pan);
    }

    float final_vol = Clamp(loop->volume * audio->sfx_volume * gain, 0.0f, 1.0f);
    SetSoundVolume(loop->voice, final_vol);
    SetSoundPitch(loop->voice, Clamp(loop->pitch, 0.25f, 3.0f));
    SetSoundPan(loop->voice, pan);
}

static void UnloadMusicDeck(SkiAudio *audio, SkiMusicDeck *deck) {
    if (!deck || !deck->loaded) return;
    if (audio && audio->device_ready) {
        StopMusicStream(deck->stream);
        UnloadMusicStream(deck->stream);
    }
    memset(deck, 0, sizeof(*deck));
}

static void RefreshMusicDeckVolume(const SkiAudio *audio, SkiMusicDeck *deck) {
    if (!audio || !audio->device_ready || !deck || !deck->loaded) return;
    float vol = Clamp(deck->base_volume * deck->fade_weight * audio->music_volume, 0.0f, 1.0f);
    SetMusicVolume(deck->stream, vol);
}

SkiAudio SkiAudioInit(const SkiPaths *paths, bool headless) {
    SkiAudio audio = { 0 };
    audio.headless       = headless;
    audio.paths          = paths;
    audio.master_volume  = 1.0f;
    audio.sfx_volume     = 1.0f;
    audio.music_volume = 1.0f;
    audio.listener_pos   = (Vector3){ 0.0f, 0.0f, 0.0f };
    audio.listener_right = (Vector3){ 1.0f, 0.0f, 0.0f };

    for (int i = 0; i < SKI_MAX_SOUNDS; i++) audio.sounds[i].generation = 1;
    for (int i = 0; i < SKI_MAX_LOOPS; i++)  audio.loops[i].generation  = 1;

    if (!headless) {
        InitAudioDevice();
        audio.device_ready = IsAudioDeviceReady();
        if (audio.device_ready) {
            SetMasterVolume(audio.master_volume);
            TraceLog(LOG_INFO, "SKI AUDIO: Audio device initialized");
        } else {
            TraceLog(LOG_WARNING, "SKI AUDIO: Audio device unavailable (running muted)");
        }
    }

    return audio;
}

void SkiAudioShutdown(SkiAudio *audio) {
    if (!audio) return;
    SkiAudioUnloadAll(audio);
    if (!audio->headless && audio->device_ready) {
        CloseAudioDevice();
        audio->device_ready = false;
    }
}

void SkiAudioSetListener(SkiAudio *audio, Camera3D camera) {
    if (!audio) return;
    audio->listener_pos = camera.position;

    Vector3 fwd = Vector3Subtract(camera.target, camera.position);
    if (Vector3LengthSqr(fwd) > 1e-6f) {
        Vector3 right = Vector3CrossProduct(Vector3Normalize(fwd), camera.up);
        if (Vector3LengthSqr(right) > 1e-6f) {
            audio->listener_right = Vector3Normalize(right);
            return;
        }
    }
    audio->listener_right = (Vector3){ 1.0f, 0.0f, 0.0f };
}

void SkiAudioUpdate(SkiAudio *audio, float dt) {
    if (!audio) return;

    // 1. Pump streaming music decks & crossfade envelopes
    for (int i = 0; i < 2; i++) {
        SkiMusicDeck *deck = &audio->music[i];
        if (!deck->loaded) continue;

        if (audio->device_ready && deck->playing && !deck->paused) {
            UpdateMusicStream(deck->stream);
        }

        if (!deck->paused && deck->fade_speed != 0.0f) {
            deck->fade_weight += deck->fade_speed * dt;
            if (deck->fade_speed > 0.0f && deck->fade_weight >= 1.0f) {
                deck->fade_weight = 1.0f;
                deck->fade_speed  = 0.0f;
            } else if (deck->fade_speed < 0.0f && deck->fade_weight <= 0.0f) {
                UnloadMusicDeck(audio, deck);
                continue;
            }
        }

        RefreshMusicDeckVolume(audio, deck);

        if (audio->device_ready && deck->playing && !deck->paused && !deck->loop) {
            if (!IsMusicStreamPlaying(deck->stream)) {
                deck->playing = false;
            }
        }
    }

    if (!audio->device_ready) return;

    // 2. Pump 3D/2D looping SFX aliases
    for (int i = 0; i < SKI_MAX_LOOPS; i++) {
        SkiLoopSlot *loop = &audio->loops[i];
        if (!loop->occupied || !loop->has_voice) continue;

        RefreshLoopMixing(audio, loop);
        if (loop->volume > 0.001f && !IsSoundPlaying(loop->voice)) {
            PlaySound(loop->voice);
        }
    }
}

void SkiAudioSetMasterVolume(SkiAudio *audio, float volume) {
    if (!audio) return;
    audio->master_volume = Clamp(volume, 0.0f, 1.0f);
    if (audio->device_ready) {
        SetMasterVolume(audio->master_volume);
    }
}

void SkiAudioSetSfxVolume(SkiAudio *audio, float volume) {
    if (!audio) return;
    audio->sfx_volume = Clamp(volume, 0.0f, 1.0f);
    for (int i = 0; i < SKI_MAX_LOOPS; i++) {
        if (audio->loops[i].occupied) {
            RefreshLoopMixing(audio, &audio->loops[i]);
        }
    }
}

SkiSoundId SkiAudioLoadSound(SkiAudio *audio, const char *rel_path, SkiAudioScope scope) {
    if (!audio || !rel_path || rel_path[0] == '\0') return SKI_INVALID_SOUND;

    // Reuse already-loaded sound by normalized relative key
    for (int i = 0; i < SKI_MAX_SOUNDS; i++) {
        SkiSoundSlot *s = &audio->sounds[i];
        if (s->occupied && strcmp(s->key, rel_path) == 0) {
            if (scope == SKI_AUDIO_SCOPE_PERSISTENT) {
                s->scope = SKI_AUDIO_SCOPE_PERSISTENT;
            }
            s->ref_count++;
            return (SkiSoundId){ SkiHandlePack((uint16_t)i, s->generation) };
        }
    }

    char full_path[SKI_PATH_MAX];
    if (!ResolveAudioPath(audio->paths, rel_path, full_path, sizeof(full_path))) {
        TraceLog(LOG_WARNING, "SKI AUDIO: Sound file not found: %s", rel_path);
        return SKI_INVALID_SOUND;
    }

    int idx = -1;
    for (int i = 0; i < SKI_MAX_SOUNDS; i++) {
        if (!audio->sounds[i].occupied) {
            idx = i;
            break;
        }
    }
    if (idx < 0) {
        TraceLog(LOG_ERROR, "SKI AUDIO: Sound cache full (%d max)", SKI_MAX_SOUNDS);
        return SKI_INVALID_SOUND;
    }

    SkiSoundSlot *slot = &audio->sounds[idx];
    uint16_t gen = slot->generation;
    memset(slot, 0, sizeof(*slot));
    slot->generation = gen;
    slot->scope      = scope;
    slot->ref_count  = 1;
    snprintf(slot->key, sizeof(slot->key), "%s", rel_path);

    if (audio->device_ready) {
        Sound src = LoadSound(full_path);
        if (src.frameCount == 0) {
            TraceLog(LOG_WARNING, "SKI AUDIO: Failed to decode sound: %s", full_path);
            return SKI_INVALID_SOUND;
        }
        slot->source = src;
        slot->alias_count = SKI_SOUND_VOICES - 1;
        for (int v = 0; v < slot->alias_count; v++) {
            slot->aliases[v] = LoadSoundAlias(slot->source);
        }
    }

    slot->occupied = true;
    audio->active_sound_count++;
    TraceLog(LOG_INFO, "SKI AUDIO: Loaded sound '%s' (%d voices)", rel_path, SKI_SOUND_VOICES);
    return (SkiSoundId){ SkiHandlePack((uint16_t)idx, gen) };
}

bool SkiAudioIsSoundValid(const SkiAudio *audio, SkiSoundId id) {
    return LookupSoundConst(audio, id) != NULL;
}

bool SkiAudioUnloadSound(SkiAudio *audio, SkiSoundId id) {
    SkiSoundSlot *s = LookupSound(audio, id);
    if (!s) return false;
    ReleaseSoundSlot(audio, SkiHandleIndex(id.raw));
    return true;
}

void SkiAudioUnloadScope(SkiAudio *audio, SkiAudioScope scope) {
    if (!audio) return;
    for (int i = 0; i < SKI_MAX_LOOPS; i++) {
        if (audio->loops[i].occupied && audio->loops[i].scope == scope) {
            ReleaseLoopSlot(audio, &audio->loops[i]);
        }
    }
    for (int i = 0; i < SKI_MAX_SOUNDS; i++) {
        if (audio->sounds[i].occupied && audio->sounds[i].scope == scope) {
            ReleaseSoundSlot(audio, (uint16_t)i);
        }
    }
}

void SkiAudioUnloadAll(SkiAudio *audio) {
    if (!audio) return;
    SkiAudioStopMusic(audio, 0.0f);
    SkiAudioStopAllLoops(audio);
    for (int i = 0; i < SKI_MAX_SOUNDS; i++) {
        if (audio->sounds[i].occupied) {
            ReleaseSoundSlot(audio, (uint16_t)i);
        }
    }
}

SkiPlayOpts SkiAudioDefaultPlayOpts(void) {
    return (SkiPlayOpts){
        .volume       = 1.0f,
        .pitch        = 1.0f,
        .pitch_jitter = 0.0f,
        .min_dist     = 4.0f,
        .max_dist     = 42.0f
    };
}

bool SkiAudioPlay(SkiAudio *audio, SkiSoundId id, SkiPlayOpts opts) {
    SkiSoundSlot *s = LookupSound(audio, id);
    if (!s) return false;
    if (!audio->device_ready) return true;

    float vol   = (opts.volume > 0.0f) ? opts.volume : 1.0f;
    float pitch = (opts.pitch > 0.0f)  ? opts.pitch  : 1.0f;
    if (opts.pitch_jitter > 0.0f) {
        pitch += RandRangef(-opts.pitch_jitter, opts.pitch_jitter);
    }

    Sound *voice = PickVoice(s);
    SetSoundVolume(*voice, Clamp(vol * audio->sfx_volume, 0.0f, 1.0f));
    SetSoundPitch(*voice, Clamp(pitch, 0.25f, 3.0f));
    SetSoundPan(*voice, 0.5f);
    PlaySound(*voice);
    return true;
}

bool SkiAudioPlay3D(SkiAudio *audio, SkiSoundId id, Vector3 pos, SkiPlayOpts opts) {
    SkiSoundSlot *s = LookupSound(audio, id);
    if (!s) return false;
    if (!audio->device_ready) return true;

    float gain = 1.0f;
    float pan  = 0.5f;
    Compute3DSpatial(audio, pos, opts.min_dist, opts.max_dist, &gain, &pan);
    if (gain <= 0.005f) return true; // Culled beyond max_dist

    float vol   = (opts.volume > 0.0f) ? opts.volume : 1.0f;
    float pitch = (opts.pitch > 0.0f)  ? opts.pitch  : 1.0f;
    if (opts.pitch_jitter > 0.0f) {
        pitch += RandRangef(-opts.pitch_jitter, opts.pitch_jitter);
    }

    Sound *voice = PickVoice(s);
    SetSoundVolume(*voice, Clamp(vol * audio->sfx_volume * gain, 0.0f, 1.0f));
    SetSoundPitch(*voice, Clamp(pitch, 0.25f, 3.0f));
    SetSoundPan(*voice, pan);
    PlaySound(*voice);
    return true;
}

static SkiLoopId StartLoopInternal(SkiAudio *audio, SkiSoundId id, bool is_3d, Vector3 pos,
                                   float volume, float pitch, float min_dist, float max_dist) {
    SkiSoundSlot *s = LookupSound(audio, id);
    if (!s) return SKI_INVALID_LOOP;

    int idx = -1;
    for (int i = 0; i < SKI_MAX_LOOPS; i++) {
        if (!audio->loops[i].occupied) {
            idx = i;
            break;
        }
    }
    if (idx < 0) {
        TraceLog(LOG_WARNING, "SKI AUDIO: Max active loops reached (%d)", SKI_MAX_LOOPS);
        return SKI_INVALID_LOOP;
    }

    SkiLoopSlot *loop = &audio->loops[idx];
    uint16_t gen = loop->generation;
    memset(loop, 0, sizeof(*loop));
    loop->occupied    = true;
    loop->generation  = gen;
    loop->sound_index = SkiHandleIndex(id.raw);
    loop->scope       = s->scope;
    loop->is_3d       = is_3d;
    loop->pos         = pos;
    loop->min_dist    = (min_dist > 0.0f) ? min_dist : 4.0f;
    loop->max_dist    = (max_dist > loop->min_dist) ? max_dist : (loop->min_dist + 38.0f);
    loop->volume      = Clamp(volume, 0.0f, 1.0f);
    loop->pitch       = (pitch > 0.0f) ? pitch : 1.0f;

    if (audio->device_ready) {
        loop->voice     = LoadSoundAlias(s->source);
        loop->has_voice = true;
        RefreshLoopMixing(audio, loop);
        if (loop->volume > 0.001f) {
            PlaySound(loop->voice);
        }
    }

    audio->active_loop_count++;
    return (SkiLoopId){ SkiHandlePack((uint16_t)idx, gen) };
}

SkiLoopId SkiAudioPlayLoop(SkiAudio *audio, SkiSoundId id, float volume, float pitch) {
    return StartLoopInternal(audio, id, false, (Vector3){ 0.0f, 0.0f, 0.0f }, volume, pitch, 0.0f, 0.0f);
}

SkiLoopId SkiAudioPlayLoop3D(SkiAudio *audio, SkiSoundId id, Vector3 pos,
                             float volume, float pitch, float min_dist, float max_dist) {
    return StartLoopInternal(audio, id, true, pos, volume, pitch, min_dist, max_dist);
}

bool SkiAudioSetLoopVolume(SkiAudio *audio, SkiLoopId id, float volume) {
    SkiLoopSlot *loop = LookupLoop(audio, id);
    if (!loop) return false;
    loop->volume = Clamp(volume, 0.0f, 1.0f);
    RefreshLoopMixing(audio, loop);
    return true;
}

bool SkiAudioSetLoopPosition(SkiAudio *audio, SkiLoopId id, Vector3 pos) {
    SkiLoopSlot *loop = LookupLoop(audio, id);
    if (!loop) return false;
    loop->pos = pos;
    RefreshLoopMixing(audio, loop);
    return true;
}

bool SkiAudioIsLoopValid(const SkiAudio *audio, SkiLoopId id) {
    if (!audio || !SKI_HANDLE_VALID(id)) return false;
    uint16_t idx = SkiHandleIndex(id.raw);
    uint16_t gen = SkiHandleGen(id.raw);
    if (idx >= SKI_MAX_LOOPS) return false;
    return audio->loops[idx].occupied && audio->loops[idx].generation == gen;
}

bool SkiAudioStopLoop(SkiAudio *audio, SkiLoopId id) {
    SkiLoopSlot *loop = LookupLoop(audio, id);
    if (!loop) return false;
    ReleaseLoopSlot(audio, loop);
    return true;
}

void SkiAudioStopAllLoops(SkiAudio *audio) {
    if (!audio) return;
    for (int i = 0; i < SKI_MAX_LOOPS; i++) {
        if (audio->loops[i].occupied) {
            ReleaseLoopSlot(audio, &audio->loops[i]);
        }
    }
}

void SkiAudioSetMusicVolume(SkiAudio *audio, float volume) {
    if (!audio) return;
    audio->music_volume = Clamp(volume, 0.0f, 1.0f);
    for (int i = 0; i < 2; i++) {
        if (audio->music[i].loaded) {
            RefreshMusicDeckVolume(audio, &audio->music[i]);
        }
    }
}

bool SkiAudioPlayMusic(SkiAudio *audio, const char *rel_path, float volume, bool loop, float fade_sec) {
    if (!audio || !rel_path || rel_path[0] == '\0') return false;
    if (fade_sec < 0.0f) fade_sec = 0.0f;
    volume = Clamp(volume, 0.0f, 1.0f);

    // If the active deck is already playing this track, smoothly retarget volume/loop
    SkiMusicDeck *cur = &audio->music[audio->active_music_deck];
    if (cur->loaded && strcmp(cur->path, rel_path) == 0) {
        cur->base_volume = volume;
        cur->loop = loop;
        if (audio->device_ready) cur->stream.looping = loop;
        if (cur->paused) SkiAudioPauseMusic(audio, false);

        if (fade_sec > 0.01f && cur->fade_weight < 1.0f) {
            cur->fade_speed = (1.0f - cur->fade_weight) / fade_sec;
        } else {
            cur->fade_weight = 1.0f;
            cur->fade_speed  = 0.0f;
        }
        if (audio->device_ready && !cur->playing) {
            PlayMusicStream(cur->stream);
            cur->playing = true;
        }
        RefreshMusicDeckVolume(audio, cur);
        return true;
    }

    char full_path[SKI_PATH_MAX];
    if (!ResolveAudioPath(audio->paths, rel_path, full_path, sizeof(full_path))) {
        TraceLog(LOG_WARNING, "SKI AUDIO: Music file not found: %s", rel_path);
        return false;
    }

    int next_idx = (fade_sec > 0.01f && cur->loaded) ? (1 - audio->active_music_deck) : 0;
    if (fade_sec <= 0.01f) {
        UnloadMusicDeck(audio, &audio->music[0]);
        UnloadMusicDeck(audio, &audio->music[1]);
    } else {
        // Fade out the old active deck and prepare the alternate deck
        if (cur->loaded) {
            cur->fade_speed = -(cur->fade_weight > 0.01f ? cur->fade_weight : 1.0f) / fade_sec;
        }
        UnloadMusicDeck(audio, &audio->music[next_idx]);
    }

    SkiMusicDeck *next = &audio->music[next_idx];
    if (audio->device_ready) {
        Music m = LoadMusicStream(full_path);
        if (m.frameCount == 0) {
            TraceLog(LOG_WARNING, "SKI AUDIO: Failed to open music stream: %s", full_path);
            return false;
        }
        m.looping = loop;
        next->stream = m;
    }

    next->loaded      = true;
    next->playing     = true;
    next->paused      = false;
    next->loop        = loop;
    next->base_volume = volume;
    next->fade_weight = (fade_sec > 0.01f) ? 0.0f : 1.0f;
    next->fade_speed  = (fade_sec > 0.01f) ? (1.0f / fade_sec) : 0.0f;
    snprintf(next->path, sizeof(next->path), "%s", rel_path);
    audio->active_music_deck = next_idx;

    if (audio->device_ready) {
        RefreshMusicDeckVolume(audio, next);
        PlayMusicStream(next->stream);
    }

    TraceLog(LOG_INFO, "SKI AUDIO: Streaming music '%s' (loop=%d, fade=%.2fs)", rel_path, loop ? 1 : 0, fade_sec);
    return true;
}

void SkiAudioStopMusic(SkiAudio *audio, float fade_sec) {
    if (!audio) return;
    for (int i = 0; i < 2; i++) {
        SkiMusicDeck *deck = &audio->music[i];
        if (!deck->loaded) continue;

        if (fade_sec > 0.01f && !deck->paused) {
            deck->fade_speed = -(deck->fade_weight > 0.01f ? deck->fade_weight : 1.0f) / fade_sec;
        } else {
            UnloadMusicDeck(audio, deck);
        }
    }
}

void SkiAudioPauseMusic(SkiAudio *audio, bool paused) {
    if (!audio) return;
    for (int i = 0; i < 2; i++) {
        SkiMusicDeck *deck = &audio->music[i];
        if (!deck->loaded) continue;

        deck->paused = paused;
        if (audio->device_ready) {
            if (paused) PauseMusicStream(deck->stream);
            else        ResumeMusicStream(deck->stream);
        }
    }
}

bool SkiAudioIsMusicPlaying(const SkiAudio *audio) {
    if (!audio) return false;
    const SkiMusicDeck *cur = &audio->music[audio->active_music_deck];
    return cur->loaded && cur->playing && !cur->paused && (cur->fade_speed >= 0.0f);
}

const char *SkiAudioGetMusicPath(const SkiAudio *audio) {
    if (!audio) return NULL;
    const SkiMusicDeck *cur = &audio->music[audio->active_music_deck];
    return (cur->loaded && cur->path[0] != '\0') ? cur->path : NULL;
}