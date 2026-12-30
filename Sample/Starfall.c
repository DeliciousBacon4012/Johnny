// A self-contained Win32 arcade game. Draw into a CPU framebuffer and
// present it through a Direct3D 11 swap chain to exercise Wine and DXVK.
#define COBJMACROS
#include <d3d11.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <windows.h>

enum { W = 800, H = 480 };
static unsigned pixels[H][W], sky[H][W];
static ID3D11Device *device;
static ID3D11DeviceContext *context;
static IDXGISwapChain *chain;
static ID3D11Texture2D *back;
static int playing, score, best, started;
static float x = W / 2, velocity, elapsed;
typedef struct {
    float x, y, speed;
    int gem;
} Drop;
static Drop drops[15];

static void box(int x, int y, int w, int h, unsigned color) {
    for (int j = max(y, 0); j < min(H, y + h); ++j)
        for (int i = max(x, 0); i < min(W, x + w); ++i)
            pixels[j][i] = color;
}
static void star(int x, int y, int r, unsigned c) {
    for (int i = -r; i <= r; i++) {
        int k = r / (1 + abs(i));
        box(x - k, y + i, 2 * k + 1, 1, c);
    }
}
static void reset(Drop *d, int first) {
    d->x = 18 + rand() % (W - 36);
    d->y = -(first ? rand() % 850 : rand() % 220) - 20;
    d->speed = 90 + rand() % 90;
    d->gem = (rand() % 3 == 0);
}
static void begin(void) {
    for (int i = 0; i < 15; i++)
        reset(&drops[i], 1);
    started = playing = 1;
    elapsed = score = velocity = 0;
    x = W / 2;
}
static void update(float dt, int dir) {
    elapsed += dt;

    velocity += (dir * 475 - velocity) * min(dt * 16, 1);
    x = max(20, min(W - 20, x + velocity * dt));
    for (int i = 0; i < 15; i++) {
        Drop *d = drops + i;
        d->y += dt * (d->speed + min(220, elapsed * 4));
        if (fabsf(d->x - x) < 21 && fabsf(d->y - (H - 57)) < 19) {
            if (!d->gem) {
                playing = 0;
                return;
            }
            score += 10;
            best = max(score, best);
            reset(d, 0);
        }
        if (d->y > H + 15)
            reset(d, 0);
    }
}
static void drawText(const char *s, int y, int size, COLORREF color) {
    HDC dc = CreateCompatibleDC(NULL);
    BITMAPINFO bi = {0};
    bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bi.bmiHeader.biWidth = W;
    bi.bmiHeader.biHeight = -H;
    bi.bmiHeader.biPlanes = 1;
    bi.bmiHeader.biBitCount = 32;
    void *bits;
    HBITMAP bitmap = CreateDIBSection(dc, &bi, DIB_RGB_COLORS, &bits, NULL, 0);
    HGDIOBJ old = SelectObject(dc, bitmap);
    HFONT font = CreateFontA(-size, 0, 0, 0, 700, 0, 0, 0, DEFAULT_CHARSET, 0, 0,
                             ANTIALIASED_QUALITY, 0, "Arial");
    HGDIOBJ prev = SelectObject(dc, font);
    memcpy(bits, pixels, sizeof pixels);
    SetTextColor(dc, color);
    SetBkMode(dc, TRANSPARENT);
    SetTextAlign(dc, TA_CENTER);
    TextOutA(dc, W / 2, y, s, (int)strlen(s));
    GdiFlush();
    memcpy(pixels, bits, sizeof pixels);
    SelectObject(dc, prev);
    SelectObject(dc, old);
    DeleteObject(font);
    DeleteObject(bitmap);
    DeleteDC(dc);
}
static int verifyFrame(void) {
    D3D11_TEXTURE2D_DESC desc;
    ID3D11Texture2D_GetDesc(back, &desc);
    desc.Usage = D3D11_USAGE_STAGING;
    desc.BindFlags = desc.MiscFlags = 0;
    desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    ID3D11Texture2D *staging;
    if (FAILED(ID3D11Device_CreateTexture2D(device, &desc, NULL, &staging)))
        return 0;
    ID3D11DeviceContext_CopyResource(context, (ID3D11Resource *)staging, (ID3D11Resource *)back);
    D3D11_MAPPED_SUBRESOURCE mapped;
    int good = 0;
    if (SUCCEEDED(ID3D11DeviceContext_Map(context, (ID3D11Resource *)staging, 0, D3D11_MAP_READ, 0,
                                          &mapped))) {
        good = 1;
        for (int row = 0; row < H; row++) {
            const void *data = (char *)mapped.pData + row * mapped.RowPitch;
            if (memcmp(data, pixels[row], W * 4) != 0) {
                good = 0;
                break;
            }
        }
        ID3D11DeviceContext_Unmap(context, (ID3D11Resource *)staging, 0);
    }
    ID3D11Texture2D_Release(staging);
    return good;
}
static int render(int check) {
    memcpy(pixels, sky, sizeof sky);
    if (playing)
        for (int i = 0; i < 15; i++) {
            int u = drops[i].x, v = drops[i].y;
            if (drops[i].gem)
                star(u, v, 11, 0xffed88);
            else {
                box(u - 6, v - 10, 12, 20, 0xff596c);
                box(u - 10, v - 6, 20, 12, 0xff596c);
                box(u - 5, v - 6, 5, 5, 0xffac94);
                box(u + 1, v, 6, 6, 0xb92f60);
            }
        }
    int y = H - 56;
    box(x - 4, y + 10, 8, 13 + GetTickCount() % 6, 0xff9564);
    box(x - 18, y + 4, 36, 9, 0x41d9ff);
    box(x - 7, y - 10, 14, 23, 0xffffff);
    box(x - 3, y - 16, 6, 10, 0xffffff);
    box(x - 3, y - 5, 6, 9, 0x5754dd);
    if (!playing) {
        drawText(started ? "GAME OVER" : "STARFALL", 125, 56, RGB(255, 252, 246));
        drawText("Arrow keys to steer     /     Collect gold stars     /     Dodge red rocks", 212,
                 19, RGB(223, 218, 255));
        drawText("SPACE   TO   PLAY", 270, 22, RGB(255, 219, 135));
    }
    char s[80];
    snprintf(s, sizeof s, "SCORE   %04d        BEST   %04d", score, best);
    drawText(s, 22, 17, RGB(255, 255, 255));
    ID3D11DeviceContext_UpdateSubresource(context, (ID3D11Resource *)back, 0, NULL, pixels, W * 4,
                                          0);
    if (check && !verifyFrame())
        return 0;
    return SUCCEEDED(IDXGISwapChain_Present(chain, 1, 0));
}
static LRESULT CALLBACK events(HWND window, UINT msg, WPARAM key, LPARAM data) {
    if (msg == WM_DESTROY) {
        PostQuitMessage(0);
        return 0;
    }
    if (msg == WM_KEYDOWN && key == VK_ESCAPE)
        DestroyWindow(window);
    if (msg == WM_KEYDOWN && key == VK_SPACE && !playing && !(data & (1 << 30)))
        begin();
    return DefWindowProcA(window, msg, key, data);
}
int WINAPI WinMain(HINSTANCE inst, HINSTANCE prev, LPSTR args, int show) {
    int smoke = !strcmp(args, "--smoke");
    WNDCLASSA wc = {0};
    wc.lpfnWndProc = events;
    wc.hInstance = inst;
    wc.lpszClassName = "Starfall";
    wc.hCursor = LoadCursor(NULL, IDC_ARROW);
    RegisterClassA(&wc);
    DWORD style = WS_CAPTION | WS_MINIMIZEBOX | WS_SYSMENU;
    RECT bounds = {0, 0, W, H};
    AdjustWindowRect(&bounds, style, FALSE);
    HWND win = CreateWindowA(wc.lpszClassName, "Starfall", style, CW_USEDEFAULT, CW_USEDEFAULT,
                             bounds.right - bounds.left, bounds.bottom - bounds.top, NULL, NULL,
                             inst, NULL);
    DXGI_SWAP_CHAIN_DESC desc = {0};
    desc.BufferCount = 1;
    desc.OutputWindow = win;
    desc.Windowed = TRUE;
    desc.BufferDesc.Width = W;
    desc.BufferDesc.Height = H;
    desc.BufferDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    desc.SampleDesc.Count = 1;
    desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    HRESULT hr =
        D3D11CreateDeviceAndSwapChain(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, 0, NULL, 0,
                                      D3D11_SDK_VERSION, &desc, &chain, &device, NULL, &context);
    if (FAILED(hr) ||
        FAILED(IDXGISwapChain_GetBuffer(chain, 0, &IID_ID3D11Texture2D, (void **)&back))) {
        if (!smoke)
            MessageBoxA(win, "Try switching the graphics renderer in Bottle Settings.",
                        "Direct3D unavailable", MB_OK);
        return 1;
    }
    for (int j = 0; j < H; j++) {
        float f = powf(j / (float)H, 2);
        unsigned c =
            ((18 + (int)(121 * f)) << 16) | ((15 + (int)(40 * f)) << 8) | (53 + (int)(90 * f));
        box(0, j, W, 1, c);
    }
    for (int i = 0; i < 160; i++)
        star(rand() % W, rand() % H, i % 12 ? 0 : 2, i % 3 ? 0x967cc5 : 0xffffdd);
    memcpy(sky, pixels, sizeof sky);
    srand(GetTickCount());
    ShowWindow(win, show);
    if (smoke)
        SendMessageA(win, WM_KEYDOWN, VK_SPACE, 0);
    MSG msg = {0};
    ULONGLONG last = GetTickCount64();
    int frames = 0;
    while (msg.message != WM_QUIT) {
        if (PeekMessageA(&msg, NULL, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessageA(&msg);
            continue;
        }
        ULONGLONG now = GetTickCount64();
        if (!IsIconic(win) && now - last >= 15) {
            if (smoke) {
                if (!playing)
                    return 2;
                update(0.015f, frames < 20 ? 1 : -1);
                if ((frames == 19 && x <= W / 2) || (frames == 44 && x >= W / 2))
                    return 3;
            } else if (playing && GetForegroundWindow() == win) {
                int dir = !!(GetAsyncKeyState(VK_RIGHT) & 0x8000) -
                          !!(GetAsyncKeyState(VK_LEFT) & 0x8000);
                update(min(now - last, 50) / 1000.f, dir);
            }
            if (!render(smoke && frames == 15))
                return 4;
            last = now;
            if (smoke && ++frames == 45)
                DestroyWindow(win);
        } else
            Sleep(2);
    }
    ID3D11Texture2D_Release(back);
    IDXGISwapChain_Release(chain);
    ID3D11DeviceContext_Release(context);
    ID3D11Device_Release(device);
    return 0;
}
