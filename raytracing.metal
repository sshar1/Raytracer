//
// raytracing.metal
// Metal compute shader for ray tracing.
//

#include <metal_stdlib>
using namespace metal;

#include "SharedTypes.hpp"

// ─── PRNG (PCG hash) ────────────────────────────────────────────────

struct RNG {
    uint state;

    RNG(uint2 pixel, uint sample, uint width) {
        state = (pixel.y * width + pixel.x) * 1973 + sample * 6547 + 1;
        next(); next();
    }

    uint next() {
        state = state * 747796405u + 2891336453u;
        uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
        return (word >> 22u) ^ word;
    }

    float random_float() {
        return float(next()) / float(0xFFFFFFFFu);
    }

    float random_float(float min_val, float max_val) {
        return min_val + (max_val - min_val) * random_float();
    }
};

// ─── Vector helpers ──────────────────────────────────────────────────

inline bool near_zero(float3 v) {
    float s = 1e-8f;
    return (abs(v.x) < s) && (abs(v.y) < s) && (abs(v.z) < s);
}

inline float3 reflect_vec(float3 v, float3 n) {
    return v - 2.0f * dot(v, n) * n;
}

inline float3 refract_vec(float3 uv, float3 n, float etai_over_etat) {
    float cos_theta = min(dot(-uv, n), 1.0f);
    float3 r_out_perp = etai_over_etat * (uv + cos_theta * n);
    float3 r_out_parallel = -sqrt(abs(1.0f - length_squared(r_out_perp))) * n;
    return r_out_perp + r_out_parallel;
}

inline float3 random_unit_vector(thread RNG& rng) {
    float3 v;
    float len_sq;
    do {
        v = float3(rng.random_float(-1, 1), rng.random_float(-1, 1), rng.random_float(-1, 1));
        len_sq = length_squared(v);
    } while (len_sq > 1.0f || len_sq < 1e-8f);
    return v / sqrt(len_sq);
}

inline float3 random_in_unit_disk(thread RNG& rng) {
    float3 p;
    do {
        p = float3(rng.random_float(-1, 1), rng.random_float(-1, 1), 0);
    } while (length_squared(p) >= 1.0f);
    return p;
}

inline float schlick_reflectance(float cosine, float refraction_index) {
    float r0 = (1.0f - refraction_index) / (1.0f + refraction_index);
    r0 = r0 * r0;
    return r0 + (1.0f - r0) * pow(1.0f - cosine, 5.0f);
}

// ─── Helper Structs ─────────────────────────────────────────────────

struct HitRecord {
    float3      p;
    float3      normal;
    float       t;
    GPUMaterial material;
    bool        front_face;
};

struct Ray {
    float3 origin;
    float3 direction;
    float  time;

    float3 at(float t) const {
        return origin + t * direction;
    }
};

// ─── Geometry hit functions ─────────────────────────────────────────

inline bool hit_sphere(float3 center1, float3 center2, float radius, 
                       const thread Ray& r,
                       float t_min, float t_max,
                       thread HitRecord& rec) {
    float3 current_center = center1 + (center2 - center1) * r.time;
    float3 oc = current_center - r.origin;
    float a = length_squared(r.direction);
    float h = dot(r.direction, oc);
    float c = length_squared(oc) - radius * radius;
    float discriminant = h * h - a * c;

    if (discriminant < 0.0f) return false;

    float sqrtd = sqrt(discriminant);
    float t = (h - sqrtd) / a;
    if (t <= t_min || t >= t_max) {
        t = (h + sqrtd) / a;
        if (t <= t_min || t >= t_max) {
            return false;
        }
    }

    rec.t = t;
    rec.p = r.at(t);
    float3 outward_normal = (rec.p - current_center) / radius;
    rec.front_face = dot(r.direction, outward_normal) < 0.0f;
    rec.normal = rec.front_face ? outward_normal : -outward_normal;

    return true;
}

// ─── World intersection (tagged union dispatch) ─────────────────────

inline bool hit_world(const thread Ray& r,
                       device const GPUHittable* hittables, uint count,
                       float t_min, float t_max, thread HitRecord& rec) {
    HitRecord temp_rec;
    bool hit_anything = false;
    float closest = t_max;

    for (uint i = 0; i < count; i++) {
        device const GPUHittable& obj = hittables[i];
        bool did_hit = false;

        switch (obj.type) {
            case HITTABLE_SPHERE:
                did_hit = hit_sphere(obj.center1.xyz, obj.center2.xyz,
                                     obj.center1.w,
                                     r, t_min, closest,
                                     temp_rec);
                break;
        }

        if (did_hit) {
            hit_anything = true;
            closest = temp_rec.t;
            temp_rec.material = obj.material;
            rec = temp_rec;
        }
    }

    return hit_anything;
}

// ─── Material scattering ────────────────────────────────────────────

