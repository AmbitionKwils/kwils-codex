# 数据集规范

## 来源三类
### A. 公共数据(研究/验证用)
- TrackNet 系列可用片段、ShuttleSet 标注(MIT 标注,但源视频多为转播,**不商用**)。
- 仅用于跑通管线、对比指标,不进入商用模型。

### B. 自采数据(商用首选,授权最干净)
- 手机/固定机位拍摄;多角度、多光照、多场馆;单打/双打;训练/比赛。
- 目标:≥30 场、≥5 万帧带球;覆盖正常/逆光/夜场。

### C. App 内真实数据(用户授权后)
- 用户明确授权的本地/云端录像 → 脱敏 → 人工标注 → 入训练集。
- 必须有授权开关与撤回机制;遵守隐私政策。

## 目录约定
```
datasets/<name>/images/        抽帧图
datasets/<name>/labels/        YOLO txt 或 TrackNet csv
datasets/<name>/annotations.json  Create ML / COCO
datasets/<name>/LICENSE_SOURCE.md 来源与授权说明(必填)
```
> 每个数据集必须有 `LICENSE_SOURCE.md` 写清来源、授权、是否可商用。无授权说明的数据集禁止用于训练发布模型。
