# ssh-mcp-kit

把「SSH MCP + 配套 Skill」打包成一个可复制、可迁移、可版本管理的工具包。默认由 **cc-switch** 统一管理 MCP 与 Skills，因此换机器时不需要手改 `opencode.json`。

- MCP 服务端：`@fangjunjie/ssh-mcp-server`（npx 即用）
- Skill：`ssh-mcp-helper`
- 配置目录：`~/.ssh-mcp/ssh-mcp-config.json`
- Skill 安装目录：`~/.agents/skills/ssh-mcp-helper`（cc-switch 统一存储）
- 导入方式：`ccswitch://v1/import?resource=mcp&...` 一键深链

## 目录结构

```text
ssh-mcp-kit/
├─ install.ps1                 # 一键安装入口
├─ kit.json                    # 版本与默认值
├─ README.md
└─ ssh-mcp-helper/             # 可独立安装的 Skill
   ├─ SKILL.md
   ├─ assets/
   │  ├─ config.example.json   # 脱敏示例
   │  ├─ profiles/             # minimal / readonly / workspace
   │  └─ templates/            # opencode / claude-code / cursor
   └─ scripts/
      ├─ New-SshMcpConfig.ps1  # 生成配置 + 深链
      ├─ Import-ExistingConfig.ps1 # 接管旧配置
      ├─ Install-SshMcp.ps1    # 安装技能 + 配置 + 自检
      ├─ Test-SshMcpConfig.ps1 # 校验配置
      ├─ Uninstall-SshMcp.ps1  # 归档卸载
      ├─ Build-Zip.ps1         # 打包分发
      └─ lib/Common.ps1
```

## 3 分钟快速开始

在 PowerShell 中：

```powershell
cd .\ssh-mcp-kit

# 1. 安装 Skill，并新增一台主机
.\install.ps1 `
  -Name gpu1 `
  -HostName 192.0.2.10 `
  -Username ubuntu `
  -PrivateKey ~/.ssh/id_ed25519 `
  -Workspace /home/ubuntu/project `
  -Preset workspace `
  -OpenLink
```

执行后会发生：

1. Skill 复制到 `~/.agents/skills/ssh-mcp-helper`（旧版本自动备份）
2. 生成 `~/.ssh-mcp/ssh-mcp-config.json`
3. 生成并打开 cc-switch 深链，弹出导入确认框
4. 自动跑一遍配置校验

然后在 cc-switch 里：

1. **MCP** 页面确认 `ssh-mcp-server`，保持 Codex / OpenCode 同步开关开启
2. **Skills** 页面刷新，确认 `ssh-mcp-helper` 已对 Codex / OpenCode 启用
3. 重启 OpenCode / Codex

验证：让 Agent 调用 `list-servers`，再执行 `whoami`。

## 只装 Skill，不建连接

```powershell
.\install.ps1 -SkipTest
```

或者手动复制：

```powershell
Copy-Item .\ssh-mcp-helper "$HOME\.agents\skills\ssh-mcp-helper" -Recurse -Force
```

## 新增/修改连接

```powershell
.\ssh-mcp-helper\scripts\New-SshMcpConfig.ps1 `
  -Name gpu2 `
  -HostName 192.0.2.11 `
  -Username ubuntu `
  -PrivateKey ~/.ssh/id_ed25519 `
  -Workspace /data/project `
  -Preset workspace
```

- 默认追加到现有配置，不会覆盖其他连接
- 同名连接需显式 `-Force`
- `-Preset readonly` 适合只做巡检；`minimal` 最保守
- 每次都会输出新的深链并保存到 `~/.ssh-mcp/import/`

## 安全预设

| 预设 | 能做什么 | 建议用途 |
|---|---|---|
| `minimal` | 系统信息、`ls/cat/head/tail/grep/find`、GPU 状态 | 共享机器、只读巡检 |
| `readonly` | minimal + 文件元信息、tmux 抓屏、Git 只读 | 代码审查、日志分析 |
| `workspace` | readonly + 严格限定在工作目录内的写操作 | 让 Agent 改代码、跑脚本 |

`workspace` 的关键约束：

- 绝对路径必须位于 `-Workspace` 下
- 禁止 `..` 路径穿越
- 白名单启用后，含 `; & | \` $() > <` 的命令会被直接拒绝
- `allowedRemotePaths` 限制 SFTP 上传/下载范围

