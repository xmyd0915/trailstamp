# TrailStamp 0.5.0

多台相机可以在同一份行程配置中分别校时，一次交付整趟行程的照片、离线报告和 GeoJSON。此前的 `--photos` 和直接传照片方式继续可用。

## 按相机校时

`--project trip.json` 为每台相机保存照片目录、时区和零至两组对时记录。照片自己的 Exif 时区仍优先；单点修正固定偏差，双点在测量区间内修正漂移。相机名称成为输出子目录，照片的原有子目录继续保留。

报告可搜索相机名称，查看校时前 UTC、校正量并展开对时依据。GeoJSON 和 JSON 状态行也记录相机与校时信息。`--dry-run` 的位置与正式成品逐张对应。

```sh
python tests/project.py --demo demo
moon run cmd/main --target js -- --project demo/trip.json --dry-run --report demo/preview.html
moon run cmd/main --target js -- --project demo/trip.json --report demo/index.html --geojson demo/photos.geojson
```

演示通过原始实拍照片的副本构造不同钟表设置，包含六张可定位照片和一张损坏照片。退出码 2 表示这张损坏照片需要处理。原始照片与轨迹从固定上游版本取得并校验摘要，未收进发布包。[配置与说明](../README.md#多台相机一次交片)

## 不同电脑与目录布局

配置内路径相对于 JSON 文件所在目录，接受 UTF-8 BOM。用 `/` 分隔的相对路径可以随着行程移动，在其他工作目录重新打开也无需改配置。

程序在写出第一张照片前检查全部配置、轨迹与相机输出根目录。未知字段、重复键、非法对时或路径关系会直接报错。输出可以放在输入目录的下级目录中并被完整排除，但不能等于输入根或进入另一台相机的输入目录。符号链接和 Windows 目录联接不能绕过这个边界。只读相机卡上的现有目录按文件身份比较，不创建大小写探针。

## 验证

两组构造时钟分别使用 UTC+08:00 和 UTC−08:00，第二组校正量为 −120000、−126000、−133000 毫秒。六张照片均回到原行程三个已知时刻与位置。ExifTool 读回坐标、海拔和 UTC，Pillow 比较解码像素；独立原始行程重算仍在完整回归中运行。

测试同时覆盖预览/交片一致、Exif 时区优先、单点校准、不同工作目录、移动整树、重复运行、配置错误、输出目录占用和只读 Unicode 相机卡。三平台流水线继续运行三个浏览器引擎；macOS 在普通 APFS、大小写敏感 APFS、exFAT 实际测试卷上运行完整照片流程。[复现程序](../tests/project.py) · [目录关系检查](../tests/project_paths.py) · [运行记录](https://github.com/xmyd0915/trailstamp/actions/workflows/ci.yml)

GitHub 和 MoonCakes 继续只发布含完整 MIT 许可的源码。编译依赖、第三方照片及本地生成的报告均不随包分发。[许可与来源](distribution.md)
