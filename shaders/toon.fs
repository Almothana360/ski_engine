#version 330

in vec3 fragPosition;
in vec3 fragNormal;
in vec2 fragTexCoord;

uniform sampler2D texture0;
uniform vec4 colDiffuse;

uniform vec3 lightDir;
uniform vec3 sunColor;
uniform vec3 horizonColor;
uniform vec3 groundBounceColor;
uniform vec3 viewPos;
uniform float time;

// Fog controls
uniform float fogStart;
uniform float fogDensity;
uniform int fogEnabled;

// Material finish & stylized mode controls
uniform float specStrength;
uniform float specShininess;
uniform float rimStrength;
uniform int styleMode;     // 0 = Clean Cel, 1 = Comic Hatching, 2 = Halftone Dots
uniform int isGround;      // 1 = procedural macro-meadow grass + slope rock
uniform int cloudsEnabled; // 1 = drifting cloud shadows

// Per-entity combat VFX
uniform float emissiveStrength;
uniform float hitFlash;
uniform vec3 hitFlashColor;

// Dynamic cel-shaded point lights (projectiles, muzzle flashes, explosions)
#define MAX_POINT_LIGHTS 12
uniform int pointLightCount;
uniform vec4 pointLightPosRadius[MAX_POINT_LIGHTS]; // xyz = world pos, w = radius
uniform vec4 pointLightColorInt[MAX_POINT_LIGHTS];  // rgb = color, a = intensity

// Directional shadow map & 1D hue-shifted toon LUT
uniform mat4 lightVP;
uniform sampler2D shadowMap;
uniform sampler2D toonRamp;

out vec4 finalColor;

const vec2 POISSON_DISK[12] = vec2[](
    vec2(-0.326212, -0.405810),
    vec2(-0.840144, -0.073580),
    vec2(-0.695914,  0.457137),
    vec2(-0.203345,  0.620716),
    vec2( 0.962340, -0.194983),
    vec2( 0.473434, -0.480026),
    vec2( 0.519456,  0.767022),
    vec2( 0.185461, -0.893124),
    vec2( 0.507431,  0.064425),
    vec2( 0.896420,  0.412458),
    vec2(-0.321940, -0.932615),
    vec2(-0.791559, -0.597710)
);

