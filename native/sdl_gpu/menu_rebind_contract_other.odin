#+build !darwin

package alicorn_sdl_gpu

// Only macOS dispatches menu shortcuts through native key equivalents. Windows
// covers its HMENU refresh with a real-window unit test, and Linux has no native
// menu, so there is nothing to run here.
native_menu_rebind_contract_test :: proc() -> (result: Native_Validation_Result, ran: bool) {
	return Native_Validation_Result{ok=true}, false
}
