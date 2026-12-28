# 交付照片和接收核验

摄影者可保留相机原片、GPX 和校时配置，只交付定位副本和一份独立的核验页。核验页在接收方的电脑上读取所选目录，与交付时记录的文件名、大小和内容摘要逐项比较。全部操作均在本机完成。

## 收到 ZIP 时

先把整个压缩包解压到本机，再打开核验页。选中与交付时同一层级的成品目录，保留里面的相机子目录。如果页面同时出现一批“缺失”和“额外文件”，先检查相对路径是否统一多出或缺少一级目录。

有些解压工具只保留整秒的修改时间。Windows 上的 WebKit 有时在读取这样的文件时报告暂时找不到文件。0.7.1 及以后生成的核验页会对同一个文件做有限重试，读取成功后仍逐字节计算 SHA-256。持续失败会显示“读取失败”。请确认文件已下载到本机，待同步完成后重新选择目录，或用可信的 JSON 清单按下文的命令核验。已有的 HTML 保留生成时的代码。

## 用实拍样本走一遍

使用 MoonBit 1.0.0-rc3、Node.js 24 和 Python 3，从源码根目录运行。首次需要联网获取依赖和固定版本的 Exiv2 实拍照片与轨迹。脚本检查四个输入的 SHA-256，保留已有目录。

```sh
moon update
python tests/delivery.py --demo recovery
```

打开 `recovery/tagged/check.html`，选择 **tagged 文件夹本身**，目录中的三张照片都应相符。再选同级的 **incomplete** 文件夹。演示会用副本构造下列四种结果。

| 相对文件名 | 接收情况 | 命令行状态 |
| --- | --- | --- |
| Camera/FurnaceCreekInn.jpg | 与交付时一致 | `verified` |
| Camera/FurnaceCreekInn2.jpg | 大小相同，最后一个字节不同 | `changed` |
| Camera/FurnaceCreekInn3.jpg | 文件缺失 | `missing` |
| Camera/extra.jpg | 清单之外的额外照片 | `extra` |

点击“待处理”只显示三处差异。展开一行可查字节数和 SHA-256，使用“选中差异清单以便复制”后可将相对文件名和状态复制给交付方。重新选择完整目录可复核补交结果。

### 用另一台电脑的清单复核

仓库附有在 Windows 上生成的[三张实拍成品清单](../examples/handoff/manifest.json)。它与本机生成的清单分开存放。在源码目录运行下列命令，核对本机重建的三个成品是否与参照逐字节相符。

```sh
moon run cmd/main --target js -- --check-manifest examples/handoff/manifest.json --folder recovery/tagged
```

三行都应显示 `verified`。把最后一个目录换成 `recovery/incomplete`，对照上表检查差异。清单只对应此次演示的固定输入和校时参数。

## 交付方生成清单

把成品放在单独的目录里。例如 `trip.json` 中的 `out` 为 `tagged`，配置文件与当前工作目录相同。已有成品可以用原片、轨迹及原设置先验一遍。

```sh
moon run cmd/main --target js -- --project trip.json --verify --manifest tagged/manifest.json --receipt tagged/check.html
```

初次生成时去掉 `--verify`，中断后用 `--resume`。直接传照片或使用 `--photos` 的命令也支持这两个清单选项。`--manifest` 和 `--receipt` 可以分别使用。若只生成接收页，将这个 HTML 与成品一起交给收件人即可。生成的页面内置清单，不需要旁边另有 JSON 文件。

程序从本次预期的 JPEG 或 XMP 计算摘要，再按目录实际内容复核。某张图无法定位、成品有差异、链接不安全或出现额外媒体文件时，本次不出具完整清单。已成功保存的照片会保留。已有文档不会覆盖，复核后可换用新的清单文件名。预览 `--dry-run` 只检查计划，不能同时生成清单。

交付目标按文件后缀识别。若将 XMP 与原片放在同一目录，原片也会被识别成批次外的 JPEG。生成独立 XMP 清单时请用专用输出目录。

## 接收方批量核验

```sh
moon run cmd/main --target js -- --check-manifest recovery/tagged/manifest.json
moon run cmd/main --target js -- --check-manifest recovery/tagged/manifest.json --folder recovery/incomplete
```

省略 `--folder` 时检查清单所在目录。目录名称、盘符和上级目录均可变化，清单下的相对目录层级要保留。第一条命令返回 0，第二条返回 2。每行 JSON 有 `path` 与 `status`。除上表外还有 `ambiguous`（规范化重名）、`unsafe`（链接或非常规媒体文件）与 `unreadable`（文件读取失败）。参数不合法、清单格式错误或目录无法枚举时返回 1。

## 交付清单 v1

UTF-8 JSON，允许开头的 BOM。以下为只包含第一张定位副本的清单，实际示例包含三条记录。

```json
{
  "version": 1,
  "algorithm": "sha256",
  "files": [
    {
      "path": "Camera/FurnaceCreekInn.jpg",
      "bytes": 39169,
      "sha256": "ed5c47e1488bdf34bae0075af6552ae7dd089bdc5ec78947ddffd39d40be47b7"
    }
  ]
}
```

- `files` 非空，单文件长度为 1 至 2,147,483,647 字节。摘要是完整文件的 SHA-256，使用 64 位小写十六进制。未知字段、重复键和重复路径均拒绝。
- 相对路径使用 `/` 分隔，按 Unicode NFC 比较，保留大小写。文件后缀限 `.jpg`、`.jpeg`、`.xmp`，识别后缀时忽略大小写。不同系统间请保留拼写。若目标卷不能同时保存两个只差大小写的文件，请先在源端分别放入独立子目录。
- 路径不得包含盘符、绝对路径、空组件、`.`、`..`、反斜杠或 Windows 保留文件名。命令行只从所选目录枚举出实际的文件，不会将清单条目拼成路径来读取。
- 输出目录和接收目录应使用实际文件夹。命令行拒绝以符号链接或目录联接充当根目录，拒绝目录内的链接及有多个硬链接的成品。Windows 下请将清单和报告保存成独立文件，不能使用 NTFS 备用数据流。浏览器无法识别文件系统中的链接关系，检查含链接的目录请用命令行。
- 浏览器逐份读取文件，内存需求随单张照片大小增加。命令行分块读回，适合大批量核验。浏览器只看得到文件夹选择器提供的文件。若浏览器屏蔽某些项目、不支持目录选择或 Web Crypto，使用命令行核验。核验期间请避免同时编辑或同步目录。
- 范围限 JPEG 和 XMP，其他格式的附件需另行核对。清单验证副本与交付时是否一致。请从可信来源保存清单，摘要本身不能确认发送人身份，也不能证明拍摄地点。核验页不嵌入原片、轨迹或坐标，文件名及目录名仍可见。

[命令行验证用例](../tests/manifest.py) · [浏览器验证](../tests/browser.cjs) · [样本及许可](distribution.md)
