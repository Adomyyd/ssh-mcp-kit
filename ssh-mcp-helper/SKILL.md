---
name: ssh-mcp-helper
description: Use when 用户希望安装、配置、迁移或排错 ssh-mcp-server 的 MCP 连接（如「帮我装一下 ssh-mcp-server」「配置 SSH MCP」「给 OpenCode/Codex 加一台远程主机」「ssh-mcp-server 的 mcp.json 怎么写」）。默认由 cc-switch 统一管理 MCP 与 Skills；技能通过问答收集主机、认证方式与安全策略，生成 ssh-mcp-config.json 和 ccswitch:// 一键导入链接，也支持直接写入 OpenCode / Claude Code / Cursor 配置。
---

# ssh-mcp-helper

## 概述

把 `@fangjunjie/ssh-mcp-server` 接到 AI 客户端，并保证配置可迁移。技能优先选择 **cc-switch 统一管理**：MCP 服务器只在 cc-switch 里维护一份，再按需同步到 OpenCode、Codex、Claude Code、Cursor 等客户端；Skill 本身也放在 cc-switch 的统一存储 `~/.agents/skills` 下。

**核心准则：**

1. **cc-switch 优先**：目标机器有 cc-switch 时，不要直接改 `opencode.json` 或 `~/.claude.json`；用 `ccswitch://` 深链导入，避免下一次同步被覆盖。
2. **凭据留在本地**：配置里只写私钥**路径**，绝不粘贴私钥内容；不要在回复中回显密码。
3. **可迁移**：配置路径、私钥路径都在安装时解析为绝对路径；换机器后重新生成配置与深链，不要复制旧机器上的绝对路径。
4. **默认收紧权限**：生产/共享主机必须配置 `commandWhitelist`；能用 `workspace` 预设就不要开放全盘写。

## 何时使用

- 安装、配置、新增、迁移 ssh-mcp-server
- 用户提到为 OpenCode / Codex / Claude Code / Cursor / Cline 添加 SSH MCP
- 在已有 MCP 里追加一台远程主机
- 问「ssh-mcp-server 的 mcp.json / config 怎么写」

## 何时不使用

- 修改 ssh-mcp-server 源码 → 直接改代码
- 只想执行一条 SSH 命令 → 直接调用已有 MCP 工具
- 问 SSH 协议概念 → 直接解释

## 本技能自带的资源

所有路径相对技能根目录：

| 路径 | 用途 |
|---|---|
| `scripts/New-SshMcpConfig.ps1` | 生成/追加连接配置，并输出 cc-switch 深链 |
| `scripts/Import-ExistingConfig.ps1` | 接管旧配置（如 `~/.cc-switch`），修复失效私钥路径 |
| `scripts/Install-SshMcp.ps1` | 安装技能 + 可选生成配置 + 生成/打开深链 + 自检 |
| `scripts/Test-SshMcpConfig.ps1` | 校验 JSON、正则、私钥、端口连通性、深链 |
| `scripts/Uninstall-SshMcp.ps1` | 归档技能与配置，提示 cc-switch 侧清理 |
| `scripts/Build-Zip.ps1` | 打可分发 ZIP |
| `assets/profiles/{minimal,readonly,workspace}.json` | 三档安全预设 |
| `assets/config.example.json` | 脱敏配置示例 |
| `assets/templates/{opencode,claude-code,cursor}.json` | 无 cc-switch 时的直写模板 |

脚本兼容 Windows PowerShell 5.1 与 PowerShell 7+，输出为 ASCII；配置与文档为 UTF-8。

## 工作流程

```dot
digraph ssh_mcp_helper {
    "0. 环境检查" [shape=box];
    "1. 选管理方式" [shape=diamond];
    "2. 认证方式" [shape=box];
    "3. 连接参数" [shape=box];
    "4. 安全预设" [shape=box];
    "5. 生成配置" [shape=box];
    "6a. cc-switch 深链导入" [shape=box];
    "6b. 直写客户端配置" [shape=box];
    "7. 验证" [shape=doublecircle];

    "0. 环境检查" -> "1. 选管理方式";
    "1. 选管理方式" -> "2. 认证方式" [label="cc-switch"];
    "1. 选管理方式" -> "2. 认证方式" [label="无 cc-switch"];
    "2. 认证方式" -> "3. 连接参数";
    "3. 连接参数" -> "4. 安全预设";
    "4. 安全预设" -> "5. 生成配置";
    "5. 生成配置" -> "6a. cc-switch 深链导入" [label="有 cc-switch"];
    "5. 生成配置" -> "6b. 直写客户端配置" [label="无 cc-switch"];
    "6a. cc-switch 深链导入" -> "7. 验证";
    "6b. 直写客户端配置" -> "7. 验证";
}
```

