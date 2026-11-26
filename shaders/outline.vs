#version 330

in vec3 vertexPosition;
in vec3 vertexNormal;

uniform mat4 mvp;
uniform mat4 matModel;
uniform vec3 viewPos;
uniform float outlineWidth;

out vec3 fragPosition;

void main() {
    vec4 worldPos = matModel * vec4(vertexPosition, 1.0);
    fragPosition = worldPos.xyz;

    float dist = length(viewPos - worldPos.xyz);
    float scale = outlineWidth * clamp(dist, 2.0, 40.0);
    vec3 extrudedPos = vertexPosition + normalize(vertexNormal) * scale;

    gl_Position = mvp * vec4(extrudedPos, 1.0);
}