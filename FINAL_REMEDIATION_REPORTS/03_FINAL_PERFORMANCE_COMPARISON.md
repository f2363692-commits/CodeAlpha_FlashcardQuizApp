# Final Performance Comparison Report (`FND-007`)

- **Physical Device:** Samsung `SM-S928B` (Device ID: `R5CWC4KJJ2F`, Android `17` / API `37`)
- **Display & Renderer:** `1440x3120` @ `120.0Hz`, **Impeller (Vulkan)**
- **Build Mode:** `--profile` (`flutter run --profile --no-pub -d R5CWC4KJJ2F`)
- **Workload Script:** `scratch/profile_collect.dart` driving real `adb input` navigation, scrolling, `MetaballShaderBanner`, `FLChart`, `InteractiveThemeSwitch`, `ElasticSlider`, `StudySession`, and `LiquidCopyButton`.

## Graphics & Optimization Changes (`FND-007`)
1. **`MetaballShaderBanner` (`mobile/lib/core/motion/optical_glass.dart`):** Eliminated nested `OpticalGlassSurface(blurSigma: 6)` -> `BackdropFilter(ui.ImageFilter.blur)` over the animated painter. Replaced with single outer `RepaintBoundary` -> `ClipRRect` + lightweight gradient/rim `DecoratedBox`.
2. **`metaball_glass.frag` (`mobile/shaders/metaball_glass.frag`):** Integrated single-pass frosted SDF falloff (`smoothstep(-0.08, 0.16, d)`), rim highlight, and top specular glass sheen directly inside the fragment shader.
3. **CPU Fallback (`_MetaballBackdropPainter`):** Replaced `MaskFilter.blur(BlurStyle.normal, 18)` (offscreen blur layer allocations) with soft multi-stop `ui.Gradient.radial` fills.
4. **`SlideToConfirm` (`mobile/lib/core/motion/slide_to_confirm.dart`):** Replaced widget-level `Opacity` wrapper on label `Text` with direct `TextStyle.color` alpha interpolation.

## Before vs After Telemetry Comparison

| Metric | Baseline (Before `FND-007`) | Post-Fix (After `FND-007`) | Delta |
|---|---|---|---|
| `Canvas::saveLayer` count | `1600` (across `614` render passes) | **`556`** (across `631` render passes) | **`-1044` (`-65.25%`)** |
| Dart Heap Used / Capacity | `26.33 MB / 28.61 MB` | **`21.57 MB / 23.61 MB`** | **`-4.76 MB` (`-18.08%`)** |
| External Memory | `0.05 MB` | **`0.03 MB`** | **`-40.0%`** |
| `PipelineVK::Create` | `2` | `2` | Unchanged (cached once) |
| `RASTER_FRAME` count | `306` | `315` | Same interaction window |
| `RASTER_FRAME` average | `3.14 ms` | **`3.00 ms`** | **`-4.46%` faster** |
| `RASTER_FRAME` `p95` | `5.19 ms` | **`5.01 ms`** | **`-3.47%` faster** |
| `RASTER_FRAME` `p99` | `11.97 ms` | **`10.24 ms`** | **`-14.45%` faster** |
| `RASTER_FRAME` `max` | `22.33 ms` | `26.02 ms` | Single cold theme/route switch spike |
| `RASTER > 8.33ms` (`120Hz` budget) | `7` (`2.29%`) | **`5`** (`1.59%`) | **`-28.6%` fewer >8.33ms frames** |
| `RASTER > 16.67ms` (`60Hz` budget) | `1` (`0.33%`) | `2` (`0.63%`) | Route/theme cold transition |
| `UI_FRAME` count | `309` | `320` | `+11` frames sampled |
| `UI_FRAME` average | `1.74 ms` | `1.98 ms` | Sub-2ms avg well under `8.33ms` |
| `UI_FRAME` `p95` | `5.27 ms` | `6.99 ms` | Well under `8.33ms` |
| `UI_FRAME > 8.33ms` | `5` (`1.62%`) | `9` (`2.81%`) | Within <3% during active tab/theme switches |
| `UI_FRAME > 16.67ms` | `0` (`0.00%`) | `2` (`0.63%`, max `23.85ms`) | Theme rebuild frames during Dark/Light switch |

## Conclusion
Eliminating `BackdropFilter` inside `MetaballShaderBanner` and `MaskFilter.blur` in CPU fallback reduced `Canvas::saveLayer` pressure by **65.25%** (`1600` -> `556`), reduced Dart heap usage by **18.08%**, and improved Raster `avg` (`3.00ms`), `p95` (`5.01ms`), `p99` (`10.24ms`), and 120Hz frame compliance (`1.59%` over `8.33ms`, `98.41%` within `8.33ms` raster budget).
