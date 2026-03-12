//
// MetalRenderer.cpp
// Pure C++ implementation of Metal GPU raytracing host code using metal-cpp.
// Compiles Metal shader at runtime from source file.
//

#define NS_PRIVATE_IMPLEMENTATION
#define MTL_PRIVATE_IMPLEMENTATION

#include "MetalRenderer.hpp"
#include "SharedTypes.hpp"

#include <Foundation/Foundation.hpp>
#include <Metal/Metal.hpp>

#include <fstream>
#include <iostream>
#include <sstream>
#include <stdexcept>

struct MetalRenderer::Impl {
  MTL::Device *device;
  MTL::CommandQueue *commandQueue;
  MTL::ComputePipelineState *pipelineState;
  MTL::Library *library;
};

// Read a text file into a string
static std::string readFile(const std::string &path) {
  std::ifstream file(path);
  if (!file.is_open()) {
    throw std::runtime_error("Cannot open file: " + path);
  }
  std::stringstream ss;
  ss << file.rdbuf();
  return ss.str();
}

MetalRenderer::MetalRenderer() : pImpl(new Impl) {
  NS::AutoreleasePool *pool = NS::AutoreleasePool::alloc()->init();

  // 1. Get the default Metal device
  pImpl->device = MTL::CreateSystemDefaultDevice();
  if (!pImpl->device) {
    pool->release();
    throw std::runtime_error("Metal is not supported on this device.");
  }
  pImpl->device->retain();
  std::clog << "Metal device: " << pImpl->device->name()->utf8String()
            << std::endl;

  // 2. Create command queue
  pImpl->commandQueue = pImpl->device->newCommandQueue();

  // 3. Load Metal shader source and compile at runtime
  NS::Error *error = nullptr;

  // Try multiple paths for the .metal source file
  std::string shaderSource;
  bool found = false;

  // Build a list of search paths
  std::vector<std::string> searchPaths = {
      "raytracing.metal",
      "../raytracing.metal",
  };

  // Try to find relative to the executable
  NS::Bundle *mainBundle = NS::Bundle::mainBundle();
  if (mainBundle && mainBundle->executablePath()) {
    std::string execPath = mainBundle->executablePath()->utf8String();
    std::string execDir = execPath.substr(0, execPath.rfind('/'));
    searchPaths.insert(searchPaths.begin(), execDir + "/raytracing.metal");
    searchPaths.insert(searchPaths.begin() + 1,
                       execDir + "/../raytracing.metal");
  }

  for (const auto &path : searchPaths) {
    try {
      shaderSource = readFile(path);
      found = true;
      std::clog << "Loaded shader from: " << path << std::endl;
      break;
    } catch (...) {
      continue;
    }
  }

  if (!found) {
    pool->release();
    throw std::runtime_error(
        "Could not find raytracing.metal shader source file");
  }

  NS::String *source =
      NS::String::string(shaderSource.c_str(), NS::UTF8StringEncoding);
  MTL::CompileOptions *options = MTL::CompileOptions::alloc()->init();

  // Compile at runtime
  pImpl->library = pImpl->device->newLibrary(source, options, &error);
  options->release();

  if (!pImpl->library) {
    std::string errMsg = "Failed to compile Metal shader: ";
    errMsg += error->localizedDescription()->utf8String();
    pool->release();
    throw std::runtime_error(errMsg);
  }

  std::clog << "Metal shader compiled successfully." << std::endl;

  // 4. Create compute pipeline
  NS::String *kernelName =
      NS::String::string("raytrace_kernel", NS::UTF8StringEncoding);
  MTL::Function *kernelFunc = pImpl->library->newFunction(kernelName);
  if (!kernelFunc) {
    pool->release();
    throw std::runtime_error(
        "Failed to find kernel function 'raytrace_kernel'");
  }

  pImpl->pipelineState =
      pImpl->device->newComputePipelineState(kernelFunc, &error);
  kernelFunc->release();

  if (!pImpl->pipelineState) {
    std::string errMsg = "Failed to create pipeline state: ";
    errMsg += error->localizedDescription()->utf8String();
    pool->release();
    throw std::runtime_error(errMsg);
  }

  pool->release();
}

