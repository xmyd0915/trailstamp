# 从相机时钟到交付照片

TrailStamp 0.1.0 的处理单位是一次行程。一次命令可以接收多份 GPX 和多张 JPEG。每张照片都单独给出定位结果或跳过原因，成功记录附有对应的文件、轨迹段和采样时间。

## 格式与输出

| 环节 | 数据约定 | 输出行为 |
| --- | --- | --- |
| 手机或手表轨迹 | GPX 1.0、1.1 的 `trk/trkseg/trkpt`，含 WGS 84 经纬度、带 UTC 偏移的时间、可选海拔 | 可混读两个版本。轨迹分段和无时间的点会中断插值。默认采样间隔上限 120 秒，精确落在采样点的照片可直接定位。 |
| 相机时钟 | JPEG Exif 的 `DateTimeOriginal`、可选 `SubSecTimeOriginal` 与 `OffsetTimeOriginal`，按 Exif 3.1 的字段定义 | 旧相机可用显式时区。一个同步点修正固定偏差，两个同步点校正其间的时钟漂移。每台相机可各自运行。 |
| JPEG 副本 | 大端序或小端序 Exif GPS IFD，写入经纬度及半球、UTC 日期和时间、坐标基准、可用海拔 | 图像压缩数据和原有相机数据的偏移保留。重写位置时清除无法从轨迹确定的旧海拔。含定位 XMP 或扩展 XMP 的图片可选择伴随文件输出。 |
| XMP 伴随文件 | Adobe Exif 命名空间，WGS 84 经纬度、UTC 时间、可用海拔及方向 | 写出 `照片原名.jpg.xmp`。同一输出名已存在时保留先前文件并给出原因。 |

[GPX 1.0 模式定义](https://www.topografix.com/GPX/1/0/gpx.xsd) · [GPX 1.1 规范](https://www.topografix.com/GPX/1/1/) · [CIPA Exif 规范与 XMP 映射](https://www.cipa.jp/e/std/std-sec.html) · [Adobe XMP GPS 属性](https://developer.adobe.com/xmp/docs/xmp-namespaces/exif/)

## 两次导出同一趟行程

复现程序从 Exiv2 的 Furnace Creek 实拍样本中提取原始 GPS 点，按采样时间拆成两份文件，模拟轨迹记录器中途重新开始记录。第一份是 GPX 1.0，有两个轨迹段。第二份是 GPX 1.1。一次处理三张原始 JPEG 时得到以下结果，表中时间均为 2008 年 5 月 8 日 UTC。[固定版本的原始行程](https://github.com/Exiv2/exiv2/tree/95e9f03b7ffb95083900a0e19c9bfbb64d4ca29e/test/data)

| 照片 | 拍摄时刻 | 来源及采样区间 | 输出纬度、经度 |
| --- | --- | --- | --- |
| FurnaceCreekInn.jpg | 17:54:28 | first.gpx，第 2 段，17:54:25 至 17:54:36 | 36.44857533，-116.85524490 |
| FurnaceCreekInn2.jpg | 17:54:34 | first.gpx，第 2 段，17:54:25 至 17:54:36 | 36.44858031，-116.85525775 |
| FurnaceCreekInn3.jpg | 17:54:41 | second.gpx，第 1 段，17:54:40 至 17:54:46 | 36.44858315，-116.85530428 |

把第二份文件的 17:54:40 和 17:54:46 划入两个分段后，前两张仍写出 XMP，第三张因断轨被跳过。同一个地点有两份相符记录、其中一份缺少海拔时，结果采用另一份可用的海拔，并列出两份来源。若同时刻的两个位置互相冲突，结果中会写明原因。

## 独立读回

在项目根目录运行。脚本校验四个输入文件的 SHA-256，分别执行单文件和双文件行程。安装 Pillow 和 ExifTool 时可同时核对解码像素和两种输出的实际 GPS 字段。

```sh
python tests/reference.py --pixels --exiftool exiftool
```

ExifTool 从原始 GPX 和三张照片各自的拍摄时间独立计算位置，再读回 TrailStamp 写出的 JPEG、XMP 并逐张比较。经纬度每轴的比对容差为 0.00000002 度，海拔容差为 0.00051 米，UTC 时刻逐张相等。上述容差衡量两种软件的计算与写出结果。实际定位精度还取决于采样信号、行走路线与相机对时。
