# Burrow：Mole CLI 的图形前端

一个原生 SwiftUI macOS 应用，把开源免费的 [Mole](https://github.com/tw93/Mole) 命令行工具（`mo`）包装成图形界面。
它不重新实现任何清理逻辑，所有操作都通过 `mo` 的公开接口完成（`--json`、`--dry-run`、`--list`、`--yes`），因此安全规则、保护名单和操作日志都与命令行完全一致。

> Burrow 是个人项目，与 Mole 及其付费的 Mole for Mac 没有关联。按照 Mole 的 TRADEMARK.md，本项目不使用 Mole 的名称和图标。

## 功能

| 页面 | 对应命令 | 说明 |
|---|---|---|
| 系统状态 | `mo status --json` | 每 2 秒刷新：健康评分、CPU（含趋势和每核）、内存、磁盘、网络、电池、进程 |
| 磁盘分析 | `mo analyze --json [路径]` | 占用排行，双击文件夹深入，面包屑返回，右键可在访达中显示或移到废纸篓 |
| 深度清理 | `mo clean --dry-run` → `mo clean` | 先预览并按分类列出，确认后执行（仅用户级）；也可在终端完整清理 |
| 卸载应用 | `mo uninstall --list` / `--dry-run` | 应用列表和卸载预览；真正卸载在终端中进行（需要逐项确认） |
| 项目清理 | `mo purge --dry-run` → `mo purge --yes` | 清理旧项目的 build、node_modules 等 |
| 系统优化 | `mo optimize --dry-run` → `mo optimize` | 先检查，再执行 |
| 更多工具 | installer / slim / clean --external / touchid / update | 预览在应用内，需要交互的步骤交给终端 |
| 清理记录 | `mo history --json` | 运行记录和删除的文件 |

需要交互选择、确认或管理员密码的步骤会打开「终端」执行对应命令，不会绕过 Mole 的确认流程。

## 构建

需要 macOS 14+ 和 Xcode 命令行工具（Swift 5.9+），以及已经安装的 `mo`
（应用会在 `~/.local/bin`、`/opt/homebrew/bin`、`/usr/local/bin` 中查找）。

```bash
./scripts/build-app.sh      # 生成 dist/Burrow.app
open dist/Burrow.app
```

开发时也可以直接运行 `swift run`。

## 许可证与致谢

Burrow 的代码以 [MIT](LICENSE) 许可证发布。

Burrow 只是在运行时调用另外安装的 `mo` 命令，本身不包含 Mole 的任何代码。Mole 以 GPL-3.0 发布，版权归其作者 [tw93](https://github.com/tw93) 所有。所有的清理、分析和安全判断都由 Mole 完成，感谢 Mole 项目。
