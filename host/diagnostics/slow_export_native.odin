#+build !js

package diagnostics

import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"

// The worker owns an immutable recorder copy. It never borrows the runtime or
// touches SDL, and the host joins it before freeing the job on shutdown.
Slow_Export_Job :: struct {
	root: string,
	state: Slow_Capture,
	clock: Clock_Calibration,
	recorder: Recorder,
}

slow_export_write :: proc(data: rawptr) {
	job := cast(^Slow_Export_Job)data
	if job == nil { return }
	stamp, _, valid := timestamp(time.now())
	if !valid { fmt.eprintln("[alicorn-slow-capture] timestamp failed"); return }
	directory, _, ok, failure := create_bundle(job.root, stamp, 1)
	if !ok { fmt.eprintln("[alicorn-slow-capture] create failed", failure); return }
	timeline := fmt.tprintf("%s/timeline.json", directory)
	if !write_timeline(timeline, &job.recorder, job.clock) {
		fmt.eprintln("[alicorn-slow-capture] timeline write failed", directory)
		return
	}
	manifest := fmt.tprintf(
		`{{"schema":1,"kind":"alicorn-slow-capture","reason":"slow_presented_host_step","trigger_ns":%d,"trigger_sequence":%d,"elapsed_ns":%d,"threshold_ns":%d,"last_sequence":%d,"pointer_events_included":false}}`,
		job.state.trigger_ns, job.state.trigger_sequence, job.state.elapsed_ns,
		job.state.threshold_ns, job.recorder.sequence,
	)
	if err := os.write_entire_file(fmt.tprintf("%s/manifest.json", directory), manifest); err != nil {
		fmt.eprintln("[alicorn-slow-capture] manifest write failed", err)
		return
	}
	fmt.println("[alicorn-slow-capture] saved", directory)
}

Slow_Export :: struct {
	job: ^Slow_Export_Job,
	worker: ^thread.Thread,
}

slow_export_start :: proc(output: ^Slow_Export, root: string, state: Slow_Capture, recorder: ^Recorder, clock: Clock_Calibration) -> bool {
	if output == nil || output.job != nil || root == "" || recorder == nil { return false }
	owned_root, err := strings.clone(root)
	if err != nil { return false }
	job := new(Slow_Export_Job)
	if job == nil { delete(owned_root); return false }
	job.root = owned_root
	job.state = state
	job.clock = clock
	job.recorder = recorder^
	job.recorder.pointer_count = 0
	job.recorder.pointer_next_index = 0
	worker := thread.create_and_start_with_data(rawptr(job), slow_export_write, name="alicorn-slow-capture")
	if worker == nil {
		delete(owned_root)
		free(job)
		return false
	}
	output.job = job
	output.worker = worker
	return true
}

slow_export_stop :: proc(output: ^Slow_Export) {
	if output == nil || output.worker == nil { return }
	thread.join(output.worker)
	thread.destroy(output.worker)
	delete(output.job.root)
	free(output.job)
	output^ = {}
}
