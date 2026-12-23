# MiniMind Research Progress: Container Release

## Previous Repository Baseline

Branch: `k3s`

Baseline commit:

`ccd3031b39bbf4ea083a1c3247a3c906fea6d221`

The previous development baseline documented local training,
DPO validation and GRPO development.

## Research Continuation

The subsequent development work included:

- Agent reward evaluation.
- Multi-call training data preparation.
- Retrieval-augmented generation experiments.
- Agent data preparation and model export.
- vLLM GPU environment preparation.
- Inference API testing.
- Verified mathematical tool calls.
- Multi-call execution and repair behavior.
- Model, inference and agent container separation.
- Private and public image publication.

Selected historical experiment sources are retained under
`experiments/` for reference.

These files are historical development candidates, not a
fully portable training pipeline.

Not every original intermediate step was recovered as an
independent script.

Private launchers, credentials, datasets, checkpoints
and raw runtime logs are excluded.

## Container Development

See [MiniMind container development](../../docker/minimind/README.md)
for image identifiers, build procedures, audit limitations
and validation results.

## Release Status

- Three-component local end-to-end validation: PASS.
- Public image publication: PASS.
- Remote digest checks: 3/3.
- Anonymous manifest access: 3/3.
- Automated security audit: HOLD.
- Manual release authorization: recorded separately.

## Next Milestone

Prepare Kubernetes manifests and validate the NVIDIA GPU
runtime in the existing K3s cluster.

The current release does not claim successful K3s deployment.
