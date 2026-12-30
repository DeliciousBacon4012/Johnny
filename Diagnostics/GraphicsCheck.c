// Runs inside a disposable Wine prefix. Keep the individual API checks independent.
#define COBJMACROS
#define INITGUID
#include <d3d11.h>
#include <d3d12.h>
#include <d3dcompiler.h>
#include <stdio.h>
#include <vulkan/vulkan_core.h>
#include <windows.h>

#define REPORT(key, fmt, value)                                                                    \
    do {                                                                                           \
        printf("JOHNNY " key "=" fmt "\n", value);                                                 \
        fflush(stdout);                                                                            \
    } while (0)
#define CHECK(expr)                                                                                \
    do {                                                                                           \
        HRESULT hr = (expr);                                                                       \
        if (FAILED(hr)) {                                                                          \
            REPORT("error", "0x%08lx", hr);                                                        \
            return 1;                                                                              \
        }                                                                                          \
    } while (0)
#define VK_CHECK(expr)                                                                             \
    do {                                                                                           \
        VkResult result = (expr);                                                                  \
        if (result != VK_SUCCESS) {                                                                \
            REPORT("vkError", "%d", result);                                                       \
            return 1;                                                                              \
        }                                                                                          \
    } while (0)

static int test11(void) {
    HMODULE module = LoadLibraryA("d3d11.dll");
    PFN_D3D11_CREATE_DEVICE create =
        (PFN_D3D11_CREATE_DEVICE)GetProcAddress(module, "D3D11CreateDevice");
    if (!create)
        return 1;
    D3D_FEATURE_LEVEL level;
    ID3D11Device *device;
    CHECK(create(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, 0, NULL, 0, D3D11_SDK_VERSION, &device,
                 &level, NULL));
    REPORT("d3d11", "%x", level);
    char source[] =
        "float4 main(float4 p:SV_Position):SV_Target { return float4(p.xy / 512.0, 0.5, 1.0); }";
    ID3DBlob *code = NULL;
    CHECK(
        D3DCompile(source, strlen(source), NULL, NULL, NULL, "main", "ps_5_0", 0, 0, &code, NULL));
    REPORT("hlsl", "%d", 1);
    if (level >= D3D_FEATURE_LEVEL_11_0) {
        ID3D11PixelShader *shader;
        CHECK(ID3D11Device_CreatePixelShader(device, ID3D10Blob_GetBufferPointer(code),
                                             ID3D10Blob_GetBufferSize(code), NULL, &shader));
        REPORT("ps5", "%d", 1);
        ID3D11PixelShader_Release(shader);
    }
    ID3D10Blob_Release(code);
    ID3D11Device_Release(device);
    return 0;
}

