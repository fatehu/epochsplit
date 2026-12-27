# Epochsplit

[![Verify](https://github.com/fatehu/epochsplit/actions/workflows/verify.yml/badge.svg)](https://github.com/fatehu/epochsplit/actions/workflows/verify.yml) · [Public API](pkg.generated.mbti) · [MIT](LICENSE)

Replayable sample scheduling across worker changes, with explicit progress receipts and resumable batches.

一批有 12 个样本，分给三个节点。首尾两个节点成功，中间节点掉线。重启时只有两个节点可用。Epochsplit 从检查点找回已确认的两个区间，只把 4 到 7 号位置重新分配，保留原来的批次边界。

![离线模拟中已确认的八个位置和等待补齐的四个位置](docs/preview.png)

## 快速运行

安装 [MoonBit 工具链](https://www.moonbitlang.com/download/)，克隆后在仓库根目录执行。命令行示例使用 13 条样本，每批最多 8 条。

```sh
moon check --deny-warn
moon test
moon run cmd/demo
```

命令会打印三个节点的初始任务、恢复所需的 JSON、改用两个节点后的读取次序，以及最终的 `complete 13/13`。

### 浏览器模拟

在 Node.js 22 下运行以下命令，双击 `_build/epochsplit.html`，无需服务器或 npm 依赖。

```sh
moon build --target js --release
node tools/build-demo.mjs
```

页面打开时重现了开头的故障。将节点数从 2 调到 6，观察本批中两个空闲节点。取消勾选一个节点后确认，只有它负责的位置会保留。展开“保存和恢复检查点”，可以导出进度，重新开始，再把保存的文本粘回页面恢复。页面使用固定数据集，序号均从 0 开始。

### 最小调用

下面的 [快速测试](quickstart_test.mbt) 在本模块的外部测试中执行。其他 MoonBit 项目引入模块后，在 `moon.pkg` 中导入 `"fatehu/epochsplit"`。

```moonbit
test "only the failed middle rank is reassigned" {
  let ds = @epochsplit.manifest([{ id: "train", rows: 13, }])
  let plan = @epochsplit.plan(ds, {
    revision: "train-v1",
    seed: 42U,
    epoch: 0,
    block_size: 4,
    global_batch: 8,
  })
  let c = plan.begin().coordinator()
  guard c.dispatch(3) is Some(w) else { fail("missing work") }
  assert_eq(c.confirm(w, 2), 2)
  assert_eq(c.confirm(w, 0), 3)
  let saved = c.snapshot().save()
  let next = plan.restore(saved).coordinator()
  guard next.dispatch(2) is Some(retry) else { fail("missing retry") }
  assert_eq(retry.tasks[0].positions().collect(), [3L, 4L])
  assert_eq(retry.tasks[1].positions().collect(), [5L])
  assert_eq(next.snapshot().remaining(), 8L)
}
```

## 三个独立层次

| 对象 | 负责的事 | 核心约束 |
| --- | --- | --- |
| `Manifest` 和 `Plan` | 固定分片、数据版本和逻辑顺序 | 有序分片 ID 唯一，允许空分片，单片行数使用非负 Int32 |
| `Progress` 和 `Batch` | 合并已持久化的半开区间，找出最早未完成批次 | 已完成区间始终有序且互不相邻，最后一批无需填充 |
| `Coordinator` 和 `Wave` | 生成本轮分配并确认整组任务 | 每次成功重新分配都会作废旧票据，同一票据和节点的重复确认返回 0 |

### 顺序和物理读取

1. 对分片应用确定性的 Fisher–Yates 排列。每个分片内部按物理行号切块，每块独立洗牌，块之间保持原序。种子和轮次控制排列，节点数与批大小不参与洗牌。
2. `Plan.reader()` 为每个消费者创建独立游标。`at` 和 `position` 在逻辑位置与分片行号之间双向映射。跨块时只为当前块建立正逆排列。块大小限制为 1 到 65,536。
3. `Wave.reads(rank, offset, limit)` 为某个节点生成一页按分片合并的物理读取请求。读取 `slice.shard` 中从 `slice.first` 开始的连续行，将第 i 行放回页内 `slice.slots[i]`。页大小上限为 65,536。允许直接定位后面的页，无需展开前面的样本。

分片前缀索引占 O(分片数) 空间。每个游标另占 O(块大小) 空间。定位逻辑位置用二分查找，未缓存的块另需一次线性洗牌。已确认进度的内存随区间数增长。分页物理读取会对页中的行排序。这个分布保留块局部性，不提供全数据集所有排列等概率的保证。

### 恢复契约

先让结果持久化，再调用 `confirm`。每次确认代表该节点当前任务全部完成。应用应串行驱动同一个协调器，并把任务标识映射到仍然有效的本地票据。节点数允许 1 到 65,536，同一波任务的数量差最多一条。调度只对最早未完成的全局批次进行，下一批不会提前补位。

`snapshot().save()` 输出 `epochsplit/v1` JSON，包含完整的有序分片清单、参数和已确认区间。64 位位置使用十进制字符串。恢复时先按可信的预期配置重建计划，再调用 `plan.restore(text)`。版本、设置、分片顺序、行数、区间编码或边界有误会被拒绝。未确认的任务不保存在检查点里。

**应用仍需保证实际写入和进度之间的一致性。** 库没有执行远程通信、写磁盘或保存模型。若崩溃发生在结果落盘和确认落盘之间，任务可能重放。对有外部副作用的作业，请实现幂等写入或事务。同步梯度训练应由训练框架处理全局批次的提交边界和空闲节点。数据内容变化时，即使分片名和行数相同，也必须更新 `revision`。

### JS 接口

`bridge.example()` 返回示例输入。用 `bridge.step(text)` 执行一次分配并确认 `confirm` 数组中指定的节点。返回的 `tasks` 和 `draws` 描述确认前的分配，`added` 按请求顺序给出新增数量。将 `checkpoint` 字符串交给下一次调用即可继续。此演示接口限制为 1 至 256 个节点、最多 4,096 条预览记录和 1,024 个确认项。

## 验证与来源

```sh
moon build --target js --release
node tools/check.mjs
node tools/check-docs.mjs
```

[独立对照](tools/check.mjs) 使用 JS 集合逐条记录完成位置。固定随机序列覆盖 180 个数据集、1,463 次分配和 7,658 个样本。另有跨后端固定排列、错误版本、无效票据、读页重排和超出 32 位位置的测试。CI 检查 wasm-gc、wasm、JS、native。

背景可参考 [PyTorch 的采样器说明](https://docs.pytorch.org/docs/stable/data.html) 和 [Streaming 的弹性确定性说明](https://docs.mosaicml.com/projects/streaming/en/latest/distributed_training/elastic_determinism.html)。本库独立实现分配与恢复协议。采样用的整数混合函数采用 [hash-prospector](https://github.com/skeeto/hash-prospector) 的公开 lowbias32 常量。此工具只用于可复现采样。

## 开发与许可

核心包只依赖 MoonBit 标准库。项目使用 [MIT](LICENSE) 许可。实现、测试和文档均使用 OpenAI Codex 辅助完成。桌面截图来自本仓库的离线演示。
