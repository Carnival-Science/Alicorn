package main

import "core:os"
import host "../sdl_gpu"

// An optional argument names a directory for the captures.
main :: proc() { host.RunTextSpecimen(os.args[1] if len(os.args) > 1 else "") }
