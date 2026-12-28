# TrailStamp 0.8.1

在 [0.8.0 的跨平台时间解析](release-notes-0.8.0.md)基础上，实拍演示增加了下载重试与样本复用。运行 `python tests/reference.py --save-samples _build/field-samples`，可以把三个 JPEG 和一份 GPX 存到新目录，再使用 `--samples _build/field-samples` 离线复核。

每个文件只在短暂连接错误、超时或上游临时不可用时重试，最多四次。下载内容与固定版本的摘要不符会立即停止，不会将错误内容作为新样本写入。

只想先算一张照片的位置，可在源码目录执行 `moon update` 和 `moon run examples/library --target wasm-gc`。示例使用实际时间与两个采样点，无需下载照片。[快速上手](../README.md) · [交付与核对](handoff.md) · [来源与分发](distribution.md)
