# 高光候选排序基线（测试版）

`eval/highlight_ranking.py` 为纯 Python 标注/切分结果排序器。输入是一组回合映射，可包含 `duration_sec` 或 `start_time` / `end_time`、`scorer`、`score.before` / `score.after`、`is_critical_point` / `critical_point_tags`、`strokes` 或 `stroke_count`。输出保留原始回合数据，并附排序分、名次和可解释理由。

## 默认配置与依据

所有数值都可通过 `HighlightRankingConfig` 调整。这组初始权重是供产品/标注团队审阅的规则先验，没有由真实比赛数据拟合，也没有代表已验证的实际效果。

| 配置 | 默认值 | 排序依据 |
|---|---:|---|
| `critical_point_weight` | 100 | 明确的关键分标记或局点/赛点等关键分标签应优先进入回放候选。 |
| `comeback_weight` | 70 | 得分方赛前落后、赛后追平或反超，表达可从比分直接验证的转折。 |
| `long_rally_weight` | 20 | 时长达到 12 秒时给长回合标签和附加分。 |
| `long_strokes_weight` | 10 | 已有击球数达到 12 次时补充长回合强度信号。 |
| `duration_weight` | 30 | 已知时长按 0–30 秒线性计分并封顶，长回合标签之外保留连续排序信息。 |
| `long_rally_duration_sec` | 12 秒 | 测试版长回合标记阈值。 |
| `long_rally_strokes` | 12 次 | 测试版击球数量标记阈值。 |
| `duration_score_cap_sec` | 30 秒 | 时长连续分的封顶点。 |

关键分权重高于普通长回合全部时长/击球分之和，因此在同一输入集内，关键分会优先于普通长回合。字段缺失或无效时不推断相应理由；逆转理由要求同时有得分方以及完整 `score.before`、`score.after`。比分差变化只用来标记从落后到追平/反超，不替代正式比赛胜负判定。排序同分时保持输入顺序，便于重现。

## 验证范围

`tests/test_highlight_ranking.py` 和 `eval/fixtures/synthetic_highlight_ranking_v1.json` 是合成测试夹具，仅用于验证排序确定性、缺字段降级、关键分优先和空输入。它们不是实测比赛，不提供准确率、召回率或用户效果结论。该实现只使用 Python 标准库，不引入第三方或 AGPL 依赖。
