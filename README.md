# HYBOX 官网 · Netlify 自动构建

本仓库存放 HYBOX 官网静态站源码。APK **不入库**，构建时由 `build.sh` 从 Gitee Release 现拉并计算 SHA-256，再生成可发布目录 `dist/`。

## 换版发布

换版**只需改仓库根目录的 `version.txt`**（一行，格式 `x.y.z`，如 `2.8.6`），然后 push。Netlify 会自动触发构建，无需手动改 HTML。

`build.sh` 会依次完成：

1. 读取并校验 `version.txt` 中的版本号；
2. 从 `https://gitee.com/hyin0315/hybox-release/releases/download/v${VER}/Hybox_v${VER}_Danmaku.apk` 下载 APK（失败重试 2 次），校验大小与 ZIP 魔数；
3. 计算 APK 的 SHA-256；
4. 把 `index.html` 中的版本号、校验值、下载链接精确替换为新值；
5. 拷贝 `assets/` 与 APK 到 `dist/`，自检后打印 `BUILD OK ...`。

## Netlify 配置

- **Build command**: `bash build.sh`
- **Publish directory**: `dist`

## 本地验证

```bash
bash build.sh
```

自检通过会输出 `BUILD OK version=<版本> sha256=<校验值>`，并在 `dist/` 下生成完整站点。
