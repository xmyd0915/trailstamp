# TrailStamp

相机拍照，手机或手表记录路线。把 JPEG 和当天的 GPX 交给 TrailStamp，它会按拍摄时刻查找位置，生成带经纬度的 JPEG 副本或 XMP 伴随文件，并列出定位用到的轨迹文件、轨迹段和前后两个 GPS 时刻。照片和轨迹都在本机处理。

交片时可以附上一页[离线核验清单](docs/handoff.md)。接收人用浏览器选择收到的目录，即可找出缺片、内容变化和额外文件，无需安装 TrailStamp 或取得原片和轨迹。

## 先算出一张照片的位置

安装 [MoonBit](https://www.moonbitlang.com/download/) 1.0.0-rc3。下面的例子自带相机时间与两个 GPS 采样点，无需准备照片。首次获取依赖需要联网。

```sh
git clone https://github.com/xmyd0915/trailstamp.git
cd trailstamp
moon update
moon run examples/library --target wasm-gc
```

相机显示 2008 年 5 月 8 日 09:54:28，拍摄时区为 UTC−08:00。示例将时间换算成 UTC，在相隔 11 秒的两个轨迹点之间定位。输出中的 `latitude` 约为 `36.44857533`，`longitude` 约为 `-116.85524490`，`window_ms` 为 `11000`。

想直接看三张实拍照片的结果，另装 Node.js 24 和 Python 3，在同一目录运行 `python tests/delivery.py --demo recovery`。打开 `recovery/verified.html` 查看位置，打开 `recovery/tagged/check.html` 选择 `tagged` 和 `incomplete` 两个文件夹，对比完整与缺片的批次。[实拍来源和操作](docs/handoff.md)

## 给自己的照片定位

命令行需要 Node.js 24。将下面的轨迹、照片名和相机时区换成自己的数据，输出使用新目录。

```sh
moon run cmd/main --target js -- --track walk.gpx --offset +08:00 --out located IMG_001.jpg IMG_002.jpg
```

成功时会得到 `located/IMG_001.jpg.xmp` 和 `located/IMG_002.jpg.xmp`。若想在原图旁边创建同名伴随文件，把 `--out` 指向照片所在目录。已有的输出会被跳过。照片自带拍摄时区时优先采用；旧相机缺少这个字段时，`--offset` 填拍照时相机所用的 UTC 偏移。

每张照片输出一行 JSON。成功记录里的 `matches` 给出轨迹文件、从 1 开始计数的轨迹及分段编号、用于计算的起止 UTC 时间。两个时刻相同时，照片恰好落在一次 GPS 采样上。照片已有 GPS 时，`original_distance_m` 表示原坐标与轨迹推算坐标之间的水平距离，单位为米。跳过的照片带有 `reason`。退出码 0 表示全部成功，2 表示有照片被跳过，1 表示参数或轨迹文件出错。

## 一次处理整张存储卡

`--photos` 递归读取一个目录中的 `.jpg`、`.jpeg`，扩展名大小写均可。子目录层级会保留，因此 `相机 A/IMG_0001.JPG` 和 `相机 B/IMG_0001.JPG` 各有自己的输出位置。目录中的符号链接和本次输出目录会被跳过。重复执行时，已有文件逐张报告跳过。

```sh
moon run cmd/main --target js -- --track walk.gpx --offset +08:00 --photos photos --out tagged --format jpeg --report tagged/index.html
```

完成后用浏览器打开 `tagged/index.html`。结果页包含缩略图、坐标、UTC 拍摄时刻与轨迹来源，可以筛选待处理照片、搜索文件名或错误原因，并打开定位副本。页面在本机使用，照片链接相对于报告保存位置。一起移动照片目录和报告时，同一目录树内的链接继续有效。另存报告请给一个新文件名。

## 先预览定位结果

加上 `--dry-run`，先核对相机时区、定位坐标、轨迹来源和计划保存的路径。预览会完整检查照片读写格式和已存在的输出，但不会生成 JPEG 或 XMP，也不会为这些照片创建目录。可以另外指定一个 HTML 报告，浏览原图和预期位置。

```sh
moon run cmd/main --target js -- --track walk.gpx --offset +08:00 --photos photos --out tagged --format jpeg --dry-run --report preview.html
```

预览中的成功记录标为 `planned`，输出位置写在 `planned_jpeg` 或 `planned_sidecar` 中；页面显示“可定位”和计划路径。确认后去掉 `--dry-run`，并给报告换一个新文件名，再运行一次写出成品。重复的目标路径、已有输出和无法定位的照片都会列出原因。

## 在另一台电脑离线运行

在装有 MoonBit、Node.js 24 和 Python 3 的开发机上执行一次 `moon update` 和 `python tools/portable.py`。将生成的 `_build/portable/trailstamp.cjs` 复制到装有 Node.js 24 的电脑。下面两条命令均可离线运行。

```sh
node trailstamp.cjs --help
node trailstamp.cjs --check-manifest tagged/manifest.json
```

定位、续交和多相机处理也可直接使用该文件。将本文命令开头的 `moon run cmd/main --target js --` 替换为 `node trailstamp.cjs`，其余参数不变。只需要检查收件的用户也可以直接打开 [HTML 核验页](docs/handoff.md)。[文件内的许可与声明](docs/distribution.md)

## 交片中断后接着做

照片拷到一半中断，先用原来的照片、轨迹和校时设置核验，再补齐缺失文件。下面的命令沿用上面的整卡示例。每份报告都用新文件名。

```sh
moon run cmd/main --target js -- --track walk.gpx --offset +08:00 --photos photos --out tagged --format jpeg --verify --report before.html
moon run cmd/main --target js -- --track walk.gpx --offset +08:00 --photos photos --out tagged --format jpeg --resume --report resumed.html --geojson resumed.geojson
moon run cmd/main --target js -- --track walk.gpx --offset +08:00 --photos photos --out tagged --format jpeg --verify --report verified.html
```

| 成品现状 | `--verify` 核验 | `--resume` 续交 |
| --- | --- | --- |
| 与本次计算结果逐字节一致 | 核验通过 | 复用，保留原文件 |
| 缺失 | 列入待处理 | 补齐 |
| 有任何字节不同 | 列入待处理 | 列入待处理，保留现有版本 |

核验时不写照片、伴随文件或临时探针。省略 `--report` 和 `--geojson` 就只在终端输出。发现内容不符时，请先检查校时设置、轨迹和后期编辑记录。需要保留两套成品时，另选输出目录。

这两个选项同样适用于 XMP 和多相机行程。核验逐张处理当前输入，无法发现已经从原片目录移走的照片或多余的成品。XMP 核验只比较伴随文件内容。

**用三张实拍照片试一次。** 下面的命令会下载并校验固定来源的 Exiv2 样本，在新目录中模拟只交付第一张就中断的情况。已下载样本时可加 `--samples` 指定目录。

```sh
python tests/delivery.py --demo recovery
```

按顺序打开 `recovery/before.html`、`resumed.html`、`verified.html`。第一次核验发现两张缺片，续交时复用一张、补齐两张，最后三张全部通过。报告可按结果筛选，GeoJSON 只包含当次成功的照片。[核验范围与输出字段](docs/compatibility.md#断点续交与核验)

## 收到成品后独立核验

**接收方**打开 `recovery/tagged/check.html`，选择 `recovery/tagged`，三张照片应全部相符。再选择 `recovery/incomplete`，这份演示副本里有一张缺失、一张只改了一个字节、另一张额外加入。可以筛选待处理项、展开查看摘要或复制差异清单。浏览器只在本地读取所选文件。

**交付方**使用独立成品目录。给下面的命令加上自己的时区和文件路径即可写出 JPEG、JSON 清单及核验页。两个清单选项也可以单独用，支持 XMP、多相机 `--project`、续交 `--resume` 和交片前的 `--verify`。

```sh
moon run cmd/main --target js -- --track walk.gpx --offset +08:00 --photos photos --out tagged --format jpeg --manifest tagged/manifest.json --receipt tagged/check.html
```

**自动归档**时用 `--check-manifest` 核对复制到另一块盘的文件。省略 `--folder` 时检查清单所在目录。

```sh
moon run cmd/main --target js -- --check-manifest recovery/tagged/manifest.json --folder recovery/incomplete
```

只在这批照片全部交付成功、目录内容与清单相符时生成清单。保留一份可信的原始清单，便于收件人验证副本。核验范围为目录下的 JPEG 和 XMP，HTML、GeoJSON 和其他附件不参与。清单包含文件名、相对路径、字节数和 SHA-256，不含原片绝对路径、轨迹或坐标。带定位的照片本身仍含位置。[交片步骤、格式和跨平台说明](docs/handoff.md)

## 在结果页查看拍摄位置

HTML 报告自动附带离线位置总览，预览和正式交付都可使用。点上的数字表示组内照片张数。点击一个点，列表会显示对应照片并跳到第一张；照片下方的“返回位置总览”可以回到视图，“清除位置选择”恢复整组列表。

搜索文件名或切换“待处理”等状态时，点位和计数同步变化。同一位置及屏幕上邻近的位置合并显示，点击后可查看组内每一张照片；放大视图会重新分组。可以从空白处或照片点上拖动平移、按按钮缩放；聚焦视图后，方向键平移，`+` / `-` 缩放，`0` 容纳当前筛选中的全部位置。

视图按经纬度显示相对位置，北方朝上；跨越 180° 经线的照片会排列在相邻区域。所有内容随 HTML 保存，不加载在线地图、道路或地形底图，也不上传照片。需要叠加地图或其他观测数据时，可使用下方的 GeoJSON 导出。

## 把照片位置交给 GIS

`--geojson` 把成功定位的照片写成 RFC 7946 GeoJSON 点图层，GIS 软件可以按照片名、UTC 拍摄时刻和定位状态查阅。它也能与预览模式一起使用，此时只生成显式指定的报告和地图文件。

```sh
moon run cmd/main --target js -- --track walk.gpx --offset +08:00 --photos photos --out tagged --format jpeg --dry-run --report preview.html --geojson preview.geojson
```

坐标采用 WGS 84 的 `[经度, 纬度]`。`properties` 保留 `photo` 原路径、`name` 相对名称、`utc`、`status`、`output`、`output_format`、`matches` 轨迹采样依据以及可选的 `elevation_m`。海拔来自 GPX，缺少时为 `null`，几何使用二维坐标。预览图层的 `status` 为 `planned`，正式交付和核验成功后为 `located`。默认模式跳过已有成品。续交与核验的成功项另有 `delivery` 字段，取值为 `reused`、`written` 或 `verified`。跳过的照片留在 JSON 状态行和 HTML 待处理列表中，全部跳过时图层为空。报告可直接链接到同次生成的 GeoJSON。[GeoJSON 坐标约定](https://www.rfc-editor.org/rfc/rfc7946.html#section-4)

用 Fiona/GDAL 读回的复现命令如下。测试校验真实照片的点数、经纬度顺序、WGS 84 坐标系、海拔属性和中文文件名。

```sh
python -m pip install Fiona==1.10.1
python tests/reference.py --gis
```

## 交付带定位的照片

把输出格式设为 `jpeg`，为副本选一个新目录。生成的 `tagged/IMG_001.jpg` 自带标准 Exif GPS 字段，可以作为一张普通照片交付给读取 GPS 的相册。该命令只需 MoonBit 和 Node.js。查看器里仍然能读到原拍摄日期，JPEG 图像数据按字节复制。

```sh
moon run cmd/main --target js -- --track walk.gpx --offset +08:00 --out tagged --format jpeg IMG_001.jpg IMG_002.jpg
exiftool -n -GPSLatitude -GPSLongitude -GPSAltitude -GPSDateTime tagged/IMG_001.jpg
```

JPEG 模式沿用原 Exif 的字节序，保留相机厂商信息与缩略图的偏移。轨迹缺少海拔时，副本中会清除旧 GPS 海拔。若原图的内嵌 XMP 也记录了坐标，或含分块的扩展 XMP，程序会提示使用默认的 XMP 伴随文件，以免在同一张照片中留下两套定位。

## 两份轨迹与相机对时

手机中途重启、另外导出了一份 GPX 时，可以给出多个 `--track`。默认只在同一段里相隔最多 120 秒的连续采样间计算位置；`--max-gap` 可以调整这个间隔。轨迹中断、点上缺少时间、超出记录时段或两个行程给出冲突位置时，该照片会被跳过。

```sh
moon run cmd/main --target js -- --track morning.gpx --track afternoon.gpx --out located --offset +08:00 --max-gap 60 IMG_001.jpg IMG_002.jpg
```

如果知道某一刻相机快了两分钟，可传一个 `--sync 相机时刻=实际时刻` 修正整批照片。若出发与收工各对过一次时，可以传两组，程序会在这两个时刻之间校正逐渐累积的时差。以下示例中，相机早上快两分钟，下午已快两分十二秒。多台相机可以使用下方的行程配置，各自校时后一起交片。

```sh
moon run cmd/main --target js -- --track walk.gpx --out calibrated --offset +08:00 --sync 2026-12-06T08:02:00+08:00=2026-12-06T08:00:00+08:00 --sync 2026-12-06T16:02:12+08:00=2026-12-06T16:00:00+08:00 IMG_001.jpg IMG_002.jpg
```

## 多台相机一次交片

将每台相机的照片放在各自目录，在 `trip.json` 中保存轨迹、输出目录和每台相机的时区与对时记录。配置中的路径以 JSON 文件所在目录为起点，移动整套行程或从另一个终端目录启动时仍可使用。相机名称会成为输出子目录，两台相机的 `IMG_0001.JPG` 各自保留。

```json
{
  "version": 1,
  "tracks": ["walk.gpx"],
  "out": "tagged",
  "format": "jpeg",
  "cameras": [
    {"name": "相机 A", "photos": "photos/A", "offset": "+08:00"},
    {"name": "相机 B", "photos": "photos/B", "offset": "+08:00",
     "sync": [{"camera": "2026-12-06T08:02:00+08:00", "gps": "2026-12-06T08:00:00+08:00"}]}
  ]
}
```

先预览，再交付。下面的报告和 GeoJSON 路径按命令运行目录解释。

```sh
moon run cmd/main --target js -- --project trip.json --dry-run --report preview.html --geojson preview.geojson
moon run cmd/main --target js -- --project trip.json --report tagged/index.html --geojson tagged/photos.geojson
```

每台相机可省略 `sync`、填一个固定偏差或两个漂移校准点。每个对时点同时记录相机时间与真实时间，均需带时区；两点校准只用于两点之间的照片。照片自己的 Exif 时区仍优先于 `offset`。报告中可以搜索相机名称，逐张查看校时前 UTC、校正毫秒数并展开对时记录。JSON 状态行和 GeoJSON 同样保留这些信息。

程序会在写片前检查整份配置。字段拼错、重复 JSON 键、相机目录重叠、输出相机名称在当前磁盘上冲突时会直接指出原因。相机名称可以包含中文与空格，但不能使用路径分隔符、Windows 保留名称或以点、空格结尾。轨迹、照片、格式和时区统一写入配置。`--project` 可以加 `--report`、`--geojson`、`--manifest`、`--receipt`，还可以从 `--dry-run`、`--resume`、`--verify` 中选一个。[配置字段与结果对照](docs/compatibility.md#多相机行程配置)

也可以先生成一份完整演示，再运行上面的两条命令（将 `trip.json` 换成 `demo/trip.json`，报告可放在 `demo` 下）。演示下载固定版本的 Exiv2 照片与轨迹，使用副本构造两台相机的不同钟表设置，原始公开照片保持不变。

```sh
python tests/project.py --demo demo
moon run cmd/main --target js -- --project demo/trip.json --report demo/index.html --geojson demo/photos.geojson
```

演示得到六张定位副本和一张损坏照片的待处理记录，因此退出码为 2。打开 `demo/index.html` 可查看整组结果。[随包配置示例](examples/multi-camera/trip.json)

## 输入与输出

Furnace Creek 的三张照片可以由两份不同版本的 GPX 连续定位。输入版本、每张照片的轨迹段和实际坐标见双文件示例。[格式范围与行程复现](docs/compatibility.md)

| 文件 | 使用的字段与行为 |
| --- | --- |
| GPX 1.0 / 1.1 | 读取一个或多个 UTF-8 XML 文件的 `trk/trkseg/trkpt`，接受默认命名空间和带前缀的写法。使用带时区的时间、WGS 84 经纬度和可选海拔。按时间在经纬度上做线性插值，跨越 180° 经线时走较短方向。 |
| 带 Exif 的 JPEG | 读取 `DateTimeOriginal`、可选的 `SubSecTimeOriginal`、`OffsetTimeOriginal` 和已有 GPS 坐标。定位时间精确到毫秒。 |
| XMP | 使用 Adobe Exif 命名空间写 WGS 84 经纬度和 UTC 时间。两个端点均有海拔时写入海拔与正负方向。 |
| JPEG 副本 | 更新 Exif GPS IFD 中的版本、经纬度与半球、可选海拔与方向、UTC 日期与时间、坐标基准。接受大端序和小端序 Exif。 |

轨迹解析使用 moongpx，XML 命名空间由 Milky2018/xml 解析；照片元数据读取、TIFF 字段编码及 JPEG 段替换使用 moonmeta。坐标计算、断段和冲突判断、相机对时、GPX 命名空间适配、XMP 输出以及保留相机原始偏移的 GPS 目录更新由 TrailStamp 实现。[GPX 1.1 规范](https://www.topografix.com/GPX/1/1/) · [CIPA Exif 3.1 与 XMP 映射标准](https://www.cipa.jp/e/std/std-sec.html) · [Adobe XMP Exif 属性](https://developer.adobe.com/xmp/docs/xmp-namespaces/exif/)

## 运行平台与浏览器

命令行在 Windows、macOS 和 Linux 上使用相同参数，依赖 MoonBit 1.0.0-rc3 与 Node.js 24。Windows PowerShell 和 macOS/Linux 终端均可直接运行上面的单行命令；包含空格的路径用双引号括起。相机时间按 Exif 时区或 `--offset` 解释，更换电脑的系统时区不会改变定位结果。

离线报告在三种系统上分别用 Chromium、Firefox 和 WebKit 检查。可以用鼠标或键盘选择点位、搜索与筛选，整包移动后仍可显示和打开同一目录树内的照片。macOS 另在大小写敏感 APFS、普通 APFS 和 exFAT 测试卷上运行完整交付。[平台、磁盘与浏览器的复现范围](docs/compatibility.md#平台磁盘与浏览器)

## 在自己的 MoonBit 程序中定位

在自己的项目目录安装定位库，再在所用的 `moon.pkg` 中导入 `"xmyd0915/trailstamp" @trail`。[MoonCakes API 文档](https://mooncakes.io/docs/xmyd0915/trailstamp@0.8.1)

```sh
moon update
moon add xmyd0915/trailstamp@0.8.1
```

照片索引、旅行日志等程序可以把每个连续的轨迹段作为一组 `Fix` 传给 `TrackLog::new`，再把 UTC 毫秒时间传给 `locate_with_sources`。返回结果包含位置、原始轨迹段在数组中的索引和采样区间。随包示例使用 Furnace Creek 的两个实际 GPS 点，计算中间那张照片的位置。[完整示例](examples/library/main.mbt)

```sh
moon run examples/library --target wasm-gc
python tests/package_consumer.py
```

第二条命令打出 MoonCakes 格式的源码包，再从独立项目导入定位库，在 JS、Wasm GC、Wasm 和原生后端核对坐标。

在自己的程序中调用 `@trail.parse_timestamp("2008:05:08 09:54:28", fallback="-08:00")` 与 `@trail.parse_timestamp("2008-05-08T17:54:28Z")`，两次都会得到 `1210269268000L`。函数返回 UTC 毫秒，输入缺少时区或日期无效时抛出错误。可把返回值直接交给 `correct_clock` 和 `locate_with_sources`。

## 用真实照片复核

Exiv2 提供了美国 Furnace Creek 同一次行程的三张 JPEG 和一份 GPX 1.0。第一张拍摄于 2008-05-08 17:54:28 UTC，前后两个采样点相隔 11 秒。写出的坐标约为 36.44857533° N、116.85524490° W，海拔 −14.414 米。相机使用 UTC−08:00；改成 UTC−07:00 后，三张照片都落在无轨迹覆盖的时段。[固定版本的实拍照片和轨迹](https://github.com/Exiv2/exiv2/tree/95e9f03b7ffb95083900a0e19c9bfbb64d4ca29e/test/data)

```sh
moon test --target js
python tests/reference.py
python tests/reference.py --pixels --exiftool exiftool
```

第一条 Python 命令获取样本、校验 SHA-256，运行定位与断轨、时区和冲突用例。已有样本可加 `--samples 目录` 离线运行。第二条使用另行安装的 Pillow 比较每张原图和副本的解码像素，再用 ExifTool 从原轨迹独立重算、读取两种输出，并从带小端序 Exif 的样例中取回原缩略图。也可以单独读回一张照片的结果。

```sh
exiftool -n -GPSLatitude -GPSLongitude -GPSAltitude -GPSDateTime located/IMG_001.jpg.xmp
```

### 把实拍样本留在本机

第一次联网运行时，可把经过摘要核对的轨迹和照片保存在一个新目录。后续的演示可重复使用该目录。工具链和依赖安装完毕后，第二条命令可以断网运行。

```sh
python tests/reference.py --save-samples _build/field-samples
python tests/delivery.py --samples _build/field-samples --demo _build/field-demo
```

每个文件遇到超时或临时服务错误最多尝试 4 次。找不到文件或 SHA-256 不符会停止。使用已有样本时请保留四个文件的原名。

## 许可与来源

TrailStamp 使用 [MIT 许可证](LICENSE)。GitHub 与 MoonCakes 提供源码，构建依赖由 MoonBit 包管理器取得。[依赖版本、许可和验证样本来源](docs/distribution.md)
