# TrailStamp

相机拍照，手机或手表记录路线。把 JPEG 和当天的 GPX 交给 TrailStamp，它会按拍摄时刻查找位置，为每张匹配的照片写一份 XMP，并列出定位用到的轨迹文件、轨迹段和前后两个 GPS 时刻。照片和轨迹都在本机处理。

## 给一组照片定位

在项目目录运行。以下示例使用 MoonBit 1.0.0-rc1 和 Node.js 24。第一次安装依赖需要联网。

```sh
moon update
moon run cmd/main --target js -- --track walk.gpx --offset +08:00 --out located IMG_001.jpg IMG_002.jpg
```

成功时会得到 `located/IMG_001.jpg.xmp` 和 `located/IMG_002.jpg.xmp`。若想在原图旁边创建同名伴随文件，把 `--out` 指向照片所在目录。已有的输出会被跳过。照片自带拍摄时区时优先采用；旧相机缺少这个字段时，`--offset` 填拍照时相机所用的 UTC 偏移。

每张照片输出一行 JSON。成功记录里的 `matches` 给出轨迹文件、从 1 开始计数的轨迹及分段编号、用于计算的起止 UTC 时间。两个时刻相同时，照片恰好落在一次 GPS 采样上。照片已有 GPS 时，`original_distance_m` 表示原坐标与轨迹推算坐标之间的水平距离，单位为米。跳过的照片带有 `reason`。退出码 0 表示全部成功，2 表示有照片被跳过，1 表示参数或轨迹文件出错。

## 两份轨迹与相机对时

手机中途重启、另外导出了一份 GPX 时，可以给出多个 `--track`。默认只在同一段里相隔最多 120 秒的连续采样间计算位置；`--max-gap` 可以调整这个间隔。轨迹中断、点上缺少时间、超出记录时段或两个行程给出冲突位置时，该照片会被跳过。

```sh
moon run cmd/main --target js -- --track morning.gpx --track afternoon.gpx --out located --offset +08:00 --max-gap 60 IMG_001.jpg IMG_002.jpg
```

如果知道某一刻相机快了两分钟，可传一个 `--sync 相机时刻=实际时刻` 修正整批照片。若出发与收工各对过一次时，可以传两组，程序会在这两个时刻之间校正逐渐累积的时差。以下示例中，相机早上快两分钟，下午已快两分十二秒。不同相机分别运行。

```sh
moon run cmd/main --target js -- --track walk.gpx --out calibrated --offset +08:00 --sync 2026-12-06T08:02:00+08:00=2026-12-06T08:00:00+08:00 --sync 2026-12-06T16:02:12+08:00=2026-12-06T16:00:00+08:00 IMG_001.jpg IMG_002.jpg
```

## 输入与输出

| 文件 | 使用的字段与行为 |
| --- | --- |
| GPX 1.0 / 1.1 | 读取一个或多个文件的 `trk/trkseg/trkpt`。使用带时区的时间、WGS 84 经纬度和可选海拔。按时间在经纬度上做线性插值，跨越 180° 经线时走较短方向。 |
| 带 Exif 的 JPEG | 读取 `DateTimeOriginal`、可选的 `SubSecTimeOriginal`、`OffsetTimeOriginal` 和已有 GPS 坐标。定位时间精确到毫秒。 |
| XMP | 使用 Adobe Exif 命名空间写 WGS 84 经纬度和 UTC 时间。两个端点均有海拔时写入海拔与正负方向。 |

轨迹解析使用 moongpx，照片元数据读取使用 moonmeta。坐标计算、断段和冲突判断、相机对时及 XMP 输出由 TrailStamp 实现。[GPX 1.1 规范](https://www.topografix.com/GPX/1/1/) · [CIPA Exif 3.1 与 XMP 映射标准](https://www.cipa.jp/e/std/std-sec.html) · [Adobe XMP Exif 属性](https://developer.adobe.com/xmp/docs/xmp-namespaces/exif/)

## 用真实照片复核

Exiv2 提供了美国 Furnace Creek 同一次行程的三张 JPEG 和一份 GPX 1.0。第一张拍摄于 2008-05-08 17:54:28 UTC，前后两个采样点相隔 11 秒。写出的坐标约为 36.44857533° N、116.85524490° W，海拔 −14.414 米。相机使用 UTC−08:00；改成 UTC−07:00 后，三张照片都落在无轨迹覆盖的时段。[固定版本的实拍照片和轨迹](https://github.com/Exiv2/exiv2/tree/95e9f03b7ffb95083900a0e19c9bfbb64d4ca29e/test/data)

```sh
moon test --target js
python tests/reference.py
python tests/reference.py --exiftool exiftool
```

第一条 Python 命令获取样本、校验 SHA-256，运行定位与断轨、时区和冲突用例。已有样本可加 `--samples 目录` 离线运行。第二条还会使用本机的 ExifTool 从原轨迹独立重算，并与实际写出的文件比较。也可以单独读回一张照片的结果。

```sh
exiftool -n -GPSLatitude -GPSLongitude -GPSAltitude -GPSDateTime located/IMG_001.jpg.xmp
```
