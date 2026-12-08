#+build !windows
package main

// Not measured outside Windows. Zero means "unknown".
process_memory :: proc() -> (memory: Process_Memory) { return }
