// Hardware accelerated model viewer. GLB is rendered by the OpenGL backend;
// FBX files are opened directly by the native ufbx path in that backend.
// Build: ./magc examples/glb_viewer.mg -o /tmp/magnetar_model_viewer
// Run:   /tmp/magnetar_glb_viewer [scene.glb] [texture_dir] [--once]

use "lib/glb_gl.mg";

fn main(int argc, char** argv) -> int {
    return glb_gpu_run_args("FanghHa_Building_Blende.glb", argc, argv);
}