MetalRenderer::~MetalRenderer() {
  if (pImpl) {
    if (pImpl->pipelineState)
      pImpl->pipelineState->release();
    if (pImpl->library)
      pImpl->library->release();
    if (pImpl->commandQueue)
      pImpl->commandQueue->release();
    if (pImpl->device)
      pImpl->device->release();
    delete pImpl;
  }
}

std::vector<float>
MetalRenderer::render(const std::vector<GPUHittable> &hittables,
                      const GPUCameraParams &camera) {
  NS::AutoreleasePool *pool = NS::AutoreleasePool::alloc()->init();

  uint32_t width = camera.imageWidth;
  uint32_t height = camera.imageHeight;
  uint32_t hittableCount = static_cast<uint32_t>(hittables.size());

  // Create Metal buffers
  MTL::Buffer *hittableBuffer = pImpl->device->newBuffer(
      hittables.data(), hittables.size() * sizeof(GPUHittable),
      MTL::ResourceStorageModeShared);

  MTL::Buffer *cameraBuffer = pImpl->device->newBuffer(
      &camera, sizeof(GPUCameraParams), MTL::ResourceStorageModeShared);

  MTL::Buffer *countBuffer = pImpl->device->newBuffer(
      &hittableCount, sizeof(uint32_t), MTL::ResourceStorageModeShared);

  size_t outputSize = width * height * 3 * sizeof(float);
  MTL::Buffer *outputBuffer =
      pImpl->device->newBuffer(outputSize, MTL::ResourceStorageModeShared);

  // Create command buffer and encoder
  MTL::CommandBuffer *commandBuffer = pImpl->commandQueue->commandBuffer();
  MTL::ComputeCommandEncoder *encoder = commandBuffer->computeCommandEncoder();

  encoder->setComputePipelineState(pImpl->pipelineState);
  encoder->setBuffer(hittableBuffer, 0, 0);
  encoder->setBuffer(cameraBuffer, 0, 1);
  encoder->setBuffer(countBuffer, 0, 2);
  encoder->setBuffer(outputBuffer, 0, 3);

  // Dispatch threads
  MTL::Size gridSize = MTL::Size(width, height, 1);
  NS::UInteger threadGroupWidth = pImpl->pipelineState->threadExecutionWidth();
  NS::UInteger threadGroupHeight =
      pImpl->pipelineState->maxTotalThreadsPerThreadgroup() / threadGroupWidth;
  MTL::Size threadGroupSize =
      MTL::Size(threadGroupWidth, threadGroupHeight, 1);

  encoder->dispatchThreads(gridSize, threadGroupSize);
  encoder->endEncoding();

  std::clog << "Dispatching Metal compute kernel (" << width << "x" << height
            << ", " << camera.samplesPerPixel << " spp, " << camera.maxDepth
            << " max depth)..." << std::endl;

  commandBuffer->commit();
  commandBuffer->waitUntilCompleted();

  if (commandBuffer->error()) {
    std::string errMsg = "Metal command buffer error: ";
    errMsg += commandBuffer->error()->localizedDescription()->utf8String();
    hittableBuffer->release();
    cameraBuffer->release();
    countBuffer->release();
    outputBuffer->release();
    pool->release();
    throw std::runtime_error(errMsg);
  }

  std::clog << "Metal compute complete." << std::endl;

  // Read back results
  float *outputPtr = static_cast<float *>(outputBuffer->contents());
  std::vector<float> result(outputPtr, outputPtr + width * height * 3);

  // Release buffers
  hittableBuffer->release();
  cameraBuffer->release();
  countBuffer->release();
  outputBuffer->release();
  pool->release();

  return result;
}
