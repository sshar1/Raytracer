# SharedTypes.h Reference

`SharedTypes.h` defines the data structures shared between the C++ host (`MetalRenderer.mm`, `main.cpp`) and the Metal shader (`raytracing.metal`). It uses `__METAL_VERSION__` to switch between `simd_float3` (C++) and `float3` (MSL).

---

## MaterialType

```c
enum MaterialType : unsigned int {
    MATERIAL_LAMBERTIAN = 0,  // Diffuse / Lambertian
    MATERIAL_METAL      = 1,  // Specular metal with fuzz
    MATERIAL_DIELECTRIC = 2,  // Glass / dielectric (Snell's law + Schlick)
};
```

---

## GPUMaterial

```c
struct GPUMaterial {
    packed_float3_t albedo;         // Base color
    float           fuzz;           // Metal only: roughness [0, 1]
    float           refractionIndex;// Dielectric only: IOR (e.g. 1.5 for glass)
    unsigned int    type;           // MaterialType enum
    float           _pad0, _pad1;  // Alignment padding
};
```

---

## GPUSphere

```c
struct GPUSphere {
    packed_float3_t center;         // World-space center
    float           radius;
    unsigned int    materialIndex;  // Index into the materials buffer
    unsigned int    _pad0, _pad1, _pad2;
};
```

---

## GPUCameraParams

Precomputed on the CPU in `main.cpp` (mirrors `Camera::initialize()`) and uploaded once per render.

```c
struct GPUCameraParams {
    packed_float3_t center;         // Camera origin
    float           defocusAngle;   // Degrees; <= 0 disables DOF
    packed_float3_t pixel00_loc;    // World position of top-left pixel center
    packed_float3_t pixel_delta_u;  // Per-pixel step rightward
    packed_float3_t pixel_delta_v;  // Per-pixel step downward
    packed_float3_t defocusDiscU;   // Defocus disk horizontal radius vector
    packed_float3_t defocusDiscV;   // Defocus disk vertical radius vector
    unsigned int    imageWidth;
    unsigned int    imageHeight;
    unsigned int    samplesPerPixel;
    unsigned int    maxDepth;
};
```