#include "Verify.h"
// Each API probe owns a short-lived process. An error exits that process.
static int checkCompute(HMODULE module, ID3D12Device *device, ID3D12CommandQueue *queue) {
    PFN_D3D12_SERIALIZE_ROOT_SIGNATURE serialize =
        (PFN_D3D12_SERIALIZE_ROOT_SIGNATURE)GetProcAddress(module, "D3D12SerializeRootSignature");
    if (!serialize)
        return 1;
    D3D12_ROOT_PARAMETER param = {.ParameterType = D3D12_ROOT_PARAMETER_TYPE_UAV,
                                  .ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL};
    D3D12_ROOT_SIGNATURE_DESC root = {.NumParameters = 1, .pParameters = &param};
    ID3DBlob *blob = NULL;
    CHECK(serialize(&root, D3D_ROOT_SIGNATURE_VERSION_1, &blob, NULL));
    ID3D12RootSignature *signature = NULL;
    CHECK(ID3D12Device_CreateRootSignature(device, 0, ID3D10Blob_GetBufferPointer(blob),
                                           ID3D10Blob_GetBufferSize(blob), &IID_ID3D12RootSignature,
                                           (void **)&signature));
    ID3D10Blob_Release(blob);
    D3D12_COMPUTE_PIPELINE_STATE_DESC desc = {.pRootSignature = signature,
                                              .CS = {verify_shader, verify_shader_len}};
    ID3D12PipelineState *pso = NULL;
    CHECK(ID3D12Device_CreateComputePipelineState(device, &desc, &IID_ID3D12PipelineState,
                                                  (void **)&pso));
    REPORT("pipeline", "%d", 1);
    D3D12_HEAP_PROPERTIES heap = {
        .Type = D3D12_HEAP_TYPE_DEFAULT, .CreationNodeMask = 1, .VisibleNodeMask = 1};
    D3D12_RESOURCE_DESC buffer = {.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER,
                                  .Width = 256,
                                  .Height = 1,
                                  .DepthOrArraySize = 1,
                                  .MipLevels = 1,
                                  .SampleDesc = {1, 0},
                                  .Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
                                  .Flags = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS};
    ID3D12Resource *gpu, *cpu;
    CHECK(ID3D12Device_CreateCommittedResource(device, &heap, D3D12_HEAP_FLAG_NONE, &buffer,
                                               D3D12_RESOURCE_STATE_UNORDERED_ACCESS, NULL,
                                               &IID_ID3D12Resource, (void **)&gpu));
    heap.Type = D3D12_HEAP_TYPE_READBACK;
    buffer.Flags = 0;
    CHECK(ID3D12Device_CreateCommittedResource(device, &heap, D3D12_HEAP_FLAG_NONE, &buffer,
                                               D3D12_RESOURCE_STATE_COPY_DEST, NULL,
                                               &IID_ID3D12Resource, (void **)&cpu));
    ID3D12CommandAllocator *allocator = NULL;
    ID3D12GraphicsCommandList *list = NULL;
    CHECK(ID3D12Device_CreateCommandAllocator(device, D3D12_COMMAND_LIST_TYPE_DIRECT,
                                              &IID_ID3D12CommandAllocator, (void **)&allocator));
    CHECK(ID3D12Device_CreateCommandList(device, 0, D3D12_COMMAND_LIST_TYPE_DIRECT, allocator, pso,
                                         &IID_ID3D12GraphicsCommandList, (void **)&list));
    ID3D12GraphicsCommandList_SetComputeRootSignature(list, signature);
    ID3D12GraphicsCommandList_SetComputeRootUnorderedAccessView(
        list, 0, ID3D12Resource_GetGPUVirtualAddress(gpu));
    ID3D12GraphicsCommandList_Dispatch(list, 1, 1, 1);
    D3D12_RESOURCE_BARRIER barrier = {0};
    barrier.Transition.pResource = gpu;
    barrier.Transition.StateBefore = D3D12_RESOURCE_STATE_UNORDERED_ACCESS;
    barrier.Transition.StateAfter = D3D12_RESOURCE_STATE_COPY_SOURCE;
    ID3D12GraphicsCommandList_ResourceBarrier(list, 1, &barrier);
    ID3D12GraphicsCommandList_CopyBufferRegion(list, cpu, 0, gpu, 0, 256);
    CHECK(ID3D12GraphicsCommandList_Close(list));
    ID3D12CommandList *submitted = (ID3D12CommandList *)list;
    ID3D12CommandQueue_ExecuteCommandLists(queue, 1, &submitted);
    ID3D12Fence *fence;
    CHECK(ID3D12Device_CreateFence(device, 0, D3D12_FENCE_FLAG_NONE, &IID_ID3D12Fence,
                                   (void **)&fence));
    CHECK(ID3D12CommandQueue_Signal(queue, fence, 1));
    HANDLE event = CreateEventA(NULL, FALSE, FALSE, NULL);
    if (!event)
        return 1;
    CHECK(ID3D12Fence_SetEventOnCompletion(fence, 1, event));
    if (WaitForSingleObject(event, 8000) != WAIT_OBJECT_0)
        return 1;
    unsigned *out = NULL;
    CHECK(ID3D12Resource_Map(cpu, 0, NULL, (void **)&out));
    int good = 1;
    for (unsigned i = 0; i < 64; i++)
        if (out[i] != i * i + 7 * i + 31)
            good = 0;
    REPORT("compute6", "%d", good);
    ID3D12Resource_Unmap(cpu, 0, NULL);
    CloseHandle(event);
    ID3D12Fence_Release(fence);
    ID3D12GraphicsCommandList_Release(list);
    ID3D12CommandAllocator_Release(allocator);
    ID3D12Resource_Release(gpu);
    ID3D12Resource_Release(cpu);
    ID3D12PipelineState_Release(pso);
    ID3D12RootSignature_Release(signature);
    return !good;
}

