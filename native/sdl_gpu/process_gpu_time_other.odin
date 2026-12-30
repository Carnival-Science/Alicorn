#+build !windows
package alicorn_sdl_gpu

// macOS records GPU time with tools/point_marker_gpu_time.py.
process_gpu_time_ns :: proc() -> (ns: i64, ok: bool) { return }
