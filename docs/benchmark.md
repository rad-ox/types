# Benchmark plan

Do not infer performance from a passing unit test. Baseline: direct bounded integer update with the same validation semantics. Use deterministic inputs, warmup, several repetitions, and a visible result to inhibit elimination. Report machine, ISA, compiler revision, C flags, GC, dataset, sample size, median and tail latency, bytes/operation and energy when available. Run isolated on dedicated hardware for release decisions. No benchmark harness or results are claimed by this template.
