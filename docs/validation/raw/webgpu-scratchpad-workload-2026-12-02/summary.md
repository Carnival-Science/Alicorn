# Scratchpad-shaped workload summary

Runs per scenario and renderer: 5. Frames: 24. CPU wall time only; no GPU execution or scanout.

`application_build` is description minus reconcile; `measure_text` is text shaping across measure and layout.

## typing

| Stage (median of per-run p95) | sdl-gpu | d3d12 | vulkan |
|---|---:|---:|---:|
| description | 0.371 | 0.362 | 0.362 |
| reconcile | 0.174 | 0.168 | 0.172 |
| reconcile_hash | 0.078 | 0.067 | 0.067 |
| reconcile_copy | 0.008 | 0.008 | 0.008 |
| structure_diff | 0.000 | 0.000 | 0.000 |
| measure | 0.051 | 0.045 | 0.043 |
| measure_text | 0.046 | 0.041 | 0.039 |
| layout | 0.001 | 0.001 | 0.001 |
| semantic_sync | 0.002 | 0.002 | 0.002 |
| paint | 0.007 | 0.007 | 0.007 |
| composition | 0.000 | 0.000 | 0.000 |
| finalize | 0.000 | 0.000 | 0.000 |
| application_build | 0.199 | 0.199 | 0.196 |
| reconcile_other | 0.040 | 0.038 | 0.040 |

## scroll

| Stage (median of per-run p95) | sdl-gpu | d3d12 | vulkan |
|---|---:|---:|---:|
| description | 0.318 | 0.325 | 0.301 |
| reconcile | 0.119 | 0.111 | 0.111 |
| reconcile_hash | 0.076 | 0.067 | 0.063 |
| reconcile_copy | 0.000 | 0.000 | 0.000 |
| structure_diff | 0.000 | 0.000 | 0.000 |
| measure | 0.000 | 0.000 | 0.000 |
| measure_text | 0.000 | 0.000 | 0.000 |
| layout | 0.002 | 0.001 | 0.001 |
| semantic_sync | 0.002 | 0.002 | 0.002 |
| paint | 0.000 | 0.000 | 0.000 |
| composition | 0.000 | 0.000 | 0.000 |
| finalize | 0.000 | 0.000 | 0.000 |
| application_build | 0.198 | 0.216 | 0.195 |
| reconcile_other | 0.043 | 0.042 | 0.044 |

## selection

| Stage (median of per-run p95) | sdl-gpu | d3d12 | vulkan |
|---|---:|---:|---:|
| description | 0.305 | 0.309 | 0.316 |
| reconcile | 0.123 | 0.114 | 0.113 |
| reconcile_hash | 0.074 | 0.065 | 0.065 |
| reconcile_copy | 0.000 | 0.000 | 0.000 |
| structure_diff | 0.000 | 0.000 | 0.000 |
| measure | 0.000 | 0.000 | 0.000 |
| measure_text | 0.000 | 0.000 | 0.000 |
| layout | 0.001 | 0.001 | 0.001 |
| semantic_sync | 0.002 | 0.002 | 0.002 |
| paint | 0.000 | 0.000 | 0.001 |
| composition | 0.000 | 0.000 | 0.000 |
| finalize | 0.000 | 0.000 | 0.000 |
| application_build | 0.192 | 0.191 | 0.198 |
| reconcile_other | 0.043 | 0.042 | 0.042 |

## resize

| Stage (median of per-run p95) | sdl-gpu | d3d12 | vulkan |
|---|---:|---:|---:|
| description | 0.521 | 0.468 | 0.462 |
| reconcile | 0.363 | 0.314 | 0.325 |
| reconcile_hash | 0.074 | 0.065 | 0.049 |
| reconcile_copy | 0.000 | 0.000 | 0.000 |
| structure_diff | 0.000 | 0.000 | 0.000 |
| measure | 0.000 | 0.000 | 0.000 |
| measure_text | 0.015 | 0.012 | 0.012 |
| layout | 0.178 | 0.159 | 0.159 |
| semantic_sync | 0.002 | 0.002 | 0.002 |
| paint | 0.031 | 0.029 | 0.023 |
| composition | 0.020 | 0.019 | 0.016 |
| finalize | 0.000 | 0.000 | 0.000 |
| application_build | 0.200 | 0.196 | 0.181 |
| reconcile_other | 0.048 | 0.046 | 0.041 |

## tabs

