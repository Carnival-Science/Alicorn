# Matched-description workload matrix

Runs per scenario: 5; frames: 32; idle hold: 1200 ms.
All timing values are host CPU wall time, not GPU execution time.

## Per-scenario medians

| Scenario | Renderer | Submits | Describe | Wake | Build p50/p95/p99 us | Encode p50/p95/p99 us | Submit p50 us | Idle ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| identical | sdl-gpu | 32 | 32 | 31 | 31.0/39.3/42.3 | 60.5/94.4/1,062.8 | 182.9 | 2,199 |
| identical | webgpu-d3d12 | 32 | 32 | 31 | 23.6/37.0/41.8 | 89.1/134.2/135.1 | 64.9 | 1,201 |
| identical | webgpu-vulkan | 32 | 32 | 31 | 20.8/39.1/40.9 | 44.1/97.3/101.8 | 40.2 | 1,201 |
| transform | sdl-gpu | 36 | 1 | 0 | 4,188.7/4,188.7/4,188.7 | 44.3/69.3/980.7 | 151.5 | 2,383 |
| transform | webgpu-d3d12 | 37 | 1 | 0 | 8.7/14.3/18.2 | 119.3/195.6/621.4 | 63.9 | 1,201 |
| transform | webgpu-vulkan | 37 | 1 | 0 | 6.9/12.7/14.1 | 55.3/167.3/225.6 | 42.0 | 1,201 |
| color | sdl-gpu | 32 | 32 | 31 | 29.1/44.0/48.8 | 51.3/72.2/964.3 | 179.2 | 2,201 |
| color | webgpu-d3d12 | 32 | 32 | 31 | 33.4/46.9/50.0 | 132.1/179.8/183.8 | 74.4 | 1,201 |
| color | webgpu-vulkan | 32 | 32 | 31 | 27.7/43.7/48.3 | 67.3/100.4/197.7 | 46.4 | 1,201 |
| layout | sdl-gpu | 32 | 32 | 31 | 34.5/73.5/81.2 | 39.8/100.9/969.0 | 152.5 | 2,206 |
| layout | webgpu-d3d12 | 32 | 32 | 31 | 40.0/61.0/66.3 | 118.8/165.3/193.4 | 64.3 | 1,201 |
| layout | webgpu-vulkan | 32 | 32 | 31 | 36.3/64.5/69.2 | 57.4/100.9/174.4 | 41.6 | 1,201 |
| scroll-1000 | sdl-gpu | 32 | 33 | 31 | 93.3/185.1/188.9 | 130.3/817.3/2,929.3 | 182.2 | 2,201 |
| scroll-1000 | webgpu-d3d12 | 32 | 33 | 31 | 83.0/171.2/175.6 | 165.7/335.7/355.9 | 63.9 | 1,201 |
| scroll-1000 | webgpu-vulkan | 32 | 33 | 31 | 84.2/182.2/189.5 | 121.8/226.9/318.1 | 46.2 | 1,201 |
| scroll-10000 | sdl-gpu | 32 | 33 | 31 | 89.6/177.1/207.5 | 113.3/1,018.2/3,142.5 | 165.4 | 2,204 |
| scroll-10000 | webgpu-d3d12 | 32 | 33 | 31 | 85.9/172.8/187.6 | 161.5/329.4/374.0 | 64.6 | 1,201 |
| scroll-10000 | webgpu-vulkan | 32 | 33 | 31 | 95.3/178.3/184.3 | 130.8/233.6/411.6 | 49.6 | 1,201 |
| multiwindow | sdl-gpu | 30 | 2 | 1 | 33.6/33.6/33.6 | 33.2/52.9/1,041.0 | 136.0 | 2,379 |
| multiwindow | webgpu-d3d12 | 37 | 1 | 1 | 8.0/15.6/17.3 | 102.1/167.1/178.4 | 59.6 | 1,201 |
| multiwindow | webgpu-vulkan | 37 | 1 | 1 | 8.9/15.1/17.3 | 59.9/160.8/183.2 | 50.3 | 1,202 |
| settled | sdl-gpu | 1 | 1 | 0 | 4,389.2/4,389.2/4,389.2 | 3,039.7/3,039.7/3,039.7 | 610.2 | 2,990 |
| settled | webgpu-d3d12 | 1 | 1 | 0 | 4,109.9/4,109.9/4,109.9 | 1,004.8/1,004.8/1,004.8 | 1,514.7 | 1,201 |
| settled | webgpu-vulkan | 1 | 1 | 0 | 4,239.3/4,239.3/4,239.3 | 933.0/933.0/933.0 | 95.4 | 1,201 |

