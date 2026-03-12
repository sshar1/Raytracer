//
// MetalRenderer.hpp
// C++ interface for Metal GPU raytracing.
//

#pragma once

#include <vector>

#include "SharedTypes.hpp"

class MetalRenderer {
public:
    MetalRenderer();
    ~MetalRenderer();

    // Non-copyable
    MetalRenderer(const MetalRenderer&) = delete;
    MetalRenderer& operator=(const MetalRenderer&) = delete;

    // Render the scene and return RGB float data (3 floats per pixel,
    // gamma-corrected). Pixel order: row-major, top-to-bottom, left-to-right.
    std::vector<float> render(
        const std::vector<GPUHittable>& hittables,
        const GPUCameraParams& camera
    );

private:
    struct Impl;
    Impl* pImpl;
};