| Stage (median of per-run p95) | sdl-gpu | d3d12 | vulkan |
|---|---:|---:|---:|
| description | 0.301 | 0.306 | 0.299 |
| reconcile | 0.113 | 0.112 | 0.116 |
| reconcile_hash | 0.067 | 0.063 | 0.069 |
| reconcile_copy | 0.000 | 0.000 | 0.000 |
| structure_diff | 0.000 | 0.000 | 0.000 |
| measure | 0.000 | 0.000 | 0.000 |
| measure_text | 0.000 | 0.000 | 0.000 |
| layout | 0.001 | 0.001 | 0.001 |
| semantic_sync | 0.002 | 0.002 | 0.002 |
| paint | 0.000 | 0.000 | 0.000 |
| composition | 0.000 | 0.000 | 0.000 |
| finalize | 0.000 | 0.000 | 0.000 |
| application_build | 0.192 | 0.193 | 0.195 |
| reconcile_other | 0.040 | 0.041 | 0.041 |

## churn

| Stage (median of per-run p95) | sdl-gpu | d3d12 | vulkan |
|---|---:|---:|---:|
| description | 0.869 | 0.825 | 0.866 |
| reconcile | 0.645 | 0.595 | 0.617 |
| reconcile_hash | 0.064 | 0.057 | 0.062 |
| reconcile_copy | 0.064 | 0.063 | 0.068 |
| structure_diff | 0.000 | 0.000 | 0.000 |
| measure | 0.231 | 0.215 | 0.229 |
| measure_text | 0.217 | 0.200 | 0.214 |
| layout | 0.181 | 0.157 | 0.178 |
| semantic_sync | 0.003 | 0.002 | 0.002 |
| paint | 0.047 | 0.045 | 0.045 |
| composition | 0.028 | 0.025 | 0.023 |
| finalize | 0.000 | 0.000 | 0.000 |
| application_build | 0.231 | 0.235 | 0.249 |
| reconcile_other | 0.056 | 0.054 | 0.059 |

## idle

| Stage (median of per-run p95) | sdl-gpu | d3d12 | vulkan |
|---|---:|---:|---:|
| description | 0.121 | 0.120 | 0.129 |
| reconcile | 0.032 | 0.032 | 0.038 |
| reconcile_hash | 0.016 | 0.014 | 0.019 |
| reconcile_copy | 0.000 | 0.000 | 0.000 |
| structure_diff | 0.000 | 0.000 | 0.000 |
| measure | 0.000 | 0.000 | 0.000 |
| measure_text | 0.000 | 0.000 | 0.000 |
| layout | 0.000 | 0.000 | 0.000 |
| semantic_sync | 0.001 | 0.001 | 0.001 |
| paint | 0.000 | 0.000 | 0.000 |
| composition | 0.000 | 0.000 | 0.000 |
| finalize | 0.000 | 0.000 | 0.000 |
| application_build | 0.087 | 0.087 | 0.091 |
| reconcile_other | 0.016 | 0.016 | 0.016 |

## Description percentiles (median across runs)

| Scenario | Renderer | p50 (ms) | p95 (ms) | p99 (ms) |
|---|---|---:|---:|---:|
| typing | sdl-gpu | 0.310 | 0.371 | 0.379 |
| typing | d3d12 | 0.239 | 0.362 | 0.385 |
| typing | vulkan | 0.256 | 0.362 | 0.396 |
| scroll | sdl-gpu | 0.267 | 0.318 | 0.338 |
| scroll | d3d12 | 0.257 | 0.325 | 0.365 |
| scroll | vulkan | 0.224 | 0.301 | 0.313 |
| selection | sdl-gpu | 0.235 | 0.305 | 0.338 |
| selection | d3d12 | 0.196 | 0.309 | 0.318 |
| selection | vulkan | 0.235 | 0.316 | 0.341 |
| resize | sdl-gpu | 0.249 | 0.521 | 0.625 |
| resize | d3d12 | 0.270 | 0.468 | 0.562 |
| resize | vulkan | 0.210 | 0.462 | 0.484 |
| tabs | sdl-gpu | 0.206 | 0.301 | 0.323 |
| tabs | d3d12 | 0.226 | 0.306 | 0.350 |
| tabs | vulkan | 0.240 | 0.299 | 0.323 |
| churn | sdl-gpu | 0.705 | 0.869 | 0.870 |
| churn | d3d12 | 0.687 | 0.825 | 0.863 |
| churn | vulkan | 0.661 | 0.866 | 0.918 |
| idle | sdl-gpu | 0.121 | 0.121 | 0.121 |
| idle | d3d12 | 0.120 | 0.120 | 0.120 |
| idle | vulkan | 0.129 | 0.129 | 0.129 |

