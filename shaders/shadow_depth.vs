#version 330

#define MAX_BONE_NUM 128

in vec3 vertexPosition;
in vec2 vertexTexCoord;
in vec4 vertexBoneIds;
in vec4 vertexBoneWeights;

uniform mat4 mvp;
uniform int useSkinning;
uniform mat4 boneMatrices[MAX_BONE_NUM];

out vec2 fragTexCoord;

void main() {
    vec3 localPos = vertexPosition;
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
            localPos = (skinMat * vec4(localPos, 1.0)).xyz;
        }
    }
    fragTexCoord = vertexTexCoord;
    gl_Position  = mvp * vec4(localPos, 1.0);
}