## Expectations

| Scenario | Renderer | Expectation | Result | Evidence |
| --- | --- | --- | --- | --- |
| identical | sdl-gpu | every planned frame is presented | PASS | submissions=32 expected=32 |
| identical | sdl-gpu | description passes stay within the bounded frame budget | PASS | describe_calls=32 planned=32 (at most one bounded stabilization pass) |
| identical | sdl-gpu | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| identical | webgpu-d3d12 | every planned frame is presented | PASS | submissions=32 expected=32 |
| identical | webgpu-d3d12 | description passes stay within the bounded frame budget | PASS | describe_calls=32 planned=32 (at most one bounded stabilization pass) |
| identical | webgpu-d3d12 | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| identical | webgpu-vulkan | every planned frame is presented | PASS | submissions=32 expected=32 |
| identical | webgpu-vulkan | description passes stay within the bounded frame budget | PASS | describe_calls=32 planned=32 (at most one bounded stabilization pass) |
| identical | webgpu-vulkan | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| identical | all | SDL_GPU and WebGPU receive the same description count | PASS | describe_calls=32 |
| identical | sdl-gpu | identical text geometry is not rebuilt or re-uploaded | PASS | text_rebuilds=1 text_vertex_uploads=1 |
| identical | sdl-gpu | identical icon/image/surface geometry is not re-uploaded | PASS | icon=0 image=0 surface=0 surface_encodes=0 |
| identical | sdl-gpu | identical solid geometry is not re-uploaded | FAIL | solid_vertex_uploads=32 (SDL_GPU reference re-uploads solid geometry per submitted frame) |
| identical | webgpu-d3d12 | identical text geometry is not rebuilt or re-uploaded | PASS | text_rebuilds=1 text_vertex_uploads=1 |
| identical | webgpu-d3d12 | identical icon/image/surface geometry is not re-uploaded | PASS | icon=0 image=0 surface=0 surface_encodes= |
| identical | webgpu-d3d12 | identical solid geometry is not rebuilt or re-uploaded | PASS | solid_mesh_rebuilds=1 solid_vertex_uploads=1 |
| identical | webgpu-vulkan | identical text geometry is not rebuilt or re-uploaded | PASS | text_rebuilds=1 text_vertex_uploads=1 |
| identical | webgpu-vulkan | identical icon/image/surface geometry is not re-uploaded | PASS | icon=0 image=0 surface=0 surface_encodes= |
| identical | webgpu-vulkan | identical solid geometry is not rebuilt or re-uploaded | PASS | solid_mesh_rebuilds=1 solid_vertex_uploads=1 |
| identical | sdl-gpu | identical text cache used for repeated descriptions | PASS | text_mesh_cache_hits=31 |
| transform | sdl-gpu | retained motion presents frames without a description | PASS | describe_calls=1 submissions=36 |
| transform | sdl-gpu | retained motion delivers no application wakes | PASS | wake_deliveries=0 |
| transform | webgpu-d3d12 | retained motion presents frames without a description | PASS | describe_calls=1 submissions=37 |
| transform | webgpu-d3d12 | retained motion delivers no application wakes | PASS | wake_deliveries=0 |
| transform | webgpu-vulkan | retained motion presents frames without a description | PASS | describe_calls=1 submissions=37 |
| transform | webgpu-vulkan | retained motion delivers no application wakes | PASS | wake_deliveries=0 |
| transform | all | SDL_GPU and WebGPU receive the same description count | PASS | describe_calls=1 |
| transform | sdl-gpu | transform-only motion keeps text geometry retained | PASS | text_mesh_rebuilds=1 |
| transform | sdl-gpu | transform-only motion avoids solid geometry re-upload | FAIL | solid_vertex_uploads=36 across 36 presented frames (no SDL_GPU transform buffer) |
| transform | webgpu-d3d12 | transform-only motion keeps text geometry retained | PASS | text_mesh_rebuilds=1 |
| transform | webgpu-d3d12 | transform-only motion updates transforms without geometry rebuilds | PASS | solid_transform_uploads=37 solid_mesh_rebuilds=1 solid_vertex_uploads=1 text_transform_uploads=37 |
| transform | webgpu-vulkan | transform-only motion keeps text geometry retained | PASS | text_mesh_rebuilds=1 |
| transform | webgpu-vulkan | transform-only motion updates transforms without geometry rebuilds | PASS | solid_transform_uploads=37 solid_mesh_rebuilds=1 solid_vertex_uploads=1 text_transform_uploads=37 |
| color | sdl-gpu | every planned frame is presented | PASS | submissions=32 expected=32 |
| color | sdl-gpu | description passes stay within the bounded frame budget | PASS | describe_calls=32 planned=32 (at most one bounded stabilization pass) |
| color | sdl-gpu | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| color | webgpu-d3d12 | every planned frame is presented | PASS | submissions=32 expected=32 |
| color | webgpu-d3d12 | description passes stay within the bounded frame budget | PASS | describe_calls=32 planned=32 (at most one bounded stabilization pass) |
| color | webgpu-d3d12 | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| color | webgpu-vulkan | every planned frame is presented | PASS | submissions=32 expected=32 |
| color | webgpu-vulkan | description passes stay within the bounded frame budget | PASS | describe_calls=32 planned=32 (at most one bounded stabilization pass) |
| color | webgpu-vulkan | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| color | all | SDL_GPU and WebGPU receive the same description count | PASS | describe_calls=32 |
| color | sdl-gpu | color animation leaves text/icon/image/surface geometry untouched | PASS | text=1 icon=1 image= surface_uploads=0 |
| color | sdl-gpu | color animation updates the changed solid content | PASS | solid_vertex_uploads=32 |
| color | webgpu-d3d12 | color animation leaves text/icon/image/surface geometry untouched | PASS | text=1 icon=1 image=1 surface_uploads=0 |
| color | webgpu-d3d12 | color animation updates the changed solid content | PASS | solid_vertex_uploads=32 |
| color | webgpu-vulkan | color animation leaves text/icon/image/surface geometry untouched | PASS | text=1 icon=1 image=1 surface_uploads=0 |
| color | webgpu-vulkan | color animation updates the changed solid content | PASS | solid_vertex_uploads=32 |
| layout | sdl-gpu | every planned frame is presented | PASS | submissions=32 expected=32 |
| layout | sdl-gpu | description passes stay within the bounded frame budget | PASS | describe_calls=32 planned=32 (at most one bounded stabilization pass) |
| layout | sdl-gpu | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| layout | webgpu-d3d12 | every planned frame is presented | PASS | submissions=32 expected=32 |
| layout | webgpu-d3d12 | description passes stay within the bounded frame budget | PASS | describe_calls=32 planned=32 (at most one bounded stabilization pass) |
| layout | webgpu-d3d12 | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| layout | webgpu-vulkan | every planned frame is presented | PASS | submissions=32 expected=32 |
| layout | webgpu-vulkan | description passes stay within the bounded frame budget | PASS | describe_calls=32 planned=32 (at most one bounded stabilization pass) |
| layout | webgpu-vulkan | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| layout | all | SDL_GPU and WebGPU receive the same description count | PASS | describe_calls=32 |
| layout | sdl-gpu | localized layout change keeps text/icon/image/surface geometry retained | PASS | text=1 icon=1 image= surface_uploads=0 |
| layout | sdl-gpu | localized layout change creates no retained-node churn | PASS | nodes_created=13 |
| layout | sdl-gpu | layout visits stay bounded per changed frame | PASS | layout_nodes_visited=242 threshold=768 |
| layout | sdl-gpu | localized layout updates the changed solid content | PASS | solid_vertex_uploads=32 |
| layout | webgpu-d3d12 | localized layout change keeps text/icon/image/surface geometry retained | PASS | text=1 icon=1 image=1 surface_uploads=0 |
| layout | webgpu-d3d12 | localized layout change creates no retained-node churn | PASS | nodes_created=12 |
| layout | webgpu-d3d12 | layout visits stay bounded per changed frame | PASS | layout_nodes_visited=178 threshold=768 |
| layout | webgpu-d3d12 | localized layout updates the changed solid content | PASS | solid_vertex_uploads=32 |
| layout | webgpu-vulkan | localized layout change keeps text/icon/image/surface geometry retained | PASS | text=1 icon=1 image=1 surface_uploads=0 |
| layout | webgpu-vulkan | localized layout change creates no retained-node churn | PASS | nodes_created=12 |
| layout | webgpu-vulkan | layout visits stay bounded per changed frame | PASS | layout_nodes_visited=178 threshold=768 |
| layout | webgpu-vulkan | localized layout updates the changed solid content | PASS | solid_vertex_uploads=32 |
| scroll-1000 | sdl-gpu | every planned frame is presented | PASS | submissions=32 expected=32 |
| scroll-1000 | sdl-gpu | description passes stay within the bounded frame budget | PASS | describe_calls=33 planned=32 (at most one bounded stabilization pass) |
| scroll-1000 | sdl-gpu | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| scroll-1000 | webgpu-d3d12 | every planned frame is presented | PASS | submissions=32 expected=32 |
| scroll-1000 | webgpu-d3d12 | description passes stay within the bounded frame budget | PASS | describe_calls=33 planned=32 (at most one bounded stabilization pass) |
| scroll-1000 | webgpu-d3d12 | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| scroll-1000 | webgpu-vulkan | every planned frame is presented | PASS | submissions=32 expected=32 |
| scroll-1000 | webgpu-vulkan | description passes stay within the bounded frame budget | PASS | describe_calls=33 planned=32 (at most one bounded stabilization pass) |
| scroll-1000 | webgpu-vulkan | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| scroll-1000 | all | SDL_GPU and WebGPU receive the same description count | PASS | describe_calls=33 |
| scroll-1000 | all | scroll work is measured per collection size | PASS | sdl-gpu(nodes=37 commands=627 shapes=27) webgpu-d3d12(nodes=36 commands=594 shapes=27) webgpu-vulkan(nodes=36 commands=594 shapes=27) |
| scroll-10000 | sdl-gpu | every planned frame is presented | PASS | submissions=32 expected=32 |
| scroll-10000 | sdl-gpu | description passes stay within the bounded frame budget | PASS | describe_calls=33 planned=32 (at most one bounded stabilization pass) |
| scroll-10000 | sdl-gpu | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| scroll-10000 | webgpu-d3d12 | every planned frame is presented | PASS | submissions=32 expected=32 |
| scroll-10000 | webgpu-d3d12 | description passes stay within the bounded frame budget | PASS | describe_calls=33 planned=32 (at most one bounded stabilization pass) |
| scroll-10000 | webgpu-d3d12 | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| scroll-10000 | webgpu-vulkan | every planned frame is presented | PASS | submissions=32 expected=32 |
| scroll-10000 | webgpu-vulkan | description passes stay within the bounded frame budget | PASS | describe_calls=33 planned=32 (at most one bounded stabilization pass) |
| scroll-10000 | webgpu-vulkan | exactly one application wake per additional frame | PASS | wake_deliveries=31 expected=31 |
| scroll-10000 | all | SDL_GPU and WebGPU receive the same description count | PASS | describe_calls=33 |
| scroll-10000 | all | scroll work is measured per collection size | PASS | sdl-gpu(nodes=37 commands=627 shapes=27) webgpu-d3d12(nodes=36 commands=594 shapes=27) webgpu-vulkan(nodes=36 commands=594 shapes=27) |
| multiwindow | sdl-gpu | motion descriptions are confined to host startup | PASS | describe_calls=2 description_span_ns=136162400 |
| multiwindow | sdl-gpu | only the scheduled auxiliary-close wake is delivered | PASS | wake_deliveries=1 |
| multiwindow | sdl-gpu | primary presents retained motion frames | PASS | submissions=30 |
| multiwindow | webgpu-d3d12 | motion descriptions are confined to host startup | PASS | describe_calls=1 description_span_ns=0 |
| multiwindow | webgpu-d3d12 | only the scheduled auxiliary-close wake is delivered | PASS | wake_deliveries=1 |
| multiwindow | webgpu-d3d12 | primary presents retained motion frames | PASS | submissions=37 |
| multiwindow | webgpu-vulkan | motion descriptions are confined to host startup | PASS | describe_calls=1 description_span_ns=0 |
| multiwindow | webgpu-vulkan | only the scheduled auxiliary-close wake is delivered | PASS | wake_deliveries=1 |
| multiwindow | webgpu-vulkan | primary presents retained motion frames | PASS | submissions=37 |
| multiwindow | all | SDL_GPU and WebGPU receive the same retained scene | PASS | describe_calls=SDL:2 WebGPU:1 (SDL startup resize may add one pre-motion pass) |
| multiwindow | sdl-gpu | auxiliary window describes once independently | PASS | aux_describe_calls=1 |
| multiwindow | sdl-gpu | auxiliary window receives no application wakes | PASS | aux_wake_deliveries=0 |
| multiwindow | sdl-gpu | primary window descriptions stay confined to startup | PASS | describe_calls=2 |
| multiwindow | webgpu-d3d12 | auxiliary window describes once independently | PASS | aux_describe_calls=1 |
| multiwindow | webgpu-d3d12 | auxiliary window receives no application wakes | PASS | aux_wake_deliveries=0 |
| multiwindow | webgpu-d3d12 | primary window descriptions stay confined to startup | PASS | describe_calls=1 |
| multiwindow | webgpu-vulkan | auxiliary window describes once independently | PASS | aux_describe_calls=1 |
| multiwindow | webgpu-vulkan | auxiliary window receives no application wakes | PASS | aux_wake_deliveries=0 |
| multiwindow | webgpu-vulkan | primary window descriptions stay confined to startup | PASS | describe_calls=1 |
| settled | sdl-gpu | retained presentation presents the settled frame once | PASS | submissions=1 |
| settled | sdl-gpu | settled interface delivers no application wakes | PASS | wake_deliveries=0 |
| settled | webgpu-d3d12 | retained presentation presents the settled frame once | PASS | submissions=1 |
| settled | webgpu-d3d12 | settled interface delivers no application wakes | PASS | wake_deliveries=0 |
| settled | webgpu-vulkan | retained presentation presents the settled frame once | PASS | submissions=1 |
| settled | webgpu-vulkan | settled interface delivers no application wakes | PASS | wake_deliveries=0 |
| settled | all | SDL_GPU and WebGPU receive the same description count | PASS | describe_calls=1 |
| settled | sdl-gpu | settled interface requests no additional frames | PASS | submissions=1 expected=1 |
| settled | sdl-gpu | settled interface delivers no additional application wakes | PASS | wake_deliveries=0 |
| settled | sdl-gpu | idle observation window is at least one second | PASS | idle_after_last_frame_ns=2990492600 |
| settled | webgpu-d3d12 | settled interface requests no additional frames | PASS | submissions=1 expected=1 |
| settled | webgpu-d3d12 | settled interface delivers no additional application wakes | PASS | wake_deliveries=0 |
| settled | webgpu-d3d12 | idle observation window is at least one second | PASS | idle_after_last_frame_ns=1201387900 |
| settled | webgpu-vulkan | settled interface requests no additional frames | PASS | submissions=1 expected=1 |
| settled | webgpu-vulkan | settled interface delivers no additional application wakes | PASS | wake_deliveries=0 |
| settled | webgpu-vulkan | idle observation window is at least one second | PASS | idle_after_last_frame_ns=1200740000 |
| scroll | sdl-gpu | scroll work stays bounded from scroll-1000 to scroll-10000 | PASS | commands scroll-1000=627 scroll-10000=627; nodes scroll-1000=37 scroll-10000=37 |
| scroll | webgpu-d3d12 | scroll work stays bounded from scroll-1000 to scroll-10000 | PASS | commands scroll-1000=594 scroll-10000=594; nodes scroll-1000=36 scroll-10000=36 |
| scroll | webgpu-vulkan | scroll work stays bounded from scroll-1000 to scroll-10000 | PASS | commands scroll-1000=594 scroll-10000=594; nodes scroll-1000=36 scroll-10000=36 |

Expectation failures: 2
- identical / sdl-gpu: identical solid geometry is not re-uploaded (solid_vertex_uploads=32 (SDL_GPU reference re-uploads solid geometry per submitted frame))
- transform / sdl-gpu: transform-only motion avoids solid geometry re-upload (solid_vertex_uploads=36 across 36 presented frames (no SDL_GPU transform buffer))
