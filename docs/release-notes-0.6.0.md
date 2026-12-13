# TrailStamp 0.6.0

交片途中遇到断电或移动硬盘断开，重新接好硬盘后可以继续处理。保留原片、GPX 和原有校时设置，先检查成品，再补齐缺片。

```sh
moon run cmd/main --target js -- --project trip.json --verify --report before.html
moon run cmd/main --target js -- --project trip.json --resume --report resumed.html --geojson resumed.geojson
moon run cmd/main --target js -- --project trip.json --verify --report verified.html
```

- `--verify` 逐张核对已有 JPEG 或 XMP 和当前预期字节。只指定核验时，无需向成品盘写入文件。
- `--resume` 复用相符文件，补齐缺失项。已有文件即使只差一个字节，也会保留下来并列为待处理。
- 报告可单独筛选已复用、已补齐的照片，地图随筛选更新。JSON 和 GeoJSON 的成功项增加 `delivery` 字段。

这两个选项也适用于直接传照片或整卡目录。原来的命令、行程配置第 1 版和 MoonBit 定位库接口保持兼容。核验范围由当前输入照片决定，XMP 仅核对伴随文件。

在一个新目录中运行 `python tests/delivery.py --demo recovery`，可以查看三张实拍照片从只交付一张到全部通过核验的三份报告。该命令从上游下载并检查固定样本。[演示与用法](../README.md#交片中断后接着做) · [格式与结果对照](compatibility.md#断点续交与核验) · [源码与许可](distribution.md)
