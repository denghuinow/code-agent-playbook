# Code Agent Playbook

本仓库用于集中管理代码类 AI Agent 的使用规范、`AGENTS.md` 模板、可复用 skills 能力包以及工程实践，适用于 GitHub、GitLab、自建代码平台和内网研发/运维项目。

## 仓库定位

`code-agent-playbook` 面向 Claude Code、Codex、Cursor、OpenCode、Aider 等代码类 AI Agent，沉淀组织级规范、项目级模板和可复用能力包。

主要内容包括：

- `AGENTS.md`：仓库级默认 Agent 行为规范。
- `agents/`：不同技术栈或场景的 `AGENTS.md` 模板。
- `skills/`：可复用 skill 能力包，例如代码审查、Linux 排障、Docker 运维、vLLM 部署等。
- `templates/`：项目接入、评审、排障、变更说明等模板。
- `docs/`：命名规范、skill 编写规范、推广指南、工作流实践

### 4. 查阅工作流文档

工作流实践文档位于 `docs/` 目录：

```text
docs/
├── chatgpt-devspace-agent-orchestrator.md  # ChatGPT 与 DevSpace/Agent Orchestrator 接入指南
├── chatgpt-devspace-herdr.md               # DevSpace 与 Herdr 独立部署及持久化工作流
├── naming-convention.md
├── skill-spec.md
└── rollout-guide.md
```

工作流文档：

- [DevSpace + Agent Orchestrator 接入指南](docs/chatgpt-devspace-agent-orchestrator.md)
- [DevSpace 与 Herdr 独立部署及持久化工作流](docs/chatgpt-devspace-herdr.md)（[历史 Pane 托管方案](docs/chatgpt-devspace-herdr-legacy.md)）

## 推荐使用方式

### ChatGPT与DevSpace指令分层

| 层级 | 文件 | 职责 |
| --- | --- | --- |
| 接入层 | [ChatGPT项目指令模板](templates/chatgpt/project-instructions.md) | 工作区定位、工具入口 |
| 用户级 | [`.devspace/AGENTS.md`](.devspace/AGENTS.md) | 跨项目通用工作规则 |
| 项目级 | `<project>/AGENTS.md` | 项目背景、目标及技术约束 |
| 子项目级 | `<project>/<module>/AGENTS.md` | 模块专属开发规范 |
| 专项能力 | `SKILL.md` | 特定任务执行流程 |

仓库中的`.devspace/AGENTS.md`是用户级参考模板，部署至`~/.devspace/AGENTS.md`后适用于当前用户的所有DevSpace工作区。已有配置应先备份并合并，保留环境专属规则。仓库根目录`AGENTS.md`仅描述本仓库自身，不作为用户级模板使用。

DevSpace打开工作区时加载用户级及项目级规则；进入子目录前检查适用的子项目规则。项目级规则补充项目特有要求，不重复维护通用规则，也不降低授权和安全约束。

AI编程研究项目应在项目级规则中保留证据分级体系（如有），不得将AI生成速度等同于完整研发效率。

### 1. 新项目接入

从 `templates/AGENTS.project.md` 复制到目标项目根目录：

```bash
cp templates/AGENTS.project.md /path/to/project/AGENTS.md
```

然后根据项目技术栈、目录结构、构建命令、测试命令和安全约束做本地化调整。

### 2. 复用组织级规范

项目内的 `AGENTS.md` 可以引用本仓库中的公共规范，例如：

```markdown
本项目遵循 code-agent-playbook 中的基础规范，并补充以下项目特定约束。
```

### 3. 维护 skills

新增 skill 时建议放在：

```text
skills/<skill-name>/SKILL.md
```

每个 skill 应包含：

- 适用场景
- 输入要求
- 执行步骤
- 输出格式
- 风险和边界
- 示例

## 目录结构

```text
code-agent-playbook/
├── README.md
├── AGENTS.md
├── agents/
│   ├── AGENTS.base.md
│   ├── AGENTS.ops.md
│   └── AGENTS.java.md
├── skills/
│   ├── README.md
│   ├── code-review/
│   │   └── SKILL.md
│   ├── docker-ops/
│   │   └── SKILL.md
│   └── linux-troubleshooting/
│       └── SKILL.md
├── templates/
│   ├── AGENTS.project.md
│   ├── CODE_REVIEW.md
│   └── INCIDENT_REPORT.md
└── docs/
    ├── naming-convention.md
    ├── skill-spec.md
    └── rollout-guide.md
```

## 维护原则

- 优先沉淀通用规范，项目特有约束放到目标项目自己的 `AGENTS.md`。
- skill 应尽量小而专，避免一个 skill 覆盖过多场景。
- 涉及生产环境、密钥、数据库、删除操作、权限变更的内容必须明确安全边界。
- 模板应保持可复制、可落地，避免只写抽象原则。

## 版本建议

建议使用语义化版本或日期版本管理组织级规范变更，例如：

```text
v0.1.0  初始规范和基础 skills
v0.2.0  增加运维类 skills
v0.3.0  增加 Java/Spring 项目模板
```
