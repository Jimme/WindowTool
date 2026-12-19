# 开发说明

主要 AHK 模块按职责保留在根目录；运行数据位于程序目录，不必为调整目录形式改变配置路径。

- `WindowTool.ahk`：入口、窗口定位、编译元数据。
- `TrayManager.ahk`：单实例、托盘、隐藏窗口及恢复记录。
- `Hotkeys.ahk`：功能定义、快捷键注册、录制器和关闭前保存检查。
- `Startup.ahk`：当前用户管理员登录任务、提权设置及旧快捷方式迁移。
- `Settings.ahk`：五标签页统一界面、配置状态、诊断和内置许可证查看。
- `SettingsViewport.ahk` 负责小工作区布局、滚动和键盘焦点跟随。
- `assets/WindowTool.ico` 是托盘、标题栏和关于页图标，构建时嵌入 EXE，按原始字节校验 SHA-256。
- `SettingsAppearance.ahk`：集中配色、原生标签、框线、键位框和列表表头的局部绘制，以及高对比度回退。
- `Updates.ahk`：手动更新检查、版本比较及网络错误处理。
- `tests/Fixture.ahk`：专用测试窗口。
- `tests/SelfTest.ahk`：本地回归及测试辅助入口。
- `tests/StartupTest.ahk`：独立管理员自启集成测试。
- `tests/UpdateTest.ahk`：版本比较与更新请求专项测试。

在项目根目录运行：

```powershell
.\scripts\test.ps1
.\scripts\test.ps1 -Background
.\scripts\build.ps1
.\scripts\test.ps1 -Compiled

# 最终源码提交后打包，需事先备齐已核对的解释器源码归档
.\scripts\package.ps1
```

工具位置不同时可指定参数：

```powershell
.\scripts\build.ps1 -AhkPath '<AutoHotkey64.exe 的绝对路径>' -CompilerPath '<Ahk2Exe.exe 的绝对路径>'
.\scripts\test.ps1 -Compiled -AhkPath '<AutoHotkey64.exe 的绝对路径>'
```

运行 `./scripts/test-build-guards.ps1` 可用隔离样本验证编号、指纹和防覆盖检查。构建要求目标版本目录不存在，已有 EXE 直接复测。当前三段版本下留存的旧版目录需包含原始 EXE 与 BUILD-INPUTS.json。构建中断时先检查残留目录和产物，保留已生成的 EXE，不要直接覆盖。

构建前按 [测试版编号与验收](RPD.md#测试版编号与验收) 核对编号与目标目录。已交付的测试版有改动时必须先确认新编号，禁止覆盖旧 EXE。构建脚本检查 Ahk2Exe 元数据和运行时版本号一致，将编译产物与说明放入 `release/<版本>/`。部署到其他安装位置是独立步骤。

测试脚本默认使用本机 AutoHotkey v2。编译版测试在 `build-check/<版本>/` 中进行，并通过进程级环境变量 `WINDOWTOOL_AHK` 指定测试窗口使用的运行时；执行后恢复该环境变量。运行测试需要交互式 Windows 桌面，请不要并发启动多个测试实例。

使用 `-Background` 可单独检查隐藏控件、模拟绑定、配置和恢复队列，不显示主界面、不注册全局快捷键。报告单独保存为 `tests/background-results.txt`。它不覆盖前台录制、真实按键、焦点或实际登录，发布前仍需完整回归。

`-Compiled -Background` 只用于可信的本项目构建。脚本会离线检查未压缩 EXE 中的参数分派、后台测试函数和报告路径，并对测试副本复查。0.3.0 及无法识别的目标会被拒绝，不回退到前台测试。修改测试入口时请同步更新检测规则与构建保护用例。

个人配置、隐藏窗口记录、日志及测试产物均由 `.gitignore` 排除。若隐藏窗口逻辑、快捷键注册逻辑或录制器发生变化，应执行对应回归。纯说明文字修改不要求重新运行全部 GUI 测试。

`tests/StartupTest.ahk` 为管理员计划任务集成测试，请以当前用户的管理员权限运行。它创建带唯一进程 ID 的 `WindowTool.Test.Startup.*` 任务，验证交互式提权、登录触发、电池与常驻条件、快捷方式匹配和任务归属检查，正常结束时清理测试任务及链接。不会修改正式自启任务；强制结束测试后需检查残留。结果写入被 Git 忽略的 `tests/startup-results.txt`。手动运行任务不等于真实重新登录验证。

发布前还需核对许可证、第三方分发说明、版本号以及源码和二进制是否对应同一份最终代码。不要把模拟任务栏消息测试标成真实登录自启测试。

解释器源码和当前构建工具的对应关系见 [构建来源](BUILD-PROVENANCE.md)。

打包脚本不会下载依赖或上传文件。它要求 Git 工作区已提交、EXE 版本一致且对应解释器源码归档哈希正确，然后产生项目源码 ZIP、Windows ZIP 和 SHA256SUMS。重新构建后，应重新测试和打包；不能将旧 EXE 与新源码混合发布。

构建生成 `BUILD-INPUTS.json`，记录根目录与测试 AHK 源码、构建脚本、内嵌 LICENSE 的规范化内容 SHA-256，以及 EXE 和编译工具 SHA-256。打包前强制核验，新增、删除或修改构建输入均需重新构建。`scripts/build-inputs.ps1` 负责版本和指纹核对，`scripts/release-files.ps1` 限定可打包文件并拒绝额外文件。指纹是本地一致性检查，不是数字签名。

纯文档修正可提交到主分支，不升级程序版本，不替换已经发布的标签和附件。下一次发布时，按新的源码提交重新构建、测试和打包，确保分发源码与 EXE 一致。

设计规格、兼容性待验和视觉参考见 [RPD](RPD.md#主界面与交互)。本地试用件按 [RPD](RPD.md#测试版编号与验收) 确认独立编号，在该版本目录构建，并在隔离目录验证。完成源码及编译版回归后，用完整提交和同一份已受测的 EXE 试打包，检查 Windows ZIP 白名单、源码 ZIP、发行清单及校验和。试打包仅生成本地文件。

人工验收可在独立目录复制候选 EXE，建立 `tests` 子目录，再以 `WindowTool.exe --preview` 启动。该入口使用隔离配置、日志和窗口恢复记录，管理员自启仅供查看。退出前恢复测试窗口。`docs/ui-reference/` 留存经过评审的设计参考，临时实拍、调试、个人配置和报告在工作区之外或忽略目录中保存。
