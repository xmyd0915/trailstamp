# 源码、依赖与验证样本

TrailStamp 的自有源码采用 [MIT 许可证](../LICENSE)，版权人为 xmyd0915。GitHub 标签源码归档和 MoonCakes 软件包均包含这份完整文本。两个渠道提供相同版本的源码；编译时由 MoonBit 工具链获取下列依赖。

| 组件 | 版本 | 用途 | 许可与来源 |
| --- | --- | --- | --- |
| moongpx | 0.1.0 | GPX 数据模型与格式校验 | Apache-2.0，[上游](https://github.com/2973181701/moongpx) |
| Milky2018/xml | 0.4.1 | XML 命名空间事件读取与序列化 | Apache-2.0，[上游](https://github.com/moonbit-community/xml-mbt) |
| moonmeta | 0.1.0 | JPEG/Exif 读取、TIFF 字段编码及 JPEG 段替换 | Apache-2.0，[上游](https://github.com/shencangsheng513/moonmeta) |
| moonbitlang/x | 0.5.5 | 上述组件的运行支持 | Apache-2.0，[上游](https://github.com/moonbitlang/x) |
| MoonBit core | 1.0.0-rc1+3c0520448 | 标准库 | Apache-2.0 及上游 NOTICE 列出的声明，[上游](https://github.com/moonbitlang/core) |

发布归档包含 TrailStamp 源码、示例、测试和文档。依赖源码、编译后的 JavaScript/Wasm、第三方照片与本地生成的报告均不随包发布。重新分发自行构建的可执行程序时，应同时提供所包含组件的许可全文、版权声明及适用 NOTICE。

实拍验证使用 Exiv2 在固定提交 `95e9f03b7ffb95083900a0e19c9bfbb64d4ca29e` 中提供的 Furnace Creek 三张照片和一份轨迹。测试从上游下载并逐文件校验 SHA-256，不将这些文件收进发行包。双文件行程、命名空间变体和模拟相机目录均由这些固定输入在临时目录生成。[原始样本及上游许可](https://github.com/Exiv2/exiv2/tree/95e9f03b7ffb95083900a0e19c9bfbb64d4ca29e/test/data) · [摘要与下载入口](../tests/reference.py)

ExifTool、Pillow 和 Fiona/GDAL 是测试时独立安装的读者，摄影者运行定位命令不需要安装它们。`python tests/package_consumer.py` 检查源码包里的 MIT 全文和文件清单，再在独立目录编译定位库与命令行。

离线位置总览的 SVG 与页面代码由项目源码生成。`tests/browser.cjs` 是本项目的浏览器回归源码；运行该回归时另行安装 Playwright 及 Chromium、Firefox、WebKit 测试浏览器，它们不随 TrailStamp 发行包提供，使用报告也不需要安装它们。

接收方核验页中的界面、矢量图和脚本来自本项目的 [receipt.mbt](../cmd/main/receipt.mbt)。生成的 HTML 不嵌入 MoonBit 编译运行库或第三方脚本。SHA-256 由本机 Node.js 或浏览器的 Web Crypto 接口计算，页面不引用外部资源。
