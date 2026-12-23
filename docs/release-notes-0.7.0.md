# TrailStamp 0.7.0

交片时可以一起交付独立核验页和 JSON 清单。接收人用浏览器选择收到的目录，就能核对 JPEG 与 XMP，找出缺失、改动和额外文件。

- `--receipt check.html` 生成内置清单的离线页面。可搜索、筛选、查看摘要、复制差异清单。
- `--manifest manifest.json` 记录相对路径、字节数和 SHA-256。清单可与成品一起移动，也可分开保存。
- `--check-manifest manifest.json --folder DIR` 只读核对收到的文件，无需原片、轨迹和相机配置。
- 原有的多相机配置、续交与交付前核验均可使用这两种新输出。直接调用 MoonBit 定位库的接口保持兼容。
- `python tools/portable.py` 生成带完整许可声明的单文件命令行，复制到仅安装 Node.js 24 的电脑也能运行。

从项目目录运行 `python tests/delivery.py --demo recovery`。打开 `recovery/tagged/check.html`，先选择 `tagged` 再选择 `incomplete`，对照完整交付与三种差异。[使用步骤与结果对照](handoff.md) · [发行范围与来源](distribution.md)
