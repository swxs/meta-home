# AGENTS.md

仓库名单以 `.meta.yaml` 为准。

## 布局

```
meta-home/
├── .meta.yaml                    # 仓库名单
├── AGENTS.md
├── home/                         # 联接 → ..\home
├── openapi_auth/                 # 联接 → ..\openapi_auth
├── openapi_user/                 # 联接 → ..\openapi_user
├── openapi_lock/                 # 联接 → ..\openapi_lock
├── openapi_file/                 # 联接 → ..\openapi_file
└── mount/                        # 联接 → ..\mount
```

从联接里看到的分支、提交和工作区就是那个仓库本身，历史在各自的 `.git` 里。

## META

### META-SKILL

本机还没有时，在这个目录运行 `meta init skills` 安装meta相关技能

### META-CLI

主检出用于阅读，以及按这个顺序同步：

```bash
meta -r git pull --ff-only
meta -r git update
```

`meta git update` 只克隆还没有的项目目录。

跨仓库的 git 用 `meta git`，跨仓库的其他命令用 `meta exec`。

改代码、改配置、改文档前，先读 [docs/dev-workflow.md](docs/dev-workflow.md)。同步、开工作树、提交和上线都跑 `scripts/dev.ps1`，不要临时拼 git 步骤。每次改动从 `master` 拉 worktree；开发分支用 `feature/<slug>`，修复分支用 `fix/<slug>`；同一任务里所有仓库用同一个分支名。用户同意上线后，再跑 `land`：rebase 到 `master`、推送，并删除远端功能分支或修复分支。

## 重要原则

### 临时脚本与临时产物

- **临时内容必须归档到规范位置**：会话中新增的脚本及各种临时内容前，读取 **`.scratch/README.md`**约定, 一律放到`.scratch/<会话编号>`目录中
- 需要长期复用的资产在 **`.scratch/资产索引.md`** 中登记, 登记文件需要用户同意
- **禁止**使用`.scratch/<会话编号>`以外的目录
