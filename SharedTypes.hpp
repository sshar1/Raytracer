//
// SharedTypes.hpp
// Shared struct definitions for CPU (C++) and GPU (Metal Shading Language).
// All vectors use float4/simd_float4 for guaranteed 16-byte alignment.
//

#ifndef SHARED_TYPES_HPP
#define SHARED_TYPES_HPP

#ifdef __METAL_VERSION__
#include <metal_stdlib>
using namespace metal;
typedef float4 vec4_t;
#else
#include <simd/simd.h>
typedef simd_float4 vec4_t;
#endif

// ─── Material ────────────────────────────────────────────────────────

enum MaterialType : unsigned int {
    MATERIAL_LAMBERTIAN = 0,
    MATERIAL_METAL      = 1,
    MATERIAL_DIELECTRIC = 2,
};

struct GPUMaterial {
    vec4_t       albedo;           // xyz = albedo, w = fuzz
    float        refractionIndex;
    unsigned int type;             // MaterialType
    unsigned int _reserved[2];
};  // 32 bytes

// ─── Hittable (tagged union) ─────────────────────────────────────────

enum HittableType : unsigned int {
    HITTABLE_SPHERE = 0,
    // Future: HITTABLE_QUAD, HITTABLE_TRIANGLE, etc.
};

struct GPUHittable {
    vec4_t       center1;          // xyz = center, w = radius
    vec4_t       center2;          // xyz = center, w = 0
    unsigned int type;             // HittableType
    unsigned int _reserved[3];
    GPUMaterial  material;
};  // 64 bytes

// ─── Camera ──────────────────────────────────────────────────────────

struct GPUCameraParams {
    vec4_t       center;           // xyz = lookFrom, w = defocusAngle
    vec4_t       pixel00_loc;      // xyz (w unused)
    vec4_t       pixel_delta_u;    // xyz (w unused)
    vec4_t       pixel_delta_v;    // xyz (w unused)
    vec4_t       defocusDiscU;     // xyz (w unused)
    vec4_t       defocusDiscV;     // xyz (w unused)
    unsigned int imageWidth;
    unsigned int imageHeight;
    unsigned int samplesPerPixel;
    unsigned int maxDepth;
};  // 112 bytes, zero padding

#endif // SHARED_TYPES_HPP