> `workspace` 预设只校验**命令字符串**；`execute-command` 的 `directory` 参数不受白名单约束。请始终把 `directory` 设为工作目录，或使用工作目录下的绝对路径；不要把 `directory` 指向工作目录之外。

> 不配置白名单 = 允许在远端执行任意命令。生产环境请务必使用 `readonly` 或 `workspace`。

## 接管现有配置

本工具包**不会**修改你现有的 `~/.cc-switch/ssh-mcp-config.json`。如果要让新体系接管：

```powershell
.\ssh-mcp-helper\scripts\Import-ExistingConfig.ps1 -FixMissingPrivateKeys -OpenLink
```

它会：

1. 读取 `~/.cc-switch/ssh-mcp-config.json`
2. 复制到 `~/.ssh-mcp/ssh-mcp-config.json`
3. 私钥路径失效时，尝试在 `~/.ssh` 下找同名文件
4. 生成 cc-switch 深链并保存

深链导入时使用同名 `ssh-mcp-server`，cc-switch 会提示覆盖；确认后，各客户端配置就会指向新路径。

## 迁移到新机器

1. 复制整个 `ssh-mcp-kit` 目录（或 `Build-Zip.ps1` 生成的 ZIP）
2. 确认 `~/.ssh` 下的私钥已就位
3. 运行 `.\install.ps1 ...` 重新生成配置（不要直接复制旧配置，里面有旧机器的绝对路径）
4. cc-switch 导入深链，勾选目标客户端
5. 跑 `Test-SshMcpConfig.ps1`

## 校验与排错

```powershell
# 静态校验（不探测端口）
.\ssh-mcp-helper\scripts\Test-SshMcpConfig.ps1 -SkipNetwork

# 含端口连通性
.\ssh-mcp-helper\scripts\Test-SshMcpConfig.ps1
```

| 现象 | 处理 |
|---|---|
| 客户端看不到 MCP | cc-switch 是否勾选同步；是否重启客户端 |
| 深链点不开 | 检查 `ccswitch://` 协议注册；重启 cc-switch |
| 连接超时 | VPN / 防火墙 / 端口；先用 `Test-NetConnection host -Port 22` |
| 命令被拒绝 | 检查是否命中白名单、是否含管道/重定向、黑名单是否过严 |
| 上传下载失败 | `shell` 模式不支持 SFTP；检查 `allowedRemotePaths` |
| 配置被覆盖 | 不要让 cc-switch 与手写配置同时管理同一客户端 |

## 打包分发

```powershell
.\ssh-mcp-helper\scripts\Build-Zip.ps1
# 输出：~/.ssh-mcp/dist/ssh-mcp-kit-v1.0.0-YYYYMMDD.zip

.\ssh-mcp-helper\scripts\Build-Zip.ps1 -SkillOnly
# 输出：~/.ssh-mcp/dist/ssh-mcp-helper-v1.0.0-YYYYMMDD.zip（可给 cc-switch「从 ZIP 安装」）
```

整包 ZIP 内顶层目录为 `ssh-mcp-kit/`，解压后运行 `install.ps1` 即可；`-SkillOnly` 的 ZIP 顶层为 `ssh-mcp-helper/`。

## 卸载

```powershell
.\ssh-mcp-helper\scripts\Uninstall-SshMcp.ps1            # 归档 Skill，保留配置
.\ssh-mcp-helper\scripts\Uninstall-SshMcp.ps1 -RemoveConfig
.\ssh-mcp-helper\scripts\Uninstall-SshMcp.ps1 -Permanent -Force   # 直接删除
```

之后在 cc-switch 的 **MCP** 与 **Skills** 页面移除对应项。

## 兼容性

- Windows PowerShell 5.1 / PowerShell 7+ / macOS & Linux 上的 pwsh
- `ccswitch://` 深链需要已安装 cc-switch
- 没有 cc-switch 时，用 `assets/templates/` 里的片段直接合并到客户端配置
- 上游包版本：见 `kit.json` 的 `upstream.testedVersion`
