// GT7 tone mapping, SDR mode. Ported from the sample implementation, version 1.0 (2025-08-10).
//
// MIT License
//
// Copyright (c) 2025 Polyphony Digital Inc.
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.
#pragma once

static const float PQ_M1 = 0.1593017578125, PQ_M2 = 78.84375, PQ_C1 = 0.8359375, PQ_C2 = 18.8515625, PQ_C3 = 18.6875;

float3 pq_decode(float3 n) {
    float3 np = pow(saturate(n), 1 / PQ_M2), l = max(np - PQ_C1, 0) / (PQ_C2 - PQ_C3 * np);
    return pow(l, 1 / PQ_M1) * 100;
}
float3 pq_encode(float3 v) {
    float3 y = pow(max(v, 0) / 100, PQ_M1);
    return exp2(PQ_M2 * (log2(PQ_C1 + PQ_C2 * y) - log2(1 + PQ_C3 * y)));
}
// Linear Rec.2020 in units of 100 cd/m2.
float3 to_ictcp(float3 c) {
    float3 p = pq_encode(float3(dot(c, float3(1688, 2146, 262)), dot(c, float3(683, 2951, 462)), dot(c, float3(99, 309, 3688))) / 4096);
    return float3((p.x + p.y) * 0.5, dot(p, float3(6610, -13613, 7003)) / 4096, dot(p, float3(17933, -17390, -543)) / 4096);
}
float3 from_ictcp(float3 i) {
    float3 p = pq_decode(float3(i.x + 0.00860904 * i.y + 0.11103 * i.z, i.x - 0.00860904 * i.y - 0.11103 * i.z, i.x + 0.560031 * i.y - 0.320627 * i.z));
    return max(float3(dot(p, float3(3.43661, -2.50645, 0.0698454)), dot(p, float3(-0.79133, 1.9836, -0.192271)), dot(p, float3(-0.0259499, -0.0989137, 1.12486))), 0);
}

static const float GT_PEAK = 2.5, GT_ALPHA = 0.25, GT_MID = 0.538, GT_LINEAR = 0.444, GT_TOE = 1.280;
float gt_curve(float x) {
    if (x < 0) return 0;
    float k = (GT_LINEAR - 1) / (GT_ALPHA - 1), a = GT_PEAK * GT_LINEAR + GT_PEAK * k, b = -GT_PEAK * k * exp(GT_LINEAR / k), c = -1 / (k * GT_PEAK);
    if (x >= GT_LINEAR * GT_PEAK) return a + b * exp(x * c);
    float w = smoothstep(0, GT_MID, x);
    return (1 - w) * GT_MID * pow(x / GT_MID, GT_TOE) + w * x;
}
// Linear Rec.2020 in, 0 to 1 out.
float3 gt7(float3 c) {
    float3 ucs = to_ictcp(c), skewed = float3(gt_curve(c.r), gt_curve(c.g), gt_curve(c.b));
    float chroma = 1 - smoothstep(0.98, 1.16, ucs.x / to_ictcp(GT_PEAK).x);
    float3 scaled = from_ictcp(float3(to_ictcp(skewed).x, ucs.yz * chroma));
    return min(lerp(skewed, scaled, 0.6), GT_PEAK) / GT_PEAK;
}