## Retained-work counters (median across runs)

| Scenario | Renderer | descriptions emitted | reused | exact-match reuses | structure-sequence matches | reconcile | measure | text shapes | layout | paint | compose | full finalize passes | semantic changes | persistent alloc calls | scratch alloc calls |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| typing | sdl-gpu | 3,588 | 3,566 | 3,566 | 23 | 3,588 | 22 | 22 | 0 | 22 | 22 | 0 | 45 | 564 | 1,383 |
| typing | d3d12 | 3,519 | 3,497 | 3,497 | 23 | 3,519 | 22 | 22 | 0 | 22 | 22 | 0 | 45 | 655 | 1,383 |
| typing | vulkan | 3,519 | 3,497 | 3,497 | 23 | 3,519 | 22 | 22 | 0 | 22 | 22 | 0 | 45 | 655 | 1,383 |
| scroll | sdl-gpu | 3,588 | 3,588 | 3,588 | 23 | 3,588 | 0 | 0 | 0 | 0 | 0 | 0 | 23 | 189 | 437 |
| scroll | d3d12 | 3,519 | 3,519 | 3,519 | 23 | 3,519 | 0 | 0 | 0 | 0 | 0 | 0 | 23 | 280 | 437 |
| scroll | vulkan | 3,519 | 3,519 | 3,519 | 23 | 3,519 | 0 | 0 | 0 | 0 | 0 | 0 | 23 | 280 | 437 |
| selection | sdl-gpu | 3,588 | 3,588 | 3,588 | 23 | 3,588 | 0 | 0 | 0 | 1 | 115 | 1 | 23 | 195 | 439 |
| selection | d3d12 | 3,519 | 3,519 | 3,519 | 23 | 3,519 | 0 | 0 | 0 | 1 | 112 | 1 | 23 | 286 | 439 |
| selection | vulkan | 3,519 | 3,519 | 3,519 | 23 | 3,519 | 0 | 0 | 0 | 1 | 112 | 1 | 23 | 286 | 439 |
| resize | sdl-gpu | 3,672 | 3,658 | 3,650 | 22 | 3,672 | 209 | 54 | 404 | 179 | 232 | 2 | 51 | 837 | 1,280 |
| resize | d3d12 | 3,603 | 3,589 | 3,581 | 22 | 3,603 | 201 | 54 | 396 | 176 | 226 | 2 | 50 | 914 | 1,269 |
| resize | vulkan | 3,603 | 3,589 | 3,581 | 22 | 3,603 | 201 | 54 | 396 | 176 | 226 | 2 | 50 | 914 | 1,269 |
| tabs | sdl-gpu | 3,588 | 3,588 | 3,588 | 23 | 3,588 | 0 | 0 | 0 | 0 | 0 | 0 | 23 | 189 | 437 |
| tabs | d3d12 | 3,519 | 3,519 | 3,519 | 23 | 3,519 | 0 | 0 | 0 | 0 | 0 | 0 | 23 | 280 | 437 |
| tabs | vulkan | 3,519 | 3,519 | 3,519 | 23 | 3,519 | 0 | 0 | 0 | 0 | 0 | 0 | 23 | 280 | 437 |
| churn | sdl-gpu | 3,588 | 2,048 | 2,048 | 23 | 3,588 | 3,410 | 154 | 3,982 | 1,738 | 2,508 | 22 | 155 | 9,499 | 7,246 |
| churn | d3d12 | 3,519 | 1,979 | 1,979 | 23 | 3,519 | 3,278 | 154 | 3,938 | 1,738 | 2,442 | 22 | 155 | 9,502 | 7,180 |
| churn | vulkan | 3,519 | 1,979 | 1,979 | 23 | 3,519 | 3,278 | 154 | 3,938 | 1,738 | 2,442 | 22 | 155 | 9,502 | 7,180 |
| idle | sdl-gpu | 156 | 156 | 156 | 1 | 156 | 0 | 0 | 0 | 0 | 0 | 0 | 1 | 4 | 19 |
| idle | d3d12 | 153 | 153 | 153 | 1 | 153 | 0 | 0 | 0 | 0 | 0 | 0 | 1 | 8 | 19 |
| idle | vulkan | 153 | 153 | 153 | 1 | 153 | 0 | 0 | 0 | 0 | 0 | 0 | 1 | 8 | 19 |

