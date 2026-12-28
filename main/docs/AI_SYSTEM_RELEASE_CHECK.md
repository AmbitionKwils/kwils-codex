# AI System Release Check

Date: 2026-06-20

## Done
- iOS queues quality score, court detection, local highlight, rally segmentation, and reel generation tasks.
- Job state includes queued, uploading inputs, processing, retry, completed, failed, and cancelled.
- Admin exposes AI jobs, datasets, training jobs, models, release checks, and system/provider settings.
- Server baseline already includes vision/replay/media sync routes.
- Local backend health reports `aiConfigured: true` with model `deepseek-v4-flash`.
- Real DeepSeek JSON provider probe passes.

## Mock
- Local AI provider is mock/local-ready.
- Training datasets/models are scaffolded and not production model claims.

## Beta
- Cloud provider adapters.
- Rally segmentation.
- Reel generation.
- Multi-angle reconstruction.

## Real API-ready
- Provider/job contracts include provider ID, model name, progress, cost estimate, retry count, and errors.
- DeepSeek text generation is wired behind server env configuration and returns parseable JSON.

## Blocked
- OSS cloud storage is not active in the current local env.
- Real datasets/model artifacts.
- Accuracy validation.
- Production inference infrastructure.

## P0
- Do not claim production AI accuracy before model validation.
- Enable production storage/deployment before presenting cloud video AI as production.

## P1
- Configure one real provider in staging and verify end-to-end uploaded video job.

## P2
- Add model cards and dataset lineage.

## Next Version
- Formal training/evaluation pipeline and Admin model promotion workflow.
