#version 330

in vec3 fragDir;

uniform vec3 lightDir;
uniform vec3 horizonColor;
uniform vec3 midSkyColor;
uniform vec3 zenithColor;
uniform float time;
uniform int cloudsEnabled;

out vec4 finalColor;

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

void main() {
    vec3 dir = normalize(fragDir);
    vec3 L = normalize(lightDir);

    // Smooth vertical daytime sky gradient (matches horizon fog color at y = 0)
    float h = clamp(dir.y, 0.0, 1.0);
    vec3 sky = mix(horizonColor, midSkyColor, smoothstep(0.0, 0.35, h));
    sky = mix(sky, zenithColor, smoothstep(0.28, 0.92, h));

    // Soft atmospheric scatter + crisp cartoon sun disk aligned to directional light
    float sunCos = max(dot(dir, L), 0.0);
    sky += vec3(1.0, 0.93, 0.74) * pow(sunCos, 10.0) * 0.28;
    sky += vec3(1.0, 0.97, 0.85) * smoothstep(0.990, 0.997, sunCos) * 0.45;
    float sunDisk = smoothstep(0.9972, 0.9982, sunCos);
    sky = mix(sky, vec3(1.0, 0.99, 0.92), sunDisk);

    // Stylized drifting cel-shaded clouds across the upper sky dome
    if (cloudsEnabled == 1 && dir.y > 0.02) {
        vec2 domeUV = dir.xz / (dir.y + 0.16);
        float c1 = valueNoise(domeUV * 1.45 + vec2(time * 0.045, time * 0.018));
        float c2 = valueNoise(domeUV * 3.10 - vec2(time * 0.022, time * 0.032));
        float c3 = valueNoise(domeUV * 6.20 + vec2(time * 0.015, -time * 0.020));
        float density = c1 * 0.58 + c2 * 0.28 + c3 * 0.14;

        float horizonFade = smoothstep(0.02, 0.22, dir.y);
        float cloudShape = smoothstep(0.55, 0.61, density) * horizonFade;

        // Two-tone sunlit top + cool sky-blue cloud belly
        float cloudShade = smoothstep(0.57, 0.72, density + sunCos * 0.12);
        vec3 cloudCol = mix(vec3(0.78, 0.88, 0.97), vec3(1.0, 0.99, 0.96), cloudShade);

        sky = mix(sky, cloudCol, cloudShape * 0.92);
    }

    finalColor = vec4(clamp(sky, 0.0, 1.0), 1.0);
}