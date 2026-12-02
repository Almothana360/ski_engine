#version 330

in vec3 vertexPosition;
in vec3 vertexNormal;

uniform mat4 mvp;
uniform mat4 matModel;
uniform vec3 viewPos;
uniform float outlineWidth;
uniform float time;
uniform float windSway;

out vec3 fragPosition;

void main() {
    vec3 localPos = vertexPosition;
    if (windSway > 0.0001) {
        vec3 objOrigin = vec3(matModel[3][0], matModel[3][1], matModel[3][2]);
        float phase = objOrigin.x * 0.37 + objOrigin.z * 0.53;
        float heightWeight = clamp(max(localPos.y, 0.0) * 0.45, 0.0, 2.5);
        float gust = sin(time * 2.1 + phase + localPos.y * 0.7) * 0.70
                   + sin(time * 4.7 + phase * 1.9 + localPos.x * 2.1) * 0.30;
        float sway = gust * windSway * heightWeight;
        localPos.x += sway;
        localPos.z += sway * 0.45;
    }

    vec4 worldPos = matModel * vec4(localPos, 1.0);
    fragPosition = worldPos.xyz;

    float dist = length(viewPos - worldPos.xyz);
    // Taper outline thickness smoothly at high RTS zoom distances so armies stay crisp
    float distFade = 1.0 - smoothstep(26.0, 68.0, dist);
    float scale = outlineWidth * clamp(dist, 2.0, 28.0) * distFade;
    vec3 extrudedPos = localPos + normalize(vertexNormal) * scale;

    gl_Position = mvp * vec4(extrudedPos, 1.0);
}