# 开发版管理

[Info.plist](../Info.plist) 是版本信息来源。`CFBundleShortVersionString` 存三段数字版本，`NotchShelfPrerelease` 存 `dev.N`，`CFBundleVersion` 存递增的整数构建号。通用页和打包脚本从这些字段读取版本。

1. 每次对外分发前递增开发序号和构建号。更新 README、CHANGELOG 并核对第三方许可。
2. 用 `./Scripts/version.sh` 查看版本。脚本只接受开发版格式。
3. 在 `main` 上构建、测试并提交。确认工作目录干净后，创建附注标签并打包。

```sh
version=$(./Scripts/version.sh)
git tag -a "v$version" -m "NotchShelf $version · 开发版"
./Scripts/package.sh
```

打包脚本从标签导出干净的源码，再构建、测试并验证解压后的签名和许可。产物保存在 `dist/v<版本>/`，包含源码 ZIP、应用 ZIP 和 SHA256SUMS。构建工具采用本地临时签名，不做公证。

已发布的标签保持不变。后续修复使用新开发序号。在 GitHub 上创建 Release 时选择 **Pre-release**，不设置为 Latest。

## 本机兼容

开发目录可用被 Git 忽略的 `.notchshelf-bundle-id` 文件保存旧版应用标识，文件仅含一行标识。独立发行包始终使用仓库的通用标识。两个标识使用各自的偏好和授权，请勿同时运行两份应用。
