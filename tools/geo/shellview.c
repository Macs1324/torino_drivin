// Draws shell.bin with a z-buffer, to look at what cook-city made. Usage:
//   shellview shell.bin out.ppm W H persp ex ey ez tx ty tz fov
//   shellview shell.bin out.ppm W H top x0 z0 metres_per_pixel
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { uint32_t kind, size; uint64_t count, off, hash; } Sec;
typedef struct { float c[3]; uint32_t v0, vn, t0, tn, pad; } Tile;
typedef struct { int16_t p[4], n[2]; float uv[2]; } Vtx;
typedef struct { uint32_t a, b, c, tag; } Tri;

static const uint8_t COLOUR[64][3] = {
    [0] = {92, 92, 96}, [1] = {150, 145, 138}, [2] = {120, 112, 108}, [3] = {182, 176, 166}, [4] = {150, 150, 150}, [5] = {215, 200, 190}, [6] = {104, 150, 72},
    [7] = {168, 140, 104}, [8] = {176, 160, 140}, [9] = {70, 120, 160}, [10] = {130, 110, 100}, [11] = {160, 120, 100}, [12] = {200, 190, 170}, [13] = {205, 205, 200},
    [14] = {214, 196, 140}, [15] = {190, 100, 80}, [16] = {130, 130, 140}, [32] = {226, 196, 132}, [33] = {214, 200, 170}, [34] = {190, 170, 150}, [35] = {200, 186, 160},
    [36] = {170, 140, 110}, [37] = {236, 230, 214}, [38] = {168, 88, 62}, [39] = {150, 150, 146}, [40] = {120, 90, 70}, [41] = {150, 130, 110}, [42] = {190, 180, 165}, [43] = {110, 150, 160}};

int W, H;
float *Z;
uint8_t *C;

static void raster(float p[][3], int n, const float rgb[3]) {
    for (int k = 1; k + 1 < n; k++) {
        float *a = p[0], *b = p[k], *c = p[k + 1];
        float d = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
        if (fabsf(d) < 1e-9f) continue;
        int x0 = fmaxf(0, ceilf(fminf(a[0], fminf(b[0], c[0])) - .5f)), x1 = fminf(W - 1, floorf(fmaxf(a[0], fmaxf(b[0], c[0])) - .5f));
        int y0 = fmaxf(0, ceilf(fminf(a[1], fminf(b[1], c[1])) - .5f)), y1 = fminf(H - 1, floorf(fmaxf(a[1], fmaxf(b[1], c[1])) - .5f));
        for (int y = y0; y <= y1; y++)
            for (int x = x0; x <= x1; x++) {
                float px = x + .5f, py = y + .5f;
                float v = ((px - a[0]) * (c[1] - a[1]) - (py - a[1]) * (c[0] - a[0])) / d;
                float w = ((b[0] - a[0]) * (py - a[1]) - (b[1] - a[1]) * (px - a[0])) / d;
                if (v < 0 || w < 0 || v + w > 1) continue;
                float z = a[2] + (b[2] - a[2]) * v + (c[2] - a[2]) * w;
                if (z <= Z[y * W + x]) continue;
                Z[y * W + x] = z;
                for (int i = 0; i < 3; i++) C[(y * W + x) * 3 + i] = rgb[i];
            }
    }
}

