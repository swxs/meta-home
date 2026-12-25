# 开发流程

改代码、改配置、改文档，都走 meta worktree。主检出只用于阅读和同步。临时文件写到主检出的 `.scratch/<会话编号>`。

开始前先同步主检出：

```bash
meta -r git pull --ff-only
meta -r git update
```

完成标准：主检出各仓库与对应 `origin/master` 一致，工作区干净。

## 开工作树

从工作区根目录创建 set。新分支一律从 `master` 拉出。同一任务里，所有仓库使用同一个分支名。

- 开发：`feature/<slug>`
- 修复：`fix/<slug>`

```bash
# 开发，只动 home 与 mount
meta git worktree create celery-async master --repo home --repo mount --branch feature/celery-async

# 修复
meta git worktree create login-timeout master --repo home --branch fix/login-timeout
```

`create` 默认带上根仓库。只改子仓库时仍用同一个 `--branch`。

完成标准：`meta git worktree status <set>` 里，本次改到的仓库都在目标分支上，且该分支从 `master` 长出。

## 在 set 里改

进入 `.worktrees/<set>/` 后再改文件、跑测试、提交。跨仓库 git 用 `meta git`，其他命令用 `meta exec`。

提交和推送都要等用户明确同意。未同意上线前，功能分支可以留在本地。

完成标准：改动只出现在该 set 中；主检出没有本次任务的编辑。

## 临时文件

在 set 里开发时，临时文件写到创建该 set 的主检出，路径是主检出根目录下的 `.scratch/<会话编号>`。目录约定仍按 `.scratch/README.md`。

`.worktrees/<set>/.scratch/` 只保留检出里的 `README.md`。会话目录若要在 set 内用相对路径访问，只把该会话目录联接到主检出的同名目录。整个 `.scratch` 保持为 set 自己的目录。

完成标准：本次会话的临时文件都在主检出的 `.scratch/<会话编号>` 中；set 内没有另一份会话目录。

## 上线

用户同意上线后，把该功能 rebase 到 `master`，再推送。

```bash
# 在 set 内对应仓库执行
git fetch origin
git rebase master
git push -u origin HEAD

# 若 master 可快进到该分支
git push origin HEAD:master
```

`master` 只做快进推送。功能分支若因 rebase 改写了已推送历史，先征得用户同意，再用 `--force-with-lease`。

完成标准：`origin/master` 包含本次功能提交；主检出随后执行 `meta -r git pull --ff-only` 后与远端一致。

## 收尾

推送完成后移除 set：

```bash
cd ../..
meta git worktree remove <set>
```

完成标准：`.worktrees/<set>` 已删除；未推送且别处没有的提交已经确认保留或按用户要求丢弃。
