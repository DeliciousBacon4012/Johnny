import MetalKit
import SwiftUI

// The preview runs a Metal fragment shader with analytic ray/sphere intersections.
// It doesn't require a hardware acceleration structure or touch a Windows process.
enum StudioShader {
    static let source = """
        #include <metal_stdlib>
        using namespace metal;
        vertex float4 studioVertex(uint id [[vertex_id]]) {
            return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0, 1);
        }
        constant float4 balls[] = {
            float4(0.35,1.15,0.0,1.15),
            float4(-1.18,0.64,1.01,0.64),
            float4(1.82,0.46,0.87,0.46),
            float4(-1.41,1.99,-0.17,0.29),
            float4(0.26,0.30,1.57,0.30)
        };
        constant float3 tints[] = {
            float3(0.89,0.95,1.0),float3(1.0,0.20,0.04),float3(0.37,0.2,1.0),
            float3(0.97,0.58,0.11),float3(0.03,0.69,0.99)
        };
        float3 sky(float3 d, float3 sun) {
            float3 c = mix(float3(1.1,0.4,0.26),float3(0.17,0.085,0.56),smoothstep(-0.18,0.26,d.y));
            c = mix(c,float3(0.035,0.06,0.2),smoothstep(0.2,0.76,d.y));
            float s = saturate(dot(d,sun));
            c += float3(1.0,0.64,0.22)*(pow(s,42.0)*2.6+smoothstep(0.996,0.997,s)*9.0);
            c += float3(0.21,0.44,0.89)*pow(saturate(dot(d,normalize(float3(-1.0,0.23,-0.76)))),9.0);
            // Softboxes and overhead lighting reflected in polished surfaces.
            c += float3(3.4,4.3,7.4)*smoothstep(0.945,0.965,d.y)*smoothstep(-0.1,0.1,d.x);
            if (abs(d.z)<0.095 && d.x<0 && d.y>0.0) c+=float3(4.0,4.5,5.0);
            return c;
        }
        float sphereHit(float3 p,float3 d,float4 s) {
            float3 o=p-s.xyz;
            float b=dot(o,d), h=b*b-dot(o,o)+s.w*s.w;
            if (h<=0.0) return 1000.0;
            float t=-b-sqrt(h);
            return t>0.0005?t:1000.0;
        }
        float3 trace(float3 p,float3 d,float3 sun,int limit) {
            float3 light=0.0, weight=1.0;
            for(int bounce=0;bounce<=limit;bounce++) {
                float t=d.y < -0.0001 ? -p.y/d.y : 1000.0;
                int target=-1;
                for(int i=0;i<5;i++){
                    float hit=sphereHit(p,d,balls[i]);
                    if(hit<t){ t=hit;target=i; }
                }
                if(t>=90.0) { light+=weight*sky(d,sun); break; }
                p+=d*t;
                float3 n=target<0 ? float3(0,1,0) : normalize(p-balls[target].xyz);
                float3 base=target<0 ? float3(0.085,0.063,0.18):tints[target];
                float occ=1.0, shadow=1.0;
                for(int k=0;k<5;k++) {
                    if(k==target) continue;
                    float3 v=balls[k].xyz-p;
                    float distance=max(0.0,length(v)-balls[k].w);
                    occ*=1.0-0.82*exp(-distance*4.0);
                    float a=dot(sun,v);
                    if(a>0.0) shadow*=smoothstep(-0.18,0.22,length(v-sun*a)-balls[k].w);
                }
                float edge=pow(1.0-saturate(-dot(d,n)),5.0);
                float mirror=target==0 ? 0.91 : (target<0?0.41:0.26);
                mirror=mix(mirror,1.0,edge);
                if(target<0) {
                    float2 q=abs(fract(p.xz*0.65)-0.5);
                    base+=float3(0.08,0.062,0.16)*smoothstep(0.485,0.50,max(q.x,q.y))*exp(-t*0.1);
                    float fade=smoothstep(7.0,30.0,t);
                    light+=weight*fade*sky(d,sun);
                    weight*=1.0-fade;
                }
                float3 diffuse=base*occ*(float3(0.64,0.62,1.0)*(0.6+0.4*n.y)+float3(1.8,1.22,0.88)*saturate(dot(n,sun))*shadow);
                light+=weight*diffuse*(1.0-mirror);
                weight*=mirror*occ;
                d=reflect(d,n);
                p+=n*0.002;
                if(bounce==limit) light+=weight*sky(d,sun);
            }
            return light;
        }
        fragment float4 studioFragment(float4 coord [[position]], constant float4& u [[buffer(0)]]) {
            float2 screen=(coord.xy-float2(0.69,0.445)*u.xy)/u.y;
            float3 camera=float3(0,1.64,5.8);

            float3 sun=normalize(float3(sin(u.z)*1.6,0.23+0.18*cos(u.z),-0.76));
            float3 c=0.0;
            for(int k=0;k<4;k++){
                float2 offset=(float2(k%2,k/2)-0.5)*0.5/u.y;
                float2 uv=screen+offset;
                float3 ray=normalize(float3(uv.x,-uv.y-0.102,-1.60));
                c+=trace(camera,ray,sun,int(u.w))*0.25;
            }
            c=c/(0.84+c);
            c=pow(max(c,0.0),float3(0.4545));
            return float4(c,1.0);
        }
        """
    static func pipeline(device: MTLDevice) throws -> MTLRenderPipelineState {
        let library = try device.makeLibrary(source: source, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "studioVertex")
        desc.fragmentFunction = library.makeFunction(name: "studioFragment")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try device.makeRenderPipelineState(descriptor: desc)
    }
}

