#+build linux, darwin
package alicorn

import "core:sys/posix"

// scaling_clock counts what this thread executed, in nanoseconds. Time spent
// waiting for a processor while other tests or programs run does not count.
scaling_clock :: proc() -> u64 {
	now: posix.timespec
	posix.clock_gettime(.THREAD_CPUTIME_ID, &now)
	return u64(now.tv_sec)*1_000_000_000 + u64(now.tv_nsec)
}
