# TrailStamp 0.7.1

改进通过 ZIP 接收照片后的离线核验。解压时文件修改时间可能变成整秒，Windows 版 WebKit 偶尔会在读取时报告找不到文件。新版核验页会对这类错误重试，最多读取同一文件 20 次。读取成功后依旧检查完整内容，持续失败的文件会列为“读取失败”，拒绝访问时直接提示。

摄影者使用新版 `--receipt` 生成核验页即可。已生成的旧页面仍可使用，遇到读取问题时可改用 `--check-manifest` 核验。JSON 清单、照片、XMP 和定位库接口保持兼容。

运行 `python tests/delivery.py --demo recovery`，把 `recovery/tagged` 压缩后解压到其他目录。打开解压后的 `check.html`，选择它所在的整个 `tagged` 目录，三张照片都应相符。再选择 `recovery/incomplete` 查看三种差异。[交片与接收](handoff.md) · [许可与来源](distribution.md)