## Step 0：环境检查

```powershell
node -v
npx --version
```

要求 Node.js 18+。缺失时先让用户安装，不要继续生成不可用的配置。

## Step 1：选择管理方式

询问用户（OpenCode 用 `question` 工具，Claude Code 用 AskUserQuestion，其他客户端直接文字提问）：

| 选项 | 后续动作 |
|---|---|
| **cc-switch 统一管理（推荐）** | 生成配置 + `ccswitch://` 深链，用户在 cc-switch 里确认导入并勾选同步的客户端 |
| 直接写客户端配置 | 读取目标 JSON，合并 `mcpServers` / `mcp` 后写入；提醒可能被 cc-switch 下次同步覆盖 |

判断 cc-switch 是否存在：`Test-Path "$HOME\.cc-switch"` 或 `Get-Command cc-switch`。存在就默认走深链。

## Step 2：认证方式（枚举，必须让用户选）

| 方式 | 配置字段 / 参数 |
|---|---|
| 私钥（推荐） | `privateKey`（文件路径） |
| 私钥 + passphrase | `privateKey` + `passphrase` |
| 密码 | `password`（明文，仅测试机） |
| ssh-agent | `agent`（socket 路径） |
| 复用 `~/.ssh/config` | 只给 `host` 别名，可加 `sshConfigFile` |
| 2FA / MFA | 密码 + 私钥 + `tryKeyboard: true` |

密码含 `{ } = ,` 等字符时，不要用旧式 `--ssh "name=...,password=..."`；用配置文件或 JSON 形式的 `--ssh`。

## Step 3：连接参数（自由文本）

- `host` / `port` / `username`（port 默认 22）
- 私钥绝对路径（Windows 示例 `C:/Users/you/.ssh/id_ed25519`）
- 可选：`commandTimeoutMs`、`connectionTimeoutMs`、`keepaliveIntervalMs`、`maxOutputBytes`
- 传输模式：默认 `exec`（支持 SFTP）；堡垒机/跳板机用 `shell`（**不支持 upload/download**）

## Step 4：安全预设

| 预设 | 能力 | 适用 |
|---|---|---|
| `minimal` | 系统信息 + 查看目录/文本 + GPU 状态 | 巡检、只读排查 |
| `readonly` | minimal + 文件元信息 + tmux 抓屏 + Git 只读 | 代码审查、日志分析 |
| `workspace` | readonly + 严格限定在 `-Workspace` 内的写操作 | 让 Agent 在项目目录里改代码/跑脚本 |

`workspace` 的约束：

- 所有绝对路径必须位于工作目录下，禁止 `..`
- 允许 `rm/mkdir/touch/cp/mv/ln/chmod/rsync/tar/unzip/python/bash/git add|commit|checkout|stash|pull`
- `allowedRemotePaths` 同步限制 SFTP 范围
- 仍建议配合 `commandBlacklist` 做纵深防御

> 注意：`workspace` 只校验命令字符串。`execute-command` 的 `directory` 参数不受白名单约束，调用时必须把 `directory` 设为工作目录，或使用工作目录下的绝对路径。

**启动时必须提醒**：不配白名单等于允许任意命令；共享/生产主机务必使用 `workspace` 或 `readonly`。

## Step 5：生成配置

推荐直接调用脚本，避免手写 JSON 与深链出错：

```powershell
.\scripts\New-SshMcpConfig.ps1 `
  -Name gpu1 `
  -HostName 192.0.2.10 `
  -Port 22 `
  -Username ubuntu `
  -PrivateKey ~/.ssh/id_ed25519 `
  -Workspace /home/ubuntu/project `
  -Preset workspace
