// GPU-accelerated (OpenGL) GLB viewer demo.
// Build: ./magc examples/glb_viewer_gpu.mg --link -o /tmp/glb_viewer_gpu
// Run:   LD_LIBRARY_PATH=lib /tmp/glb_viewer_gpu FanghHa_Building_Blende.glb [--once]

use "lib/glb_gl.mg";

fn main(int argc, char** argv) -> int {
    return glb_gpu_run_args("FanghHa_Building_Blende.glb", argc, argv);
}
