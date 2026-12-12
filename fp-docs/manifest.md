# FeaturePilot Manifest

Schema: fp-manifest/v2
Generated: 2026-12-12
Project root: `.`
FP docs root: `fp-docs/`
Git SHA: 521ec54592a460642b772c07aef5cc9ac4ecf9ab
Working tree: dirty

## Precedence

当前状态以源码和实际命令输出为准。目标需求以用户指令和已批准的变更说明为准。

## Settings Files

| File | Role | Authoritative For | When To Read | Status |
| --- | --- | --- | --- | --- |
| `settings/agent.md` | 工作流 | 通用策略 | 工作流问题 | missing |
| `settings/frontend.md` | Flutter 移动客户端 | 实现、代码规范和界面验收 | 开发、审查或验证客户端时 | present |
| `settings/backend.md` | 服务端 | 后端开发与验收 | 服务端开发时 | not-applicable |
| `settings/code-standards.md` | 项目专属规则 | 指定应用的规则 | 对应应用已登记此规则来源时 | missing |
| `settings/prototype-style.md` | 原型样式 | 原型一致性 | 生成原型时 | not-applicable |

## Code Map

| Provider | Status | Version | Index Path | Last Checked | Use As |
| --- | --- | --- | --- | --- | --- |
| CodeGraph | skipped | unavailable | `.codegraph/` | not-checked | navigation-hint-only |

## Intel Artifacts

| File | Purpose | When To Read | Freshness | Sources |
| --- | --- | --- | --- | --- |
| `intel/project-facts.md` | 可选事实缓存 | 查阅验证要求或工程边界时 | missing | 经批准的项目扫描 |
| `intel/.freshness.json` | 事实元数据 | 检查缓存时效时 | missing | 随事实缓存生成 |
| `intel/unknowns.md` | 未知项 | 有相关条目时 | missing | 人工维护 |
| `intel/decisions.md` | 项目决策 | 有相关条目时 | missing | 人工维护 |

## External Project Docs

| File | Priority | Notes |
| --- | --- | --- |
| `README.md` | 项目说明 | Android 使用、构建和验证方式 |

## Critical Unknowns

尚未登记关键未知项。

## Consumption Rules

- 先读此索引，按 `When To Read` 选择必要的设置和事实，不批量读取。
- 客户端工作读取 `settings/frontend.md`。后端和原型工作仅在相应设置存在时读取。
- 代码图和事实缓存只用于定位线索。依据当前源文件、生成内容和元数据核实时效及冲突；引用失效时重新核实。
- 编辑前核对源码，报告验证结果前重新执行检查。
