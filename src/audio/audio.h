#ifndef SKI_AUDIO_H
#define SKI_AUDIO_H

#include "raylib.h"
#include "core/handles.h"
#include "core/paths.h"
#include <stdbool.h>
#include <stdint.h>

#define SKI_MAX_SOUNDS    128
#define SKI_SOUND_VOICES  8   // 1 primary + 7 aliases per sound for overlapping swarm SFX
#define SKI_MAX_LOOPS     16

typedef enum SkiAudioScope {
    SKI_AUDIO_SCOPE_SCENE = 0,
    SKI_AUDIO_SCOPE_PERSISTENT
} SkiAudioScope;

typedef struct SkiPlayOpts {
    float volume;       // 0.0 - 1.0 (<= 0 defaults to 1.0)
    float pitch;        // Base pitch multiplier (<= 0 defaults to 1.0)
    float pitch_jitter; // +/- random pitch offset (e.g. 0.08)
    float min_dist;     // 3D full-volume radius (<= 0 defaults to 4.0)
    float max_dist;     // 3D silence radius (<= 0 defaults to 42.0)
} SkiPlayOpts;

typedef struct SkiSoundSlot {
    bool occupied;
    uint16_t generation;
    SkiAudioScope scope;
    int ref_count;
    char key[SKI_PATH_MAX];

    Sound source;
    Sound aliases[SKI_SOUND_VOICES - 1];
    int alias_count;
    int next_voice;
} SkiSoundSlot;

typedef struct SkiLoopSlot {
    bool occupied;
    uint16_t generation;
    uint16_t sound_index;
    SkiAudioScope scope;

    Sound voice;
    bool has_voice;
    bool is_3d;
    Vector3 pos;
    float min_dist;
    float max_dist;
    float volume;
    float pitch;
} SkiLoopSlot;

typedef struct SkiMusicDeck {
    bool loaded;
    bool playing;
    bool paused;
    bool loop;
    float base_volume;   // Per-track volume (0.0 - 1.0)
    float fade_weight;   // Crossfade envelope (0.0 - 1.0)
    float fade_speed;    // Envelope change per second (+fade in, -fade out)
    Music stream;
    char path[SKI_PATH_MAX];
} SkiMusicDeck;

typedef struct SkiAudio {
    bool headless;
    bool device_ready;
    const SkiPaths *paths;

    float master_volume;
    float sfx_volume;

    // 3D listener state (synced to active render camera each frame)
    Vector3 listener_pos;
    Vector3 listener_right;

    SkiSoundSlot sounds[SKI_MAX_SOUNDS];
    SkiLoopSlot loops[SKI_MAX_LOOPS];
    int active_sound_count;
    int active_loop_count;

    float music_volume;
    SkiMusicDeck music[2];   // Dual decks for seamless crossfading
    int active_music_deck;
} SkiAudio;

// Lifecycle
SkiAudio SkiAudioInit(const SkiPaths *paths, bool headless);
void SkiAudioShutdown(SkiAudio *audio);

// Per-frame listener sync & loop maintenance
void SkiAudioSetListener(SkiAudio *audio, Camera3D camera);
void SkiAudioUpdate(SkiAudio *audio, float dt);

// Volume controls
void SkiAudioSetMasterVolume(SkiAudio *audio, float volume);
void SkiAudioSetSfxVolume(SkiAudio *audio, float volume);

// Cached sound loading & scoped cleanup
SkiSoundId SkiAudioLoadSound(SkiAudio *audio, const char *rel_path, SkiAudioScope scope);
bool SkiAudioIsSoundValid(const SkiAudio *audio, SkiSoundId id);
bool SkiAudioUnloadSound(SkiAudio *audio, SkiSoundId id);
void SkiAudioUnloadScope(SkiAudio *audio, SkiAudioScope scope);
void SkiAudioUnloadAll(SkiAudio *audio);

// One-shot playback (2D and 3D attenuated/panned)
SkiPlayOpts SkiAudioDefaultPlayOpts(void);
bool SkiAudioPlay(SkiAudio *audio, SkiSoundId id, SkiPlayOpts opts);
bool SkiAudioPlay3D(SkiAudio *audio, SkiSoundId id, Vector3 pos, SkiPlayOpts opts);

// Looping ambient/effect playback
SkiLoopId SkiAudioPlayLoop(SkiAudio *audio, SkiSoundId id, float volume, float pitch);
SkiLoopId SkiAudioPlayLoop3D(SkiAudio *audio, SkiSoundId id, Vector3 pos,
                             float volume, float pitch, float min_dist, float max_dist);
bool SkiAudioSetLoopVolume(SkiAudio *audio, SkiLoopId id, float volume);
bool SkiAudioSetLoopPosition(SkiAudio *audio, SkiLoopId id, Vector3 pos);
bool SkiAudioIsLoopValid(const SkiAudio *audio, SkiLoopId id);
bool SkiAudioStopLoop(SkiAudio *audio, SkiLoopId id);
void SkiAudioStopAllLoops(SkiAudio *audio);

// Streaming background music (separate bus from SFX, with crossfade support)
void SkiAudioSetMusicVolume(SkiAudio *audio, float volume);
bool SkiAudioPlayMusic(SkiAudio *audio, const char *rel_path, float volume, bool loop, float fade_sec);
void SkiAudioStopMusic(SkiAudio *audio, float fade_sec);
void SkiAudioPauseMusic(SkiAudio *audio, bool paused);
bool SkiAudioIsMusicPlaying(const SkiAudio *audio);
const char *SkiAudioGetMusicPath(const SkiAudio *audio);

#endif