#pragma once
#include <math.h>

// World metres in an upright gate's local frame. Depth is signed distance
// along the course. Height is measured from the scanned floor.
static inline float rrGateFraction(float depthA, float depthB, float xA, float xB,
                                   float yA, float yB, float halfWidth,
                                   float height, float carHalfWidth) {
    if (!isfinite(depthA) || !isfinite(depthB) || !isfinite(xA) || !isfinite(xB) ||
        !isfinite(yA) || !isfinite(yB) || !isfinite(halfWidth) || !isfinite(height) ||
        !isfinite(carHalfWidth) || halfWidth <= 0 || height <= 0 || carHalfWidth < 0 ||
        depthA == depthB || (depthA > 0 && depthB > 0) || (depthA < 0 && depthB < 0))
        return -1;
    float t = depthA / (depthA - depthB);
    float x = xA + t * (xB - xA);
    float y = yA + t * (yB - yA);
    float tolerance = fminf(.012f, .003f + .5f * carHalfWidth);
    return fabsf(x) <= halfWidth + tolerance && y >= -.005f && y <= height ? t : -1;
}
