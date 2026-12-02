#version 330

in vec3 vertexPosition;
in vec2 vertexTexCoord;
in vec3 vertexNormal;
in vec4 vertexColor;

uniform mat4 mvp;
uniform mat4 matModel;
uniform mat4 matNormal;
uniform float time;
uniform float windSway;

out vec3 fragPosition;
out vec3 fragNormal;
out vec2 fragTexCoord;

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
    fragNormal   = normalize(mat3(matNormal) * vertexNormal);
    fragTexCoord = vertexTexCoord;
    gl_Position  = mvp * vec4(localPos, 1.0);
}