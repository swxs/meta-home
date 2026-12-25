# 开发流程

改代码、改配置、改文档，都走 meta worktree。主检出只用于阅读和同步。临时文件写到主检出的 `.scratch/<会话编号>`。

流程命令一律跑固定脚本，不要临时拼一套 git 步骤：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 <command>
```

提交、推送、上线仍要等用户明确同意。同意之后再跑对应命令。

## 同步

在主检出运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 sync
```

脚本会检查主检出都在 `master` 且工作区干净，然后执行 `meta -r git pull --ff-only` 和 `meta -r git update`。

完成标准：主检出各仓库与对应 `origin/master` 一致，工作区干净。

## 开工作树

在主检出运行。新分支一律从 `master` 拉出。同一任务里，所有仓库使用同一个分支名。

- 开发：`feature/<slug>`
- 修复：`fix/<slug>`

```powershell
# 开发，只动 home 与 mount
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 start -Set celery-async -Kind feature -Repo home -Repo mount

# 修复
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 start -Set login-timeout -Kind fix -Repo home
```

`start` 会先同步主检出。不传 `-Repo` 时只建根仓库，脚本会带上 `--repo .`。传入子仓库时，`create` 仍会带上根仓库。只改子仓库时仍用同一个分支名。`-Set` 只能用小写字母、数字和连字符。

完成标准：`meta git worktree status <set>` 里，本次改到的仓库都在目标分支上，且该分支从 `master` 长出。

## 在 set 里改

进入 `.worktrees/<set>/` 后再改文件、跑测试。跨仓库 git 用 `meta git`，其他命令用 `meta exec`。

用户同意提交后，在 set 里运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 commit -Message "说明为什么改"
```

脚本会提交已跟踪文件的改动。有未跟踪文件时，用 `-Path` 逐个点名，例如 `-Path scripts/dev.ps1`。

未同意上线前，功能分支可以留在本地。

完成标准：改动只出现在该 set 中；主检出没有本次任务的编辑。

## 临时文件

在 set 里开发时，临时文件写到创建该 set 的主检出，路径是主检出根目录下的 `.scratch/<会话编号>`。目录约定仍按 `.scratch/README.md`。

`.worktrees/<set>/.scratch/` 只保留检出里的 `README.md`。会话目录若要在 set 内用相对路径访问，只把该会话目录联接到主检出的同名目录。整个 `.scratch` 保持为 set 自己的目录。

完成标准：本次会话的临时文件都在主检出的 `.scratch/<会话编号>` 中；set 内没有另一份会话目录。

## 上线

用户同意上线后，在主检出运行。当前目录不能停在 set 里，否则 Windows 删不掉这个 set。根仓库有改动时，用 set 里的脚本，因为上线前主检出还没有这次改动：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .worktrees/<set>/scripts/dev.ps1 land -Set <set>
```

根仓库没有改动时，用主检出的 `scripts/dev.ps1`。

脚本按仓库依次执行：

1. `git fetch origin`，再 rebase 到 `origin/master`
2. 推送功能分支
3. 若 `master` 可快进到该分支，执行 `git push origin HEAD:master`
4. 确认 `origin/master` 已包含本次提交后，删除远端的 `feature/<slug>` 或 `fix/<slug>`
5. 回到主检出执行 `meta -r git pull --ff-only`
6. 移除 set

`master` 只做快进推送。rebase 若改写了已推送历史，脚本会停住。用户同意后，再用 `-ForceWithLease` 重跑 `land`。远端分支上若还有没进入 `master` 的提交，脚本不会删除它。

完成标准：`origin/master` 包含本次功能提交；对应的远端功能分支或修复分支已删除；主检出与远端一致；`.worktrees/<set>` 已删除。

## 收尾

`land` 已经包含移除 set。若上线中途停止，先确认未推送且别处没有的提交已经保留或按用户要求丢弃，再移除：

```powershell
meta git worktree remove <set>
```
