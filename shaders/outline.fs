#version 330

in vec3 fragPosition;

uniform vec4 colDiffuse;
uniform vec3 outlineColor;
uniform vec3 viewPos;
uniform vec3 lightDir;
uniform vec3 horizonColor;

uniform float fogStart;
uniform float fogDensity;
uniform int fogEnabled;

out vec4 finalColor;

void main() {
    vec3 color = mix(outlineColor, colDiffuse.rgb * 0.22, 0.35);

    if (fogEnabled == 1) {
        vec3 viewToFrag = fragPosition - viewPos;
        float dist = length(viewToFrag);
        vec3 viewDir = (dist > 0.0001) ? (viewToFrag / dist) : vec3(0.0, 0.0, 1.0);

        float fogFactor = 1.0 - exp(-pow(max(dist - fogStart, 0.0) * fogDensity, 2.0));
        float sunScatter = pow(max(dot(viewDir, normalize(lightDir)), 0.0), 6.0);
        vec3 fogCol = mix(horizonColor, vec3(1.0, 0.96, 0.86), sunScatter * 0.35);
        color = mix(color, fogCol, clamp(fogFactor, 0.0, 1.0));
    }

    finalColor = vec4(color, 1.0);
}