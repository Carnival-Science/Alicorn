package main

import "core:fmt"
import ui "alicorn:ui"

// Compact, app-owned status card; its informational note participates in normal
// text measurement and wraps to the card's available width.
cue_catalog_status :: proc(ctx: ^ui.UI, ready: bool, count: int) {
 if ui.panel(ctx, key="catalog-status-card", padding=10, gap=4) {
  if ready {
   ui.text(ctx, fmt.tprintf("Library ready: %d takes", count), size=14)
   ui.text(ctx, "Available for this take", key="catalog-available-note")
  } else {
   ui.text(ctx, "Preparing take metadata…", size=14)
  }
 }
}