```

参数说明：

| 参数 | 说明 |
|---|---|
| `-Name` | 连接名（JSON key，也是 `connectionName`） |
| `-HostName` | 主机或 `~/.ssh/config` 别名 |
| `-PrivateKey` / `-Password` | 二选一；可同时给（2FA 场景再配 `tryKeyboard`） |
| `-Workspace` | POSIX 绝对路径；`workspace` 预设必填 |
| `-Preset` | `minimal` / `readonly` / `workspace` |
| `-ConfigPath` | 默认 `~/.ssh-mcp/ssh-mcp-config.json` |
| `-Apps` | 深链同步目标，默认 `codex,opencode` |
| `-Force` | 覆盖同名连接 |

默认行为：

- 配置写入 `~/.ssh-mcp/ssh-mcp-config.json`（**不要**写进 `~/.cc-switch`，那是应用数据目录）
- 同名连接已存在时报错，要求 `-Force`
- 自动把 `~/.ssh/...` 解析为绝对路径
- 输出深链并保存到 `~/.ssh-mcp/import/`

如果用户坚持手写，使用 `assets/config.example.json` 为骨架，并遵守：

- 每个连接一个 key，值是连接对象
- 正则在 JSON 中要双写反斜杠（`\s` → `\\s`）
- `allowedRemotePaths` 用 POSIX 绝对路径
- 不要把私钥内容写进 JSON

## Step 6a：导入 cc-switch（推荐）

生成深链：

```powershell
$configPath = "$HOME\.ssh-mcp\ssh-mcp-config.json"
$mcp = @{
  mcpServers = @{
    'ssh-mcp-server' = @{
      command = 'npx'
      args = @('-y','@fangjunjie/ssh-mcp-server','--config-file',$configPath)
    }
  }
} | ConvertTo-Json -Depth 10 -Compress
$b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($mcp))
$link = "ccswitch://v1/import?resource=mcp&apps=codex,opencode&config=" + [uri]::EscapeDataString($b64)
Start-Process $link
```

深链格式要点：

- `resource=mcp`
- `apps` 可用：`claude` / `codex` / `gemini` / `grokbuild` / `opencode` / `hermes` / `pi` / `kimi` / `copilot` / `codebuddy` / `zcode` 等，逗号分隔
- `config` 是 `{"mcpServers":{...}}` 的 Base64，再做 URL 转义
- 只能导入**可信来源**的链接；导入前 cc-switch 会显示确认框

用户侧步骤：

1. 点开深链（或双击 `~/.ssh-mcp/import/ssh-mcp-import.url`）
2. cc-switch 弹出确认框 → 确认导入
3. MCP 页面保持 Codex / OpenCode 的同步开关为开启
4. 重启对应客户端

## Step 6b：直写客户端配置（无 cc-switch）

先读后合并，**不要覆盖整个文件**：

- OpenCode：`~/.config/opencode/opencode.json` 的 `mcp` 字段，值为 `{"type":"local","command":[...],"enabled":true}`
- Claude Code：`~/.claude.json` 或项目根 `.mcp.json` 的 `mcpServers`
- Cursor：`~/.cursor/mcp.json` 的 `mcpServers`

OpenCode 片段：

```json
{
  "mcp": {
    "ssh-mcp-server": {
      "type": "local",
      "command": ["npx", "-y", "@fangjunjie/ssh-mcp-server", "--config-file", "<CONFIG_PATH>"],
      "enabled": true
    }
  }
}
```

Claude Code / Cursor 片段：

```json
{
  "mcpServers": {
    "ssh-mcp-server": {
      "command": "npx",
      "args": ["-y", "@fangjunjie/ssh-mcp-server", "--config-file", "<CONFIG_PATH>"]
    }
  }
}
```

规则：

- 每个参数和值必须是数组里的独立元素，不能写成 `"--host 1.2.3.4"`
- 同名 key 先问用户「覆盖 / 改名 / 取消」
- 写入前展示最终片段，写入后给出绝对路径

## Step 7：验证

```powershell
.\scripts\Test-SshMcpConfig.ps1 -ConfigPath ~/.ssh-mcp/ssh-mcp-config.json -SkipNetwork
```

检查项：Node 版本、JSON 可解析、认证字段、私钥存在、正则可编译、端口可达、深链可生成。

运行时验证：

1. 重启 OpenCode / Codex
2. 让 Agent 调用 `list-servers`，应看到连接名
3. 执行 `execute-command`：`whoami`
4. 再执行一条白名单内的只读命令：`ls -la`

## Step 8：迁移到新机器

1. 复制整个 `ssh-mcp-kit` 目录（或 ZIP）
2. 运行 `.\install.ps1`，或只复制 `ssh-mcp-helper` 到 `~/.agents\skills\`
3. 确认 `~/.ssh/id_*` 私钥已存在（或重新生成/拷贝）
4. 重新运行 `New-SshMcpConfig.ps1` 生成新机器上的绝对路径
5. 在 cc-switch 里导入深链，勾选目标客户端
6. 跑 `Test-SshMcpConfig.ps1`

已有旧配置时，用 `scripts/Import-ExistingConfig.ps1 -FromPath <旧配置> -FixMissingPrivateKeys` 接管；它会复制配置、尝试修复私钥路径并生成深链。不要直接复制旧机器的 `ssh-mcp-config.json`：里面的私钥路径和配置路径都是旧机器的绝对路径。

## 常见坑

- ❌ 把 `"--host 192.168.1.1"` 当一个 args 元素 → ✅ 拆成两个
- ❌ 把配置写进 `~/.cc-switch` → ✅ 用 `~/.ssh-mcp`（cc-switch 升级/重置不影响）
- ❌ 直接改 `opencode.json` 但 cc-switch 也在管 → ✅ 走深链，避免下次同步被覆盖
- ❌ 配置里写 `~/.ssh/id_rsa` 期望自动展开 → ✅ 生成脚本会解析成绝对路径；手写时也用绝对路径
- ❌ `shell` 模式还想 upload/download → ✅ 切回 `exec`
- ❌ 白名单里用管道/重定向/命令替换 → ✅ 启用白名单后这些会被直接拒绝，逻辑写进固定脚本
- ❌ 把 `execute-command` 的 `directory` 指到工作目录外，却用相对路径写文件 → ✅ `directory` 必须在工作目录内，或写绝对路径
- ❌ 黑名单 `^shutdown.*` 拦不住 `Shutdown` → ✅ 黑名单默认区分大小写，用字符组或成对规则
- ❌ 只配白名单不配 `allowedRemotePaths` → ✅ 两者一起配，限制 SFTP 范围
- ❌ 把密码/私钥内容贴进聊天或配置 → ✅ 只写路径，凭据留在本地

## 速查表

| 场景 | 关键配置 |
|---|---|
| 私钥认证 | `privateKey` |
| 密码认证 | `password`（仅测试） |
| 复用 ssh config 别名 | `host: "alias"`（可加 `sshConfigFile`） |
| 代理 | `proxy`（支持 socks5/http/https） |
| 堡垒机 | `transportMode: "shell"` + `shellReadyTimeoutMs` |
| 2FA | `password` + `privateKey` + `tryKeyboard: true` |
| 多连接 | 配置文件里多个 key，调用时传 `connectionName` |
| 命令白名单 | `commandWhitelist`（正则数组） |
| 命令黑名单 | `commandBlacklist`（正则数组，区分大小写） |
| 路径白名单 | `allowedRemotePaths` / `allowedLocalPaths` |
| 启动预连接 | `preConnect: true` |
| HTTP 接入 | 进程加 `--mcp-transport http`，客户端用 `url` + Bearer token |

## 故障排查

| 现象 | 排查 |
|---|---|
| 客户端看不到 MCP | cc-switch 是否勾选该客户端的同步开关；是否重启客户端 |
| `list-servers` 为空 | 配置文件路径是否正确；JSON 是否可解析 |
| 连接超时 | 主机/端口/VPN；`Test-SshMcpConfig.ps1` 去掉 `-SkipNetwork` |
| 命令被拒绝 | 是否命中白名单；是否包含 `; & \| \` $() > <`；黑名单是否过严 |
| 上传/下载失败 | 是否 `shell` 模式；`allowedRemotePaths` 是否包含目标路径 |
| 深链点不开 | 检查 `HKEY_CLASSES_ROOT\ccswitch`；重启 cc-switch 或重新安装 |
| 中文乱码 | 配置文件按 UTF-8 读取；脚本本身是 ASCII |