float toonStep(float edge, float value) {
    float fw = max(fwidth(value), 0.0005);
    return smoothstep(edge - fw, edge + fw, value);
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float calcShadow(vec3 worldPos, vec3 N, float NdotL) {
    vec4 lightSpacePos = lightVP * vec4(worldPos + N * 0.015, 1.0);
    vec3 projCoords = lightSpacePos.xyz / lightSpacePos.w;
    projCoords = projCoords * 0.5 + 0.5;

    if (projCoords.x <= 0.0 || projCoords.x >= 1.0 ||
        projCoords.y <= 0.0 || projCoords.y >= 1.0 ||
        projCoords.z <= 0.0 || projCoords.z >= 1.0) {
        return 0.0;
    }

    float currentDepth = projCoords.z;
    float bias = max(0.0020 * (1.0 - max(NdotL, 0.0)), 0.0005);

    vec2 texelSize = 1.0 / vec2(textureSize(shadowMap, 0));
    float pcf = 0.0;
    for (int i = 0; i < 12; i++) {
        float mapDepth = texture(shadowMap, projCoords.xy + POISSON_DISK[i] * texelSize * 1.45).r;
        pcf += (currentDepth - bias > mapDepth) ? 1.0 : 0.0;
    }
    pcf /= 12.0;

    return smoothstep(0.35, 0.65, pcf);
}

float calcCloudShadow(vec3 worldPos, vec3 L) {
    vec2 uv = worldPos.xz + L.xz * ((20.0 - worldPos.y) / max(L.y, 0.25));
    float c1 = valueNoise(uv * 0.068 + vec2(time * 0.060, time * 0.024));
    float c2 = valueNoise(uv * 0.145 - vec2(time * 0.032, time * 0.044));
    return smoothstep(0.58, 0.72, c1 * 0.70 + c2 * 0.30);
}

void main() {
    vec4 texel = texture(texture0, fragTexCoord);
    // Crisp cutout for foliage leaf cards (untextured primitives/smoke have texel.a == 1.0)
    if (texel.a < 0.5) discard;
    float outAlpha = texel.a * colDiffuse.a;
    if (outAlpha < 0.05) discard;

    vec3 N = normalize(fragNormal);
    vec3 L = normalize(lightDir);
    vec3 viewToFrag = fragPosition - viewPos;
    float dist = length(viewToFrag);
    vec3 viewDir = (dist > 0.0001) ? (viewToFrag / dist) : vec3(0.0, 0.0, 1.0);
    vec3 V = -viewDir;

    // Multiply model albedo texture with tint (untextured primitives get 1x1 white automatically)
    vec3 baseColor = texel.rgb * colDiffuse.rgb;
    if (isGround == 1) {
        // Multi-scale macro-meadow + fine grass patches for large RTS battlefields
        float macroN = valueNoise(fragPosition.xz * 0.045) * 0.65
                     + valueNoise(fragPosition.xz * 0.115 + vec2(17.3, -9.1)) * 0.35;
        float fineN  = valueNoise(fragPosition.xz * 0.34) * 0.70
                     + valueNoise(fragPosition.xz * 1.05) * 0.30;

        float macroBand  = toonStep(0.48, macroN);
        float grassPatch = toonStep(0.50, fineN);

        vec3 lushTone = baseColor * mix(0.92, 1.05, grassPatch);
        vec3 dryTone  = mix(baseColor, vec3(0.46, 0.44, 0.30), 0.24) * mix(0.93, 1.04, grassPatch);
        vec3 meadow   = mix(lushTone, dryTone, macroBand * 0.65);

        // Slope-based rock/cliff exposure on steeper hillsides
        float slope     = 1.0 - clamp(N.y, 0.0, 1.0);
        float rockNoise = valueNoise(fragPosition.xz * 0.28 + vec2(4.2, 11.7));
        float rockMask  = smoothstep(0.14, 0.28, slope + (rockNoise - 0.5) * 0.07);
        float rockBand  = toonStep(0.46, valueNoise(fragPosition.xz * 0.55));
        vec3 rockColor  = mix(vec3(0.36, 0.35, 0.33), vec3(0.48, 0.45, 0.41), rockBand);

        baseColor = mix(meadow, rockColor, rockMask);
    }

    float NdotL = dot(N, L);
    float shadow = (NdotL > 0.0) ? calcShadow(fragPosition, N, NdotL) : 0.0;
    float cloudShadow = (cloudsEnabled == 1) ? calcCloudShadow(fragPosition, L) : 0.0;
    float litFactor = (1.0 - shadow) * (1.0 - cloudShadow * 0.52);

    // 1. Hue-shifted 1D LUT ramp (RGB = lighting tint, A = stepped diffuse level)
    float rampU = clamp((NdotL + 0.10) / 1.10, 0.0, 1.0) * litFactor;
    vec4 rampSample = texture(toonRamp, vec2(rampU, 0.5));
    float diffuse = rampSample.a;

    vec3 color = baseColor * rampSample.rgb;

    // 2. Ground bounce light on shaded undersides of objects
    if (isGround == 0) {
        float bounceMask = max(-N.y, 0.0) * (1.0 - diffuse);
        color += groundBounceColor * baseColor * bounceMask * 0.48;
    }

    // 3. Screen-space comic hatching or halftone dots in shadow & terminator bands
    if (styleMode == 1 && diffuse < 0.45) {
        vec2 p = gl_FragCoord.xy;
        float diag1 = (p.x + p.y) * 0.70710678;
        float diag2 = (p.x - p.y) * 0.70710678;

        float dist1 = abs(fract(diag1 / 7.0) - 0.5) * 7.0;
        float hatch = 1.0 - smoothstep(0.55, 1.25, dist1);

        if (diffuse < 0.15 && isGround == 0) {
            float dist2 = abs(fract(diag2 / 7.0) - 0.5) * 7.0;
            float hatch2 = 1.0 - smoothstep(0.55, 1.25, dist2);
            hatch = max(hatch, hatch2 * 0.75);
        }

        float inkStrength = (isGround == 1) ? 0.20 : 0.32;
        color = mix(color, vec3(0.08, 0.10, 0.18), hatch * inkStrength);
    } else if (styleMode == 2 && diffuse < 0.45) {
        vec2 rotP = mat2(0.866025, -0.5, 0.5, 0.866025) * gl_FragCoord.xy;
        float cellSize = 7.0;
        vec2 cellPos = (fract(rotP / cellSize) - 0.5) * cellSize;

        float radiusPx = mix(2.15, 1.20, clamp(diffuse / 0.45, 0.0, 1.0));
        float dotMask = 1.0 - smoothstep(radiusPx - 0.55, radiusPx + 0.55, length(cellPos));

        float dotStrength = (isGround == 1) ? 0.22 : 0.36;
        color = mix(color, vec3(0.08, 0.10, 0.18), dotMask * dotStrength);
    }

    // 4. Crisp specular highlight (suppressed inside object and cloud shadows)
    if (specStrength > 0.0) {
        vec3 H = normalize(L + V);
        float NdotH = max(dot(N, H), 0.0);
        float litMask = smoothstep(0.30, 0.60, NdotL) * (1.0 - shadow) * (1.0 - cloudShadow * 0.85);
        float specRaw = pow(NdotH, specShininess) * litMask;
        float specBand = toonStep(0.50, specRaw);
        color += sunColor * specBand * specStrength;
    }

    // 5. Dual Fresnel rims: warm sun rim on sunlit side + cool sky rim on shadow side
    if (rimStrength > 0.0) {
        float fresnel = 1.0 - max(dot(V, N), 0.0);

        float litRimRaw = fresnel * smoothstep(0.05, 0.50, NdotL) * litFactor;
        float litRimBand = toonStep(0.72, litRimRaw);
        color += sunColor * litRimBand * rimStrength;

        float shadowRimRaw = fresnel * (1.0 - smoothstep(-0.15, 0.25, NdotL));
        float shadowRimBand = toonStep(0.76, shadowRimRaw);
        color += vec3(0.58, 0.80, 1.0) * shadowRimBand * (rimStrength * 0.55);
    }

    // 6. Dynamic 2-band cel point lights (projectiles, flashes, explosions)
    if (pointLightCount > 0) {
        vec3 pointAccum = vec3(0.0);
        int pCount = min(pointLightCount, MAX_POINT_LIGHTS);
        for (int i = 0; i < pCount; i++) {
            vec3 toLight = pointLightPosRadius[i].xyz - fragPosition;
            float pDist = length(toLight);
            float pRad = max(pointLightPosRadius[i].w, 0.001);
            if (pDist < pRad) {
                float att = 1.0 - (pDist / pRad);
                att = att * att;
                float celAtt = smoothstep(0.06, 0.11, att) * 0.42
                             + smoothstep(0.38, 0.46, att) * 0.58;
                vec3 pDir = toLight / max(pDist, 0.0001);
                float pNdotL = (isGround == 1)
                    ? clamp(dot(N, pDir) * 0.65 + 0.35, 0.35, 1.0)
                    : clamp(dot(N, pDir) * 0.70 + 0.30, 0.20, 1.0);
                pointAccum += pointLightColorInt[i].rgb * (pointLightColorInt[i].a * celAtt * pNdotL);
            }
        }
        pointAccum = pointAccum / (vec3(1.0) + pointAccum * 0.90);
        color += baseColor * pointAccum * 0.80;
    }

    // 7. Per-entity emissive boost (keeps bolts, blades & crystals glowing in shadow/night)
    if (emissiveStrength > 0.001) {
        vec3 glowCol = baseColor * (1.0 + emissiveStrength * 0.45);
        color = mix(color, glowCol, clamp(emissiveStrength, 0.0, 1.0));
    }

    // 8. Post-lighting arcade hit-frame flash (pure flash even in deep shadow)
    if (hitFlash > 0.001) {
        color = mix(color, hitFlashColor, clamp(hitFlash, 0.0, 1.0));
    }

    // 9. Aerial daytime distance fog seamlessly blending distant ground into horizon sky
    if (fogEnabled == 1) {
        float fogFactor = 1.0 - exp(-pow(max(dist - fogStart, 0.0) * fogDensity, 2.0));
        float sunScatter = pow(max(dot(viewDir, L), 0.0), 6.0);
        vec3 fogCol = mix(horizonColor, vec3(1.0, 0.96, 0.86), sunScatter * 0.35);
        color = mix(color, fogCol, clamp(fogFactor, 0.0, 1.0));
    }

    finalColor = vec4(clamp(color, 0.0, 1.0), outAlpha);
}