static int test12(void) {
    HMODULE module = LoadLibraryA("d3d12.dll");
    PFN_D3D12_CREATE_DEVICE create =
        (PFN_D3D12_CREATE_DEVICE)GetProcAddress(module, "D3D12CreateDevice");
    if (!create)
        return 1;
    ID3D12Device *device = NULL;
    CHECK(create(NULL, D3D_FEATURE_LEVEL_11_0, &IID_ID3D12Device, (void **)&device));
    REPORT("d3d12", "%d", 1);
    D3D12_FEATURE_DATA_D3D12_OPTIONS5 opts = {0};
    if (SUCCEEDED(ID3D12Device_CheckFeatureSupport(device, D3D12_FEATURE_D3D12_OPTIONS5, &opts,
                                                   sizeof(opts))))
        REPORT("dxr", "%d", opts.RaytracingTier);
    for (int model = 0x69; model >= 0x51; --model) {
        if (model > 0x51 && model < 0x60)
            continue;
        D3D12_FEATURE_DATA_SHADER_MODEL query = {(D3D_SHADER_MODEL)model};
        if (SUCCEEDED(ID3D12Device_CheckFeatureSupport(device, D3D12_FEATURE_SHADER_MODEL, &query,
                                                       sizeof(query)))) {
            REPORT("model", "%x", query.HighestShaderModel);
            break;
        }
    }
    D3D12_COMMAND_QUEUE_DESC desc = {0};
    ID3D12CommandQueue *queue = NULL;
    CHECK(ID3D12Device_CreateCommandQueue(device, &desc, &IID_ID3D12CommandQueue, (void **)&queue));
    REPORT("queue", "%d", 1);
    int status = checkCompute(module, device, queue);
    ID3D12CommandQueue_Release(queue);
    ID3D12Device_Release(device);
    return status;
}

static int testVulkan(void) {
    HMODULE module = LoadLibraryA("vulkan-1.dll");
    PFN_vkGetInstanceProcAddr load =
        (PFN_vkGetInstanceProcAddr)GetProcAddress(module, "vkGetInstanceProcAddr");
    if (!load)
        return 1;
    VkInstance instance = VK_NULL_HANDLE;
#define LOAD(name)                                                                                 \
    PFN_##name name = (PFN_##name)load(instance, #name);                                           \
    if (!name)                                                                                     \
    return 1
    LOAD(vkCreateInstance);
    VkApplicationInfo app = {.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO,
                             .pApplicationName = "Johnny",
                             .apiVersion = VK_API_VERSION_1_0};
    PFN_vkEnumerateInstanceVersion version =
        (PFN_vkEnumerateInstanceVersion)load(instance, "vkEnumerateInstanceVersion");
    if (version)
        version(&app.apiVersion);
    VkInstanceCreateInfo info = {.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
                                 .pApplicationInfo = &app};
    VK_CHECK(vkCreateInstance(&info, NULL, &instance));
    LOAD(vkEnumeratePhysicalDevices);
    LOAD(vkGetPhysicalDeviceProperties);
    LOAD(vkGetPhysicalDeviceQueueFamilyProperties);
    LOAD(vkCreateDevice);
    LOAD(vkDestroyDevice);
    LOAD(vkDestroyInstance);
    uint32_t count = 16;
    VkPhysicalDevice physical[16];
    VK_CHECK(vkEnumeratePhysicalDevices(instance, &count, physical));
    for (uint32_t n = 0; n < count; n++) {
        VkPhysicalDeviceProperties props;
        vkGetPhysicalDeviceProperties(physical[n], &props);
        uint32_t families = 64;
        VkQueueFamilyProperties queues[64];
        vkGetPhysicalDeviceQueueFamilyProperties(physical[n], &families, queues);
        for (uint32_t i = 0; i < families; i++) {
            if (!(queues[i].queueFlags & VK_QUEUE_GRAPHICS_BIT))
                continue;
            float priority = 1.0;
            VkDeviceQueueCreateInfo q = {.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
                                         .queueFamilyIndex = i,
                                         .queueCount = 1,
                                         .pQueuePriorities = &priority};
            VkDeviceCreateInfo desc = {.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
                                       .queueCreateInfoCount = 1,
                                       .pQueueCreateInfos = &q};
            VkDevice device;
            VK_CHECK(vkCreateDevice(physical[n], &desc, NULL, &device));
            printf("JOHNNY vulkan=%u.%u.%u\n", VK_VERSION_MAJOR(props.apiVersion),
                   VK_VERSION_MINOR(props.apiVersion), VK_VERSION_PATCH(props.apiVersion));
            REPORT("adapter", "%s", props.deviceName);
            vkDestroyDevice(device, NULL);
            vkDestroyInstance(instance, NULL);
            return 0;
        }
    }
    return 1;
}

int main(int argc, char **argv) {
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX);
    if (argc == 2) {
        if (!strcmp(argv[1], "vk"))
            return testVulkan();
        if (!strcmp(argv[1], "d3d11"))
            return test11();
        if (!strcmp(argv[1], "d3d12"))
            return test12();
    }
    return 2;
}
