# Metal GPU Raytracer

## Overview

All raytracing logic runs as a Metal compute shader on the GPU. The CPU is only used for scene setup and PPM output. The project is **pure C++** — no Objective-C++ — using Apple's [metal-cpp](https://developer.apple.com/metal/cpp/) header-only library.

## Project Structure

```
├── main.cpp              # Scene setup, camera params, PPM output
├── MetalRenderer.hpp     # C++ interface (pImpl pattern)
├── MetalRenderer.cpp     # Pure C++ Metal host code (metal-cpp)
├── SharedTypes.hpp       # GPU/CPU shared structs
├── raytracing.metal      # Metal compute shader
├── CMakeLists.txt        # CXX-only build
├── metal-cpp/            # Apple's header-only C++ Metal wrappers
└── docs/                 # Documentation
```

## Build & Run

```bash
cmake -B cmake-build-metal -DCMAKE_BUILD_TYPE=Release
cmake --build cmake-build-metal
./cmake-build-metal/RaytracingOneWeekend > image.ppm
```

Requires macOS with Metal support. Only Xcode Command Line Tools needed — the Metal shader is compiled at runtime via `MTL::Device::newLibrary()`.

## Architecture

```
CPU (main.cpp)
  ├─ Build scene → std::vector<GPUSphere>, std::vector<GPUMaterial>
  ├─ Compute camera → GPUCameraParams
  └─ MetalRenderer::render()
       ├─ newLibrary() (compile raytracing.metal at runtime)
       ├─ Alloc MTL::Buffer (spheres, materials, camera, output)
       ├─ dispatchThreads() (1 thread per pixel)
       ├─ waitUntilCompleted()
       └─ return std::vector<float> (RGB, gamma-corrected)
            └─ CPU writes PPM to stdout
```

## Key Design Decisions

- **Pure C++ via metal-cpp**: No Objective-C++ needed. Uses `MTL::Device*`, `NS::AutoreleasePool`, explicit `retain()`/`release()`.
- **Runtime shader compilation**: `.metal` source compiled at runtime — no `xcrun metal` build step needed.
- **Iterative ray bouncing**: Replaces recursive `ray_color` (MSL has no recursion).
- **GPU PRNG (PCG hash)**: Per-pixel/per-sample seeded. Deterministic, but pixel values differ from CPU version.

## Parameters

| Parameter | Default | Notes |
|-----------|---------|-------|
| `imageWidth` | 1200 | Image width in pixels |
| `samplesPerPixel` | 500 | Higher = less noise, longer render |
| `maxDepth` | 50 | Max ray bounces |
| `vfov` | 20° | Vertical field of view |
| `defocusAngle` | 0.6° | Depth of field |
| `focusDistance` | 10.0 | Focus plane distance |
