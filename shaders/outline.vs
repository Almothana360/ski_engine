#version 330

#define MAX_BONE_NUM 128

in vec3 vertexPosition;
in vec3 vertexNormal;
in vec4 vertexBoneIds;
in vec4 vertexBoneWeights;

uniform mat4 mvp;
uniform mat4 matModel;
uniform vec3 viewPos;
uniform float outlineWidth;
uniform float time;
uniform float windSway;
uniform int useSkinning;
uniform mat4 boneMatrices[MAX_BONE_NUM];

out vec3 fragPosition;

void main() {
    vec3 localPos  = vertexPosition;
    vec3 localNorm = vertexNormal;

    if (useSkinning == 1) {
        int b0 = clamp(int(vertexBoneIds.x), 0, MAX_BONE_NUM - 1);
        int b1 = clamp(int(vertexBoneIds.y), 0, MAX_BONE_NUM - 1);
        int b2 = clamp(int(vertexBoneIds.z), 0, MAX_BONE_NUM - 1);
        int b3 = clamp(int(vertexBoneIds.w), 0, MAX_BONE_NUM - 1);
        vec4 w = vertexBoneWeights;
        float wSum = w.x + w.y + w.z + w.w;
        if (wSum > 0.0001) {
            w /= wSum;
            mat4 skinMat = w.x * boneMatrices[b0]
                         + w.y * boneMatrices[b1]
                         + w.z * boneMatrices[b2]
                         + w.w * boneMatrices[b3];
            localPos  = (skinMat * vec4(localPos, 1.0)).xyz;
            localNorm = normalize(mat3(skinMat) * localNorm);
        }
    }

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
    float distFade = 1.0 - smoothstep(26.0, 64.0, dist);
    float scale = outlineWidth * clamp(dist, 2.0, 26.0) * distFade;
    vec3 extrudedPos = localPos + normalize(localNorm) * scale;

    gl_Position = mvp * vec4(extrudedPos, 1.0);
}