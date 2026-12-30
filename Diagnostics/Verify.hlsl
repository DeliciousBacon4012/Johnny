// The host validates every word after reading the GPU result back.
RWByteAddressBuffer outputBuffer : register(u0);
[numthreads(64,1,1)]
void main(uint3 tid : SV_DispatchThreadID) {
    uint i = tid.x;
    outputBuffer.Store(i * 4, i * i + 7 * i + 31);
}