int main(int argc, char **argv) {
    FILE *f = fopen(argv[1], "rb");
    fseek(f, 0, SEEK_END);
    long len = ftell(f);
    rewind(f);
    uint8_t *b = malloc(len);
    if (fread(b, 1, len, f) != (size_t)len || memcmp(b, "TSHL", 4)) return 1;
    Sec *s = (Sec *)(b + *(uint64_t *)(b + 16));
    Tile *tile = (Tile *)(b + s[0].off);
    Vtx *vtx = (Vtx *)(b + s[1].off);
    Tri *tri = (Tri *)(b + s[2].off);
    W = atoi(argv[3]), H = atoi(argv[4]);
    Z = malloc(4L * W * H), C = malloc(3L * W * H);
    int top = argv[5][0] == 't';
    float e[3] = {0}, fw[3] = {0}, rt[3] = {0}, up[3] = {0}, foc = 1, mpp = 1, X0 = 0, Z0 = 0;
    for (long i = 0; i < (long)W * H; i++) {
        Z[i] = -1e9f;
        C[i * 3] = top ? 20 : 170, C[i * 3 + 1] = top ? 20 : 195, C[i * 3 + 2] = top ? 24 : 225;
    }
    if (top) X0 = atof(argv[6]), Z0 = atof(argv[7]), mpp = atof(argv[8]);
    else {
        float l = 0;
        for (int i = 0; i < 3; i++) e[i] = atof(argv[6 + i]), fw[i] = atof(argv[9 + i]) - e[i], l += fw[i] * fw[i];
        for (int i = 0; i < 3; i++) fw[i] /= sqrtf(l);
        l = hypotf(fw[0], fw[2]);
        rt[0] = -fw[2] / l, rt[2] = fw[0] / l;
        up[0] = rt[1] * fw[2] - rt[2] * fw[1], up[1] = rt[2] * fw[0] - rt[0] * fw[2], up[2] = rt[0] * fw[1] - rt[1] * fw[0];
        foc = H * .5f / tanf(atof(argv[12]) * 3.14159265f / 360);
    }
    for (uint64_t t = 0; t < s[0].count; t++)
        for (uint32_t k = tile[t].t0; k < tile[t].t0 + tile[t].tn; k++) {
            Vtx *q[3] = {vtx + tile[t].v0 + tri[k].a, vtx + tile[t].v0 + tri[k].b, vtx + tile[t].v0 + tri[k].c};
            float w[3][3], o[8][3];
            for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++) w[i][j] = tile[t].c[j] + q[i]->p[j] / 128.f;
            float n[3], u[3], v[3];
            for (int j = 0; j < 3; j++) u[j] = w[1][j] - w[0][j], v[j] = w[2][j] - w[0][j];
            n[0] = u[1] * v[2] - u[2] * v[1], n[1] = u[2] * v[0] - u[0] * v[2], n[2] = u[0] * v[1] - u[1] * v[0];
            float l = sqrtf(n[0] * n[0] + n[1] * n[1] + n[2] * n[2]);
            if (l < 1e-9f) continue;
            float light = .55f + .45f * fmaxf(0, (n[0] * -.45f + n[1] * .75f + n[2] * .48f) / l);
            int m = tri[k].tag >> 24;
            float rgb[3];
            for (int i = 0; i < 3; i++) rgb[i] = COLOUR[m][i] * light;
            if (top && (m == 38 || m == 39)) {
                float h = fminf(1, fmaxf(0, (w[0][1] + 10) / 50));
                rgb[0] = (110 + 145 * h) * light, rgb[1] = (70 + 60 * h) * light, rgb[2] = (60 + 30 * (1 - h)) * light;
            }
            if (top) {
                if (n[1] <= 0) continue;
                for (int i = 0; i < 3; i++) o[i][0] = (w[i][0] - X0) / mpp, o[i][1] = (w[i][2] - Z0) / mpp, o[i][2] = w[i][1];
                raster(o, 3, rgb);
                continue;
            }
            float side = 0, c[3][3];
            for (int j = 0; j < 3; j++) side += n[j] * (e[j] - w[0][j]);
            if (side <= 0) continue;
            for (int i = 0; i < 3; i++) {
                float d[3] = {w[i][0] - e[0], w[i][1] - e[1], w[i][2] - e[2]};
                c[i][0] = d[0] * rt[0] + d[1] * rt[1] + d[2] * rt[2], c[i][1] = d[0] * up[0] + d[1] * up[1] + d[2] * up[2], c[i][2] = d[0] * fw[0] + d[1] * fw[1] + d[2] * fw[2];
            }
            int m2 = 0;
            for (int i = 0; i < 3; i++) {
                float *A = c[i], *B = c[(i + 1) % 3];
                if (A[2] > .1f) memcpy(o[m2++], A, 12);
                if ((A[2] > .1f) != (B[2] > .1f)) {
                    float t0 = (.1f - A[2]) / (B[2] - A[2]);
                    for (int j = 0; j < 3; j++) o[m2][j] = A[j] + (B[j] - A[j]) * t0;
                    m2++;
                }
            }
            if (m2 < 3) continue;
            float haze = fminf(.75f, o[0][2] / 2500);
            rgb[0] += (170 - rgb[0]) * haze, rgb[1] += (195 - rgb[1]) * haze, rgb[2] += (225 - rgb[2]) * haze;
            for (int i = 0; i < m2; i++) {
                float iz = 1 / o[i][2];
                o[i][0] = W * .5f + o[i][0] * iz * foc, o[i][1] = H * .5f - o[i][1] * iz * foc, o[i][2] = iz;
            }
            raster(o, m2, rgb);
        }
    FILE *g = fopen(argv[2], "wb");
    fprintf(g, "P6\n%d %d\n255\n", W, H);
    fwrite(C, 3, (size_t)W * H, g);
    fclose(g);
    return 0;
}
