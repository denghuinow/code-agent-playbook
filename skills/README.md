# Skills 能力包

本目录集中维护可复用的 Code Agent skills。每个 skill 聚焦一个明确场景，并提供可直接加载的 `SKILL.md`、使用说明及所需资源。

## Skill 导航

| Skill | 用途 | 文档 |
| --- | --- | --- |
| `git-release` | 按语义化版本执行提交、版本更新、打 tag 和推送等完整发布流程 | [使用说明](git-release/README.md) · [Skill 定义](git-release/SKILL.md) |

## 目录约定

```text
skills/
├── README.md
└── <skill-name>/
    ├── SKILL.md
    ├── README.md
    ├── scripts/       # 可选：辅助脚本
    ├── references/    # 可选：参考资料
    └── assets/        # 可选：模板等静态资源
```

- `SKILL.md`：Agent 加载的能力定义和执行规范。
- `README.md`：面向使用者和维护者的说明文档。
- skill 名称使用小写字母和连字符，例如 `git-release`。
- 脚本应可独立校验，并明确前置条件、风险及失败处理方式。

## 使用方式

将所需 skill 目录复制到目标 Agent 支持的 skills 目录中。不同 Agent 的加载位置和启用方式可能不同，请以对应工具的配置文档为准。

使用前应阅读该 skill 的 `README.md`，确认运行环境、权限和副作用。涉及提交、推送、发布或生产环境操作时，执行前必须检查工作区和目标环境。

## 新增 Skill

1. 在 `skills/<skill-name>/` 下创建 `SKILL.md`。
2. 添加 `README.md`，说明适用场景、输入要求、执行步骤、输出格式、风险边界和示例。
3. 按需添加 `scripts/`、`references/` 或 `assets/`。
4. 在本页“Skill 导航”中登记名称、用途和文档链接。
5. 校验文档链接、脚本语法和示例命令。