inline bool scatter(const thread Ray& r, HitRecord rec,
                    thread float3& attenuation,
                    thread Ray& scattered_ray,
                    thread RNG& rng) {

    float3 albedo = rec.material.albedo.xyz;
    float  fuzz   = rec.material.albedo.w;
    uint mat_type = rec.material.type;

    if (mat_type == MATERIAL_LAMBERTIAN) {
        float3 direction = rec.normal + random_unit_vector(rng);
        if (near_zero(direction)) {
            direction = rec.normal;
        }
        scattered_ray = {rec.p, direction, r.time};
        attenuation = albedo;
        return true;
    }
    else if (mat_type == MATERIAL_METAL) {
        float3 reflected = reflect_vec(r.direction, rec.normal);
        reflected = normalize(reflected) + (fuzz * random_unit_vector(rng));
        scattered_ray = {rec.p, reflected, r.time};
        attenuation = albedo;
        return dot(reflected, rec.normal) > 0.0f;
    }
    else { // MATERIAL_DIELECTRIC
        attenuation = float3(1.0f, 1.0f, 1.0f);
        float ri = rec.front_face ? (1.0f / rec.material.refractionIndex) : rec.material.refractionIndex;
        float3 unit_dir = normalize(r.direction);

        float cos_theta = min(dot(-unit_dir, rec.normal), 1.0f);
        float sin_theta = sqrt(1.0f - cos_theta * cos_theta);

        float3 scattered_dir;
        if (ri * sin_theta > 1.0f || schlick_reflectance(cos_theta, ri) > rng.random_float()) {
            scattered_dir = reflect_vec(unit_dir, rec.normal);
        } else {
            scattered_dir = refract_vec(unit_dir, rec.normal, ri);
        }

        scattered_ray = {rec.p, scattered_dir, r.time};
        return true;
    }
}

// ─── Ray color (iterative) ──────────────────────────────────────────

inline float3 ray_color(const thread Ray& r, device const GPUHittable* hittables, uint count,
                         uint max_depth, thread RNG& rng) {

    float3 throughput = float3(1.0f, 1.0f, 1.0f);
    float3 accumulated_color = float3(0.0f, 0.0f, 0.0f);

    Ray current_ray = r;

    for (uint depth = 0; depth < max_depth; depth++) {
        HitRecord rec;

        if (hit_world(current_ray, hittables, count, 0.001f, 1e30f, rec)) {
            float3 attenuation;
            Ray scattered_ray;

            if (scatter(current_ray, rec, attenuation, scattered_ray, rng)) {
                throughput *= attenuation;
                current_ray = scattered_ray;
            } else {
                return accumulated_color;
            }
        } else {
            float3 unit_direction = normalize(current_ray.direction);
            float a = 0.5f * (unit_direction.y + 1.0f);
            float3 sky = (1.0f - a) * float3(1.0f, 1.0f, 1.0f) + a * float3(0.5f, 0.7f, 1.0f);
            accumulated_color += throughput * sky;
            return accumulated_color;
        }
    }

    return accumulated_color;
}

// ─── Kernel entry point ─────────────────────────────────────────────

kernel void raytrace_kernel(
    device const GPUHittable*     hittables      [[buffer(0)]],
    constant GPUCameraParams&     camera         [[buffer(1)]],
    constant uint&                hittable_count [[buffer(2)]],
    device float*                 output         [[buffer(3)]],
    uint2                         gid            [[thread_position_in_grid]])
{
    uint width  = camera.imageWidth;
    uint height = camera.imageHeight;

    if (gid.x >= width || gid.y >= height) return;

    uint i = gid.y;
    uint j = gid.x;

    float3 pixel_color = float3(0.0f, 0.0f, 0.0f);
    float samples_scale = 1.0f / float(camera.samplesPerPixel);

    // Unpack camera vectors from float4
    float3 cam_center     = camera.center.xyz;
    float  defocusAngle   = camera.center.w;
    float3 pixel00_loc    = camera.pixel00_loc.xyz;
    float3 pixel_delta_u  = camera.pixel_delta_u.xyz;
    float3 pixel_delta_v  = camera.pixel_delta_v.xyz;
    float3 defocusDiscU   = camera.defocusDiscU.xyz;
    float3 defocusDiscV   = camera.defocusDiscV.xyz;

    for (uint sample = 0; sample < camera.samplesPerPixel; sample++) {
        RNG rng(gid, sample, width);

        float offset_x = rng.random_float() - 0.5f;
        float offset_y = rng.random_float() - 0.5f;

        float3 pixel_sample = pixel00_loc
            + (float(i) + offset_x) * pixel_delta_v
            + (float(j) + offset_y) * pixel_delta_u;

        float3 ray_origin;
        if (defocusAngle <= 0.0f) {
            ray_origin = cam_center;
        } else {
            float3 p = random_in_unit_disk(rng);
            ray_origin = cam_center + p.x * defocusDiscU + p.y * defocusDiscV;
        }

        float3 ray_dir = pixel_sample - ray_origin;
        float ray_time = rng.random_float();
        Ray r = {ray_origin, ray_dir, ray_time};

        pixel_color += ray_color(r, hittables, hittable_count,
                                  camera.maxDepth, rng);
    }

    pixel_color *= samples_scale;

    float r = pixel_color.x > 0.0f ? sqrt(pixel_color.x) : 0.0f;
    float g = pixel_color.y > 0.0f ? sqrt(pixel_color.y) : 0.0f;
    float b = pixel_color.z > 0.0f ? sqrt(pixel_color.z) : 0.0f;

    r = clamp(r, 0.0f, 0.999f);
    g = clamp(g, 0.0f, 0.999f);
    b = clamp(b, 0.0f, 0.999f);

    uint idx = (i * width + j) * 3;
    output[idx + 0] = r;
    output[idx + 1] = g;
    output[idx + 2] = b;
}