private final class StudioView: MTKView {
    var pipeline: MTLRenderPipelineState?
    var queue: MTLCommandQueue?
    var angle: Float = 1
    var bounces: Float = 3
    override func draw(_ dirtyRect: NSRect) {
        guard let pipeline, let command = queue?.makeCommandBuffer(),
            let pass = currentRenderPassDescriptor, let surface = currentDrawable,
            let encoder = command.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        var params = SIMD4<Float>(Float(surface.texture.width), Float(surface.texture.height), angle, bounces)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&params, length: MemoryLayout.size(ofValue: params), index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.present(surface)
        command.commit()
    }
}

private struct StudioCanvas: NSViewRepresentable {
    var angle: Double
    var bounces: Int
    @Binding var failed: Bool

    func makeNSView(context: Context) -> StudioView {
        let view = StudioView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        if let device = view.device {
            view.queue = device.makeCommandQueue()
            view.pipeline = try? StudioShader.pipeline(device: device)
        }
        if view.pipeline == nil || view.queue == nil { Task { @MainActor in failed = true } }
        return view
    }
    func updateNSView(_ view: StudioView, context: Context) {
        view.angle = Float(angle)
        view.bounces = Float(bounces)
        view.needsDisplay = true
    }
}

struct RayStudio: View {
    @State var angle = 0.68
    @State var bounces = 3
    @State var failed = false
    var body: some View {
        ZStack(alignment: .leading) {
            if failed { Color.indigo } else { StudioCanvas(angle: angle, bounces: bounces, failed: $failed) }
            LinearGradient(
                colors: [Color(rgb: 0x0d0b27).opacity(0.97), Color(rgb: 0x140e30).opacity(0.77), .clear],
                startPoint: .leading, endPoint: UnitPoint(x: 0.53, y: 0.5))
            VStack(alignment: .leading, spacing: 12) {
                Text("Ray Studio").font(.system(size: 28, weight: .bold, design: .rounded))
                if failed {
                    Text("Metal preview unavailable")
                } else {
                    Text("Native Metal preview").foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    HStack {
                        Image(systemName: "sun.min")
                        Slider(value: $angle, in: -1.6...1.6).tint(.white).accessibilityLabel(
                            "Light direction")
                        Image(systemName: "sun.max")
                    }.frame(width: 185)
                    Stepper("Reflections  \(bounces)", value: $bounces, in: 0...6).fixedSize()
                }
            }.padding(24).foregroundStyle(.white).environment(\.colorScheme, .dark)
        }.frame(height: 215).clipShape(.rect(cornerRadius: 22))
    }
}
