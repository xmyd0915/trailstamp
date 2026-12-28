# TrailStamp 0.8.0

照片索引和旅行日志应用现在可以直接调用 `parse_timestamp`，将相机时间和 GPX 时间换算成 UTC 毫秒。时区、闰年、亚秒和跨日换算在 JS、Wasm GC、Wasm 与原生后端使用相同的 MoonBit 实现。UTC 年份越过四位数范围时会给出错误。

在安装 MoonBit 1.0.0-rc3 后，从源码目录运行 `moon update` 和 `moon run examples/library --target wasm-gc`，即可从实际相机时间和两个轨迹点计算拍摄位置。需要处理 JPEG 文件时使用 Node.js 24。[快速上手](../README.md) · [实拍交付](handoff.md)

源码包仅收录指定的代码、示例、文档、测试和许可文件。打包检查会在独立副本中加入模拟相册和定位输出，核对再次打包后的文件清单。自行构建的单文件程序保留自有和依赖组件的许可与声明。[来源与分发](distribution.md)
